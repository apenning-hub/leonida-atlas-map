// Leonida Atlas service worker: app shell and data work offline.
// HTML, app.js and style.css: network first (so a deploy shows up on the next load). Everything else same-origin
// (data, MapLibre, fonts, icons): cache first. build_site.sh stamps BUILD, so each deploy gets a fresh cache.
// Model files are not handled here: WebLLM keeps its own cache. Cross-origin requests (CDNs, API calls) pass straight through.
const BUILD = "__BUILD__", CACHE = "atlas-" + BUILD;
const SHELL = ["./", "index.html", "app.js", "style.css", "manifest.webmanifest", "vendor/maplibre-gl.js", "vendor/maplibre-gl.css", "icons/icon-192.png", "icons/apple-touch-icon.png",
  ...["locations", "vector", "checklist", "missables", "roadworks"].flatMap(n => [`data/${n}.json`, `../data/${n}.json`])];
self.addEventListener("install", e => { e.waitUntil(caches.open(CACHE).then(c => Promise.all(SHELL.map(u => c.add(u).catch(() => {})))).then(() => self.skipWaiting())); });
self.addEventListener("activate", e => { e.waitUntil(caches.keys().then(ks => Promise.all(ks.filter(k => k.startsWith("atlas-") && k !== CACHE).map(k => caches.delete(k)))).then(() => self.clients.claim())); });
const networkFirst = async req => { const c = await caches.open(CACHE); try { const r = await fetch(req); if (r.ok) c.put(req, r.clone()); return r; } catch { return (await c.match(req, {ignoreSearch: true})) || Response.error(); } };
const cacheFirst = async req => { const c = await caches.open(CACHE), hit = await c.match(req); if (hit) return hit; const r = await fetch(req); if (r.ok) c.put(req, r.clone()); return r; };
// Map tiles live in their own cache, so a code deploy doesn't throw them away. Their address carries the render's hash (?v=, tiles/index.json "rev"):
// a new render is fetched and replaces the old picture; offline, an older picture is better than none.
const TILES = "tiles-1";
const tileFirst = async req => {
  const c = await caches.open(TILES), hit = await c.match(req); if (hit) return hit;
  try { const r = await fetch(req); if (r.ok) { const copy = r.clone(); c.delete(req, {ignoreSearch: true}).then(() => c.put(req, copy)); } return r; }
  catch (e) { const old = await c.match(req, {ignoreSearch: true}); if (old) return old; throw e; }
};
self.addEventListener("fetch", e => {
  const req = e.request, u = new URL(req.url); if (req.method !== "GET" || u.origin !== location.origin || req.headers.has("range")) return;
  if (/\/tiles\/(day|night|game)\/\d+\/\d+_\d+\.(webp|jpg)$/.test(u.pathname)) return e.respondWith(tileFirst(req));
  const shell = req.mode === "navigate" || /\/(app\.js|style\.css|sw\.js|manifest\.webmanifest)$/.test(u.pathname) || u.pathname.endsWith("/");
  e.respondWith(shell ? networkFirst(req) : cacheFirst(req));
});
