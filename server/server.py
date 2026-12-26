#!/usr/bin/env python3
"""WatchYT personal YouTube remux backend.

Primary path (verified 2026-12-26): VISIONOS InnerTube client with a
visitorData obtained via the KR HOME residential proxy returns an HLS
master manifest; we pick the avc1 variant <= requested quality plus its
audio rendition playlist and ffmpeg -c copy remux to event HLS.

Fallback: IOS adaptive fMP4 tracks with a bgutils-js PO token (sidecar
on 127.0.0.1:9444) appended as pot= — kept for client changes; as of
2026-12-26 web PO tokens do not unlock IOS/ANDROID gated downloads
(only first 1MiB), so this path usually fails and returns 502.

Token-gated, session-cached 30min, max 2 concurrent ffmpeg.
"""
import http.client, json, os, re, shutil, socket, ssl, subprocess, threading, time, urllib.error, urllib.request, urllib.parse
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from urllib.parse import urlparse, parse_qs

PORT = int(os.environ.get("WATCHYT_PORT", "9443"))
TOKEN = os.environ.get("WATCHYT_TOKEN") or open("/etc/watchyt-yt/token").read().strip()
CACHE = os.environ.get("WATCHYT_CACHE", "/var/cache/watchyt-yt")
PROXY = os.environ.get("WATCHYT_HTTP_PROXY")
POT_URL = os.environ.get("WATCHYT_POT_URL", "http://127.0.0.1:9444")
MAX_FFMPEG = 2
SESSION_TTL = 1800
SAFARI_UA = ("Mozilla/5.0 (Macintosh; Intel Mac OS X 15_7_3) AppleWebKit/605.1.15 "
             "(KHTML, like Gecko) Version/26.0 Safari/605.1.15")
IOS_UA = "com.google.ios.youtube/20.30.4 (iPhone17,1; U; CPU iOS 18_5 like Mac OS X;)"
os.makedirs(CACHE, exist_ok=True)

sessions = {}
lock = threading.Lock()
ffmpeg_sem = threading.BoundedSemaphore(MAX_FFMPEG)
_visitor = {"data": None, "ts": 0}
_visitor_lock = threading.Lock()


def opener():
    if PROXY:
        return urllib.request.build_opener(
            urllib.request.ProxyHandler({"http": PROXY, "https": PROXY}))
    return urllib.request.build_opener()


def fetch(url, data=None, headers=None, timeout=25):
    req = urllib.request.Request(url, data=data, headers=headers or {})
    with opener().open(req, timeout=timeout) as r:
        return r.read()


def get_visitor(video_id):
    with _visitor_lock:
        if _visitor["data"] and time.time() - _visitor["ts"] < 6 * 3600:
            return _visitor["data"]
    html = fetch(f"https://www.youtube.com/watch?v={video_id}",
                 headers={"User-Agent": SAFARI_UA}).decode("utf-8", "ignore")
    m = re.search(r'"visitorData":"([^"]+)"', html)
    if not m:
        raise RuntimeError("visitorData not found")
    with _visitor_lock:
        _visitor.update(data=m.group(1), ts=time.time())
    return m.group(1)


def invalidate_visitor():
    with _visitor_lock:
        _visitor.update(data=None, ts=0)


def is_transient(err):
    if isinstance(err, (ssl.SSLError, ConnectionError, TimeoutError,
                        socket.timeout, http.client.RemoteDisconnected,
                        urllib.error.URLError)):
        return True
    if isinstance(err, urllib.error.HTTPError) and err.code in (502, 503, 504):
        return True
    msg = str(err).lower()
    return any(k in msg for k in ("unexpected_eof", "eof occurred", "connection reset",
                                  "connection aborted", "timed out", "timeout",
                                  "temporarily unavailable", "broken pipe",
                                  "remote end closed", "ffmpeg exited",
                                  "ffmpeg startup timeout"))


def player(client, ua, video_id, extra_headers=None, extra_body=None):
    body = {"context": {"client": client}, "videoId": video_id,
            "racyCheckOk": True, "contentCheckOk": True}
    if extra_body:
        body.update(extra_body)
    headers = {"Content-Type": "application/json", "User-Agent": ua,
               "X-Goog-Api-Format-Version": "2"}
    if extra_headers:
        headers.update(extra_headers)
    raw = fetch("https://www.youtube.com/youtubei/v1/player?prettyPrint=false",
                data=json.dumps(body).encode(), headers=headers)
    return json.loads(raw)


def resolve_visionos(video_id, quality):
    visitor = get_visitor(video_id)
    client = {"clientName": "VISIONOS", "clientVersion": "1.02",
              "deviceMake": "Apple", "deviceModel": "RealityDevice17,1",
              "userAgent": SAFARI_UA, "osName": "visionOS",
              "osVersion": "26.5.23O471", "hl": "zh-TW", "gl": "TW",
              "utcOffsetMinutes": 480, "visitorData": visitor}
    data = player(client, SAFARI_UA, video_id,
                  {"X-YouTube-Client-Name": "101", "X-Goog-Visitor-Id": visitor})
    status = (data.get("playabilityStatus") or {}).get("status")
    if status != "OK":
        reason = (data.get("playabilityStatus") or {}).get("reason", status)
        raise RuntimeError(f"visionos playability {status}: {reason}")
    sd = data.get("streamingData") or {}
    manifest_url = sd.get("hlsManifestUrl")
    if not manifest_url:
        raise RuntimeError("visionos: no hlsManifestUrl")
    manifest = fetch(manifest_url, headers={"User-Agent": SAFARI_UA}).decode()
    audio_groups = {}
    variants = []
    lines = manifest.splitlines()
    for i, line in enumerate(lines):
        if line.startswith("#EXT-X-MEDIA") and 'TYPE=AUDIO' in line:
            gid = re.search(r'GROUP-ID="([^"]+)"', line)
            uri = re.search(r'URI="([^"]+)"', line)
            if gid and uri:
                audio_groups[gid.group(1)] = uri.group(1)
        elif line.startswith("#EXT-X-STREAM-INF"):
            res = re.search(r"RESOLUTION=\d+x(\d+)", line)
            codecs = re.search(r'CODECS="([^"]+)"', line)
            audio = re.search(r'AUDIO="([^"]+)"', line)
            url = lines[i + 1].strip() if i + 1 < len(lines) else ""
            if url.startswith("http"):
                variants.append({
                    "height": int(res.group(1)) if res else 0,
                    "codecs": codecs.group(1) if codecs else "",
                    "audio": audio.group(1) if audio else None,
                    "url": url,
                })
    avc = [v for v in variants if "avc1" in v["codecs"]]
    under = [v for v in avc if v["height"] <= quality]
    if not (under or avc):
        raise RuntimeError("visionos: no avc1 variant")
    chosen = max(under or avc, key=lambda v: v["height"])
    audio_url = audio_groups.get(chosen["audio"])
    if not audio_url:
        raise RuntimeError("visionos: no audio rendition")
    return chosen["url"], audio_url, SAFARI_UA


def get_po_token(video_id):
    try:
        raw = urllib.request.urlopen(f"{POT_URL}/pot?video={video_id}", timeout=30).read()
        return json.loads(raw).get("poToken")
    except Exception:
        return None


def resolve_ios_fallback(video_id, quality):
    client = {"clientName": "IOS", "clientVersion": "20.30.4",
              "deviceMake": "Apple", "deviceModel": "iPhone17,1",
              "osName": "iOS", "osVersion": "18.5.22F76",
              "hl": "zh-TW", "gl": "TW", "utcOffsetMinutes": 480}
    data = player(client, IOS_UA, video_id)
    status = (data.get("playabilityStatus") or {}).get("status")
    if status != "OK":
        reason = (data.get("playabilityStatus") or {}).get("reason", status)
        raise RuntimeError(f"ios playability {status}: {reason}")
    sd = data.get("streamingData") or {}
    formats = sd.get("adaptiveFormats") or []
    videos = [f for f in formats if f.get("url")
              and (f.get("mimeType") or "").startswith("video/mp4")
              and "avc1" in (f.get("mimeType") or "")]
    audios = [f for f in formats if f.get("url")
              and (f.get("mimeType") or "").startswith("audio/mp4")]
    if not videos or not audios:
        raise RuntimeError("ios: no avc1/mp4a tracks")
    under = [f for f in videos if (f.get("height") or 9999) <= quality]
    video = max(under or videos, key=lambda f: f.get("height") or 0)
    audio = max(audios, key=lambda f: f.get("bitrate") or 0)
    pot = get_po_token(video_id)
    vurl, aurl = video["url"], audio["url"]
    if pot:
        sep = "&" if "?" in vurl else "?"
        vurl += sep + "pot=" + urllib.parse.quote(pot)
        sep = "&" if "?" in aurl else "?"
        aurl += sep + "pot=" + urllib.parse.quote(pot)
    return vurl, aurl, IOS_UA


def resolve(video_id, quality):
    last_err = None
    for attempt in range(1, 4):
        try:
            return resolve_visionos(video_id, quality)
        except Exception as vision_err:
            if is_transient(vision_err):
                # Same proxy egress: fallback would fail identically; retry primary.
                last_err = vision_err
                transient = True
            else:
                try:
                    return resolve_ios_fallback(video_id, quality)
                except Exception as ios_err:
                    last_err = RuntimeError(f"{vision_err}; fallback {ios_err}")
                    transient = is_transient(ios_err)
            print(f"resolve {video_id} attempt {attempt} failed "
                  f"transient={transient}: {str(last_err)[:160]}", flush=True)
            if not transient or attempt == 3:
                raise last_err
            invalidate_visitor()  # fresh visitorData next attempt
            time.sleep(1.5 * attempt)
    raise last_err


def _start_session_once(key, video_id, quality):
    vurl, aurl, ua = resolve(video_id, quality)
    if not ffmpeg_sem.acquire(blocking=False):
        raise RuntimeError("busy: too many concurrent streams")
    sdir = os.path.join(CACHE, key)
    shutil.rmtree(sdir, ignore_errors=True)
    os.makedirs(sdir)
    px = ["-http_proxy", PROXY] if PROXY else []
    rec = ["-reconnect", "1", "-reconnect_streamed", "1",
           "-reconnect_on_network_error", "1", "-reconnect_delay_max", "5"]
    cmd = ["ffmpeg", "-hide_banner", "-loglevel", "warning",
           "-readrate", "10", "-user_agent", ua] + px + rec + ["-i", vurl,
           "-readrate", "10", "-user_agent", ua] + px + rec + ["-i", aurl,
           "-map", "0:v:0", "-map", "1:a:0", "-c", "copy",
           "-f", "hls", "-hls_time", "4", "-hls_playlist_type", "event",
           "-hls_segment_filename", os.path.join(sdir, "seg%05d.ts"),
           os.path.join(sdir, "index.m3u8")]
    log = open(os.path.join(sdir, "ffmpeg.log"), "wb")
    proc = subprocess.Popen(cmd, stdout=log, stderr=log,
                            preexec_fn=lambda: os.nice(10))
    with lock:
        sessions[key] = {"dir": sdir, "proc": proc, "last": time.time()}

    def waiter():
        proc.wait()
        ffmpeg_sem.release()
    threading.Thread(target=waiter, daemon=True).start()
    playlist = os.path.join(sdir, "index.m3u8")
    for _ in range(120):
        if os.path.exists(playlist) and ".ts" in open(playlist).read():
            return sdir
        if proc.poll() is not None:
            tail = open(os.path.join(sdir, "ffmpeg.log")).read()[-300:]
            tail = re.sub(r"https?://\S+", "<url>", tail)
            raise RuntimeError(f"ffmpeg exited {proc.returncode}: {tail}")
        time.sleep(0.25)
    raise RuntimeError("ffmpeg startup timeout")


def start_session(key, video_id, quality):
    for attempt in range(1, 3):
        try:
            return _start_session_once(key, video_id, quality)
        except Exception as err:
            print(f"start_session {key} attempt {attempt} failed: "
                  f"{str(err)[:160]}", flush=True)
            if attempt == 2 or not str(err).startswith("ffmpeg"):
                raise
            invalidate_visitor()
            time.sleep(2)  # let waiter release ffmpeg semaphore / proxy recover


def get_session(video_id, quality):
    key = f"{video_id}_{quality}"
    with lock:
        s = sessions.get(key)
        if s and time.time() - s["last"] < SESSION_TTL and \
           os.path.exists(os.path.join(s["dir"], "index.m3u8")):
            s["last"] = time.time()
            return s["dir"]
    return start_session(key, video_id, quality)


def cleanup():
    while True:
        time.sleep(300)
        now = time.time()
        with lock:
            for key, s in list(sessions.items()):
                if now - s["last"] > SESSION_TTL:
                    if s["proc"].poll() is None:
                        s["proc"].kill()
                    shutil.rmtree(s["dir"], ignore_errors=True)
                    del sessions[key]


class Handler(BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"

    def log_message(self, fmt, *args):
        pass

    def send_json(self, code, obj):
        body = json.dumps(obj, ensure_ascii=False).encode()
        self.send_response(code)
        self.send_header("Content-Type", "application/json; charset=utf-8")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def do_GET(self):
        u = urlparse(self.path)
        qs = parse_qs(u.query)
        if u.path == "/yt/health":
            pot_ok = False
            try:
                pot_ok = json.loads(urllib.request.urlopen(
                    f"{POT_URL}/health", timeout=3).read()).get("ok", False)
            except Exception:
                pass
            return self.send_json(200, {"ok": True, "service": "watchyt-yt",
                                        "potSidecar": pot_ok})
        if qs.get("k", [""])[0] != TOKEN:
            return self.send_json(403, {"ok": False, "error": "bad token"})
        m = re.fullmatch(r"/yt/([\w-]{11})/(index\.m3u8|seg\d{5}\.ts)", u.path)
        if not m:
            return self.send_json(404, {"ok": False, "error": "not found"})
        video_id, fname = m.groups()
        quality = qs.get("q", ["480"])[0]
        quality = int(quality) if quality in ("360", "480", "720") else 480
        try:
            sdir = get_session(video_id, quality)
        except Exception as e:
            code = 503 if "busy" in str(e) else 502
            return self.send_json(code, {"ok": False, "error": str(e)[:300]})
        path = os.path.join(sdir, fname)
        for _ in range(40):
            if os.path.exists(path) and os.path.getsize(path) > 0:
                break
            time.sleep(0.25)
        if not os.path.exists(path):
            return self.send_json(404, {"ok": False, "error": "segment not ready"})
        data = open(path, "rb").read()
        if fname.endswith(".m3u8"):
            text = data.decode()
            text = re.sub(r"(seg\d{5}\.ts)", rf"\1?q={quality}&k={TOKEN}", text)
            data = text.encode()
            ctype = "application/vnd.apple.mpegurl"
        else:
            ctype = "video/mp2t"
        self.send_response(200)
        self.send_header("Content-Type", ctype)
        self.send_header("Content-Length", str(len(data)))
        self.send_header("Cache-Control", "no-cache")
        self.end_headers()
        self.wfile.write(data)


if __name__ == "__main__":
    import ssl
    threading.Thread(target=cleanup, daemon=True).start()
    server = ThreadingHTTPServer(("0.0.0.0", PORT), Handler)
    ctx = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
    cert_dir = os.environ.get("WATCHYT_CERT_DIR",
                              "/etc/letsencrypt/live/ns1.shielddns.us.ci")
    ctx.load_cert_chain(f"{cert_dir}/fullchain.pem", f"{cert_dir}/privkey.pem")
    server.socket = ctx.wrap_socket(server.socket, server_side=True)
    print(f"watchyt-yt listening :{PORT}", flush=True)
    server.serve_forever()
