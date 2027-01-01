// Leonida Atlas: an unofficial fan map with chat, search and filters. Vector map drawn on the GPU with MapLibre GL.
// Engines: quick (rules, offline), claude and openai (your own key, called from the browser), device (WebLLM, opt-in download).
// what the data and the quick answers' rules (web/answers.js) share, filled in once they have arrived: the map doesn't wait for them
let CAT, CK, D, LOC, MS, MSBY, SEC, book, dkey, fmtLine, groupOf, inChapter, inDistrict, isCounted, keyOf, matchCategory, matchDistrict, missionName, norm, quick;
const SHARED = m => ({CAT, CK, D, LOC, MS, MSBY, SEC, book, dkey, fmtLine, groupOf, inChapter, inDistrict, isCounted, keyOf, matchCategory, matchDistrict, missionName, norm, quick} = m);
const $ = s => document.querySelector(s);
const esc = s => String(s ?? "").replace(/[&<>"']/g, c => ({"&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;", "'": "&#39;"}[c]));
const store = {get(k) { try { return localStorage.getItem(k); } catch { return null; } }, set(k, v) { try { v == null ? localStorage.removeItem(k) : localStorage.setItem(k, v); return true; } catch { return false; } }};
const saved = (k, d) => { try { return JSON.parse(store.get(k)) ?? d; } catch { return d; } }, savedList = k => { const a = saved(k, []); return Array.isArray(a) ? a : []; };
const BASE = new URL(".", location.href).href;

/* ---------- paths: deployed build (flat) or repo checkout (web/ beside data/ at the repo root) ---------- */
let ROOT = "", booted; const dataReady = new Promise(r => booted = r); // true once the places are on the map, false if they couldn't load
async function loadJSON(url, onProgress) {
  const r = await fetch(url); if (!r.ok) throw new Error(url + " " + r.status);
  if (!onProgress || !r.body) return r.json();
  const rd = r.body.getReader(); const parts = []; let n = 0;
  for (;;) { const {done, value} = await rd.read(); if (done) break; parts.push(value); n += value.length; onProgress(n); }
  return JSON.parse(new TextDecoder().decode(await new Blob(parts).arrayBuffer()));
}
const TIDX = await loadJSON("tiles/index.json").catch(() => { ROOT = "../"; return loadJSON("../tiles/index.json"); }).catch(() => { ROOT = ""; return null; });
// the small files start downloading now; the places, the rules and the drawings (titles, pins), most of the first visit, only once the map is there (at the bottom of this file)
const data = (n, onProgress) => { const p = loadJSON(`${ROOT}data/${n}.json`, onProgress); p.catch(() => {}); return p; };
/* ---------- fan art: Rockstar's own pictures, every one of them in fanart/ (see its README). Without that folder the app has its own drawn titles and pins, and no Cal ---------- */
const ICONS = "arcade bank basejump bookswap bridge card doubloon drone fence fishing flamingo gang hoop hunting kenton knife magazine meteorite mural package payday playlist race range safe safehouse smash streetart stunt towatm treasure underwater waink watch weapon"; // the kinds of place with one of the game's icons: tools/build_site.sh fills in what is in fanart/icons, nothing if there is no fanart/
const ART = new URL(ROOT + "fanart/", location.href).href;
let PICS = null, fun = null; // place -> its picture in fanart/pins; and web/fun.js, with Cal and the postcards. Both stay null without the folder
const picUrl = id => `${ART}pins/${id}.webp${PICS.v ? "?v=" + PICS.v : ""}`;
// the six areas with a postcard: where its lettering goes round the area's point (box: as in titles.json; `at`: a point for the three the data has none for) and which districts the postcard takes you to
const CARDS = [
  {id: "vicecity", name: "Vice City", box: [-143, -39.5, 163, 79.0], show: ["Vice City", "Vice Beach"]},
  {id: "leonidakeys", name: "Leonida Keys", at: [-6450, -5300], box: [-70, -36.1, 140, 72.3], show: ["Corsair Key", "Shoeless Keys", "Key Lento", "Abismo Key", "Maroon Key", "Permit Keys", "Southwind", "Goose Key", "Riquezas Keys"]},
  {id: "grassrivers", name: "Grassrivers", at: [-4650, -1420], box: [-90, -20.7, 180, 41.4], show: ["Big Pine", "Breakwater Quarry"]},
  {id: "portgellhorn", name: "Port Gellhorn", box: [-93, -35.4, 140, 70.8], show: ["Port Gellhorn", "North Gellhorn", "South Gellhorn", "Gellhorn International Raceway"]},
  {id: "ambrosia", name: "Ambrosia", box: [-86, -27.9, 162, 55.7], show: ["Ambrosia"]},
  {id: "mountkalaganationalpark", name: "Mount Kalaga", at: [-3600, 6450], box: [-71, -37.7, 142, 75.3], show: ["Mount Kalaga", "West Kalaga", "East Kalaga"]},
];
const EXTRAS = ["vector", "roadworks", "missables", "checklist"].map(n => data(n).catch(() => null));

/* ---------- projection: the game world is web-mercator tile (128,128) at zoom 8 ---------- */
const DEG = 180 / Math.PI;
const uv = (u, v) => [u * 1.40625 / 1024, Math.atan(Math.sinh(-Math.PI * v / 131072)) * DEG];
const ll = (x, y) => uv((x + 16384) / 32, (16384 - y) / 32);
const HOME = [ll(-10400, -9000), ll(3600, 9300)];

/* ---------- themes: colours of the labels drawn over the map, and of the map key in Settings (key: [fill, edge], the ones tools/render_tiles.py draws with) ---------- */
const THEMES = {
  day: {sea: "#8CC2DC", border: "#77716A", label: "#2B2B2B", region: "#2F2F2F", water: "#12455F", halo: "rgba(255,255,255,0.9)", shield: ["#FFFFFF", "#6B6B6B"], shieldText: "#222",
    key: {ground: "#E7E3DA", enter: ["#CFB992", "#A9936C"], other: ["#D3CFC6", "#BFB9AD"], highway: ["#F7C766", "#D49A2E"], main: ["#FFF0C4", "#C9B587"], street: ["#FFFFFF", "#C6BFB0"], race: ["#F0EBD0", "#8E8A6C"], rail: ["#B3BCCB", "#8B95A6"], path: ["#A88A5E"]}},
  night: {sea: "#0A1C27", border: "#99A1AA", label: "#E6E8EA", region: "#F2F2F2", water: "#9CCDEC", halo: "rgba(0,0,0,0.8)", shield: ["#3B4048", "#8B9097"], shieldText: "#E6E8EA",
    key: {ground: "#2D3137", enter: ["#665A46", "#85765A"], other: ["#3D434C", "#4B525C"], highway: ["#BE9240", "#4A3A18"], main: ["#8A8264", "#1A1C1F"], street: ["#585D65", "#1A1C1F"], race: ["#6B7A66", "#17191B"], rail: ["#6E88B4", "#2C3A50"], path: ["#7A6950"]}},
};
const GAMEKEY = {ground: "#BCC0C8", enter: ["#94A4BC"], other: ["#ACB8CC"], highway: ["#DAD6C2"], street: ["#D0D0D8"]};
let theme = store.get("theme"); if (!THEMES[theme]) theme = matchMedia("(prefers-color-scheme: dark)").matches ? "night" : "day"; // the device's own setting until the moon button is used
document.documentElement.dataset.map = theme;

/* ---------- map style: "game" is the in-game map (gtadb.org's tiles, tiles/game), "atlas" is our own drawn map (tiles/day, tiles/night) ----------
   tiles/index.json lists the blocks that exist in each set (the rest is open sea) and each set's sea colour. The game set has
   one look; at night it is shown at reduced brightness, and the sea behind it is darkened to match. */
const TBASE = new URL(ROOT + "tiles/", location.href).href;
if (TIDX) TIDX.has = Object.fromEntries(Object.entries(TIDX.blocks).map(([t, zs]) => [t, new Set(Object.entries(zs).flatMap(([z, bs]) => bs.map(b => z + "/" + b)))]));
const GAME = TIDX?.sets?.game && TIDX.has.game?.size ? {sea: TIDX.sea.game || "#2E8FB0", dim: TIDX.sets.game.night ?? 0.5} : null;
let outlines = store.get("outlines") !== "off";
const vis = on => ({visibility: on ? "visible" : "none"});
let mapStyle = store.get("mapStyle") === "atlas" || !GAME ? "atlas" : "game";
const tileSet = () => mapStyle === "game" ? "game" : theme;
const setZmax = t => TIDX?.sets?.[t]?.zmax ?? TIDX?.zmax ?? 6;
const dimHex = (hex, k) => "#" + [1, 3, 5].map(i => Math.round(parseInt(hex.slice(i, i + 2), 16) * k).toString(16).padStart(2, "0")).join("");
const baseDim = () => mapStyle === "game" && theme === "night" ? GAME.dim : 1;
const seaColor = () => mapStyle === "game" ? dimHex(GAME.sea, baseDim()) : TIDX?.sea?.[theme] || THEMES[theme].sea; // the pictures' own sea, so the two never differ

const LINEAR = (...stops) => ["interpolate", ["linear"], ["zoom"], ...stops.flat()];
// Landmark names by how far out they show: 0 the seas, 1 the big sights, 2 lakes, rivers and hills, 3 everything else with a name of its own, 4 names used over and over ("Parking Lot") or in doubt.
const SEA = /\b(ocean|gulf|straits?)\b/i, WET = /\b(ocean|gulf|straits?|bay|river|creek|lake|canal|inlet|cove|waterfall)\b/i, SIGHT = /\b(airport|stadium|arena|mall|speedway|raceway|raceway park|courthouse|city hall|state prison|golf club|country club|observatory|lighthouse|hospital|medical center|casino|opera house|concert hall|theme park|marina|refinery|power plant|train station|state park)$/i;
function nameRank(l, uses) {
  if (uses > 2 || /[?"(]|^(lake|river|canal|cove|park|peninsula|sandbars|waterfall)$/i.test(l.name)) return 4;
  return l.tags?.includes("natural") ? SEA.test(l.name) ? 0 : 2 : SIGHT.test(l.name) && uses === 1 ? 1 : 3;
}
// District borders, each one once (neighbours share their edges) and none out at sea. `big`: between counties, or the city limits of Vice City and Vice Beach.
function borders(secs) {
  const sides = new Map(), out = [], key = (a, b) => [a, b].map(String).sort().join(), edges = s => s.points.map((p, i, all) => [p, all[(i + 1) % all.length]]);
  for (const s of secs) for (const [a, b] of edges(s)) { const k = key(a, b); sides.set(k, [...(sides.get(k) || []), s]); }
  for (const s of secs) {
    let run = null;
    for (const [a, b] of edges(s)) {
      const k = key(a, b), [x, y] = sides.get(k) || []; sides.delete(k);
      if (!x?.county || !y?.county) { run = null; continue; }
      const big = x.county !== y.county || x.municipality !== y.municipality;
      if (run?.big === big) run.points.push(b); else out.push(run = {big, points: [a, b]});
    }
  }
  return out;
}
const STICK = 14; // the zoom from which vehicles wear their stickers; a whole one, as layers' filters know no others
let titles = null, answered = false; // titles.json, once it's here, and whether an answer's places or a route are on the map: then, or without the file, the areas have their plain names all the way out, which hide less
function styleLayers() {
  const T = THEMES[theme], far = titles ? titles.fade[1] : 0;
  const dots = {"line-color": T.border, "line-dasharray": [0.1, 3.4]};
  const names = (id, rank, minzoom, size, color, more = {}) => ({id, type: "symbol", source: "landmarks", minzoom, filter: ["==", ["get", "rank"], rank],
    layout: {"text-field": ["get", "name"], "text-font": ["Noto Sans Regular"], "text-size": size, "text-max-width": 9, "text-padding": 4, "text-variable-anchor-offset": ["center", [0, 0], "top", [0, 1.7], "bottom", [0, -1.7], "left", [1.8, 0], "right", [-1.8, 0]], "text-justify": "auto", ...more},
    paint: {"text-color": color, "text-halo-color": T.halo, "text-halo-width": 1.4, "text-opacity": rank > 2 ? 0.85 : 1}});
  const area = (id, on, zooms, more, ...fade) => ({id, type: "symbol", source: "regions-pts", ...zooms, maxzoom: 12.2,
    layout: {...vis(on), "text-field": ["downcase", ["get", "name"]], "text-font": ["Noto Sans Bold"], "text-size": LINEAR([7.9, 10.5], [8.1, 11.2], [11, 17]), "text-letter-spacing": 0.14, "text-max-width": ["step", ["zoom"], 5, 8.8, 10], "text-padding": 3, ...more},
    paint: {"text-color": T.region, "text-halo-color": T.halo, "text-halo-width": 2, "text-opacity": LINEAR(...fade, [11.9, 1], [12.2, 0])}});
  return [
    {id: "bg", type: "background", paint: {"background-color": seaColor()}},
    {id: "base", type: "raster", source: "base", paint: {"raster-fade-duration": 0, "raster-resampling": "linear", "raster-brightness-max": baseDim()}},
    // borders are small faint dots: a line or a dash down a highway or across the bay reads as a road, a railway or a ferry
    {id: "region-line", type: "line", source: "borders", maxzoom: 11.5, filter: ["get", "big"], layout: {...vis(outlines), "line-cap": "round"}, paint: {...dots, "line-width": 1.3, "line-opacity": LINEAR([10.5, .55], [11.5, 0])}},
    {id: "section-line", type: "line", source: "borders", minzoom: 10.5, layout: {...vis(outlines), "line-cap": "round"}, paint: {...dots, "line-width": LINEAR([10.5, 1.3], [15, 2.6]), "line-opacity": LINEAR([10.5, 0], [11.5, .5])}},
    {id: "hl-fill", type: "fill", source: "hl", paint: {"fill-color": "#007AFF", "fill-opacity": 0.1}},
    {id: "hl-line", type: "line", source: "hl", paint: {"line-color": "#007AFF", "line-width": 2.5}},
    // a route is solid with a light edge, so it stands out from the water and where it runs back along itself it is still one line
    {id: "route-edge", type: "line", source: "route", layout: {"line-cap": "round", "line-join": "round"}, paint: {"line-color": "#fff", "line-width": LINEAR([8, 7], [14, 12])}},
    {id: "route", type: "line", source: "route", layout: {"line-cap": "round", "line-join": "round"}, paint: {"line-color": "#0062E0", "line-width": LINEAR([8, 4], [14, 7.5])}},
    // names: the lower a layer is in this list, the earlier it is placed, so where two would collide the bigger place keeps its name
    names("landmark-minor", 4, 15, 10.5, T.label), names("landmark-label", 3, 14.2, 11, T.label),
    {id: "shield", type: "symbol", source: "shields", minzoom: 8.4, maxzoom: 14,
      layout: {"text-field": ["get", "ref"], "text-font": ["Noto Sans Bold"], "text-size": 10, "icon-image": "shield", "icon-text-fit": "both", "icon-text-fit-padding": [1, 3, 1, 3], "text-padding": 8, "icon-padding": 4},
      paint: {"text-color": T.shieldText}},
    names("water-label", 2, 11.4, LINEAR([11, 10.5], [14, 13]), ["case", ["get", "wet"], T.water, T.label], {"text-font": ["Noto Sans Bold"], "text-letter-spacing": 0.06}), names("sight-label", 1, 12.2, LINEAR([12, 10.5], [14, 12.5]), T.label, {"text-font": ["Noto Sans Bold"]}),
    names("sea-label", 0, 8.8, LINEAR([8, 10.5], [12, 15]), T.water, {"text-font": ["Noto Sans Bold"], "text-letter-spacing": 0.14, "text-variable-anchor-offset": AFLOAT}),
    // close in, a collectible vehicle wears its sticker (fanart/pins) instead of its pin. Under the pins, so it hides none and takes no tap from one
    {id: "v-stickers", type: "symbol", source: "places", minzoom: STICK, filter: ["==", "x", "y"], layout: {"icon-image": ["concat", "pic:", ["get", "pic"]], "icon-size": LINEAR([STICK, 0.85], [15.3, 1.1]), "icon-allow-overlap": true, "symbol-z-order": "source"}},
    {id: "f-blips", type: "symbol", source: "places", filter: ["==", "x", "y"],
      layout: {"icon-image": ["get", "icon"], "icon-size": LINEAR([8, 0.42], [11, 0.62], [14, 0.85], [16, 1]), "icon-allow-overlap": true, "icon-ignore-placement": ["step", ["zoom"], true, 12.5, false], "symbol-z-order": "source"}}, // in list order; a sort key would cost one draw call per pin. Closer in, landmarks' names step aside for the pins
    // over the filters' pins, which can cover a whole region or district; what was searched for stays on top
    {id: "section-label", type: "symbol", source: "section-pts", minzoom: 11.2, maxzoom: 15.5,
      layout: {"text-field": ["step", ["zoom"], ["case", ["has", "again"], "", ["downcase", ["get", "name"]]], 12.2, ["downcase", ["get", "name"]]], "text-font": ["Noto Sans Bold"], "text-size": LINEAR([11, 10.5], [14, 13]), "text-letter-spacing": 0.12, "text-max-width": 8, "text-padding": 6},
      paint: {"text-color": T.label, "text-halo-color": T.halo, "text-halo-width": 1.6, "text-opacity": 0.8}},
    // the areas twice: their titles far out and plain names closer in, or, with an answer on the map, plain names all the way. Only one of the two is ever visible
    ...(titles ? [area("region-label", !answered, {minzoom: far - .2}, {"text-allow-overlap": true}, [far - .2, 0], [far, 1]),
      {id: "region-title", type: "symbol", source: "regions-pts", maxzoom: far, filter: ["has", "img"],
        layout: {...vis(!answered), "icon-image": ["get", "img"], "icon-size": LINEAR(...titles.scale), "icon-offset": ["get", "off"], "icon-allow-overlap": true, "icon-padding": 1},
        paint: {"icon-opacity": LINEAR([titles.fade[0], 1], [far, 0])}}] : []),
    area("region-plain", answered || !titles, {}, {"text-variable-anchor-offset": ["step", ["zoom"], ["case", ["has", "sea"], ANCHORS("right", "center"), ANCHORS("center", "left", "right")], 9, ANCHORS("center", "left", "right")], "text-justify": "auto"}),
    // where a route starts (a ring), stops (numbered as in the answer) and ends
    {id: "route-end", type: "circle", source: "ends", paint: {"circle-radius": ["case", ["has", "num"], 9.5, 6], "circle-color": ["case", ["has", "start"], "#fff", "#0062E0"], "circle-stroke-color": ["case", ["has", "start"], "#0062E0", "#fff"], "circle-stroke-width": ["case", ["has", "start"], 3.5, 2]}},
    {id: "route-num", type: "symbol", source: "ends", filter: ["has", "num"], layout: {"text-field": ["get", "num"], "text-font": ["Noto Sans Bold"], "text-size": 11.5, "text-allow-overlap": true, "text-ignore-placement": true}, paint: {"text-color": "#fff"}},
    {id: "sel", type: "circle", source: "sel", paint: {"circle-radius": 19, "circle-color": "rgba(0,122,255,0.18)", "circle-stroke-color": "#007AFF", "circle-stroke-width": 2.5}},
    // the chosen place's picture, big, below its pin; a vehicle that wore its sticker shows its pin again meanwhile
    {id: "sel-pic", type: "symbol", source: "sel", filter: ["has", "pic"], layout: {"icon-image": ["concat", "big:", ["get", "pic"]], "icon-anchor": "top", "icon-offset": [0, 23], "icon-allow-overlap": true, "icon-ignore-placement": true}},
    {id: "sel-pin", type: "symbol", source: "sel", filter: ["has", "icon"], layout: {"icon-image": ["get", "icon"], "icon-size": LINEAR([8, 0.42], [11, 0.62], [14, 0.85], [16, 1]), "icon-allow-overlap": true, "icon-ignore-placement": true}},
    {id: "r-blips", type: "symbol", source: "result",
      layout: {"icon-image": ["get", "icon"], "icon-size": LINEAR([8, 0.55], [11, 0.75], [14, 0.95], [16, 1.05]), "icon-allow-overlap": true, "icon-ignore-placement": ["step", ["zoom"], true, 12.5, false]}},
    // the stops of a route, numbered as in the answer
    {id: "r-dot", type: "circle", source: "result", filter: ["has", "num"], paint: {"circle-radius": 8.5, "circle-translate": [10, -10], "circle-color": "#007AFF", "circle-stroke-color": "#fff", "circle-stroke-width": 1.5}},
    {id: "r-num", type: "symbol", source: "result", filter: ["has", "num"], layout: {"text-field": ["get", "num"], "text-font": ["Noto Sans Bold"], "text-size": 11, "text-allow-overlap": true, "text-ignore-placement": true}, paint: {"text-color": "#fff", "text-translate": [10, -10]}},
  ];
}
// route-shield badge (9-slice so it stretches round the ref text); redrawn per theme
const ANCHORS = (...first) => ["literal", [...first, "top", "bottom"].flatMap(a => [a, [0, 0]]).concat("top", [[.3, .9]], "left", [[2.6, 0]])]; // where a name may sit round its point, best first
const AFLOAT = ["literal", ["center", [0, 0], ...[1.7, 3, 4.5, 6].flatMap(d => ["bottom", [0, -d], "top", [0, d], "left", [d, 0], "right", [-d, 0]])]]; // a sea is wide, so its name may go further to keep clear of a title
const AT_SEA = "Watson Bay"; // zoomed out on a small phone its name goes first, out over the sea, or Hamlet's would take its place
function shieldImage() {
  const T = THEMES[theme], c = document.createElement("canvas"); c.width = c.height = 32; const g = c.getContext("2d");
  g.fillStyle = T.shield[0]; g.strokeStyle = T.shield[1]; g.lineWidth = 2; g.beginPath(); g.roundRect(2, 6, 28, 20, 8); g.fill(); g.stroke();
  const d = g.getImageData(0, 0, 32, 32); return {width: 32, height: 32, data: d.data};
}
function setShield() { const o = {pixelRatio: 2, stretchX: [[12, 20]], stretchY: [[12, 20]], content: [10, 8, 22, 24]}; if (map.hasImage("shield")) map.removeImage("shield"); map.addImage("shield", shieldImage(), o); }
// outlines filled in from the bottom up: [path, colour], the drawing's corner, the picture's size and its scale
function picture(layers, x, y, w, h, k) {
  const c = document.createElement("canvas"); c.width = w; c.height = h; const g = c.getContext("2d"); g.scale(k, k); g.translate(-x, -y);
  for (const [d, color] of layers) { g.fillStyle = color; g.fill(new Path2D(d)); }
  return {width: w, height: h, data: g.getImageData(0, 0, w, h).data};
}
const SCREEN = Math.min(3, Math.max(2, Math.ceil(devicePixelRatio))); // pixels a point for what is drawn here
const loaded = async url => { const im = new Image(); im.src = url; await im.decode(); return im; };
// a picture from fanart/ as pixels, as big as fits in w × h; `top`: against the top instead of in the middle
async function photo(url, w, h, top) {
  const im = await loaded(url), c = document.createElement("canvas"), k = Math.min(w / im.naturalWidth, h / im.naturalHeight), iw = im.naturalWidth * k, ih = im.naturalHeight * k; c.width = w; c.height = h;
  const g = c.getContext("2d"); g.imageSmoothingQuality = "high"; g.drawImage(im, (w - iw) / 2, top ? 0 : (h - ih) / 2, iw, ih);
  return {width: w, height: h, data: g.getImageData(0, 0, w, h).data};
}
// the postcards' lettering, with the edge the drawn titles have, so it stands clear of the map: dark, then light by day
const lettered = new Map(), EDGE = 3.6; // id -> picture; the width of the edge, in points
function cardTitle(c, im) {
  const k = titles.scale.at(-1)[1] * SCREEN, w = Math.ceil(c.box[2] * k), h = Math.ceil(c.box[3] * k), e = EDGE * k, sheet = () => { const v = document.createElement("canvas"); v.width = w; v.height = h; return [v, v.getContext("2d")]; };
  const [face, f] = sheet(), [shape, s] = sheet(), [out, g] = sheet(); f.imageSmoothingQuality = "high"; f.drawImage(im, e, e, w - 2 * e, h - 2 * e);
  for (const [r, color] of [[e - 1, theme === "night" ? "#3B2A4D" : "#FFF4DC"], [e * .55, "#1B1326"]]) { s.globalCompositeOperation = "copy"; s.drawImage(face, 0, 0); s.globalCompositeOperation = "source-in"; s.fillStyle = color; s.fillRect(0, 0, w, h);
    for (let a = 0; a < 32; a++) g.drawImage(shape, r * Math.cos(a * Math.PI / 16), r * Math.sin(a * Math.PI / 16)); }
  g.drawImage(face, 0, 0); return {width: w, height: h, data: g.getImageData(0, 0, w, h).data};
}
async function cardTitles() { // the areas whose lettering arrived
  await Promise.all(CARDS.map(c => loaded(`${ART}titles/title-${c.id}.webp`).then(im => lettered.set(c.id, im), () => {}))); setTitles(); return CARDS.filter(c => lettered.has(c.id));
}
/* stickers and big pictures, fetched when the map first wants one: until it is here, or if it never comes, a sticker is the vehicle's pin and a big picture is nothing */
const PICBOX = {pic: [78, 60], big: [128, 96]};
function wantPic(id) {
  const [kind, name] = id.split(":"), box = PICBOX[kind]; if (!box || !PICS || map.hasImage(id)) return;
  const [w, h] = box.map(v => v * SCREEN), c = document.createElement("canvas"); c.width = w; c.height = h; const g = c.getContext("2d");
  if (kind === "pic") { const n = 28 * SCREEN; g.translate((w - n) / 2, (h - n) / 2); g.scale(n / pinSize(), n / pinSize()); for (const [d, color] of pinLayers("vehicle")) { g.fillStyle = color; g.fill(new Path2D(d)); } }
  map.addImage(id, {width: w, height: h, data: g.getImageData(0, 0, w, h).data}, {pixelRatio: SCREEN});
  photo(picUrl(name), w, h, kind === "big").then(im => { map.updateImage(id, im); map.triggerRepaint(); }, () => {});
}
/* The areas' titles (titles.json, drawn by tools/build_titles.py): pictures made here from their outlines, once for the day and once for the night.
   They stay on their own area whatever is there, so pins under one, or under an area's plain name closer in, sit back (dimUnder). */
function setTitles() {
  const k = titles.scale.at(-1)[1] * Math.min(3, Math.ceil(devicePixelRatio)), night = theme === "night";
  for (const t of titles.titles) {
    const [x, y, w, h] = t.box, id = "title-" + t.name, im = picture(t.layers.map(l => [l[0], night ? l.at(-1) : l[1]]), x * titles.grid, y * titles.grid, Math.ceil(w * k), Math.ceil(h * k), k / titles.grid);
    map.hasImage(id) ? map.updateImage(id, im) : map.addImage(id, im, {pixelRatio: k});
  }
  for (const c of CARDS) if (lettered.has(c.id)) { const id = "card-" + c.id, im = cardTitle(c, lettered.get(c.id)); map.hasImage(id) ? map.updateImage(id, im) : map.addImage(id, im, {pixelRatio: titles.scale.at(-1)[1] * SCREEN}); }
}
function setAnswered(on) { // which of the areas' two sets of names is visible
  if (on === answered) return; answered = on;
  for (const [id, show] of [["region-label", !on], ["region-title", !on], ["region-plain", on || !titles]]) if (map.getLayer(id)) map.setLayoutProperty(id, "visibility", show ? "visible" : "none");
  dimUnder(true);
}
const sizeAt = (stops, z) => { const i = Math.max(1, stops.findIndex(s => s[0] >= z)), [a, p] = stops[i - 1], [b, q] = stops[i]; return p + (q - p) * Math.min(1, Math.max(0, (z - a) / (b - a))); };
let spots = [], areas = [], under = new Set(), underAt = NaN; // every pin and every area's own point, in game units; the pins that sit back, and the zoom that was worked out for
function dimUnder(again) {
  const z = map.getZoom(), step = Math.round(z * 8); if (!titles || !again && step === underAt) return; underAt = step;
  const now = new Set(), u = 64 / 2 ** (z - 8), pin = 7 * sizeAt([[8, .42], [11, .62], [14, .85]], z), k = sizeAt(titles.scale, z), size = 11 + 2 * Math.min(3, Math.max(0, z - 8));
  if (z < 12.2 && F.cats.size && !answered) for (const a of areas) {
    const [x, y, w, h] = z < titles.fade[1] ? a.box.map(v => v * k) : [-a.name.length * .36 * size, -.65 * size, a.name.length * .72 * size, 1.3 * size];
    const x0 = a.x + (x - pin) * u, x1 = a.x + (x + w + pin) * u, y0 = a.y - (y + h + pin) * u, y1 = a.y - (y - pin) * u;
    spots.forEach((s, i) => { if (s.x > x0 && s.x < x1 && s.y > y0 && s.y < y1 && F.cats.has(s.cat)) now.add(i); });
  }
  for (const i of under) if (!now.has(i)) map.setFeatureState({source: "places", id: i}, {under: false});
  for (const i of now) if (!under.has(i)) map.setFeatureState({source: "places", id: i}, {under: true});
  under = now;
}
// the map key in Settings, in the colours of the map being shown
const KEYNAMES = {enter: "Building you can enter", other: "Other building", highway: "Highway", main: "Main road", street: "Street", race: "Race track", rail: "Railway", path: "Path or track"};
function mapKey() {
  const K = mapStyle === "game" ? GAMEKEY : THEMES[theme].key;
  const line = (c, w, more = "") => c ? `<path d="M-2 16 42 8" fill="none" stroke="${c}" stroke-width="${w}"${more}/>` : "";
  const draw = (k, [fill, edge]) => k === "enter" || k === "other" ? `<path d="M9 5h22v14H20v-4H9Z" fill="${fill}"${edge ? ` stroke="${edge}"` : ""}/>`
    : k === "path" ? line(fill, 2) : k === "rail" ? line(edge, 5) + line(fill, 3) : line(edge, 9) + line(fill, 7);
  $("#mapkey").innerHTML = Object.entries(KEYNAMES).filter(([k]) => K[k]).map(([k, name]) =>
    `<li><svg aria-hidden="true" viewBox="0 0 40 24" width="40" height="24"><rect width="40" height="24" fill="${K.ground}"/>${draw(k, K[k])}</svg>${name}</li>`).join("");
}
function applyTheme() {
  for (const l of styleLayers()) {
    if (!map.getLayer(l.id)) continue;
    for (const [k, v] of Object.entries(l.paint || {})) map.setPaintProperty(l.id, k, v);
  }
  if (map.getLayer("shield")) { setShield(); if (titles) setTitles(); }
  mountBase(); mapKey();
  document.documentElement.dataset.map = theme;
  document.querySelectorAll("#styleseg button").forEach(b => b.setAttribute("aria-selected", b.dataset.style === mapStyle));
  document.querySelectorAll("[data-theme]").forEach(b => b.setAttribute("aria-pressed", b.dataset.theme === theme));
  $('meta[name="theme-color"]').content = seaColor(); keepOverview();
}

/* ---------- base map: pre-rendered tiles (tools/render_tiles.py), 1024 px blocks shown at 512 css px so they're sharp on Retina ----------
   Block zoom gz covers the world in 2^gz × 2^gz blocks; the world is web-mercator tile (128,128) at zoom 8, so source zoom = gz + 8.
   Below that, the one gz 0 block is scaled into place. A set's deepest level (game: 5, ours: 6) is the source's maxzoom; closer in, MapLibre enlarges it. */
let EMPTY = null; const empty = async () => { if (!EMPTY) { const c = new OffscreenCanvas(1, 1); c.getContext("2d"); EMPTY = await (await c.convertToBlob({type: "image/png"})).arrayBuffer(); } return EMPTY.slice(0); };
const tileUrl = (t, b) => `${TBASE}${t}/${b}.${TIDX.sets?.[t]?.ext || "webp"}${TIDX.rev?.[t] ? "?v=" + TIDX.rev[t] : ""}`;
maplibregl.addProtocol("atlas", baseTile);
// open sea is an empty tile. A tile that can't be fetched is an error, so MapLibre shows the level above it instead of a hole
async function baseTile(params, abort) {
  const [t, Z, X, Y] = params.url.slice(8).split("/"), z = +Z, x = +X, y = +Y, idx = TIDX; if (!idx) return {data: await empty()};
  const gz = z - 8, get = async (bz, bx, by) => { const b = `${bz}/${bx}_${by}`; if (!idx.has[t]?.has(b)) return null; const r = await fetch(tileUrl(t, b), {signal: abort.signal}); if (!r.ok) throw new Error(`tile ${t}/${b}: ${r.status}`); return r; };
  if (gz >= 0) { if (gz > setZmax(t)) return {data: await empty()}; const r = await get(gz, x - 128 * 2 ** gz, y - 128 * 2 ** gz); return {data: r ? await r.arrayBuffer() : await empty()}; }
  const k = 2 ** (z - 1); if (x !== k || y !== k) return {data: await empty()};          // the one tile holding the whole world, top-left aligned
  const r = await get(0, 0, 0); if (!r) return {data: await empty()};
  const c = new OffscreenCanvas(512, 512), w = 512 / 2 ** -gz; c.getContext("2d").drawImage(await createImageBitmap(await r.blob()), 0, 0, w, w);
  return {data: await (await c.convertToBlob({type: "image/png"})).arrayBuffer()};
}
const baseTiles = () => [`atlas://${tileSet()}/{z}/{x}/{y}`];
const baseSource = () => ({type: "raster", tiles: baseTiles(), tileSize: 512, minzoom: 6, maxzoom: 8 + setZmax(tileSet())});
function mountBase(again = told) { // the two styles end at different zooms, so changing style swaps the source; so does trying again after tiles failed
  const s = map.getSource("base"); if (!s || !again && s.tiles?.[0] === baseTiles()[0]) return;
  if (!again && s.maxzoom === 8 + setZmax(tileSet())) return s.setTiles(baseTiles());
  map.removeLayer("base"); map.removeSource("base"); map.addSource("base", baseSource());
  map.addLayer(styleLayers().find(l => l.id === "base"), map.getLayer("region-line") ? "region-line" : undefined);
}

/* ---------- map ---------- */
const FC = (features = []) => ({type: "FeatureCollection", features});
// room to move past the coast; more of it to the south when the sheet covers the lower half, so all of Leonida fits above it
const narrow = matchMedia("(max-width:899px)"), limits = () => narrow.matches ? [ll(-46000, -62000), ll(26000, 22000)] : [ll(-38000, -20000), ll(18000, 22000)];
const short = () => innerHeight < 500; // no room for the sheet and the map: it starts tucked away
const side = matchMedia("(min-width:560px) and (max-width:899px) and (max-height:499px)"); // a phone on its side: the sheet stands beside the map
const beside = () => narrow.matches ? side.matches && detent !== "peek" : panelOpen();
const newMap = () => new maplibregl.Map({
  container: "map", bounds: HOME, fitBoundsOptions: {padding: narrow.matches ? side.matches ? {top: 6, left: 20, right: 20, bottom: 84} : {top: short() ? 6 : 20, left: 20, right: 20, bottom: short() ? 166 : innerHeight * .52 + 12} : {left: $("#panel").offsetWidth + 30, top: 30, right: 70, bottom: 30}}, minZoom: 7.6, maxZoom: 15.3,
  maxBounds: limits(), renderWorldCopies: false, attributionControl: false, refreshExpiredTiles: false,
  dragRotate: false, pitchWithRotate: false, touchPitch: false, fadeDuration: 120, maxTileCacheSize: 400, locale: {"Map.Title": "Map of Leonida"},
  style: {version: 8, glyphs: BASE + "fonts/{fontstack}/{range}.pbf", sources: TIDX ? {base: baseSource()} : {}, layers: styleLayers().filter(l => l.id === "bg" || TIDX && l.id === "base")},
});
let map; try { map = newMap(); } catch (e) { fatal("This browser can’t draw the map: it needs WebGL. Turn on hardware acceleration, or try another browser."); throw e; }
let told = false; const retryTiles = () => { if (!told) return; told = false; notice("nTiles"); mountBase(true); };
map.on("error", e => { 
  if (e.sourceId !== "base") return console.warn(e.error?.message || e.error);
  if (told) return; told = true; // say it once; the level above stands in for a missing tile
  notice("nTiles", navigator.onLine ? "Parts of the map couldn’t load" : "Offline: the map is blurred where it isn’t saved", "", "Try Again", retryTiles); setTimeout(() => notice("nTiles"), 8000);
});
addEventListener("online", retryTiles);
narrow.addEventListener("change", () => map.setMaxBounds(limits()));
map.touchZoomRotate.disableRotation(); map.keyboard.disableRotation();
if (matchMedia("(hover:hover)").matches) map.addControl(new maplibregl.NavigationControl({showCompass: false}), "bottom-right");
const mapReady = new Promise(r => map.once("load", r));
// the fan art waits its turn: pics.json comes after the map, pictures after the places; from the second visit on all of it is on this device and comes at once
const kept = !!navigator.serviceWorker?.controller;
const art = ICONS ? (kept ? Promise.resolve() : mapReady).then(() => loadJSON(ART + "pics.json")).then(p => PICS = p).catch(() => null) : Promise.resolve(null);
if (ICONS && store.get("cal") !== "off") $("#chips").previousElementSibling.insertAdjacentHTML("beforebegin", `<div id="calsoon"></div>`); // Cal's place above the suggestions, kept from the start so they don't move when he comes

/* ---------- pins: pins.json, drawn by tools/build_pins.py and shared with the Apple app ---------- */
let pins = null; // set before the first one is drawn; without the file every place gets a plain dot
const pinOf = slug => [slug, slug.split(":")[0]].find(k => pins?.pins[k]) || "other";
const pinLayers = slug => pins ? pins.pins[pinOf(slug)].map(([p, c]) => [pins.paths[p], pins.colors[c]]) : [["M12 2a10 10 0 1 0 .01 0z", "#1B1326"], ["M12 8a4 4 0 1 0 .01 0z", "#fff"]];
const iconKey = slug => "pin-" + pinOf(slug);
const pinSize = () => pins ? pins.size * pins.grid : 24;
const gameIcon = slug => PICS && ICONS.split(" ").includes(slug) ? `${ART}icons/${slug}.webp` : "";
const iconURL = slug => { const n = pinSize(); return gameIcon(slug) || "data:image/svg+xml;charset=utf-8," + encodeURIComponent(`<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 ${n} ${n}">${pinLayers(slug).map(([d, c]) => `<path fill="${c}" d="${d}"/>`).join("")}</svg>`); };
function addIcons(slugs) {
  for (const s of slugs) if (!map.hasImage(iconKey(s))) map.addImage(iconKey(s), picture(pinLayers(s), 0, 0, 28 * SCREEN, 28 * SCREEN, 28 * SCREEN / pinSize()), {pixelRatio: SCREEN});
}
async function gameIcons() { // the game's own icons take over from the drawn pins of the same kinds
  await Promise.all(ICONS.split(" ").map(s => photo(gameIcon(s), 28 * SCREEN, 28 * SCREEN).then(im => map.updateImage(iconKey(s), im), () => {}))); map.triggerRepaint();
}

/* ---------- data ---------- */
/* ---------- tools (shared by every engine) ---------- */
function score(q, name, rest) {
  const nq = norm(q), toks = nq.split(" ").filter(Boolean); if (!toks.length) return 0;
  const nn = norm(name), all = nn + " " + norm(rest); let s = 0;
  if (nn === nq) s += 40; else if (nn.startsWith(nq)) s += 18; else if (nn.includes(nq)) s += 15;
  s -= nn.length / 100;
  for (const t of toks) { if (nn.split(" ").includes(t)) s += 6; else if (nn.includes(t)) s += 3; else if (all.includes(t)) s += 2; else s -= 3; }
  return s;
}
// a named place's tags in a player's words; "demolished", "closed" and the like are about the real building it is based on
const KINDS = {hotel: "Hotel", retail: "Shop", supermarket: "Shop", clothes: "Shop", restaurant: "Restaurant", fastfood: "Restaurant", transportation: "Transport", residential: "Residential building", leisure: "Leisure", natural: "Nature", government: "Government building", industrial: "Industrial", utilities: "Utilities", office: "Offices", agriculture: "Farm", church: "Church"};
const catName = l => CAT.get(l.cat)?.name || (KINDS[l.tags?.find(t => KINDS[t])] || "Landmark") + (l.tags?.includes("enterable") ? " you can enter" : "");
const brief = l => l.ref.startsWith("g:")
  ? {ref: l.ref, name: l.name, category: CAT.get(l.cat)?.name, district: l.district, precision: l.precision, community: l.community || undefined, note: l.desc?.slice(0, 140) || undefined}
  : {ref: l.ref, name: l.name, kind: "landmark", district: l.district, area: l.area, tags: l.tags?.slice(0, 3), real_world: l.real || undefined};
const OPS = {"<": (a, b) => a < b, "<=": (a, b) => a <= b, ">": (a, b) => a > b, ">=": (a, b) => a >= b, "=": (a, b) => norm(a) === norm(b), "!=": (a, b) => norm(a) !== norm(b), contains: (a, b) => norm(a).includes(norm(b))};
const T = {
  find_places({query, category, district, limit = 20}) {
    let pool = [...LOC.values()];
    if (category) pool = pool.filter(l => l.cat === category);
    if (district) pool = pool.filter(l => inDistrict(l, district));
    const hits = pool.map(l => [score(query, l.name, [CAT.get(l.cat)?.name, l.tags?.join(" "), l.district, l.area, l.desc].join(" ")), l]).filter(h => h[0] > 0).sort((a, b) => b[0] - a[0]);
    return {total: hits.length, results: hits.slice(0, Math.min(limit, 50)).map(h => brief(h[1]))};
  },
  list_categories() { return D.categories.map(c => ({slug: c.slug, name: c.name, count: c.count})); },
  category_summary({slug}) {
    const c = CAT.get(slug); if (!c) return {error: "unknown slug; call list_categories"};
    const by = {}; D.locations.filter(l => l.cat === slug).forEach(l => by[l.district] = (by[l.district] || 0) + 1);
    return {name: c.name, count: c.count, by_district: Object.entries(by).sort((a, b) => b[1] - a[1]).slice(0, 25)};
  },
  describe_district({name}) {
    const n = norm(name), s = SEC.get(n);
    const here = D.locations.filter(l => inDistrict(l, name)); const by = {};
    here.forEach(l => { const k = CAT.get(l.cat)?.name || l.cat; by[k] = (by[k] || 0) + 1; });
    const lms = D.landmarks.filter(l => (norm(l.district) === n || norm(l.area) === n) && norm(l.name));
    return {district: s?.name || name, municipality: s?.municipality, county: s?.county, places: here.length, counts: by, landmarks: lms.slice(0, 30).map(l => l.name), landmark_total: lms.length};
  },
  show_on_map(a) { return draw(a); },
  progress({category, district}) {
    const rows = new Map();
    for (const l of LOC.values()) { const c = l.cat || "landmarks"; if (!isCounted(c) || (category && c !== category) || (district && !inDistrict(l, district))) continue;
      const r = rows.get(c) || rows.set(c, {slug: c, name: CAT.get(c)?.name, found: 0, total: 0}).get(c); r.total++; if (FOUND.has(l.ref)) r.found++; }
    const list = [...rows.values()]; const t = list.reduce((a, r) => a + r.total, 0), f = list.reduce((a, r) => a + r.found, 0);
    return {found: f, total: t, percent: t ? +(100 * f / t).toFixed(1) : 0, categories: list.sort((a, b) => (b.total - b.found) - (a.total - a.found))};
  },
  official_100() { const o = official(); return {percent_estimate: +o.percent.toFixed(1), complete: o.done, of: o.lines.length, lines: o.lines.map(l => ({id: l.id, group: l.group, name: l.name, have: l.value, need: l.target, total: l.total, note: l.note, map_categories: l.map}))}; },
  set_progress({line, value}) { const l = CK.lines.find(x => x.id === line); if (!l) return {error: "unknown line; use an id from official_100"}; setCount(line, value); return {line, have: lineValue(l), need: l.target, percent_estimate: +official().percent.toFixed(1)}; },
  hard_100() { let g = 0, t = 0; for (const l of LOC.values()) if (isCounted(l.cat || "landmarks")) { t++; if (FOUND.has(l.ref)) g++; } const h = hardTotals(g, t); return {done: h.got, total: h.tot, percent: +pct(h.got, h.tot).toFixed(1), lists: CK.lists.map(L => ({name: L.name, done: L.groups.flatMap(x => x.items).filter(i => FOUND.has(i.ref)).length, total: L.groups.flatMap(x => x.items).length}))}; },
  missables({chapter, character, query} = {}) {
    if (!MS) return {error: "the missables list is not available in this build"};
    const nq = norm(query), skip = new Set("the before can miss what start starting mission i a of in do to any all missable missables point points no return".split(" ")), toks = nq.split(" ").filter(t => t.length > 1 && !skip.has(t));
    const nr = MS.noReturn.filter(n => nq && nq.includes(norm(missionName(n)))), locked = new Set(nr.flatMap(n => n.locks));
    let rows = MS.missables.filter(m => (!chapter || m.chapter == chapter) && (!character || m.character === "either" || norm(m.character) === norm(character)));
    if (locked.size) rows = rows.filter(m => locked.has(m.id));
    else if (toks.length) rows = rows.map(m => { const h = norm([m.name, m.kind, m.available, m.deadline, m.note, m.district].join(" ")); return [toks.filter(t => h.includes(t)).length, m]; }).filter(x => x[0]).sort((a, b) => b[0] - a[0]).map(x => x[1]);
    const pts = (nr.length ? nr : MS.noReturn.filter(n => !chapter || n.chapter == chapter)).map(n => ({mission: n.mission, chapter: n.chapter, locks: n.locks.map(i => MSBY.get(i)?.name).filter(Boolean), note: n.note}));
    return {total: rows.length, results: rows.slice(0, 40).map(m => ({id: m.id, name: m.name, kind: m.kind, character: m.character, chapter: m.chapter, available: m.available, deadline: m.deadline, note: m.note, district: m.district, confidence: m.confidence, refs: m.refs?.filter(r => LOC.has(r)), done: FOUND.has("m:" + m.id)})), points_of_no_return: pts,
      tips: !chapter && !query ? MS.tips.slice(0, 4).map(t => t.text) : undefined};
  },
  remaining({category, district, limit = 40}) {
    const items = [...LOC.values()].filter(l => (l.cat || "landmarks") === category && !FOUND.has(l.ref) && (!district || inDistrict(l, district)));
    return {remaining: items.length, results: items.slice(0, Math.min(limit, 80)).map(brief)};
  }
};
const S = (props, req = []) => ({type: "object", properties: props, ...(req.length ? {required: req} : {})});
const TOOL_DEFS = [
  ["find_places", "Search every place on the map by name, category or district. Returns refs for show_on_map.", S({query: {type: "string"}, category: {type: "string", description: "category slug from list_categories"}, district: {type: "string"}, limit: {type: "number"}}, ["query"])],
  ["list_categories", "All map categories: slug, name, count. Shops/services look like shop:ammu-nation, food:bar, transport:bus-stop.", S({})],
  ["category_summary", "Count and per-district breakdown for one category.", S({slug: {type: "string"}}, ["slug"])],
  ["describe_district", "What is in a district: municipality, counts per category, landmarks.", S({name: {type: "string"}}, ["name"])],
  ["show_on_map", "Draw the answer on the map: refs from find_places and/or whole categories (optionally only 'within' districts), plus districts to 'highlight'. Always call it when places are involved.",
    S({title: {type: "string"}, refs: {type: "array", items: {type: "string"}}, categories: {type: "array", items: {type: "string"}}, within: {type: "array", items: {type: "string"}}, highlight: {type: "array", items: {type: "string"}}, checklist: {type: "boolean", description: "all 100% checklist categories at once"}, unfound: {type: "boolean", description: "leave out items the player has already found; use for what's-left questions"}}, ["title"])],
  ["official_100", "The game's own 100% completion list (35 requirements) with what the player has and needs. The percentage is an equal-weight estimate. Use for any question about 100% unless they say hard, everything or a district.", S({})],
  ["set_progress", "Record a number the player tells you for an official 100% line, e.g. 'I've done 40 flamingos'. Only when they state it.", S({line: {type: "string", description: "id from official_100"}, value: {type: "number"}}, ["line", "value"])],
  ["hard_100", "Hard 100% totals: literally everything (all map places, missions, challenges, trophies, maxed counters).", S({})],
  ["progress", "Map places found, for hard 100% or one district: found/total per collectible, activity and crime category (most remaining first), optionally within one district.", S({district: {type: "string"}, category: {type: "string", description: "optional category slug"}})],
  ["missables", "Things the player can permanently miss in the story (missions, collectibles, vehicles, choices) and the points of no return that lock them. Filter by chapter (1-5), character (Jason or Lucia) or a free-text query such as a mission name ('before Tourist Trap'). Story spoilers.",
    S({chapter: {type: "number"}, character: {type: "string", enum: ["Jason", "Lucia"]}, query: {type: "string"}})],
  ["remaining", "Items of one category the player hasn't marked found yet, optionally in a district. Use show_on_map with their refs to show what's left.", S({category: {type: "string"}, district: {type: "string"}, limit: {type: "number"}}, ["category"])],
];
const toolDefs = () => TOOL_DEFS;
async function runTool(name, input) { try { return await T[name](input || {}); } catch (e) { return {error: String(e?.message || e)}; } }

/* ---------- features ---------- */
function toFeatures(items) {
  const groups = new Map();
  for (const l of items) { if (l.x == null) continue; const k = l.precision === "district" ? `${l.cat}|${l.district}` : l.ref; (groups.get(k) || groups.set(k, []).get(k)).push(l); }
  return [...groups.values()].map(g => ({type: "Feature", geometry: {type: "Point", coordinates: ll(g[0].x, g[0].y)},
    properties: {refs: g.map(l => l.ref).join(","), cat: g[0].cat || "landmarks", icon: iconKey(g[0].cat || "landmarks"), dk: dkey(g[0]), ...(g.length === 1 && PICS?.[g[0].ref] && {pic: PICS[g[0].ref], ...(g[0].cat === "vehicle" && {stk: 1})})}}));
}

/* ---------- popups ---------- */
let popup = null;
function popupFor(items) {
  const l = items[0];
  if (items.length === 1) {
    const where = [l.district, l.area !== l.district ? l.area : ""].filter(Boolean).join(", ");
    return `<div class="pop">${PICS?.[l.ref] ? `<img class="popic" src="${picUrl(PICS[l.ref])}" alt="">` : ""}<h3>${esc(l.name)}</h3><p class="where">${esc(catName(l))}${where ? " · " + esc(where) : ""}${l.precision === "district" ? " · approximate spot" : ""}${l.community ? " · reported by players" : ""}</p>${l.desc ? `<p>${esc(l.desc)}</p>` : ""}${l.real ? `<p class="where">Based on ${esc(l.real)}</p>` : ""}${l.sources?.length ? `<div class="src">${msrc(l.sources)}</div>` : ""}<div class="pacts">${isCounted(l.cat || "landmarks") ? `<button class="found${FOUND.has(l.ref) ? " on" : ""}" type="button" data-found="${esc(l.ref)}" aria-pressed="${FOUND.has(l.ref)}">${FOUND.has(l.ref) ? "Found ✓" : "Mark Found"}</button>` : ""}${engine === "quick" ? "" : `<button class="ask" type="button" data-ask="Tell me about ${esc(l.name)}${l.district ? " in " + esc(l.district) : ""}">Ask About This</button>`}</div></div>`; // Quick Answers would only repeat the card
  }
  return `<div class="pop"><h3>${items.length} ${esc(catName(l))}</h3><p class="where">${esc(l.district)} · approximate spots</p><ol>${items.map(i => `<li>${esc(i.name)}</li>`).join("")}</ol></div>`;
}
function openPopup(refs, lnglat) {
  const items = refs.map(r => LOC.get(r)).filter(Boolean); if (!items.length) return;
  popup?.remove(); const from = document.activeElement;
  popup = new maplibregl.Popup({maxWidth: "310px", offset: 16, focusAfterOpen: byKeys()}).setLngLat(lnglat || ll(items[0].x, items[0].y)).setHTML(popupFor(items)).addTo(map);
  map.getSource("sel")?.setData(FC([{type: "Feature", geometry: {type: "Point", coordinates: lnglat || ll(items[0].x, items[0].y)}, properties: items.length === 1 && PICS?.[items[0].ref] ? {pic: PICS[items[0].ref], ...(items[0].cat === "vehicle" && {icon: iconKey("vehicle")})} : {}}]));
  setChosen(items.length === 1 && items[0].cat === "vehicle" ? items[0].ref : null);
  popup.on("close", () => { map.getSource("sel")?.setData(FC()); setChosen(null); if (byKeys() && from?.isConnected) from.focus(); });
  const b = popup.getElement().getBoundingClientRect(), P = $("#panel").getBoundingClientRect(), over = (lo, hi, a, z) => a < lo ? a - lo : z > hi ? Math.min(z - hi, a - lo) : 0; // slide the map if the panel, the tab bar or an edge hides part of it
  const dx = over(beside() ? P.right + 10 : 10, innerWidth - 10, b.left, b.right), pin = map.project(lnglat || ll(items[0].x, items[0].y)).y, dy = over(10, Math.min(narrow.matches && !side.matches ? P.top : innerHeight, $(".tabbar").getBoundingClientRect().top) - 10, Math.min(b.top, pin - 16), Math.max(b.bottom, pin + 16)); // the pin too, not just its card
  if (dx || dy) map.panBy([dx, dy], {duration: 250});
}

let chosen = -1; // the vehicle whose sticker is hidden while its card is open
function setChosen(ref) {
  if (chosen >= 0) map.setFeatureState({source: "places", id: chosen}, {chosen: false});
  chosen = ref && PICS?.[ref] ? spots.findIndex(l => l.ref === ref) : -1; if (chosen >= 0) map.setFeatureState({source: "places", id: chosen}, {chosen: true});
}
document.addEventListener("error", e => { if (e.target.classList?.contains("popic")) e.target.remove(); }, true); // no picture after all

/* ---------- drawing (answers and search picks) ---------- */
const panelOpen = () => !$(".app").classList.contains("nopanel");
function padding() { // keep answers clear of the panel/sheet and the map buttons
  const P = $("#panel").getBoundingClientRect(), W = innerWidth, H = innerHeight;
  if (side.matches) return {top: 60, left: beside() ? P.right + 24 : 30, right: 64, bottom: 90};
  if (narrow.matches) { const vis = Math.max(0, $("#panel").offsetHeight - sheetY(detent)); /* where it will stand: it may still be sliding there */ return {top: 70, left: 30, right: 64, bottom: Math.min(H * .6, vis + 24)}; }
  return {top: 70, left: panelOpen() ? Math.min(W * .6, $("#panel").offsetWidth + 40) : 40, right: 70, bottom: 110};
}
// to one point, in the middle of what the panel leaves free. An offset, as padding would stick to the map; and flyTo drops both when motion is reduced
function flyTo(center, ms) { const p = padding(), o = {center, zoom: Math.max(map.getZoom(), 14.2), duration: ms, offset: [(p.left - p.right) / 2, (p.top - p.bottom) / 2]}; matchMedia("(prefers-reduced-motion: reduce)").matches ? map.easeTo(o) : map.flyTo(o); }
let resultTitle = "", resultCount = 0, resultItems = [], keepFound = true, onMap = false; // onMap: an answer's places or a route
const plainNames = () => setAnswered(onMap || F.cats.size > 0); // the big titles would lie over the pins, a filter's as much as an answer's
function filterResult() { // Hide Found takes found places out of an answer too, but not the one place asked for, nor the stops of a drive
  const hide = F.hideFound && !keepFound, on = ["!", ["in", ["get", "refs"], ["literal", [...FOUND]]]];
  resultCount = hide ? resultItems.filter(l => !FOUND.has(l.ref)).length : resultItems.length;
  for (const [id, own] of [["r-blips", null], ["r-dot", ["has", "num"]], ["r-num", ["has", "num"]]]) if (map.getLayer(id)) map.setFilter(id, hide ? own ? ["all", own, on] : on : own);
}
function draw({title, refs = [], categories = [], within = [], highlight = [], checklist = false, unfound = false, path = null, stops = false, at = []}) {
  let items = refs.map(r => LOC.get(r)).filter(Boolean);
  for (const cat of categories) items.push(...[...LOC.values()].filter(l => l.cat === cat && (!within.length || within.some(w => inDistrict(l, w)))));
  if (checklist) items.push(...[...LOC.values()].filter(l => isCounted(l.cat || "landmarks") && (!within.length || within.some(w => inDistrict(l, w)))));
  items = [...new Map(items.map(l => [l.ref, l])).values()].filter(l => l.x != null && !(unfound && FOUND.has(l.ref)));
  const feats = toFeatures(items); if (stops) feats.forEach(f => f.properties.num = String(refs.indexOf(f.properties.refs.split(",")[0]) + 1));
  const polys = path ? [] : highlight.map(h => SEC.get(norm(h))).filter(Boolean); // borders would only hide the route
  map.getSource("hl")?.setData(FC(polys.map(s => ({type: "Feature", geometry: {type: "Polygon", coordinates: [[...s.points, s.points[0]].map(p => ll(p[0], p[1]))]}, properties: {}}))));
  map.getSource("route")?.setData(FC(path ? [{type: "Feature", geometry: {type: "LineString", coordinates: path.map(p => ll(p[0], p[1]))}, properties: {}}] : []));
  const pinned = p => p.ref && refs.includes(p.ref), num = i => at.length > 2 ? {num: String(i)} : {};
  if (path) for (const f of feats) { const i = at.findIndex((p, i) => i && pinned(p) && f.properties.refs.split(",").includes(p.ref)); if (i > 0) Object.assign(f.properties, num(i)); }
  const ends = !path ? [] : at.map((p, i) => ({p, i})).filter(({p, i}) => i ? !pinned(p) : !at.slice(1).some(q => Math.hypot(q.x - p.x, q.y - p.y) < 60)) // back where it started: the number is enough
    .map(({p, i}) => ({type: "Feature", geometry: {type: "Point", coordinates: ll(p.x, p.y)}, properties: i ? num(i) : {start: 1}}));
  map.getSource("ends")?.setData(FC(ends)); map.getSource("result")?.setData(FC(feats)); onMap = feats.length > 1 || !!path; plainNames();
  resultTitle = title || ""; resultItems = items; keepFound = !!path || stops || items.length === 1 || items.every(l => FOUND.has(l.ref)); filterResult(); renderBar();
  const pts = feats.map(f => f.geometry.coordinates); (path ? [{points: path}] : polys).forEach(s => s.points.forEach(p => pts.push(ll(p[0], p[1]))));
  popup?.remove();
  if (pts.length === 1) flyTo(pts[0], 1100);
  else if (pts.length) { const b = new maplibregl.LngLatBounds(pts[0], pts[0]); pts.forEach(p => b.extend(p)); map.fitBounds(b, {padding: padding(), maxZoom: 14.5, duration: 1100}); }
  if (feats.length === 1 && !path) { const show = () => openPopup(feats[0].properties.refs.split(","), feats[0].geometry.coordinates); map.isMoving() ? map.once("moveend", show) : show(); } // with reduced motion the map is already there
  return {drawn: items.length, markers: feats.length, missing_refs: refs.filter(r => !LOC.has(r))};
}
function clearResult() { draw({}); map.getSource("sel")?.setData(FC()); }

/* ---------- filters ---------- */
const GROUP_ORDER = ["Collectibles", "Activities", "Crime", "Places", "Other"]; // the data's groups; the first three make up Hard 100% (isCounted in web/answers.js)

/* ---------- 100% progress: found items, kept in this browser only ---------- */
const FOUND = new Set(savedList("found"));
function setFound(ref, on) { setFoundAll([ref], on); }
function setFoundAll(refs, on) {
  const fresh = on ? refs.filter(r => !FOUND.has(r)) : [], was = fun && allDone();
  for (const ref of refs) on ? FOUND.add(ref) : FOUND.delete(ref);
  keep("found", [...FOUND]);
  foundChanged(); if (fun && fresh.length) cheer(was, fresh);
}
/* a whole list finished: with the fan art, a banner and Cal make something of it */
const allDone = () => !!D && official().done === CK.lines.length;
function cheer(was, fresh = []) {
  if (!D) return; if (!was && allDone()) return fun.passed("100%", "The game’s whole list");
  const now = new Set(fresh), left = new Set(); for (const l of LOC.values()) if (!FOUND.has(l.ref)) left.add(l.cat);
  const cat = [...new Set(fresh.map(r => LOC.get(r)?.cat))].find(c => c && isCounted(c) && !left.has(c)); if (cat) return fun.passed("all found", CAT.get(cat).name, cat);
  const all = L => L.groups.flatMap(g => g.items.map(i => i.ref)), L = CK.lists.find(L => all(L).some(r => now.has(r)) && all(L).every(r => FOUND.has(r))); if (L) return fun.passed("all done", L.name);
  if (MS && fresh.some(r => r.startsWith("m:")) && MS.missables.every(m => FOUND.has("m:" + m.id))) fun.passed("all done", "Missables");
}
function keep(k, v) { if (!store.set(k, JSON.stringify(v))) notice("nKeep", "This browser isn’t saving your progress", "", "OK", () => notice("nKeep")); } // storage full or switched off
addEventListener("storage", e => { // another tab ticked something: take over its lists, so neither tab overwrites the other
  if (e.key === "found") { FOUND.clear(); savedList("found").forEach(x => FOUND.add(x)); }
  else if (e.key === "counts") { Object.keys(COUNTS).forEach(k => delete COUNTS[k]); Object.assign(COUNTS, saved("counts", {})); } else return;
  if (D) { foundChanged(); renderMiss(); }
});
// numbers typed in from the game's own 100% page: {line id: {v: value, t: when}}
const COUNTS = Object(saved("counts", {}));
function setCount(id, v) {
  const was = fun && allDone(); COUNTS[id] = {v: Math.max(0, Math.round(+v) || 0), t: Date.now()};
  keep("counts", COUNTS);
  renderFilterCounts(); if (fun) cheer(was);
}
function foundChanged() {
  const lst = ["literal", [...FOUND]], op = ["case", ["in", ["get", "refs"], lst], 0.3, 1];
  if (map.getLayer("r-blips")) map.setPaintProperty("r-blips", "icon-opacity", op);
  if (map.getLayer("v-stickers")) map.setPaintProperty("v-stickers", "icon-opacity", ["case", ["boolean", ["feature-state", "chosen"], false], 0, op]);
  if (map.getLayer("f-blips")) map.setPaintProperty("f-blips", "icon-opacity", ["*", op, ["case", ["boolean", ["feature-state", "under"], false], 0.3, 1]]);
  applyFilters();
  if (listSlug) { // update the open list in place so it keeps its scroll position
    let n = 0, t = 0;
    document.querySelectorAll("#flist .it").forEach(li => { const on = FOUND.has(li.dataset.ref); li.classList.toggle("got", on); const cb = li.querySelector(".fd"); if (cb) cb.checked = on; t++; if (on) n++; });
    document.querySelectorAll("#flist .n").forEach(e => { const its = [...e.parentElement.nextElementSibling.querySelectorAll(".it")]; e.textContent = `${its.filter(li => FOUND.has(li.dataset.ref)).length}/${its.length}`; });
    const p = $("#flist .lhead p"); if (p) p.firstChild.textContent = p.firstChild.textContent.replace(/^\d+ of \d+ found/, `${n} of ${t} found`);
  }
}
const F = {cats: new Set(savedList("filters")), district: store.get("filterDistrict") || "", hideFound: store.get("hideFound") === "1"};
function applyFilters() {
  const expr = ["all", ["in", ["get", "cat"], ["literal", [...F.cats]]]];
  if (F.district) expr.push(["in", `|${norm(F.district)}|`, ["get", "dk"]]);
  if (F.hideFound && FOUND.size) expr.push(["!", ["in", ["get", "refs"], ["literal", [...FOUND]]]]);
  store.set("hideFound", F.hideFound ? "1" : null);
  if (map.getLayer("f-blips")) { map.setFilter("f-blips", [...expr, ["any", ["!", ["has", "stk"]], ["<", ["zoom"], STICK]]]); map.setFilter("v-stickers", [...expr, ["has", "stk"]]); dimUnder(true); }
  store.set("filters", JSON.stringify([...F.cats])); store.set("filterDistrict", F.district || null);
  $("#fcount").textContent = F.cats.size ? F.cats.size : ""; $("#fclear").parentElement.hidden = !F.cats.size && !F.district;
  renderFilterCounts(); filterResult(); plainNames(); renderBar(); // the bar shows what the count finds
}
let countCache = null;
const CHEV = `<svg aria-hidden="true" class="chev" viewBox="0 0 8 13" width="8" height="13"><path d="M1.5 1.5 6.5 6.5l-5 5" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"/></svg>`;
const EYE = `<svg aria-hidden="true" viewBox="0 0 24 24" width="18" height="18"><path d="M2 12s3.6-6.5 10-6.5S22 12 22 12s-3.6 6.5-10 6.5S2 12 2 12Z" fill="none" stroke="currentColor" stroke-width="2"/><circle cx="12" cy="12" r="3" fill="currentColor"/></svg>`;
const pct = (a, b) => b ? 100 * a / b : 0;
function renderFilterCounts() {
  if (!D) return;
  const n = new Map(), f = new Map(); let tot = 0, got = 0;
  for (const l of LOC.values()) { const c = l.cat || "landmarks"; if (F.district && !inDistrict(l, F.district)) continue;
    n.set(c, (n.get(c) || 0) + 1); const done = FOUND.has(l.ref); if (done) f.set(c, (f.get(c) || 0) + 1);
    if (isCounted(c)) { tot++; if (done) got++; } }
  countCache = F.hideFound ? new Map([...n].map(([c, k]) => [c, k - (f.get(c) || 0)])) : n;
  renderHundred(got, tot);
  document.querySelectorAll(".frow").forEach(r => { const s = r.dataset.slug, k = n.get(s) || 0, d = f.get(s) || 0, track = isCounted(s);
    r.querySelector(".acc").textContent = track ? `${d.toLocaleString()}/${k.toLocaleString()}` : k.toLocaleString();
    r.classList.toggle("zero", !k); r.classList.toggle("nohere", !!F.district && !k && !F.cats.has(s)); r.classList.toggle("done", track && k > 0 && d === k);
    const mb = r.querySelector(".minibar i"); if (mb) mb.style.setProperty("--p", `${pct(d, k)}%`);
    const v = r.querySelector(".vis"); if (v) { v.setAttribute("aria-pressed", F.cats.has(s)); r.classList.toggle("on", F.cats.has(s)); } });
  document.querySelectorAll("[data-area]").forEach(sel => sel.value = F.district);
  document.querySelectorAll("#fgroups .fgroup").forEach(g => { const rows = [...g.querySelectorAll(".frow")]; g.querySelector(".gall").textContent = rows.every(r => F.cats.has(r.dataset.slug)) ? "Hide All" : "Show All"; });
}
/* ---------- 100%: the game's own 35 lines (official), or everything there is (hard) ---------- */
let hard = store.get("hard") === "1";
const ticked = l => {
  if (l.id === "challenges") return CK.lists.find(x => x.id === "challenges").groups.flatMap(g => g.items).filter(i => FOUND.has(i.ref)).length;
  if (l.id === "story") return CK.lists.find(x => x.id === "story").groups.filter(g => g.items.every(i => FOUND.has(i.ref))).length;
  if (!l.auto) return 0;
  let n = 0; for (const r of FOUND) { const p = LOC.get(r); if (p && l.auto.includes(p.cat) && !(l.skip || []).some(k => p.name.includes(k))) n++; } return n; };
const lineValue = l => Math.max(COUNTS[l.id]?.v || 0, ticked(l));
function official() {
  const lines = CK.lines.map(l => ({...l, value: lineValue(l)}));
  return {lines, done: lines.filter(l => l.value >= l.target).length, percent: lines.length ? 100 * lines.reduce((a, l) => a + Math.min(1, l.value / l.target), 0) / lines.length : 0}; // equal weights: mean of each line's capped fraction (an estimate)
}
function hardTotals(got, tot) { // every place on the map, every mission, challenge and trophy, and every counter at its maximum
  for (const L of CK.lists) for (const g of L.groups) for (const i of g.items) { tot++; if (FOUND.has(i.ref)) got++; }
  for (const l of CK.lines) if (l.auto && !F.district) { // a typed number beyond what's ticked still counts
    let pins = 0; for (const p of LOC.values()) if (l.auto.includes(p.cat) && !(l.skip || []).some(k => p.name.includes(k))) pins++;
    got += Math.max(0, Math.min(lineValue(l), pins) - ticked(l)); } else if (l.id === "challenges") got += Math.max(0, Math.min(lineValue(l), l.total) - ticked(l));
  for (const l of CK.lines) if (l.hard) { const m = l.total || l.target; tot += l.hard; got += Math.floor(l.hard * Math.min(1, lineValue(l) / m)); }
  return {got, tot};
}
function renderHundred(got, tot) {
  const O = official(), H = hardTotals(got, tot), p = hard ? pct(H.got, H.tot) : O.percent;
  $("#progressview").classList.toggle("hard", hard);
  document.querySelectorAll("[data-hard]").forEach(b => b.setAttribute("aria-selected", (b.dataset.hard === "1") === hard));
  $("#overall").innerHTML = `<div class="big"><b>${hard ? "" : "≈ "}${p > 0 && p < 100 ? p.toFixed(1) : p.toFixed(0)}%</b><span>${hard ? `${H.got.toLocaleString()} of ${H.tot.toLocaleString()}` : `${O.done} of ${O.lines.length} requirements`}</span></div><div class="bar"><i style="--p:${p}%"></i></div><small>${hard
    ? (F.district ? `Map places counted in ${esc(F.district)} only; everything else is game-wide.` : "Everything: every place on the map, mission, challenge and trophy, and every counter at its maximum.")
    : "The game’s own list. Copy your numbers from Progress › Stats and Collections in the game. The percentage is an estimate: here every requirement counts equally."}</small>`;
  document.querySelectorAll(".line").forEach(li => {
    const l = CK.lines.find(x => x.id === li.dataset.line), v = lineValue(l), max = hard ? l.total || l.target : l.target, ok = v >= max;
    li.hidden = hard && !l.hard && !l.total;
    li.classList.toggle("done", ok); li.querySelector(".check").checked = ok;
    const inp = li.querySelector("input[type=number]"); if (document.activeElement !== inp) inp.value = v || "";
    li.querySelector(".num span").textContent = "/ " + fmtLine(l, max);
    li.querySelector(".minibar i").style.setProperty("--p", pct(Math.min(v, max), max) + "%");
  });
  document.querySelectorAll("#lines .fgroup").forEach(g => g.hidden = [...g.querySelectorAll(".line")].every(x => x.hidden));
  document.querySelectorAll(".clist").forEach(li => { const L = CK.lists.find(x => x.id === li.dataset.list), all = L.groups.flatMap(g => g.items), n = all.filter(i => FOUND.has(i.ref)).length;
    li.querySelector(".acc").textContent = `${n}/${all.length}`; li.querySelector(".minibar i").style.setProperty("--p", pct(n, all.length) + "%"); });
}
function buildHundred() {
  const groups = [...new Set(CK.lines.map(l => l.group))];
  $("#lines").innerHTML = groups.map(g => `<section class="fgroup"><p class="sechead"><span>${g}</span></p><ul class="list inset">${CK.lines.filter(l => l.group === g).map(l =>
    `<li class="line" data-line="${l.id}"><input type="checkbox" class="check green" aria-label="${esc(l.name)} complete"><span class="tx"><b>${esc(l.name)}</b>${l.note ? `<small>${esc(l.note)}</small>` : ""}${l.map ? `<button type="button" class="onmap">Show on Map</button>` : ""}<span class="minibar"><i></i></span></span><span class="num${l.unit === "$" ? " money" : ""}"><input type="number" inputmode="numeric" min="0" placeholder="0" aria-label="${esc(l.name)} so far"><span></span></span></li>`).join("")}</ul></section>`).join("");
  $("#clists").innerHTML = `<section class="fgroup"><p class="sechead"><span>Missions, Challenges and Trophies</span></p><ul class="list inset">${CK.lists.map(L => `<li class="clist tap" data-list="${L.id}"><span class="tx"><b>${esc(L.name)}</b>${L.spoiler ? "<small>Names may spoil the story</small>" : ""}<span class="minibar"><i></i></span></span><span class="acc"></span><button class="fopen" type="button" aria-label="List ${esc(L.name)}">${CHEV}</button></li>`).join("")}</ul></section>`;
  document.querySelectorAll("[data-hard]").forEach(b => b.onclick = () => { hard = b.dataset.hard === "1"; store.set("hard", hard ? "1" : null); renderFilterCounts(); });
  const of = e => CK.lines.find(l => l.id === e.target.closest(".line")?.dataset.line);
  $("#lines").addEventListener("change", e => { const l = of(e); if (!l) return;
    if (e.target.matches(".check")) { setCount(l.id, e.target.checked ? (hard ? l.total || l.target : l.target) : 0); if (!e.target.checked && ticked(l)) renderFilterCounts(); }
    else setCount(l.id, e.target.value); });
  $("#lines").addEventListener("click", e => { const l = e.target.closest(".onmap") && of(e); if (l) { draw({title: l.name, categories: l.map, unfound: true}); sheet("peek"); } });
  $("#clists").addEventListener("click", e => { const li = e.target.closest(".clist"); if (li) renderCheckList(li.dataset.list); });
}
function renderCheckList(id) {
  const L = CK.lists.find(x => x.id === id); listSlug = "list:" + id;
  const all = L.groups.flatMap(g => g.items), n = all.filter(i => FOUND.has(i.ref)).length;
  $("#flist").innerHTML = `<header class="lhead"><div class="lnav"><button type="button" class="back"><svg aria-hidden="true" viewBox="0 0 12 20" width="12" height="20"><path d="M10 2 2 10l8 8" fill="none" stroke="currentColor" stroke-width="2.6" stroke-linecap="round" stroke-linejoin="round"/></svg>100%</button></div><div class="lt"><div><h3>${esc(L.name)}</h3><p>${n} of ${all.length} found</p></div></div></header>` +
    L.groups.map(g => `<section data-cgroup><p class="sechead"><span>${esc(g.name)}</span><button type="button" class="tickall">Tick All</button></p><ul class="list inset items">${g.items.map(i =>
      `<li class="it${FOUND.has(i.ref) ? " got" : ""}" data-ref="${i.ref}"><input type="checkbox" class="check fd" aria-label="${esc(i.name)} done"${FOUND.has(i.ref) ? " checked" : ""}><button type="button" class="go"><b>${esc(i.name)}</b></button></li>`).join("")}</ul></section>`).join("");
  $("#flist").scrollTop = 0; showView("list");
}
function buildFilterPanel() {
  const cats = [...D.categories, {slug: "landmarks", name: "Landmarks and named places"}];
  const by = new Map(); for (const c of cats) { const g = groupOf(c.slug); (by.get(g) || by.set(g, []).get(g)).push(c); }
  const order = GROUP_ORDER.filter(g => by.has(g));
  const rows = (g, body) => by.get(g).sort((a, b) => a.name.localeCompare(b.name)).map(body).join("");
  $("#fgroups").innerHTML = order.map(g => `<section class="fgroup"><p class="sechead"><span>${g}</span><button class="gall" type="button">Show All</button></p><ul class="list inset">${rows(g, c =>
    `<li class="frow tap" data-slug="${esc(c.slug)}"><button class="vis" type="button" aria-pressed="false" aria-label="Show ${esc(c.name)} on the map">${EYE}</button><img class="ic" src="${iconURL(c.slug)}" alt="" width="26" height="26"><span class="tx"><b>${esc(c.name)}</b></span><span class="acc"></span><button class="fopen" type="button" aria-label="List ${esc(c.name)}">${CHEV}</button></li>`)}</ul></section>`).join("");
  $("#pgroups").innerHTML = order.filter(g => isCounted(by.get(g)[0].slug)).map(g => `<section class="fgroup"><p class="sechead"><span>${g}</span></p><ul class="list inset">${rows(g, c =>
    `<li class="frow tap" data-slug="${esc(c.slug)}"><img class="ic" src="${iconURL(c.slug)}" alt="" width="26" height="26"><span class="tx"><b>${esc(c.name)}</b><span class="minibar"><i></i></span></span><span class="acc"></span><button class="fopen" type="button" aria-label="List ${esc(c.name)}">${CHEV}</button></li>`)}</ul></section>`).join("");
  const opts = [...new Set([...D.sections.map(s => s.name), ...D.sections.map(s => s.municipality).filter(Boolean)])].sort();
  for (const sel of document.querySelectorAll("[data-area]")) sel.innerHTML = `<option value="">Everywhere</option>` + opts.map(o => `<option${o === F.district ? " selected" : ""}>${esc(o)}</option>`).join("");
  $("#fgroups").addEventListener("click", e => {
    const b = e.target.closest(".gall"); if (b) { const slugs = [...b.closest(".fgroup").querySelectorAll(".frow")].map(r => r.dataset.slug); const on = b.textContent === "Show All";
      slugs.forEach(s => on ? F.cats.add(s) : F.cats.delete(s)); applyFilters(); return; }
    const r = e.target.closest(".frow"); if (!r) return; const s = r.dataset.slug;
    if (e.target.closest(".fopen")) return renderList(s);
    F.cats.has(s) ? F.cats.delete(s) : F.cats.add(s); applyFilters();
  });
  $("#pgroups").addEventListener("click", e => { const r = e.target.closest(".frow"); if (r) renderList(r.dataset.slug); });
  for (const sel of document.querySelectorAll("[data-area]")) sel.onchange = e => { F.district = e.target.value; applyFilters(); if (F.district) fitDistrict(F.district); };
  $("#showleft").onclick = () => {
    if (hard) draw({title: `What's left${F.district ? " in " + F.district : ""}`, checklist: true, unfound: true, within: F.district ? [F.district] : [], highlight: F.district ? D.sections.filter(s => s.name === F.district || s.municipality === F.district).map(s => s.name) : []});
    else draw({title: "Left for 100%", categories: [...new Set(official().lines.filter(l => l.value < l.target).flatMap(l => l.map || []))], unfound: true});
    sheet("peek"); };
  $("#fclear").onclick = () => { F.cats.clear(); F.district = ""; applyFilters(); };
  $("#hidefound").checked = F.hideFound; $("#hidefound").onchange = e => { F.hideFound = e.target.checked; applyFilters(); };
  $("#ffilter").oninput = e => { const q = norm(e.target.value); $("#fgroups").classList.toggle("finding", !!q);
    document.querySelectorAll("#fgroups .frow").forEach(r => r.hidden = q && !norm(r.textContent).includes(q));
    document.querySelectorAll("#fgroups .fgroup").forEach(g => g.hidden = ![...g.querySelectorAll(".frow")].some(r => !r.hidden)); };
}
/* every item of one category: the index */
let listSlug = null;
function renderList(slug) {
  listSlug = slug; const c = CAT.get(slug) || {name: "Landmarks and named places"}, track = isCounted(slug);
  const items = [...LOC.values()].filter(l => (l.cat || "landmarks") === slug && (!F.district || inDistrict(l, F.district)))
    .sort((a, b) => (a.district || "~").localeCompare(b.district || "~") || a.name.localeCompare(b.name, undefined, {numeric: true}));
  const done = items.filter(l => FOUND.has(l.ref)).length;
  let html = `<header class="lhead"><div class="lnav"><button type="button" class="back"><svg aria-hidden="true" viewBox="0 0 12 20" width="12" height="20"><path d="M10 2 2 10l8 8" fill="none" stroke="currentColor" stroke-width="2.6" stroke-linecap="round" stroke-linejoin="round"/></svg>${currentTab === "progress" ? "100%" : "Filters"}</button>
    <button type="button" class="pillbtn${F.cats.has(slug) ? " on" : ""}" id="lshow">${F.cats.has(slug) ? "On Map" : "Show on Map"}</button></div>
    <div class="lt"><img src="${iconURL(slug)}" alt="" width="34" height="34"><div><h3>${esc(c.name)}</h3><p id="lcount">${track ? `${done} of ${items.length} found` : `${items.length} places`}${F.district ? " · " + esc(F.district) : ""}</p></div></div></header>`;
  const groups = new Map(); for (const l of items) { const k = l.district || "Elsewhere"; (groups.get(k) || groups.set(k, []).get(k)).push(l); }
  for (const [d, ls] of groups) {
    html += `<p class="sechead"><span>${esc(d)}</span><span${track ? ` class="n"` : ""}>${track ? `${ls.filter(l => FOUND.has(l.ref)).length}/${ls.length}` : ls.length}</span></p><ul class="list inset items">` + ls.map(l =>
      `<li class="it${FOUND.has(l.ref) ? " got" : ""}" data-ref="${esc(l.ref)}">${track ? `<input type="checkbox" class="check fd" aria-label="${esc(l.name)} found"${FOUND.has(l.ref) ? " checked" : ""}>` : ""}<button type="button" class="go"><b>${esc(l.name)}</b>${l.desc ? `<small>${esc(l.desc.slice(0, 120))}${l.desc.length > 120 ? "…" : ""}</small>` : ""}</button></li>`).join("") + `</ul>`;
  }
  $("#flist").innerHTML = html; $("#flist").scrollTop = 0;
  showView("list");
}
function closeList() { listSlug = null; setTab(currentTab); }
$("#flist").addEventListener("click", e => {
  if (e.target.closest(".back")) return closeList();
  if (e.target.closest("#lshow")) { F.cats.has(listSlug) ? F.cats.delete(listSlug) : F.cats.add(listSlug); applyFilters();
    const b = $("#lshow"), on = F.cats.has(listSlug); b.classList.toggle("on", on); b.textContent = on ? "On Map" : "Show on Map";
    if (on) { fitItems([...LOC.values()].filter(l => (l.cat || "landmarks") === listSlug && (!F.district || inDistrict(l, F.district)))); sheet("peek"); } return; }
  const ta = e.target.closest(".tickall"); if (ta) { const refs = [...ta.closest("[data-cgroup]").querySelectorAll(".it")].map(x => x.dataset.ref); return setFoundAll(refs, !refs.every(r => FOUND.has(r))); }
  const it = e.target.closest(".it"); if (!it) return;
  if (it.dataset.ref.startsWith("c:")) { setFound(it.dataset.ref, !FOUND.has(it.dataset.ref)); return; }
  if (e.target.closest(".fd")) return setFound(it.dataset.ref, e.target.checked);
  if (e.target.closest(".go")) { const l = LOC.get(it.dataset.ref); draw({title: l.name, refs: [l.ref]}); sheet("peek"); }
});

function fitDistrict(name, more) { // one name, or several
  const names = [name].flat(), secs = D.sections.filter(s => names.includes(s.name) || names.includes(s.municipality)); if (!secs.length) return;
  const b = new maplibregl.LngLatBounds(); secs.forEach(s => s.points.forEach(p => b.extend(ll(p[0], p[1]))));
  map.fitBounds(b, {padding: padding(), duration: 900, maxZoom: 14, ...more});
}

/* ---------- missables: what you can lose for good, by chapter, with the points of no return ---------- */
let mchar = store.get("mchar") || "", mchap = +(store.get("mchap") ?? 1); // who, and which chapter (0: all); the first, so nobody reads about later ones by accident
const mhost = u => { try { return new URL(u).hostname.replace(/^www\./, ""); } catch { return ""; } };
const msrc = a => (a || []).filter(u => /^https:\/\//.test(u)).map(u => `<a href="${esc(u)}" target="_blank" rel="noopener">${esc(mhost(u))}</a>`).join(" · ");
function missRow(m) {
  const on = FOUND.has("m:" + m.id), who = m.character === "either" ? "Either" : m.character;
  return `<li class="it mrow${on ? " got" : ""}" data-mid="${esc(m.id)}"><input type="checkbox" class="check mfd" aria-label="${esc(m.name)} done"${on ? " checked" : ""}><div class="mbody"><button type="button" class="go"><b>${esc(m.name)}</b><span class="cb ${esc(m.character)}">${esc(who)}</span><small class="dl">${esc(m.deadline || "")}</small>${m.note ? `<small>${esc(m.note)}</small>` : ""}</button>${m.sources?.length ? `<details class="src"><summary>${m.sources.length === 1 ? "Source" : `${m.sources.length} sources`}</summary>${msrc(m.sources)}</details>` : ""}</div></li>`;
}
const locks = (n, list) => { const k = list.filter(m => n.locks.includes(m.id)).length; return k ? `It locks ${k === 1 ? "one of the things" : `${k} of the things`} below.` : ""; };
function renderMiss() {
  if (!MS) { $("#mlist").innerHTML = `<p class="empty">The missables list isn’t available in this build.</p>`; return; }
  const all = [...new Set(MS.missables.map(m => m.chapter).filter(c => c != null))].sort((a, b) => a - b), chs = all.filter(c => !mchap || c === mchap);
  const rows = MS.missables.filter(m => (!mchar || m.character === "either" || m.character === mchar) && inChapter(m, mchap));
  $("#mchap").style.gridTemplateColumns = `repeat(${all.length + 1}, 1fr)`; $("#mchap").innerHTML = [0, ...all].map(c => `<button type="button" role="tab" data-chap="${c}" aria-selected="${c === mchap}"${c ? ` aria-label="Chapter ${c}"` : ""}>${c ? "Ch. " + c : "All"}</button>`).join("");
  const done = rows.filter(m => FOUND.has("m:" + m.id)).length;
  let h = `<p class="secfoot" style="margin-top:10px">${done} of ${rows.length} handled. ${mchap ? "Other chapters may give away the story." : "May give away the story."}</p>`;
  for (const ch of [...chs, null]) {
    const list = rows.filter(m => (m.chapter ?? null) === ch), nr = MS.noReturn.filter(n => n.chapter === ch); if (!list.length && !nr.length) continue;
    h += `<section class="fgroup"><p class="sechead"><span>${ch == null ? "Any time" : "Chapter " + ch}</span></p>` + nr.map(n => `<div class="card nr"><b>Before you start ${esc(n.mission)}</b><span>${locks(n, list)}</span>${n.note ? `<small>${esc(n.note)}</small>` : ""}</div>`).join("") +
      (list.length ? `<ul class="list inset items">${list.map(missRow).join("")}</ul>` : "") + `</section>`;
  }
  if (!rows.length) h += `<p class="empty">Nothing for ${esc(mchar)} yet.</p>`;
  if (MS.sets?.length) h += `<section class="fgroup"><p class="sechead"><span>Collections</span></p><ul class="list inset items">${MS.sets.map(x => `<li class="it mset" data-sid="${esc(x.id)}"><div class="mbody"><button type="button" class="go"><b>${esc(x.name)}${x.total ? ` · ${x.total}` : ""}</b>${x.note ? `<small>${esc(x.note)}</small>` : ""}${x.reward ? `<small>Reward: ${esc(x.reward)}</small>` : ""}</button>${x.sources?.length ? `<div class="src">${msrc(x.sources)}</div>` : ""}</div></li>`).join("")}</ul></section>`;
  const tips = MS.tips?.filter(t => inChapter(t, mchap)) || []; if (tips.length) h += `<section class="fgroup"><p class="sechead"><span>Tips</span></p><ul class="list inset items">${tips.map(t => `<li><div class="mbody"><span class="mtip">${esc(t.text)}</span>${t.sources?.length ? `<div class="src">${msrc(t.sources)}</div>` : ""}</div></li>`).join("")}</ul></section>`;
  h += `<p class="secfoot">${esc(MS.credit || "")}</p>`;
  const sc = $("#missview .scroll").scrollTop; $("#mlist").innerHTML = h; $("#missview .scroll").scrollTop = sc;
  document.querySelectorAll("#mchar button").forEach(b => b.setAttribute("aria-selected", b.dataset.char === mchar));
}
function buildMissables() {
  renderMiss();
  document.querySelectorAll("#mchar button").forEach(b => b.onclick = () => { mchar = b.dataset.char; store.set("mchar", mchar || null); renderMiss(); });
  $("#mchap").addEventListener("click", e => { const b = e.target.closest("button"); if (!b) return; mchap = +b.dataset.chap; store.set("mchap", mchap); renderMiss(); $("#missview .scroll").scrollTop = 0; $(`#mchap [data-chap="${mchap}"]`).focus({preventScroll: true}); });
  $("#mlist").addEventListener("click", e => {
    if (e.target.closest("a")) return;
    const it = e.target.closest(".mrow"), st = e.target.closest(".mset");
    if (it && e.target.closest(".mfd")) { setFound("m:" + it.dataset.mid, e.target.checked); it.classList.toggle("got", e.target.checked); const n = $("#mlist .secfoot"); if (n) renderMiss(); return; }
    const m = it && MSBY.get(it.dataset.mid) || st && MS.sets.find(x => x.id === st.dataset.sid); if (!m || !e.target.closest(".go")) return;
    const refs = (m.refs || []).filter(r => LOC.has(r)); draw({title: m.name, refs, highlight: !refs.length && m.district && SEC.has(norm(m.district)) ? [m.district] : []});
    if (!refs.length && m.district && !SEC.has(norm(m.district))) fitDistrict(m.district);
    sheet("peek");
  });
}

/* ---------- status pills on the map ---------- */
const XICON = `<svg aria-hidden="true" viewBox="0 0 12 12" width="10" height="10"><path d="M2 2l8 8M10 2l-8 8" stroke="currentColor" stroke-width="2" stroke-linecap="round"/></svg>`;
function renderBar() {
  const bar = $("#pills"); bar.textContent = "";
  const pill = (title, sub, onClear) => { const p = document.createElement("div"); p.className = "pill";
    const b = document.createElement("b"), s = document.createElement("span"), x = document.createElement("button");
    b.textContent = title; s.textContent = sub; x.type = "button"; x.innerHTML = XICON; x.setAttribute("aria-label", "Clear " + title); x.onclick = onClear; p.append(b, s, x); bar.appendChild(p); };
  if (resultTitle) pill(resultTitle, resultCount ? resultCount.toLocaleString() : "", clearResult);
  if (F.cats.size) {
    const names = [...F.cats].map(s => CAT.get(s)?.name || (s === "landmarks" ? "Landmarks" : s));
    const n = [...F.cats].reduce((a, s) => a + (countCache?.get(s) || 0), 0);
    pill(names.length > 2 ? `${names.length} categories` : names.join(" + "), `${n.toLocaleString()}${F.district ? " · " + F.district : ""}`, () => { F.cats.clear(); applyFilters(); });
  }
}

/* notices sit under the pills: loading, errors, a new version */
function notice(id, text, sub = "", button = "", fn = null) {
  let p = document.getElementById(id); if (!text) return p?.remove();
  if (!p) { p = document.createElement("div"); p.id = id; p.className = "pill note"; p.innerHTML = `<b></b><span aria-hidden="true"></span><button type="button"></button>`; $("#notices").append(p); }
  const [b, i, x] = p.children; if (b.textContent !== text) b.textContent = text; i.textContent = sub; i.hidden = !sub; x.textContent = button; x.hidden = !button; x.onclick = fn;
}
let loadedBytes = 0, gaveUp = false;
function progress(n = loadedBytes) { if (gaveUp) return; loadedBytes = n; const mb = n ? `${(n / 1048576).toFixed(1)} MB` : ""; if ($("#loading").classList.contains("done")) notice("nLoad", "Loading places…", mb); }

/* ---------- search (results replace the panel content while typing, like Apple Maps) ---------- */
let hits = [], hi = 0, prevTab = "ask";
const COMMON = ["shop:ammu-nation", "shop:clothes-shop", "shop:mod-shop", "safehouse", "loot", "flamingo", "card", "package", "stunt", "shop:gas-station", "civic:hospital", "shop:atm"]; // shown before anything is typed
function searchAll(q) {
  const nq = norm(q); if (!nq) return [];
  const out = [], means = book().get(keyOf(q))?.cat; // "guns" means the gun shops, before anything with "gun" in its name
  for (const c of [...D.categories, {slug: "landmarks", name: "Landmarks and named places"}]) { const s = Math.max(means === c.slug ? 40 : 0, score(q, c.name, c.slug.replace(/[:-]/g, " "))); if (s > 4) out.push({kind: "cat", s: s + 10, c}); } // a kind of place or an area whose name has it comes before single places
  for (const d of new Set([...D.sections.map(s => s.name), ...D.sections.map(s => s.municipality).filter(Boolean)])) { const s = score(q, d, ""); if (s > 4) out.push({kind: "district", s: s + 11, d}); }
  const all = l => nq.split(" ").every(w => [l.name, catName(l), l.district, l.area, l.desc, ...(l.tags || [])].some(t => norm(t).includes(w))); // "strip club" is not a golf club
  T.find_places({query: q, limit: 40}).results.map(r => LOC.get(r.ref)).filter(all).forEach((l, i) => out.push({kind: "place", s: 30 - i * .5, l}));
  return out.sort((a, b) => b.s - a.s).slice(0, 30);
}
const PIN = `<svg aria-hidden="true" class="ic" viewBox="0 0 26 26" width="26" height="26"><circle cx="13" cy="13" r="13" fill="var(--fill2)"/><path d="M8 8h10v10H8z" fill="none" stroke="var(--label2)" stroke-width="1.8" stroke-dasharray="3 2"/></svg>`;
function renderHits() {
  const ul = $("#results"), q = $("#search").value.trim();
  if (!q && D) hits = COMMON.map(c => ({kind: "cat", c: CAT.get(c)})).filter(h => h.c);
  $("#hitshead").hidden = !!q || !D; $("#noresults").hidden = !q || !D || hits.length > 0; $("#askit").dataset.ask = q;
  ul.hidden = !hits.length;
  ul.style.setProperty("--sep-left", "54px");
  const inp = $("#search"); inp.setAttribute("aria-expanded", hits.length > 0); hits.length ? inp.setAttribute("aria-activedescendant", "hit" + hi) : inp.removeAttribute("aria-activedescendant");
  ul.innerHTML = hits.map((h, i) => {
    const sel = ` id="hit${i}" aria-selected="${i === hi}"`;
    if (h.kind === "cat") return `<li class="tap" role="option" data-i="${i}"${sel}><img class="ic" src="${iconURL(h.c.slug)}" alt="" width="26" height="26"><span class="tx"><b>${esc(h.c.name)}</b><small>${F.cats.has(h.c.slug) ? "Shown on map · tap to hide" : `Category · ${(countCache?.get(h.c.slug) || h.c.count || 0).toLocaleString()} places`}</small></span>${CHEV}</li>`;
    if (h.kind === "district") return `<li class="tap" role="option" data-i="${i}"${sel}>${PIN}<span class="tx"><b>${esc(h.d)}</b><small>Area</small></span>${CHEV}</li>`;
    return `<li class="tap" role="option" data-i="${i}"${sel}><img class="ic" src="${iconURL(h.l.cat || "landmarks")}" alt="" width="26" height="26"><span class="tx"><b>${esc(h.l.name)}</b><small>${esc(catName(h.l))}${h.l.district ? " · " + esc(h.l.district) : ""}</small></span></li>`;
  }).join("");
}
function searchMode(on) {
  $("#searchCancel").hidden = !on;
  if (on) { if (!$("#resultsview").hidden) return; prevTab = currentTab; openPanel(); if (!$("#search").value.trim()) { hi = -1; renderHits(); } showView("results"); sheet("full"); }
  else setTab(prevTab);
}
$("#searchBtn").onclick = () => { openPanel(); $("#search").focus(); searchMode(true); };
function pick(h) {
  if (!h) return;
  $("#search").blur(); searchMode(false); sheet("peek");
  if (h.kind === "cat") { F.cats.has(h.c.slug) ? F.cats.delete(h.c.slug) : F.cats.add(h.c.slug); applyFilters(); if (F.cats.has(h.c.slug)) fitItems([...LOC.values()].filter(l => (l.cat || "landmarks") === h.c.slug && (!F.district || inDistrict(l, F.district)))); }
  else if (h.kind === "district") draw({title: h.d, highlight: D.sections.filter(s => s.name === h.d || s.municipality === h.d).map(s => s.name)});
  else draw({title: h.l.name, refs: [h.l.ref]});
}
function fitItems(items) { const pts = items.filter(l => l.x != null).map(l => ll(l.x, l.y)); if (!pts.length) return; const b = new maplibregl.LngLatBounds(pts[0], pts[0]); pts.forEach(p => b.extend(p)); map.fitBounds(b, {padding: padding(), maxZoom: 14, duration: 900}); }
let st = 0;
$("#search").addEventListener("focus", () => { if (!byKeys()) searchMode(true); }); // tabbing past the field leaves the panel as it is; typing opens the results
$("#search").addEventListener("input", e => { searchMode(true); clearTimeout(st); st = setTimeout(() => { if (!D) return; hits = searchAll(e.target.value); hi = e.target.value.trim() ? 0 : -1; renderHits(); }, 60); });
$("#search").addEventListener("keydown", e => {
  if (e.key === "ArrowDown") { hi = Math.max(0, Math.min(hits.length - 1, hi + 1)); renderHits(); $("#hit" + hi)?.scrollIntoView({block: "nearest"}); e.preventDefault(); }
  else if (e.key === "ArrowUp") { hi = Math.max(0, hi - 1); renderHits(); $("#hit" + hi)?.scrollIntoView({block: "nearest"}); e.preventDefault(); }
  else if (e.key === "Enter") { pick(hits[hi]); e.preventDefault(); }
  else if (e.key === "Escape") { $("#searchCancel").click(); }
});
$("#searchCancel").onclick = () => { $("#search").value = ""; hits = []; renderHits(); $("#search").blur(); searchMode(false); sheet("half"); };
$("#results").addEventListener("click", e => { const li = e.target.closest("li"); if (li) pick(hits[+li.dataset.i]); });
const byKeys = () => document.documentElement.classList.contains("keys"); // the last thing used was the keyboard: show focus rings, move focus into popups
document.addEventListener("pointerdown", () => document.documentElement.classList.remove("keys"), true);
document.addEventListener("keydown", e => {
  const typing = e.target.closest("input:not([type=checkbox]):not([type=radio]),textarea,select");
  if (typing ? e.key === "Tab" : !e.metaKey && !e.ctrlKey && !e.altKey) document.documentElement.classList.add("keys");
  const tab = e.target.closest('[role="tab"]'), step = {ArrowRight: 1, ArrowLeft: -1}[e.key]; // tabs and segmented controls: arrow keys move between them
  if (tab && step) { const all = [...tab.closest('[role="tablist"]').querySelectorAll('[role="tab"]:not(:disabled)')], n = all[(all.indexOf(tab) + step + all.length) % all.length]; n.focus(); n.click(); return e.preventDefault(); }
  if (typing || e.target.closest("dialog")) return;
  if (e.key === "/") { e.preventDefault(); openPanel(); $("#search").focus(); }
  if (e.key === "Escape") popup?.remove();
}, true);

/* ---------- bottom sheet (narrow screens): drag between peek, half and full, like Apple Maps ---------- */
let detent = "half";
function sheetY(d) {
  const P = $("#panel"), H = P.offsetHeight, head = $(".phead").offsetHeight + 18 + (side.matches ? 0 : 84);
  return d === "full" ? 0 : d === "peek" ? Math.max(0, H - head) : side.matches ? 0 : Math.max(0, H - Math.round(innerHeight * .52));
}
let atHome = false; map.once("load", () => atHome = true); map.on("movestart", e => atHome = !!e.home); // all of Leonida is showing, untouched
function sheet(d) {
  const was = detent; if (d) detent = d; if (side.matches && detent === "full") detent = "half"; // beside the map it is open or tucked away
  const P = $("#panel"); if (!narrow.matches) { P.style.removeProperty("--sheet-y"); return; }
  P.style.setProperty("--sheet-y", sheetY(detent) + "px"); P.dataset.detent = detent;
  P.style.setProperty("--sheet-pad", sheetY(detent) + (side.matches ? 0 : 86) + "px"); // keep the bottom of each view above the tab bar at every detent
  if (side.matches && atHome && was !== detent) goHome(300); // the panel opens over the left of the map: move Leonida clear of it
}
(() => {
  const P = $("#panel"); let y0 = 0, t0 = 0, base = 0, dragging = false, moved = false;
  const start = e => { if (!narrow.matches || e.target.closest("input,textarea,select,button,a")) return;
    dragging = true; moved = false; y0 = e.clientY; t0 = performance.now(); base = sheetY(detent); P.classList.add("dragging"); P.setPointerCapture?.(e.pointerId); };
  const move = e => { if (!dragging) return; const dy = e.clientY - y0; if (Math.abs(dy) > 4) moved = true;
    P.style.setProperty("--sheet-y", Math.max(0, base + dy) + "px"); };
  const end = e => { if (!dragging) return; dragging = false; P.classList.remove("dragging");
    const dy = e.clientY - y0, v = dy / Math.max(1, performance.now() - t0), y = base + dy;
    if (!moved) return sheet(detent === "peek" ? "half" : detent);
    const opts = (side.matches ? ["half", "peek"] : ["full", "half", "peek"]).map(d => [d, sheetY(d)]);
    let target = opts.reduce((a, b) => Math.abs(b[1] - y) < Math.abs(a[1] - y) ? b : a)[0];
    if (v > .5) target = detent === "full" ? "half" : "peek"; else if (v < -.5) target = detent === "peek" ? "half" : "full";
    sheet(target); };
  for (const el of [$("#grabber"), $(".phead")]) { el.addEventListener("pointerdown", start); }
  addEventListener("pointermove", move); addEventListener("pointerup", end); addEventListener("pointercancel", end);
  narrow.addEventListener("change", () => sheet()); addEventListener("resize", () => sheet());
  sheet(short() ? "peek" : "half");
})();

/* ---------- drive times: the road network (data/roads.json), fetched the first time a question needs it; same sums as Roads.swift ---------- */
const PACE = [38, 27, 19, 12], WRONG_WAY = 8; // metres a second on a highway, main road, street and track; a one-way road the wrong way is a last resort
let roadsP = null;
const roads = () => roadsP ||= (async () => {
  const f = await loadJSON(`${ROOT}data/roads.json`), n = f.points.length / 2, X = new Float64Array(n), Y = new Float64Array(n), first = new Int32Array(n + 1), m = f.edges.length / 3, to = new Int32Array(2 * m), len = new Float32Array(2 * m), cost = new Float32Array(2 * m);
  for (let i = 0; i < n; i++) { X[i] = f.points[2 * i]; Y[i] = f.points[2 * i + 1]; }
  for (let k = 0; k < m; k++) { first[f.edges[3 * k] + 1]++; first[f.edges[3 * k + 1] + 1]++; }
  for (let i = 1; i <= n; i++) first[i] += first[i - 1];
  const fill = first.slice();
  for (let k = 0; k < m; k++) { const a = f.edges[3 * k], b = f.edges[3 * k + 1], way = f.edges[3 * k + 2], d = Math.hypot(X[a] - X[b], Y[a] - Y[b]), t = d / PACE[way % 4]; // way is 4 more than the kind when one-way, a to b
    for (const [s, e, c] of [[a, b, t], [b, a, way > 3 ? t * WRONG_WAY : t]]) { const i = fill[s]++; to[i] = e; len[i] = d; cost[i] = c; } }
  const group = new Int32Array(n).fill(-1); let big = 0, size = 0; // only the network that reaches everywhere counts
  for (let s = 0, g = 0; s < n; s++) { if (group[s] >= 0) continue; const st = [s]; let c = 0; group[s] = g;
    while (st.length) { const v = st.pop(); c++; for (let i = first[v]; i < first[v + 1]; i++) if (group[to[i]] < 0) { group[to[i]] = g; st.push(to[i]); } }
    if (c > size) { size = c; big = g; } g++; }
  const nearest = p => { let b = -1, d = Infinity; for (let i = 0; i < n; i++) if (group[i] === big) { const e = (X[i] - p.x) ** 2 + (Y[i] - p.y) ** 2; if (e < d) { d = e; b = i; } } return [b, Math.sqrt(d)]; };
  function spread(s, goal = -1) { // seconds from one point to every other, or until it reaches the goal
    const time = new Float64Array(n).fill(Infinity), back = new Int32Array(n).fill(-1), left = v => goal < 0 ? 0 : Math.hypot(X[v] - X[goal], Y[v] - Y[goal]) / PACE[0], H = [];
    const push = v => { let i = H.push(v) - 1; for (let p; i && H[p = (i - 1) >> 1][0] > v[0]; i = p) H[i] = H[p]; H[i] = v; };
    const pop = () => { const out = H[0], v = H.pop(); if (H.length) { let i = 0; for (let c; (c = 2 * i + 1) < H.length; i = c) { if (c + 1 < H.length && H[c + 1][0] < H[c][0]) c++; if (v[0] <= H[c][0]) break; H[i] = H[c]; } H[i] = v; } return out; };
    time[s] = 0; push([left(s), s]);
    while (H.length) { const [f0, v] = pop(); if (v === goal) break; if (f0 > time[v] + left(v) + 1e-6) continue;
      for (let i = first[v]; i < first[v + 1]; i++) { const t = time[v] + cost[i], e = to[i]; if (t < time[e]) { time[e] = t; back[e] = v; push([t + left(e), e]); } } }
    return {time, back};
  }
  return {
    signs: f.shields, // where the numbered roads have their signs
    trip(a, b) { const [s, off] = nearest(a), [t, gap] = nearest(b), {time, back} = spread(s, t); if (time[t] === Infinity) return null;
      const nodes = [t]; while (nodes[0] !== s) nodes.unshift(back[nodes[0]]);
      let m = off + gap; for (let i = 1; i < nodes.length; i++) m += Math.hypot(X[nodes[i]] - X[nodes[i - 1]], Y[nodes[i]] - Y[nodes[i - 1]]);
      const via = []; for (const v of nodes) for (const q of f.shields) if (!via.includes(q.ref) && Math.hypot(X[v] - q.x, Y[v] - q.y) < 130) via.push(q.ref);
      // an area (r: how far its middle reaches) is no address: the line starts at its edge and ends once it is in. The sums are to the middle
      const within = (p, v) => Math.hypot(X[v] - p.x, Y[v] - p.y) < (p.r || 0), on = nodes.slice(); while (on.length > 2 && within(b, on.at(-2))) on.pop(); while (on.length > 2 && within(a, on[1])) on.shift();
      return {m, s: time[t] + (off + gap) / 6, off, gap, via, path: [...a.r == null ? [[a.x, a.y]] : [], ...on.map(v => [X[v], Y[v]]), ...b.r != null && gap < 400 ? [] : [[b.x, b.y]]]}; },
    times(p, all) { const [s, off] = nearest(p), {time} = spread(s); return all.map(q => { const [v, gap] = nearest(q); return time[v] + (off + gap) / 6; }); }
  };
})().catch(() => (roadsP = null));
const roadsSoon = () => Promise.race([roads(), new Promise(r => setTimeout(r, 6000, null))]); // a slow connection gets straight lines instead of a long wait

/* ---------- engines 2-4: your own key (Claude or OpenAI-compatible), or an on-device model ---------- */
const SYS = () => `You are the assistant inside Leonida Atlas, an unofficial fan map for Grand Theft Auto VI. The user is playing and wants quick, accurate answers; you put places on the map.
Data: about 8,800 places with exact coordinates (collectibles, activities, shops, services, transport), 5,400+ landmarks and 103 districts. Plus a list of story missables and points of no return (missables tool). Nothing else (no vehicle stats, prices or mission guides).
- Use tools; never invent places or facts. If the data has no answer, say so plainly.
- "100%" means the game's own 35-line list (official_100, an equal-weight estimate); "hard 100%" means everything (hard_100, progress). For "what's left" or "how far am I" use progress (it takes a district and gives exact totals; never add them up yourself) and show_on_map with checklist + within + unfound. Found items are marked by the user in the app.
- When the answer involves places, always call show_on_map with a short lower-case title.
- Call list_categories when you need a category slug; never guess slugs.
- Don't spoil the story unless asked. Answer in 1-5 short sentences or a compact list (up to ~15 items, most relevant first). Use **bold** for names. No preamble.`;
const trimTurns = msgs => { while (msgs.length > 30) { const i = msgs.findIndex((m, j) => j > 0 && m.role === "user" && typeof m.content === "string"); if (i < 0) break; msgs.splice(0, i); } return msgs; }; // whole turns, so tool calls keep their results
const fail = (code, message) => Object.assign(new Error(message || code), {code});

/* Anthropic, straight from the browser with the user's own key */
let anthropic = null, claudeMsgs = [];
const CLAUDE_MODELS = ["claude-sonnet-5-5", "claude-opus-5-5", "claude-haiku-5-5"];
const claudeModel = () => CLAUDE_MODELS.includes(store.get("claudeModel")) ? store.get("claudeModel") : CLAUDE_MODELS[0];
async function askClaude(q, status) {
  const key = store.get("anthropicKey"); if (!key) throw fail("nokey", "Add your Anthropic API key in Settings.");
  if (!anthropic) { const {default: Anthropic} = await import("https://cdn.jsdelivr.net/npm/@anthropic-ai/sdk@1.12.0/+esm"); anthropic = new Anthropic({apiKey: key, dangerouslyAllowBrowser: true}); }
  const tools = TOOL_DEFS.map(([name, description, input_schema]) => ({name, description, input_schema}));
  claudeMsgs.push({role: "user", content: q}); trimTurns(claudeMsgs);
  for (let step = 0; step < 12; step++) {
    const res = await anthropic.messages.create({model: claudeModel(), max_tokens: 4000, system: SYS(), tools, messages: claudeMsgs});
    claudeMsgs.push({role: "assistant", content: res.content});
    if (res.stop_reason === "refusal") return "Claude declined to answer that one.";
    const uses = res.content.filter(b => b.type === "tool_use");
    if (res.stop_reason !== "tool_use" || !uses.length) return res.content.filter(b => b.type === "text").map(b => b.text).join("\n").trim();
    const results = [];
    for (const u of uses) { status(u.name.replace(/_/g, " ") + "…"); results.push({type: "tool_result", tool_use_id: u.id, content: JSON.stringify(await runTool(u.name, u.input)).slice(0, 20000)}); }
    claudeMsgs.push({role: "user", content: results});
  }
  return "That took too many steps; try a narrower question.";
}

/* any OpenAI-compatible /chat/completions endpoint (OpenAI, OpenRouter, Ollama, LM Studio…) with function calling */
let oaMsgs = [];
const oaCfg = () => ({base: (store.get("oaBase") || "").trim().replace(/\/+$/, ""), key: (store.get("oaKey") || "").trim(), model: (store.get("oaModel") || "").trim()});
const oaTools = () => TOOL_DEFS.map(([name, description, parameters]) => ({type: "function", function: {name, description, parameters}}));
async function askOpenAI(q, status) {
  const c = oaCfg(); if (!c.base || !c.model) throw fail("nosetup", "Set the endpoint and model name in Settings.");
  oaMsgs.push({role: "user", content: q}); trimTurns(oaMsgs);
  for (let step = 0; step < 8; step++) {
    const r = await fetch(c.base + "/chat/completions", {method: "POST", headers: {"content-type": "application/json", ...(c.key ? {authorization: "Bearer " + c.key} : {})},
      body: JSON.stringify({model: c.model, messages: [{role: "system", content: SYS()}, ...oaMsgs], tools: oaTools(), tool_choice: "auto"})});
    if (!r.ok) throw Object.assign(new Error((await r.text().catch(() => "")).slice(0, 200) || "HTTP " + r.status), {status: r.status});
    const m = (await r.json()).choices?.[0]?.message; if (!m) throw fail("bad", "The endpoint sent no answer.");
    oaMsgs.push({role: "assistant", content: m.content ?? "", ...(m.tool_calls?.length ? {tool_calls: m.tool_calls} : {})});
    if (!m.tool_calls?.length) return (m.content || "").replace(/<think>[\s\S]*?<\/think>/g, "").trim() || "No answer.";
    for (const t of m.tool_calls) {
      status(t.function.name.replace(/_/g, " ") + "…");
      let args = {}; try { args = JSON.parse(t.function.arguments || "{}"); } catch {}
      oaMsgs.push({role: "tool", tool_call_id: t.id, content: JSON.stringify(await runTool(t.function.name, args)).slice(0, 12000)});
    }
  }
  return "That took too many steps; try a narrower question.";
}

/* on-device (WebLLM): opt-in download, WebGPU only. Small models are weak at multi-step tool use,
   so we retrieve first (the same tools), hand the model the top results and pin them ourselves. */
const WL_VER = "0.2.89";
const WL_MODELS = [ // sizes are approximate downloads (q4f16_1 weights)
  {id: "Qwen3-0.6B-q4f16_1-MLC", name: "Qwen3 0.6B (smallest)", mb: 400, gpu: "1.4 GB"},
  {id: "Llama-3.2-1B-Instruct-q4f16_1-MLC", name: "Llama 3.2 1B", mb: 700, gpu: "0.9 GB"},
  {id: "Qwen3-1.7B-q4f16_1-MLC", name: "Qwen3 1.7B", mb: 1100, gpu: "2.0 GB"},
  {id: "Llama-3.2-3B-Instruct-q4f16_1-MLC", name: "Llama 3.2 3B (largest)", mb: 1800, gpu: "2.3 GB"}];
const weakDevice = /iPhone|iPad|iPod/.test(navigator.userAgent) || (navigator.platform === "MacIntel" && navigator.maxTouchPoints > 1) || (navigator.deviceMemory && navigator.deviceMemory < 8);
const wlPick = () => WL_MODELS.find(m => m.id === store.get("wlModel")) || (weakDevice ? WL_MODELS[0] : WL_MODELS[2]);
const wlSize = mb => mb >= 1000 ? (mb / 1000).toFixed(1) + " GB" : mb + " MB";
let wlLib = null, wlEngine = null, wlEngineId = null;
const loadWl = () => wlLib ||= import(`https://cdn.jsdelivr.net/npm/@mlc-ai/web-llm@${WL_VER}/+esm`);
async function wlSupport() {
  if (!navigator.gpu) return "WebGPU isn't available in this browser. Try Safari 26, or recent Chrome or Edge on a Mac or PC.";
  try { if (!(await navigator.gpu.requestAdapter())) return "No usable GPU was found for WebGPU on this device."; } catch { return "WebGPU couldn't start on this device."; }
  return "";
}
async function wlLoad(m, onProgress) {
  const lib = await loadWl();
  if (wlEngine && wlEngineId !== m.id) { await wlEngine.unload().catch(() => {}); wlEngine = null; }
  if (!wlEngine) { wlEngine = await lib.CreateMLCEngine(m.id, {initProgressCallback: onProgress}); wlEngineId = m.id; }
  return wlEngine;
}
async function askDevice(q, status) {
  const m = wlPick(); if (store.get("wlReady") !== m.id) throw fail("nodevice", "Download an on-device model in Settings first.");
  status("Searching…");
  const ctx = retrieve(q);
  status("Loading model…");
  const eng = await wlLoad(m, r => status(`Loading model… ${Math.round(100 * (r.progress || 0))}%`));
  status("Writing…");
  const out = await eng.chat.completions.create({stream: false, temperature: 0.3, max_tokens: 260, extra_body: {enable_thinking: false}, messages: [
    {role: "system", content: "You answer questions about places in the video game GTA 6 using ONLY the context given. Reply in 1-3 short sentences. Use **bold** for place names. If the context doesn't answer the question, say you couldn't find it. The places are already pinned on the map."},
    {role: "user", content: `Context:\n${ctx}\n\nQuestion: ${q}`}]});
  return (out.choices[0].message.content || "").replace(/<think>[\s\S]*?<\/think>/g, "").trim() || "I couldn't work out an answer; the places are pinned on the map.";
}
function retrieve(q) { // run the search tools on the question, pin what they find, and return a compact context
  const cat = matchCategory(q), dist = matchDistrict(q), lines = [];
  const STOP = /\b(where|is|are|the|a|an|can|i|find|show|me|all|of|whats|what|in|at|to|get|buy|located|location|locations|near|nearest|closest|any|some|there|how|many|do|does)\b/g;
  const stripped = norm(q).replace(STOP, " ").replace(/\s+/g, " ").trim();
  if (MS && /miss|point of no return|before|lock/.test(norm(q))) {
    const nr = MS.noReturn.find(n => norm(q).includes(norm(missionName(n)))), ch = norm(q).match(/chapter (\d)/), r = T.missables({chapter: ch ? +ch[1] : undefined, query: nr ? nr.mission : ""});
    if (r.total) { r.results.slice(0, 10).forEach(x => lines.push(`- ${x.name} (${x.character}, chapter ${x.chapter}): ${x.deadline}. ${x.note || ""}`.slice(0, 260))); r.points_of_no_return.forEach(p => lines.push(`Point of no return: ${p.mission} (chapter ${p.chapter})`));
      draw({title: nr ? "before " + nr.mission.toLowerCase() : "missables", refs: r.results.flatMap(x => x.refs || [])}); return lines.join("\n").slice(0, 2600); }
  }
  if (/100|percent|left|remaining|progress|complete/.test(norm(q))) {
    const o = T.official_100(); lines.push(`The player's official 100% estimate is ${o.percent_estimate}% (${o.complete} of ${o.of} requirements done).`);
    const left = o.lines.filter(l => l.have < l.need).sort((a, b) => (b.need - b.have) / b.need - (a.need - a.have) / a.need).slice(0, 6); left.forEach(l => lines.push(`- ${l.name}: ${l.have} of ${l.need}`));
    draw({title: "left for 100%", categories: [...new Set(left.flatMap(l => l.map_categories || []))], unfound: true}); return lines.join("\n");
  }
  if (cat) {
    const sum = T.category_summary({slug: cat}); lines.push(`Category "${sum.name}": ${sum.count} places in total. Most are in: ${sum.by_district.slice(0, 5).map(([d, n]) => `${d} (${n})`).join(", ")}.`);
    const f = T.find_places({query: stripped || sum.name, category: cat, district: dist || undefined, limit: 8});
    f.results.forEach(r => lines.push(`- ${r.name}${r.district ? ` (${r.district})` : ""}${r.note ? `: ${r.note}` : ""}`));
    draw({title: sum.name.toLowerCase() + (dist ? " in " + dist.toLowerCase() : ""), categories: [cat], within: dist ? [dist] : [], highlight: dist && SEC.has(norm(dist)) ? [dist] : []});
  } else if (dist && (!stripped || norm(dist) === stripped)) {
    const d = T.describe_district({name: dist}); lines.push(`${d.district}${d.municipality ? ` (${d.municipality})` : ""}: ${d.places} places. ${Object.entries(d.counts).sort((a, b) => b[1] - a[1]).slice(0, 6).map(([k, n]) => `${n} ${k}`).join(", ")}. Landmarks: ${d.landmarks.slice(0, 8).join(", ")}.`);
    draw({title: dist.toLowerCase(), highlight: [dist]});
  } else {
    const f = T.find_places({query: stripped || q, district: dist || undefined, limit: 8});
    f.results.forEach(r => lines.push(`- ${r.name}${r.category ? ` [${r.category}]` : ""}${r.district ? ` (${r.district})` : ""}${r.note ? `: ${r.note}` : r.tags?.length ? ` (${r.tags.join(", ")})` : ""}`));
    if (!f.total) lines.push("No matching places were found.");
    draw({title: (stripped || q).slice(0, 40), refs: f.results.map(r => r.ref)});
  }
  return lines.join("\n").slice(0, 2400);
}

/* ---------- chat UI ---------- */
const NAMES = {quick: "Quick Answers", claude: "Claude", openai: "Your endpoint", device: "On-device"};
let engine = store.get("engineChoice"); if (!NAMES[engine]) engine = "quick";
const setEngine = e => { engine = e; };
function md(s) {
  const inline = t => t.replace(/\*\*(.+?)\*\*/g, "<b>$1</b>").replace(/\[([^\]]+)\]\((https:\/\/[^)\s]+)\)/g, '<a href="$2" target="_blank" rel="noopener">$1</a>');
  let out = "", list = "";
  for (const l of esc(s).split("\n")) { const m = l.match(/^\s*([-*•]|\d+[.)])\s+(.*)/), kind = m && (/\d/.test(m[1]) ? "ol" : "ul"); // the stops of a route keep their numbers
    if (list && list !== kind) { out += `</${list}>`; list = ""; }
    if (m) { if (!list) out += `<${list = kind}>`; out += `<li>${inline(m[2])}</li>`; continue; }
    if (l.trim()) out += `<p>${inline(l.replace(/^#+\s*/, ""))}</p>`; }
  return out + (list ? `</${list}>` : "");
}
// in a quick answer, a place's name shows it on the map, and a question given as an example asks it
function linkUp(el, refs) {
  const at = new Map(); for (const r of refs) { const l = LOC.get(r), n = l?.name.replace(/^"(.*)"$/, "$1"); if (n) (at.get(n) || at.set(n, []).get(n)).push(r); }
  const link = (n, attr) => { const a = document.createElement("a"); a.href = "#"; a.role = "button"; a.className = "lnk"; Object.assign(a.dataset, attr); n.replaceWith(a); a.append(n); };
  for (const n of el.querySelectorAll("b")) { const rs = at.get(n.textContent); if (rs) link(n, {go: rs.length > 1 ? rs.shift() : rs[0]}); }
  const texts = [], W = document.createTreeWalker(el, NodeFilter.SHOW_TEXT); while (W.nextNode()) texts.push(W.currentNode);
  for (let t of texts) for (let m; m = t.data.match(/(?<=\b(?:ask|for|like|or|say) )“([^”]{6,})”/i);) { const q = t.splitText(m.index); t = q.splitText(m[0].length); link(q, {ask: m[1]}); }
}
function goTo(ref) { // from a name in the text to its pin
  const l = LOC.get(ref); if (!l) return; if (detent === "full") sheet("half");
  const show = () => openPopup([ref]); flyTo(ll(l.x, l.y), 900); map.isMoving() ? map.once("moveend", show) : show();
}
function add(cls) { $("#empty")?.remove(); const d = document.createElement("div"); d.className = "msg " + cls; $("#log").appendChild(d); $("#log").scrollTop = 1e9; return d; }
let busy = false;
async function ask() {
  const q = $("#q").value.trim(); if (!q || busy) return;
  setTab("ask"); $("#q").blur();
  busy = true; $("#send").disabled = true; $("#q").value = ""; autosize();
  add("you").textContent = q;
  const bot = add("bot"); const status = t => { bot.innerHTML = `<p class="tool">${esc(t)}</p>`; $("#log").scrollTop = 1e9; };
  if (!D) { status("Loading places…"); if (!(await dataReady)) { bot.innerHTML = `<p class="err">The places couldn’t load, so there is nothing to answer from. Check your connection and reload.</p>`; busy = false; $("#send").disabled = false; return; } }
  status(engine === "quick" ? "Looking…" : "Thinking…");
  let text = null, via = engine;
  try {
    if (engine === "claude") text = await askClaude(q, status);
    else if (engine === "openai") text = await askOpenAI(q, status);
    else if (engine === "device") text = await askDevice(q, status);
  } catch (e) {
    if (engine === "claude") claudeMsgs = []; if (engine === "openai") oaMsgs = [];
    via = "quick"; text = null;
    const who = NAMES[engine];
    const why = ["nokey", "nosetup", "nodevice"].includes(e?.code) ? e.message : e?.status === 401 || e?.status === 403 ? `${who} rejected the API key.` : e?.status === 429 ? `${who} is busy or out of quota right now.` : e instanceof TypeError ? `Couldn't reach ${who}. Check your connection and settings.` : String(e?.message || e).slice(0, 160);
    add("bot").innerHTML = `<p class="err">${esc(why)} Here's a quick answer instead.</p>`;
  }
  let refs = null; if (!text) { via = "quick"; const r = await quick(q); text = r.t; refs = r.d?.refs || []; if (r.d || detent === "peek") sheet("half"); if (r.d) draw(r.d); } // the panel first, so the map is framed in what it leaves free
  bot.innerHTML = md(text) + (via !== engine ? `<p class="via">${esc(NAMES[via])}</p>` : ""); if (refs) linkUp(bot, refs);
  fun?.aside(q, $("#log")); // Cal, in a box of his own after the answer
  busy = false; $("#send").disabled = false;
  { const L = $("#log"), y = [...L.querySelectorAll(".msg.you")].pop(); L.scrollTop += y.getBoundingClientRect().top - L.getBoundingClientRect().top - 12; } // read answers from the question down
  if (resultCount || detent === "peek") sheet("half");
}
function autosize() { const t = $("#q"); t.style.height = "38px"; t.style.height = Math.min(120, t.scrollHeight + 1) + "px"; t.style.overflowY = t.scrollHeight > 119 ? "auto" : "hidden"; }
$("#q").addEventListener("input", autosize);
$("#form").addEventListener("submit", e => { e.preventDefault(); ask(); });
$("#q").addEventListener("keydown", e => { if (e.key === "Enter" && !e.shiftKey) { e.preventDefault(); ask(); } });
$("#q").addEventListener("focus", () => sheet("full"));
document.addEventListener("click", e => { if (e.target.closest(".lnk")) e.preventDefault(); const a = e.target.closest("[data-ask]"); if (a) { $("#search").value = ""; $("#q").value = a.dataset.ask; ask(); }
  const g = e.target.closest("[data-go]"); if (g) goTo(g.dataset.go);
  const f = e.target.closest("[data-found]"); if (f) { const on = !FOUND.has(f.dataset.found); setFound(f.dataset.found, on); f.classList.toggle("on", on); f.setAttribute("aria-pressed", on); f.textContent = on ? "Found ✓" : "Mark Found"; } });
const chips = ["What can I miss in Chapter 1?", "Nearest Ammu-Nation to Vice Beach", "What's left for 100%?", "Plan a route for the 1010 murals", "Show yellow boxes in Hamlet", "Show hospitals in Vice City", "Which districts have the most flamingos?"];
$("#chips").innerHTML = chips.map(c => `<li class="tap"><button type="button" class="rowbtn" data-ask="${esc(c)}">${esc(c)}</button></li>`).join("");

/* tabs */
let currentTab = "ask";
const TABS = ["ask", "filters", "progress", "missables"];
const VIEWS = {ask: "#askview", filters: "#filterview", progress: "#progressview", missables: "#missview", results: "#resultsview", list: "#listview"};
function showView(v) { for (const [k, sel] of Object.entries(VIEWS)) $(sel).hidden = k !== v; }
function openPanel(on = true) { $(".app").classList.toggle("nopanel", !on); }
function setTab(t) {
  currentTab = t; listSlug = null; $("#searchCancel").hidden = true;
  document.querySelectorAll("[data-tab]").forEach(b => b.setAttribute("aria-selected", b.dataset.tab === t));
  $(".tabs").style.setProperty("--i", TABS.indexOf(t));
  showView(t); openPanel();
}
// tap the tab you're on to go back to its first page, then to tuck the panel away and see the whole map; Ask, with nothing asked yet, goes to the question box
document.querySelectorAll("[data-tab]").forEach(b => b.onclick = () => {
  const t = b.dataset.tab, atRoot = !$(VIEWS[t]).hidden;
  $("#search").value = ""; hits = [];
  if (t === "ask" && atRoot && $("#empty") && (narrow.matches || panelOpen())) return $("#q").focus();
  if (t === currentTab && atRoot) { if (narrow.matches) return sheet(detent === "peek" ? "half" : "peek"); return openPanel(!panelOpen()); }
  setTab(t); if (detent === "peek") sheet("half");
});
// hide the bar while the on-screen keyboard is up
const isText = el => el?.matches?.("textarea,input:not([type=checkbox]):not([type=radio])");
document.addEventListener("focusin", e => { if (isText(e.target) && e.target.closest(".panel")) $(".app").classList.add("typing"); });
document.addEventListener("focusout", () => setTimeout(() => { if (!isText(document.activeElement)) $(".app").classList.remove("typing"); }, 50));
// drag the sidebar's edge to resize it
{ const set = w => document.documentElement.style.setProperty("--panel-w", Math.max(340, Math.min(680, Math.max(380, innerWidth - 480), w)) + "px"), R = $("#resizer"); let w = +store.get("panelW");
  if (w) set(w);
  R.onpointerdown = e => { R.setPointerCapture(e.pointerId); R.onpointermove = m => { w = m.clientX - $("#panel").getBoundingClientRect().left; set(w); }; };
  R.onpointerup = R.onpointercancel = () => { R.onpointermove = null; if (w) store.set("panelW", Math.round(w)); };
  R.ondblclick = () => { document.documentElement.style.removeProperty("--panel-w"); store.set("panelW", null); w = 0; }; }
const SUN = `<svg aria-hidden="true" viewBox="0 0 24 24" width="22" height="22"><circle cx="12" cy="12" r="4.2" fill="currentColor"/><g stroke="currentColor" stroke-width="2" stroke-linecap="round"><path d="M12 2.5v2.2M12 19.3v2.2M2.5 12h2.2M19.3 12h2.2M5.3 5.3l1.6 1.6M17.1 17.1l1.6 1.6M5.3 18.7l1.6-1.6M17.1 6.9l1.6-1.6"/></g></svg>`;
const MOON = `<svg aria-hidden="true" viewBox="0 0 24 24" width="20" height="20"><path d="M20 14.5A8.5 8.5 0 0 1 9.5 4a8.5 8.5 0 1 0 10.5 10.5Z" fill="currentColor"/></svg>`;
function themeIcon() { $("#themeBtn").innerHTML = theme === "night" ? SUN : MOON; $("#themeBtn").setAttribute("aria-label", theme === "night" ? "Day map" : "Night map"); }
$("#themeBtn").onclick = () => { theme = theme === "night" ? "day" : "night"; store.set("theme", theme); applyTheme(); themeIcon(); };
matchMedia("(prefers-color-scheme: dark)").addEventListener("change", e => { if (store.get("theme")) return; theme = e.matches ? "night" : "day"; applyTheme(); themeIcon(); });
themeIcon();
document.querySelectorAll("#styleseg button").forEach(b => { b.disabled = b.dataset.style === "game" && !GAME; b.onclick = () => setMapStyle(b.dataset.style); });
function setOutlines(on) {
  outlines = on; store.set("outlines", on ? null : "off");
  for (const id of ["region-line", "section-line"]) if (map.getLayer(id)) map.setLayoutProperty(id, "visibility", on ? "visible" : "none");
}
mapKey();
{ const t = document.getElementById("outlinesToggle"); if (t) { t.checked = outlines; t.onchange = () => setOutlines(t.checked); } }
function setMapStyle(v) { mapStyle = v === "atlas" || !GAME ? "atlas" : "game"; store.set("mapStyle", mapStyle); applyTheme(); mapSaved(); }
function goHome(ms) { map.fitBounds(HOME, {padding: {...padding(), ...(side.matches && {top: 6, bottom: 84})}, duration: ms}, {home: true}); }
$("#home").onclick = () => goHome(900);

/* settings */
const dlg = $("#settings"), paneOf = e => dlg.querySelector(`.engpane[data-pane="${e}"]`);
const showPanes = e => dlg.querySelectorAll(".engpane").forEach(p => p.hidden = p.dataset.pane !== e);
function wlStatus(msg) {
  const m = wlPick(), ready = store.get("wlReady") === m.id;
  $("#wlStatus").textContent = msg || (ready ? `${m.name} is downloaded and ready.` : `${m.name}: about ${wlSize(m.mb)} to download, ${m.gpu} of GPU memory.${weakDevice && m.id !== WL_MODELS[0].id ? " This device may struggle with it." : ""}`);
  $("#wlDelete").disabled = !store.get("wlReady"); $("#wlGet").textContent = ready ? "Re-download…" : "Download and Enable…";
}
const wlSelect = $("#wlModel"); wlSelect.innerHTML = WL_MODELS.map(m => `<option value="${m.id}">${esc(m.name)} · ${wlSize(m.mb)}</option>`).join("");
wlSelect.onchange = () => { store.set("wlModel", wlSelect.value); wlStatus(); };
$("#wlGet").onclick = async () => {
  const m = wlPick(), bad = await wlSupport(); if (bad) return wlStatus(bad);
  $("#wlConsentText").textContent = `${m.name} is about ${wlSize(m.mb)}. It downloads once from Hugging Face and is stored in this browser, and it runs on your GPU using about ${m.gpu} of memory. ` +
    (weakDevice ? (m.id === WL_MODELS[0].id ? "This looks like a phone, tablet or low-memory device, so stay on the smallest model. " : "Warning: this looks like a phone, tablet or low-memory device, and a model this large can make it slow or crash the browser. The smallest model is safer. ") : "") + "You can delete it here at any time.";
  const c = $("#wlConsent"); c.returnValue = ""; c.showModal(); await new Promise(r => c.addEventListener("close", r, {once: true}));
  if (c.returnValue !== "yes") return;
  const prog = $("#wlProg"); prog.hidden = false; prog.value = 0; $("#wlGet").disabled = true;
  try { await wlLoad(m, r => { prog.value = r.progress || 0; wlStatus(r.text || "Downloading…"); }); store.set("wlReady", m.id); wlStatus(); }
  catch (e) { wlStatus("Download failed: " + String(e?.message || e).slice(0, 140)); }
  prog.hidden = true; $("#wlGet").disabled = false; wlStatus(store.get("wlReady") === m.id ? undefined : $("#wlStatus").textContent);
};
$("#wlDelete").onclick = async () => {
  const id = store.get("wlReady"); if (!id) return;
  try { if (wlEngine) { await wlEngine.unload().catch(() => {}); wlEngine = null; wlEngineId = null; }
    const lib = await loadWl(); await lib.deleteModelAllInfoInCache(id); } catch {}
  try { for (const k of await caches.keys()) if (/webllm|mlc/i.test(k)) await caches.delete(k); } catch {}
  store.set("wlReady", null); wlStatus("Deleted."); setTimeout(() => wlStatus(), 1500);
};
$("#oaPreset").onchange = e => { if (e.target.value) $("#oaBase").value = e.target.value; };
dlg.addEventListener("change", e => { if (e.target.name === "engine") showPanes(e.target.value); });
const openSettings = () => {
  dlg.querySelector(`input[value="${engine}"]`).checked = true; showPanes(engine);
  $("#apiKey").value = store.get("anthropicKey") || ""; $("#claudeModel").value = claudeModel();
  const o = oaCfg(); $("#oaBase").value = o.base; $("#oaKey").value = o.key; $("#oaModel").value = o.model; $("#oaPreset").value = [...$("#oaPreset").options].some(x => x.value === o.base) ? o.base : "";
  wlSelect.value = wlPick().id; wlStatus(); mapSaved(); say("progRes", ""); dlg.showModal();
};
$("#settingsBtn").onclick = openSettings;
for (const d of [dlg, $("#welcome")]) d.addEventListener("click", e => { if (e.target === d) d.close(); }); // a click beside the sheet closes it
{ const b2 = $("#settingsBtn").cloneNode(true); b2.id = "settingsBtn2"; b2.onclick = openSettings; $(".searchrow").appendChild(b2); }
dlg.addEventListener("close", () => {
  const k = $("#apiKey").value.trim(); if (k !== (store.get("anthropicKey") || "")) { store.set("anthropicKey", k || null); anthropic = null; claudeMsgs = []; }
  store.set("claudeModel", $("#claudeModel").value);
  const o = oaCfg(), n = {base: $("#oaBase").value.trim(), key: $("#oaKey").value.trim(), model: $("#oaModel").value.trim()};
  if (JSON.stringify(o) !== JSON.stringify({base: n.base.replace(/\/+$/, ""), key: n.key, model: n.model})) oaMsgs = [];
  store.set("oaBase", n.base || null); store.set("oaKey", n.key || null); store.set("oaModel", n.model || null);
  const e = dlg.querySelector('input[name="engine"]:checked')?.value || "quick"; store.set("engineChoice", e); setEngine(e);
});

/* ---------- the map on this device: the overview by itself, all of it when asked ---------- */
const MB = {game: 18, day: 47, night: 40}, KEPT = "tiles-1"; // sizes of tiles/; the cache sw.js reads tiles from
const blocks = zmax => { const t = tileSet(); return Object.entries(TIDX?.blocks[t] || {}).flatMap(([z, bs]) => +z <= zmax ? bs.map(b => tileUrl(t, z + "/" + b)) : []); };
async function keepTiles(urls, onProgress) { // six at a time, skipping what is already here
  const c = await caches.open(KEPT), have = new Set((await c.keys()).map(q => q.url)), todo = urls.filter(u => !have.has(u)); let n = urls.length - todo.length;
  await Promise.all(Array.from({length: 6}, async () => { for (let u; (u = todo.pop());) { const q = await fetch(u); if (!q.ok) throw new Error(u + " " + q.status); await c.put(u, q); onProgress?.(++n / urls.length); } }));
}
async function keepOverview() { // enough to show every part of Leonida offline, if coarsely
  if (!navigator.serviceWorker?.controller || navigator.connection?.saveData) return;
  await keepTiles(blocks(2)).catch(() => {});
}
let saving = false;
async function mapSaved() { // the row in Settings: what is saved of the map being shown
  if (saving) return; const btn = $("#mapSave"), t = tileSet(), name = t === "game" ? "Game map" : `Atlas drawn map (${t})`;
  if (!("caches" in window) || !TIDX || ROOT) { btn.disabled = true; return say("mapRes", "This browser can’t save the map."); }
  const c = await caches.open(KEPT).catch(() => null), have = new Set(((await c?.keys()) || []).map(q => q.url)), all = blocks(9).every(u => have.has(u));
  btn.dataset.saved = all ? "1" : ""; btn.classList.toggle("danger", all); btn.textContent = all ? "Remove Saved Map" : "Save Whole Map for Offline Use";
  say("mapRes", all ? `The whole ${name} is on this device.` : `About ${MB[t]} MB for the ${name}. Without it, only the parts you have looked at are sharp offline.`);
}
$("#mapSave").onclick = async () => {
  if (saving) return; saving = true; const btn = $("#mapSave"); btn.disabled = true; let err = "";
  try {
    if (btn.dataset.saved) { const c = await caches.open(KEPT); await Promise.all(blocks(9).map(u => c.delete(u))); keepOverview(); }
    else { navigator.storage?.persist?.(); await keepTiles(blocks(9), p => { $("#mapRes").textContent = `Saving… ${Math.floor(100 * p)}%`; }); }
  } catch (e) { err = e?.name === "QuotaExceededError" ? "There isn’t enough space on this device." : "That stopped part way. Check your connection and tap Save again; it carries on from there."; }
  saving = false; btn.disabled = false; await mapSaved(); if (err) say("mapRes", err, false);
};

/* ---------- a copy of the progress: to keep, or to move to another browser ---------- */
$("#progSave").onclick = () => {
  const f = new File([JSON.stringify({app: "leonida-atlas", saved: new Date().toISOString(), found: [...FOUND], counts: COUNTS})], `leonida-atlas-progress-${new Date().toISOString().slice(0, 10)}.json`, {type: "application/json"});
  if (iosBrowser && navigator.canShare?.({files: [f]})) return navigator.share({files: [f]}).catch(() => {});
  const a = document.createElement("a"); a.href = URL.createObjectURL(f); a.download = f.name; a.click(); setTimeout(() => URL.revokeObjectURL(a.href), 60000);
};
$("#progLoad").onclick = () => $("#progFile").click();
$("#progFile").onchange = async e => { // adds to what is here; nothing already ticked is lost
  const f = e.target.files[0]; e.target.value = ""; if (!f) return;
  try {
    const j = JSON.parse(await f.text()), refs = j.found.filter(x => typeof x === "string"), before = FOUND.size;
    for (const [k, c] of Object.entries(Object(j.counts))) if (Number.isFinite(c?.v) && !(COUNTS[k]?.t > c.t)) COUNTS[k] = {v: Math.max(0, Math.round(c.v)), t: +c.t || 0};
    keep("counts", COUNTS); setFoundAll(refs, true); renderMiss();
    say("progRes", `Added ${(FOUND.size - before).toLocaleString()} ticks. You now have ${FOUND.size.toLocaleString()}.`, true);
  } catch { say("progRes", "That file isn’t a copy of Leonida Atlas progress.", false); }
};

/* ---------- key tests, welcome sheet, install hint ---------- */
function say(id, msg, ok) { const el = $("#" + id); el.textContent = msg; el.className = "secfoot testres" + (ok === true ? " ok" : ok === false ? " bad" : ""); }
const whyStatus = (who, st) => st === 401 || st === 403 ? `${who} rejected the key. Check that you copied all of it, with no spaces.` : st === 404 ? `${who} couldn't find that model or address. Check the model name and base URL.` : st === 429 ? `${who} is busy, or the account is out of credit.` : st === 400 ? `${who} didn't accept the request. The model name may be wrong.` : `${who} sent an error (${st}).`;
$("#claudeTest").onclick = async () => {
  const key = $("#apiKey").value.trim(); if (!key) return say("claudeRes", "Paste your Anthropic key above first.", false);
  say("claudeRes", "Testing…");
  try { const r = await fetch("https://api.anthropic.com/v1/messages", {method: "POST", headers: {"content-type": "application/json", "x-api-key": key, "anthropic-version": "2023-06-01", "anthropic-dangerous-direct-browser-access": "true"}, body: JSON.stringify({model: $("#claudeModel").value, max_tokens: 8, messages: [{role: "user", content: "Say ok"}]})});
    say("claudeRes", r.ok ? "Works. Claude is ready." : whyStatus("Anthropic", r.status), r.ok); }
  catch { say("claudeRes", "Couldn't reach Anthropic. Check your internet connection.", false); }
};
$("#oaTest").onclick = async () => {
  const base = $("#oaBase").value.trim().replace(/\/+$/, ""), key = $("#oaKey").value.trim(), model = $("#oaModel").value.trim();
  if (!base || !model) return say("oaRes", "Fill in the base URL and model name first (or pick a preset).", false);
  say("oaRes", "Testing…");
  try { const r = await fetch(base + "/chat/completions", {method: "POST", headers: {"content-type": "application/json", ...(key ? {authorization: "Bearer " + key} : {})}, body: JSON.stringify({model, max_tokens: 8, messages: [{role: "user", content: "Say ok"}]})});
    say("oaRes", r.ok ? "Works. The endpoint answered." : whyStatus("The server", r.status), r.ok); }
  catch { say("oaRes", /localhost|127\.0\.0\.1/.test(base) ? "Couldn't reach it. Is the server running? Ollama also needs OLLAMA_ORIGINS set to allow this site." : "Couldn't reach it. Check the address and your connection.", false); }
};
const welcome = $("#welcome");
welcome.addEventListener("close", () => store.set("welcomed", "1"));
$("#showWelcome").onclick = () => { dlg.close(); welcome.showModal(); };
const known = !!store.get("welcomed"); // installing is offered from the second visit: the first is for looking around
const iosBrowser = /iPhone|iPad|iPod/.test(navigator.userAgent) || (navigator.platform === "MacIntel" && navigator.maxTouchPoints > 1);
if (known && iosBrowser && !navigator.standalone && !matchMedia("(display-mode: standalone)").matches && store.get("installDismissed") !== "1") $("#installHint").hidden = false;
let installer = null;
addEventListener("beforeinstallprompt", e => { // Android: the same card, with a button that installs
  if (!matchMedia("(hover:none)").matches || store.get("installDismissed") === "1") return;
  e.preventDefault(); installer = e; const h = $("#installHint"); if (!h || !known) return; h.querySelector("span").textContent = "Atlas then opens full screen and works offline."; $("#installGo").hidden = h.hidden = false;
});
addEventListener("appinstalled", () => { store.set("installDismissed", "1"); $("#installHint")?.remove(); });
$("#installGo").onclick = () => installer?.prompt();
$("#installX").onclick = () => { $("#installHint").hidden = true; store.set("installDismissed", "1"); };

/* ---------- Cal, the postcards and the rest of the fun, with the fan art only ---------- */
art.then(p => p && import("./fun.js")).then(m => { fun = m?.start({art: ART, store, cards: CARDS, mapReady, palms: kept && known, pictures: kept ? mapReady : dataReady,
  go: async c => { if (narrow.matches && !side.matches) sheet("peek"); if (await dataReady) fitDistrict(c.show, {maxZoom: 10.3, duration: 1600}); }, // far enough out to read the lettering
  room: () => narrow.matches && !side.matches ? detent === "full" ? null : $("#panel").offsetHeight - sheetY(detent) : 0}); }).catch(e => console.warn(e)).then(() => $("#calsoon")?.remove()); // room: how much of the bottom of the map the sheet covers; null: all of it

/* ---------- boot: the map first, the places when they arrive ---------- */
mapReady.then(() => {
  $("#loading").classList.add("done"); setTimeout(() => $("#loading").hidden = true, 300);
  if (!D) progress(); if (!TIDX) notice("nTiles", "Couldn’t load the map pictures", "", "Try Again", () => location.reload());
  if (!store.get("welcomed")) welcome.showModal();
});
// tools/build_site.sh sends the places column by column, which compresses a quarter smaller; a repo checkout has them row by row
const rows = c => Array.isArray(c) ? c : Object.values(c)[0].map((_, i) => { const r = {}; for (const k in c) if (c[k][i] != null) r[k] = c[k][i]; return r; });
try {
  const drawings = n => mapReady.then(() => loadJSON(`${BASE}${n}.json`)).catch(() => null); // titles.json: the areas' lettering; pins.json: a pin for every kind of place
  const [rules, d, lettering, drawn, vec, rw, ms, ck] = await Promise.all([mapReady.then(() => import("./answers.js")), mapReady.then(() => data("locations", progress)), drawings("titles"), drawings("pins"), ...EXTRAS, art]);
  rules.load({places: {...d, locations: rows(d.locations), landmarks: rows(d.landmarks)}, works: rw, missables: ms, checklist: ck}, {FOUND, official, lineValue, roads: roadsSoon});
  SHARED(rules);

  const pt = (c, props) => ({type: "Feature", geometry: {type: "Point", coordinates: c}, properties: props});
  const mean = a => a.reduce((x, y) => x + y, 0) / a.length;
  const src = (id, data, extra = {}) => map.addSource(id, {type: "geojson", data, buffer: 64, tolerance: 0.3, ...extra});
  src("shields", FC(vec ? (vec.routes || []).map(r => pt(uv(r.u, r.v), {ref: r.ref})) : []));
  titles = lettering; pins = drawn; const boxes = new Map((titles?.titles || []).map(t => [t.name, t.box]));
  // the areas, each with its title: a postcard's lettering, or the drawn one. `cards`: the postcards that are here; null while they are on their way, when their areas have no title yet
  const areaNames = cards => FC(vec ? [...vec.regions.toSorted((a, b) => (b.name === AT_SEA) - (a.name === AT_SEA)).map(r => [r.name, uv(r.u, r.v)]), ...CARDS.filter(c => c.at).map(c => [c.name, ll(...c.at)])].map(([name, at]) => {
    const card = (cards || CARDS).find(c => c.name === name), b = card?.box || boxes.get(name), img = card ? cards && "card-" + card.id : b && "title-" + name;
    return pt(at, {name, ...(name === AT_SEA && {sea: 1}), ...(img && {img, off: [b[0] + b[2] / 2, b[1] + b[3] / 2]})}); }) : []);
  src("regions-pts", areaNames(PICS && titles ? null : []));
  areas = (vec?.regions || []).filter(r => boxes.has(r.name)).map(r => ({name: r.name, box: boxes.get(r.name), x: 32 * r.u - 16384, y: 16384 - 32 * r.v}));
  src("borders", FC(borders(D.sections).map(b => ({type: "Feature", geometry: {type: "LineString", coordinates: b.points.map(p => ll(p[0], p[1]))}, properties: {big: b.big}}))));
  // no name is on the map twice at once: a district called like its region waits until the region's name is gone, and a landmark called like its district leaves it the name. The open sea is named by its landmarks
  const land = D.sections.filter(s => s.county), regions = new Set([...vec?.regions || [], ...CARDS].map(r => norm(r.name))), districts = new Set(land.map(s => norm(s.name)));
  src("section-pts", FC(land.map(s => pt(ll(mean(s.points.map(p => p[0])), mean(s.points.map(p => p[1]))), {name: s.name, ...(regions.has(norm(s.name)) && {again: 1})}))));
  const uses = new Map(); for (const l of D.landmarks) uses.set(l.name, (uses.get(l.name) || 0) + 1);
  src("landmarks", FC(D.landmarks.filter(l => !districts.has(norm(l.name))).map(l => pt(ll(l.x, l.y), {name: l.name, rank: nameRank(l, uses.get(l.name)), wet: WET.test(l.name)}))));
  src("hl", FC()); src("route", FC()); src("ends", FC()); src("sel", FC()); src("result", FC());
  const all = [...LOC.values()].map(l => (l.cat ? l : Object.assign(l, {cat: undefined})));
  const dots = toFeatures(all); src("places", FC(dots), {generateId: true}); spots = dots.map(f => LOC.get(f.properties.refs.split(",")[0]));
  setShield(); if (titles) setTitles();
  addIcons(["landmarks", ...D.categories.map(c => c.slug)]);
  map.on("styleimagemissing", e => wantPic(e.id));
  for (const l of styleLayers()) if (l.id !== "bg" && l.id !== "base") map.addLayer(l);
  applyTheme();
  if (PICS) { gameIcons();
    if (titles) { const show = cards => map.getSource("regions-pts").setData(areaNames(cards)), late = setTimeout(show, 2500, []); cardTitles().then(cards => { clearTimeout(late); show(cards); }); } }

  map.on("zoom", () => dimUnder());
  for (const id of ["f-blips", "r-blips", "v-stickers"]) {
    map.on("mouseenter", id, () => map.getCanvas().style.cursor = "pointer");
    map.on("mouseleave", id, () => map.getCanvas().style.cursor = "");
  }
  map.on("click", e => {
    const b = [[e.point.x - 10, e.point.y - 10], [e.point.x + 10, e.point.y + 10]];
    const far = f => { const p = map.project(f.geometry.coordinates); return Math.hypot(p.x - e.point.x, p.y - e.point.y); };
    const f = map.queryRenderedFeatures(b, {layers: ["r-blips", "f-blips"]})[0] || map.queryRenderedFeatures(e.point, {layers: ["v-stickers"]}).sort((a, b) => far(a) - far(b))[0]; // a pin first; where stickers overlap, the nearest
    if (f) openPopup(f.properties.refs.split(","), f.geometry.coordinates);
  });

  buildFilterPanel(); buildHundred(); buildMissables(); foundChanged();
  window.atlas = {map, tool: runTool, engines: {get engine() { return engine; }}, ll, F, applyFilters, draw, searchAll, pick, get resultCount() { return resultCount; }, setTheme(t) { theme = t; applyTheme(); }, setStyle: setMapStyle};
  notice("nLoad", ""); booted(true);
  if (!$("#resultsview").hidden) $("#search").dispatchEvent(new Event("input")); // opened while loading
  const h = decodeURIComponent(location.hash.replace(/^#q=/, "")); if (location.hash.startsWith("#q=") && h) { $("#q").value = h.replace(/-/g, " "); ask(); }
} catch (e) {
  console.error(e); booted(false); gaveUp = true; document.querySelectorAll(".wait").forEach(p => p.textContent = "Couldn’t load this.");
  if (TIDX) mapReady.then(() => notice("nLoad", "Couldn’t load the places", "", "Try Again", () => location.reload())); else fatal("Couldn’t load Leonida. Check your connection, then try again.");
}
if ("serviceWorker" in navigator) {
  const sw = navigator.serviceWorker; let had = !!sw.controller, checked = Date.now();
  sw.addEventListener("controllerchange", () => { if (had) notice("nNew", "A new version is ready", "", "Reload", () => location.reload()); had = true; keepOverview(); });
  sw.register("sw.js").then(reg => document.addEventListener("visibilitychange", () => { // a Home Screen app is rarely reloaded: look for a new version when it comes back
    if (!document.hidden && Date.now() - checked > 36e5) { checked = Date.now(); reg.update().catch(() => {}); } })).catch(() => {});
  setTimeout(keepOverview, 3000);
}
