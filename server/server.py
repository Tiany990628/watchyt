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
                bw = re.search(r"BANDWIDTH=(\d+)", line)
                resfull = re.search(r"RESOLUTION=(\d+x\d+)", line)
                variants.append({
                    "bandwidth": int(bw.group(1)) if bw else 1500000,
                    "resolution": resfull.group(1) if resfull else f"854x{quality}",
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
    return chosen["url"], audio_url, SAFARI_UA, chosen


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
    return vurl, aurl, IOS_UA, {"height":quality,"codecs":"avc1.640028,mp4a.40.2","bandwidth":1500000}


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



# --- HLS proxy sessions (no ffmpeg): rewrite playlists, proxy segments ---
import hashlib
seg_cache = {}
seg_cache_lock = threading.Lock()

def _fetch_playlist(sess, kind):
    with sess.setdefault(kind+"_lock", threading.Lock()):
        return _fetch_playlist_locked(sess, kind)

def _fetch_playlist_locked(sess, kind):
    now = time.time()
    if sess.get(kind+"_pl") and now - sess.get(kind+"_ts",0) < 10:
        return sess[kind+"_pl"]
    url = sess["vurl"] if kind=="video" else sess["aurl"]
    text = fetch(url, headers={"User-Agent": sess["ua"]}).decode()
    out = []
    for line in text.splitlines():
        line=line.strip()
        if line.startswith("http"):
            h = hashlib.sha1(line.encode()).hexdigest()[:16]
            with lock:
                sess["segs"][h] = line
            out.append(f"s/{h}.ts?q={sess['quality']}&k={TOKEN}")
        elif 'URI="http' in line:
            m=re.search(r'URI="(http[^"]+)"', line)
            if m:
                h=hashlib.sha1(m.group(1).encode()).hexdigest()[:16]
                with lock: sess["segs"][h]=m.group(1)
                line=line.replace(m.group(1), f"s/{h}.ts?q={sess['quality']}&k={TOKEN}")
            out.append(line)
        else:
            out.append(line)
    pl = "\n".join(out) + "\n"
    sess[kind+"_pl"]=pl; sess[kind+"_ts"]=now
    return pl

def _prefetch(sess):
    try:
        pls={}
        def load(kind): pls[kind]=_fetch_playlist(sess,kind)
        ts=[threading.Thread(target=load,args=(k,)) for k in ("video","audio")]
        [t.start() for t in ts]; [t.join() for t in ts]
        # prefetch first 2 segments of each in parallel
        urls=[]
        for kind in ("video","audio"):
            hs=re.findall(r"s/([0-9a-f]{16})\.ts", pls[kind])[:2]
            urls += [sess["segs"][h] for h in hs if h in sess["segs"]]
        def grab(u):
            try:
                data=fetch(u, headers={"User-Agent":sess["ua"]}, timeout=30)
                h=hashlib.sha1(u.encode()).hexdigest()[:16]
                with seg_cache_lock: seg_cache[h]=data
            except Exception: pass
        ts=[threading.Thread(target=grab,args=(u,)) for u in urls]
        [t.start() for t in ts]
    except Exception as e:
        print("prefetch failed", str(e)[:120], flush=True)

def get_session(video_id, quality):
    key=f"{video_id}_{quality}"
    with lock:
        sess=sessions.get(key)
        if sess and time.time()-sess["last"]<SESSION_TTL:
            sess["last"]=time.time(); return sess
    vurl,aurl,ua,info=resolve(video_id,quality)
    sess={"vurl":vurl,"aurl":aurl,"ua":ua,"info":info,"quality":quality,
          "segs":{},"last":time.time()}
    with lock: sessions[key]=sess
    threading.Thread(target=_prefetch,args=(sess,),daemon=True).start()
    return sess

def master_playlist(sess):
    info=sess["info"]; q=sess["quality"]
    codecs=info.get("codecs") or "avc1.640028,mp4a.40.2"
    if "mp4a" not in codecs: codecs+=",mp4a.40.2"
    return ("#EXTM3U\n#EXT-X-VERSION:6\n"
      f'#EXT-X-MEDIA:TYPE=AUDIO,GROUP-ID="aud",NAME="Audio",DEFAULT=YES,AUTOSELECT=YES,URI="audio.m3u8?q={q}&k={TOKEN}"\n'
      f'#EXT-X-STREAM-INF:BANDWIDTH={info.get("bandwidth",1500000)},RESOLUTION={info.get("resolution","854x480")},CODECS="{codecs}",AUDIO="aud"\n'
      f"video.m3u8?q={q}&k={TOKEN}\n")

def cleanup():
    while True:
        time.sleep(300)
        now=time.time()
        with lock:
            for key,sess in list(sessions.items()):
                if now-sess["last"]>SESSION_TTL:
                    del sessions[key]
        with seg_cache_lock:
            if len(seg_cache)>200: seg_cache.clear()

class TLSServer(ThreadingHTTPServer):
    daemon_threads = True
    request_queue_size = 64
    ssl_ctx = None

    def get_request(self):
        sock, addr = self.socket.accept()
        sock.settimeout(10)
        try:
            # Handshake in accept loop only with a hard timeout; a scanner
            # that never speaks TLS must not block all later connections.
            return self.ssl_ctx.wrap_socket(sock, server_side=True), addr
        except Exception:
            try: sock.close()
            except Exception: pass
            raise ConnectionAbortedError("tls handshake failed")

    def process_request(self, request, client_address):
        request.settimeout(60)
        super().process_request(request, client_address)

class Handler(BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"
    timeout = 60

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
        m = re.fullmatch(r"/yt/([\w-]{11})/(index\.m3u8|video\.m3u8|audio\.m3u8|s/[0-9a-f]{16}\.ts)", u.path)
        if not m:
            return self.send_json(404, {"ok": False, "error": "not found"})
        video_id, fname = m.groups()
        quality = qs.get("q", ["480"])[0]
        quality = int(quality) if quality in ("360", "480", "720") else 480
        try:
            sess = get_session(video_id, quality)
        except Exception as e:
            code = 503 if "busy" in str(e) else 502
            return self.send_json(code, {"ok": False, "error": str(e)[:300]})
        try:
            if fname == "index.m3u8":
                data = master_playlist(sess).encode(); ctype="application/vnd.apple.mpegurl"
            elif fname in ("video.m3u8","audio.m3u8"):
                data = _fetch_playlist(sess, fname.split(".")[0]).encode(); ctype="application/vnd.apple.mpegurl"
            else:
                h = fname[2:-3]
                with seg_cache_lock: data = seg_cache.get(h)
                if data is None:
                    url = sess["segs"].get(h)
                    if not url:
                        _fetch_playlist(sess,"video"); _fetch_playlist(sess,"audio")
                        url = sess["segs"].get(h)
                    if not url:
                        return self.send_json(404, {"ok": False, "error": "segment unknown"})
                    data = fetch(url, headers={"User-Agent": sess["ua"]}, timeout=30)
                    with seg_cache_lock:
                        if len(seg_cache)<200: seg_cache[h]=data
                ctype="video/mp2t"
        except Exception as e:
            return self.send_json(502, {"ok": False, "error": str(e)[:300]})
        self.send_response(200)
        self.send_header("Content-Type", ctype)
        self.send_header("Content-Length", str(len(data)))
        self.send_header("Cache-Control", "no-cache")
        self.end_headers()
        self.wfile.write(data)


if __name__ == "__main__":
    import ssl
    threading.Thread(target=cleanup, daemon=True).start()
    server = TLSServer(("0.0.0.0", PORT), Handler)
    ctx = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
    cert_dir = os.environ.get("WATCHYT_CERT_DIR",
                              "/etc/letsencrypt/live/ns1.shielddns.us.ci")
    ctx.load_cert_chain(f"{cert_dir}/fullchain.pem", f"{cert_dir}/privkey.pem")
    server.ssl_ctx = ctx
    print(f"watchyt-yt listening :{PORT}", flush=True)
    server.serve_forever()
