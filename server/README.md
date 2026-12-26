# WatchYT YouTube remux backend (shielddns-1)

Status 2026-12-26: DEPLOYED and verified live.

App URL format:
    https://ns1.shielddns.us.ci:9443/yt/{videoId}/index.m3u8?q=480&k=<token in ~/workspace/watchyt/server-token.txt>
Health: https://ns1.shielddns.us.ci:9443/yt/health  (includes potSidecar flag)

## How it works

Primary path (verified): VISIONOS InnerTube client (1.02, Safari UA,
X-YouTube-Client-Name 101) with visitorData fetched through the KR HOME
residential proxy (127.0.0.1:7890) returns an HLS master manifest.
server.py picks the avc1 variant <= q (360/480/720) plus its audio
rendition playlist; ffmpeg -c copy -readrate 10 remuxes to event HLS.
Session cache 30min, max 2 concurrent ffmpeg (3rd gets 503 busy),
Nice=10, CPUQuota=60%, MemoryMax=400M, reuses ns1 LE cert, port 9443.
Startup ~13-18s (proxy resolve latency); segments then stream ahead.

PO token sidecar (watchyt-pot, 127.0.0.1:9444, bgutils-js 4.0.3 +
jsdom 31 bundled to pot.cjs, runs on /opt/node24): mints WebPO tokens
bound to video ID, minter cached until integrity-token refresh
threshold, all Google traffic via the same proxy egress. Integrated as
fallback: IOS adaptive tracks get &pot= appended. Verified 2026-12-26
that web PO tokens do NOT unlock IOS/ANDROID gated downloads (still
403 past first 1MiB; WEB/MWEB are SABR-only, TV muxed is
signatureCipher, VR LOGIN_REQUIRED) — hence visionOS HLS is primary
and the sidecar is kept for future client changes. Sidecar RSS ~90-120MB,
MemoryMax=320M. GET /pot?video=<id>, GET /health (localhost only).

Errors: JSON {ok:false,error} — 502 resolve/ffmpeg, 503 busy, 403 bad
token. Signed URLs are stripped from error messages.
Known fragility: depends on KR HOME proxy egress; during its periodic
node harvest the proxy briefly refuses connections and playlist
requests can 502 — retry. Made-for-kids / age / region-restricted
videos may fail resolve. E2.1.Micro 1GB RAM: watch load during
concurrent streams + KR harvest.

## Files / rebuild pot.cjs

pot.mjs is the source. Bundle (needs bgutils-js, jsdom, https-proxy-agent,
esbuild): esbuild --bundle --platform=node --target=node18 --format=cjs,
then replace require.resolve("./xhr-sync-worker.js") with __filename
(jsdom sync-XHR worker stub; unused). pot.cjs is gitignored (11MB).
Host node: /opt/node24 (official tarball, sha256 verified) because
jsdom 31 needs Node >=22.15-ish; system node is 18.

## Install / rollback

    scp server.py pot.cjs watchyt-yt.service watchyt-pot.service install.sh token ubuntu@168.110.15.129:/tmp/
    ssh ubuntu@168.110.15.129 'cd /tmp && sudo bash install.sh'
Rollback: sudo systemctl disable --now watchyt-yt watchyt-pot
