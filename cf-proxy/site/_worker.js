// WristPlay stream proxy: wristplay.pages.dev -> Oracle origin.
// Playlists never cached; segments cached at edge.
const ORIGIN = "https://ns1.shielddns.us.ci:9443";
export default {
  async fetch(request, env, ctx) {
    const url = new URL(request.url);
    if (!url.pathname.startsWith("/yt/")) {
      return new Response("WristPlay", { headers: { "content-type": "text/plain" } });
    }
    const isSegment = /\.(ts|m4s|mp4)$/.test(url.pathname);
    const cache = caches.default;
    if (isSegment) {
      const hit = await cache.match(request);
      if (hit) return hit;
    }
    const headers = new Headers();
    const range = request.headers.get("range");
    if (range) headers.set("range", range);
    headers.set("user-agent", request.headers.get("user-agent") || "WristPlay");
    let resp;
    try {
      resp = await fetch(ORIGIN + url.pathname + url.search, { headers, redirect: "follow" });
    } catch (e) {
      return new Response(JSON.stringify({ ok: false, error: "origin unreachable" }), {
        status: 502, headers: { "content-type": "application/json" }
      });
    }
    const out = new Headers(resp.headers);
    out.delete("set-cookie");
    if (isSegment && resp.status === 200) {
      out.set("cache-control", "public, max-age=3600");
      const cached = new Response(resp.clone().body, { status: resp.status, headers: out });
      ctx.waitUntil(cache.put(request, cached));
    } else {
      out.set("cache-control", "no-store");
    }
    return new Response(resp.body, { status: resp.status, headers: out });
  }
};
