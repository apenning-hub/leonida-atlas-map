// Leonida Atlas service worker: the app opens from this device, online or not, and updates itself in the background.
// tools/build_site.sh fills FILES with every file the app needs and a hash of its content. A deploy therefore changes this script, and the
// browser installs it: files with the same hash are kept, the others are fetched, and only when every one is right does the new version
// take over (app.js then offers a reload). So two versions never mix, and an update costs only what changed. In a repo checkout FILES is empty.
// The pictures in fanart/ may be missing: the app works without them. Stickers are too many to fetch ahead, so each is kept once it has been seen.
// Model files are not handled here: WebLLM keeps its own cache. Cross-origin requests (CDNs, API calls) pass straight through.
const FILES = {/*FILES*/}, CACHE = "atlas-files", ROOT = self.registration.scope, key = p => `${ROOT}${encodeURI(p)}?h=${FILES[p]}`;
const hash = async r => [...new Uint8Array(await crypto.subtle.digest("SHA-256", await r.clone().arrayBuffer()))].map(b => b.toString(16).padStart(2, "0")).join("").slice(0, 12);
async function fetchFile(c, p) {
  if (await c.match(key(p))) return;
  for (const cache of ["default", "reload"]) { const r = await fetch(ROOT + encodeURI(p), {cache}); if (r.ok && await hash(r) === FILES[p]) return c.put(key(p), r); } // the page has often just fetched it; if that copy is old, ask the server
  throw new Error(p + " is not the version this build needs");
}
self.addEventListener("install", e => e.waitUntil(caches.open(CACHE).then(c => Promise.all(Object.keys(FILES).map(p => fetchFile(c, p).catch(e => { if (!p.startsWith("fanart/")) throw e; })))).then(() => self.skipWaiting())));
self.addEventListener("activate", e => e.waitUntil((async () => {
  for (const k of await caches.keys()) if (k.startsWith("atlas-") && k !== CACHE) await caches.delete(k);
  const c = await caches.open(CACHE), keep = new Set(Object.keys(FILES).map(key)); for (const r of await c.keys()) if (!keep.has(r.url)) await c.delete(r);
  const t = await caches.open(TILES); for (const r of await t.keys()) if (/\/fanart\/pins\/[0-9a-f]{12}\.webp/.test(r.url)) await t.delete(r); // the first set of stickers, which the app no longer has
  await self.clients.claim();
})()));
const appFile = async (p, req) => (await (await caches.open(CACHE)).match(key(p))) || fetch(req);
// Map tiles, stickers and extra glyphs live in their own cache, so a deploy doesn't throw them away. A tile's address carries the render's hash (?v=, tiles/index.json "rev"; the stickers' is "v" in fanart/pics.json):
// a new render is fetched and replaces the old picture; offline, an older picture is better than none.
const TILES = "tiles-1";
const tileFirst = async req => {
  const c = await caches.open(TILES), hit = await c.match(req); if (hit) return hit;
  try { const r = await fetch(req); if (r.ok) { const copy = r.clone(); c.delete(req, {ignoreSearch: true}).then(() => c.put(req, copy)).catch(() => {}); } return r; }
  catch (e) { const old = await c.match(req, {ignoreSearch: true}); if (old) return old; throw e; }
};
self.addEventListener("fetch", e => {
  const req = e.request; if (req.method !== "GET" || !req.url.startsWith(ROOT) || req.headers.has("range") || req.headers.has("x-save")) return;
  const p = decodeURIComponent(new URL(req.url).pathname.slice(new URL(ROOT).pathname.length)) || "index.html";
  if (FILES[p]) return e.respondWith(appFile(p, req));
  if (/^(tiles\/(day|night|game)\/\d+\/\d+_\d+\.(webp|jpg)|fanart\/pins\/[^/]+\.webp|fonts\/.+\.pbf)$/.test(p)) e.respondWith(tileFirst(req));
});
