// WatchYT PO token generator (bgutils-js, user-approved 2026-12-26).
// Modes:
//   node pot.cjs <videoId>     -> prints {"poToken":"..."} (fresh minter)
//   node pot.cjs --serve       -> HTTP 127.0.0.1:9444/pot?video=<id>
//                                 caches minter until integrity TTL refresh
// All Google requests go through WATCHYT_HTTP_PROXY when set, so token
// generation shares egress with InnerTube resolve + ffmpeg download.
import http from 'node:http';
import https from 'node:https';
import { JSDOM } from 'jsdom';
import { HttpsProxyAgent } from 'https-proxy-agent';
import { BotGuardClient, getChallenge } from 'bgutils-js/botguard';
import { WebPoMinter } from 'bgutils-js/webpo';
import { getHeaders, buildURL } from 'bgutils-js/utils';

const REQUEST_KEY = 'O43z0dpjhgX20SCx4KAo'; // YouTube web BotGuard request key
const PROXY = process.env.WATCHYT_HTTP_PROXY || '';
const UA = 'Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36';

function fetchViaProxy(url, options = {}) {
  return new Promise((resolve, reject) => {
    const u = new URL(url);
    const req = https.request({
      hostname: u.hostname,
      port: u.port || 443,
      path: u.pathname + u.search,
      method: options.method || 'GET',
      headers: options.headers || {},
      agent: PROXY ? new HttpsProxyAgent(PROXY) : undefined,
      timeout: 30000,
    }, (res) => {
      const chunks = [];
      res.on('data', (c) => chunks.push(c));
      res.on('end', () => {
        const text = Buffer.concat(chunks).toString('utf-8');
        resolve({
          ok: res.statusCode >= 200 && res.statusCode < 300,
          status: res.statusCode,
          text: async () => text,
          json: async () => JSON.parse(text),
        });
      });
    });
    req.on('error', reject);
    req.on('timeout', () => req.destroy(new Error('fetch timeout')));
    if (options.body) req.write(options.body);
    req.end();
  });
}

let minterState = null; // {minter, expiresAt}
let minterPromise = null;

async function createMinter() {
  const challenge = await getChallenge({
    requestKey: REQUEST_KEY,
    fetchFunction: fetchViaProxy,
  });
  const dom = new JSDOM(
    '<!DOCTYPE html><html><head><title>YouTube</title></head><body></body></html>',
    { url: 'https://www.youtube.com/', referrer: 'https://www.youtube.com/', userAgent: UA, pretendToBeVisual: true }
  );
  // BotGuard VM expects browser globals; expose jsdom's on globalThis.
  globalThis.window = dom.window;
  globalThis.document = dom.window.document;
  globalThis.navigator = dom.window.navigator;
  globalThis.location = dom.window.location;
  globalThis.HTMLElement = dom.window.HTMLElement;
  globalThis.getComputedStyle = dom.window.getComputedStyle;
  globalThis.requestAnimationFrame = dom.window.requestAnimationFrame;
  globalThis.matchMedia = dom.window.matchMedia;
  const script = challenge.interpreterJavascript?.privateDoNotAccessOrElseSafeScriptWrappedValue;
  if (script) {
    new Function(script)();
  } else if (challenge.interpreterUrl?.privateDoNotAccessOrElseTrustedResourceUrlWrappedValue) {
    const url = 'https:' + challenge.interpreterUrl.privateDoNotAccessOrElseTrustedResourceUrlWrappedValue;
    const resp = await fetchViaProxy(url, { headers: { 'user-agent': UA } });
    new Function(await resp.text())();
  } else {
    throw new Error('no interpreter script in challenge');
  }
  const botguard = await BotGuardClient.create({
    program: challenge.program,
    globalName: challenge.globalName,
    globalObject: globalThis,
  });
  const webPoSignalOutput = [];
  const botguardResponse = await botguard.snapshot({ webPoSignalOutput });
  const itResp = await fetchViaProxy(buildURL('GenerateIT', false), {
    method: 'POST',
    headers: getHeaders(),
    body: JSON.stringify([REQUEST_KEY, botguardResponse]),
  });
  if (!itResp.ok) throw new Error(`GenerateIT HTTP ${itResp.status}`);
  const [integrityToken, estimatedTtlSecs, mintRefreshThreshold, websafeFallbackToken] = await itResp.json();
  if (!integrityToken) throw new Error('no integrity token');
  const minter = await WebPoMinter.create(
    { integrityToken, estimatedTtlSecs, mintRefreshThreshold, websafeFallbackToken },
    webPoSignalOutput
  );
  const ttl = Math.min(estimatedTtlSecs || 3600, 6 * 3600);
  const refresh = mintRefreshThreshold && mintRefreshThreshold < ttl ? mintRefreshThreshold : ttl * 0.8;
  return { minter, expiresAt: Date.now() + refresh * 1000, ttl };
}

async function getMinter() {
  if (minterState && Date.now() < minterState.expiresAt) return minterState.minter;
  if (!minterPromise) {
    minterPromise = createMinter()
      .then((s) => { minterState = s; return s.minter; })
      .finally(() => { minterPromise = null; });
  }
  return minterPromise;
}

async function mint(videoId) {
  try {
    const minter = await getMinter();
    return await minter.mintAsWebsafeString(videoId);
  } catch (e) {
    // one retry with a fresh minter (stale integrity token etc.)
    minterState = null;
    const minter = await getMinter();
    return await minter.mintAsWebsafeString(videoId);
  }
}

if (process.argv[2] === '--serve') {
  const port = parseInt(process.env.WATCHYT_POT_PORT || '9444', 10);
  const server = http.createServer(async (req, res) => {
    const u = new URL(req.url, 'http://127.0.0.1');
    const send = (code, obj) => {
      const body = JSON.stringify(obj);
      res.writeHead(code, { 'Content-Type': 'application/json', 'Content-Length': Buffer.byteLength(body) });
      res.end(body);
    };
    if (u.pathname === '/health') return send(200, { ok: true, minterReady: !!minterState });
    if (u.pathname !== '/pot') return send(404, { ok: false, error: 'not found' });
    const video = u.searchParams.get('video') || '';
    if (!/^[\w-]{11}$/.test(video)) return send(400, { ok: false, error: 'bad video id' });
    try {
      const poToken = await mint(video);
      send(200, { ok: true, poToken });
    } catch (e) {
      send(502, { ok: false, error: String(e && e.message || e).slice(0, 200) });
    }
  });
  server.listen(port, '127.0.0.1', () => console.log(`pot sidecar listening 127.0.0.1:${port}`));
  // warm up minter in background
  getMinter().then(() => console.log('minter ready')).catch((e) => console.error('warmup failed:', e.message));
} else {
  const videoId = process.argv[2];
  if (!videoId) { console.error('usage: pot.cjs <videoId> | --serve'); process.exit(2); }
  mint(videoId)
    .then((poToken) => { console.log(JSON.stringify({ ok: true, poToken })); })
    .catch((e) => { console.error('mint failed:', e.message); process.exit(1); });
}
