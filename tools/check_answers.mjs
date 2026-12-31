// Quick answers check: asks every question in tools/questions.json in the real web app (headless Chrome) and compares
// the answer and its pins with what data/ says. No dependencies; takes about ten seconds.
//   node tools/check_answers.mjs            failures only (exit code 1 if any)
//   node tools/check_answers.mjs -v         every answer;  -g typo  one group (-g '!typo'  all but that one);  -o out.json  save the answers
//   node tools/check_answers.mjs -a in.json check saved answers instead (the Mac app writes them: see apple/README.md)
// PORT and CDP_PORT choose the ports. The questions run in order in one conversation, as a player's would.
import {spawn} from "node:child_process";
import {createServer} from "node:http";
import {readFileSync, writeFileSync, existsSync, statSync, rmSync} from "node:fs";
import {join, extname, normalize} from "node:path";
const ROOT = join(import.meta.dirname, ".."), json = f => JSON.parse(readFileSync(join(ROOT, f)));
const arg = f => { const i = process.argv.indexOf(f); return i < 0 ? null : process.argv[i + 1] || true; };
const G = arg("-g"), wanted = g => !G || (G[0] === "!" ? g !== G.slice(1) : g === G), QS = json("tools/questions.json").filter(q => wanted(q.g));

/* ---------- what data/ says ---------- */
const norm = s => String(s || "").toLowerCase().replace(/[’']/g, "").replace(/[^a-z0-9]+/g, " ").trim();
const L = json("data/locations.json"), RW = json("data/roadworks.json").roadworks, MS = json("data/missables.json").missables, CK = json("data/checklist.json"), NR = json("data/missables.json").noReturn;
const LOC = new Map([...L.locations.map(l => ({...l, ref: "g:" + l.id})), ...RW.map(r => ({...r, ref: "g:roadworks-" + r.id, cat: "roadworks"})), ...L.landmarks.filter(l => norm(l.name)).map(l => ({...l, ref: "l:" + l.id, cat: "landmark"}))].map(l => [l.ref, l]));
const GROUP = Object.fromEntries(L.categories.map(c => [c.slug, c.group]));
for (const l of LOC.values()) if (l.cat === "bank" && /^ATM/.test(l.name)) l.cat = "bank-atm"; // the banks list holds 34 ATMs; a bank is a bank
const isCat = (l, c) => c[0] === "#" ? GROUP[l.cat] === c.slice(1) : l.cat === c;
const inside = (p, x, y) => p.reduce((c, [ax, ay], i) => { const [bx, by] = p.at(i - 1); return (ay > y) !== (by > y) && x < (bx - ax) * (y - ay) / (by - ay) + ax ? !c : c; }, false);
for (const l of LOC.values()) { const s = L.sections.find(s => norm(s.name) === norm(l.district)) || L.sections.find(s => inside(s.points, l.x, l.y)); l.where = [l.district, l.area, l.municipality, s?.name, s?.municipality, s?.county].map(norm).join("|"); } // by position when the district isn't one
const inArea = (l, a) => l.where.includes(norm(a));
const pick = spec => { const [cats, areas] = spec.split("@"), cs = cats.split("|").filter(Boolean), as = areas?.split("|");  // "loot|safe@Capri|Hamlet"
  return [...LOC.values()].filter(l => (cs.length ? cs.some(c => isCat(l, c)) : l.cat !== "landmark") && (!as || as.some(a => inArea(l, a)))); };
const fill = s => s.replace(/\{([^}]+)\}/g, (_, k) => { // {spec} a count from the data, {miss:1} missables in a chapter, {=list:story:3} missions in it, {=total:flamingos} and {=need:flamingos} from the checklist, {=before:Tourist Trap} what it locks, {=left:flamingo} not found yet
  const [what, id, nth] = k.split(":"), items = l => l.groups.reduce((n, g) => n + g.items.length, 0), list = CK.lists.find(l => l.id === id), line = CK.lines.find(l => l.id === id);
  const n = k === "*" ? LOC.size : k === "=cats" ? L.categories.length + 1 : k === "=districts" ? L.sections.length : what === "=list" ? nth ? list.groups[nth - 1].items.length : items(list) : what === "=total" ? line.total : what === "=need" ? line.target : k === "=lines" ? CK.lines.length : what === "=before" ? NR.find(n => n.mission.startsWith(id)).locks.length : what === "=left" ? pick(id).length - FOUND.filter(r => LOC.has(r)).length : k.startsWith("miss:") ? MS.filter(m => k === "miss:*" || m.chapter === +k.slice(5)).length : pick(k).length;
  return `(?<![\\d,.])${n < 1000 ? n : `(?:${n}|${n.toLocaleString("en")})`}(?![\\d]|,\\d)`; });
const middle = a => { const p = L.sections.filter(s => s.name === a || s.municipality === a).flatMap(s => s.points); return {x: p.reduce((t, v) => t + v[0], 0) / p.length, y: p.reduce((t, v) => t + v[1], 0) / p.length}; };
// a player who has found ten flamingos, handled one missable and studied 40 animals
const FOUND = [...pick("flamingo").slice(0, 10).map(l => l.ref), "m:macizo-cigars"], COUNTS = {animals: {v: 40, t: 1}};

const arr = v => v == null ? [] : [].concat(v), plain = s => String(s || "").replace(/\*\*/g, "").replace(/’/g, "'");
const IDK = /(don't|doesn't|do not|can't|cannot|couldn't|isn't|aren't) (know|have|find|cover|say|see|match|tell|on|in|here|any)|nothing (here|on|called|by)|only knows?|no (place|pin)/i;
const CLUMSY = [[/undefined|null|NaN|\[object/, "leaks code"], [/\(\s*\)|\s[.,;:](?!\d)|(?<!\.)\.\.(?!\.)|,\s*\.|\*\*\s*\*\*/, "broken punctuation"], [/(?<![\d,.])1 (places|matches|things|pins|missables|hospitals)\b/, "plural"], [/^[a-z]/, "no capital"], [/^\s*$/, "empty"]];
function faults(q, r) {
  const out = [], a = plain(r.a), pins = r.refs.map(x => LOC.get(x)).filter(Boolean), names = pins.map(l => l.name);
  const need = (ok, why) => { if (!ok) out.push(why); };
  for (const s of arr(q.say)) need(new RegExp(fill(s), "i").test(a), `should say /${s}/`);
  for (const s of arr(q.not)) need(!new RegExp(fill(s), "i").test(a), `should not say /${s}/`);
  for (const [re, why] of CLUMSY) need(!re.test(a), why);
  need(a.length < 1100, "too long");
  if (q.pins) { const want = new Set(pick(q.pins).map(l => l.ref)); need(want.size === r.refs.length && r.refs.every(x => want.has(x)), `pins ${r.refs.length}, should be the ${want.size} of ${q.pins}`); }
  if (q.in) need(pins.length && pins.every(l => q.in.some(c => isCat(l, c))), `pins should all be ${q.in} (${[...new Set(pins.map(l => l.cat))].slice(0, 4)})`);
  if (q.at) need(pins.length && pins.every(l => inArea(l, q.at)), `pins should all be in ${q.at}`);
  for (const h of arr(q.has)) need(names.some(n => new RegExp(`^(${h.replace(/[()]/g, "\\$&").replace(/\\\\/g, "\\")})$`).test(n) || n === h), `should pin ${h}`);
  if (q.max != null) need(pins.length <= q.max, `${pins.length} pins, at most ${q.max}`);
  if (q.min != null) need(pins.length >= q.min, `${pins.length} pins, at least ${q.min}`);
  if (q.n != null) { const n = typeof q.n === "string" ? pick(q.n).length : q.n; need(pins.length === n, `${pins.length} pins, should be ${n}`); }
  if (q.none ?? q.idk) need(!pins.length, `pins ${pins.length} things it shouldn't (${names[0]})`);
  if (q.idk) need(IDK.test(a), "should say it doesn't know");
  if (q.unfound) need(!r.refs.some(x => FOUND.includes(x)), "pins found things");
  if (q.top) { const by = {}; pick(q.top).forEach(l => by[l.district] = (by[l.district] || 0) + 1); const [d, n] = Object.entries(by).sort((x, y) => y[1] - x[1])[0]; need(a.includes(d) && a.includes(String(n)), `should name ${d} (${n})`); }
  if (q.km) { const m = a.match(/([\d.]+) (km|m)\b/), v = m ? m[1] / (m[2] === "m" ? 1000 : 1) : -1; need(v >= q.km[0] && v <= q.km[1], `distance ${m?.[0]}, should be ${q.km.join(" to ")} km`); }
  if (q.near) { // the first one named is inside the area, or one of the three closest to its middle
    const [cat, to] = q.near.split(">"), place = to[0] === "=", c = place ? [...LOC.values()].find(l => l.name === to.slice(1)) : middle(to), all = pick(cat);
    const good = all.filter(l => !place && inArea(l, to)).concat(all.map(l => [Math.hypot(l.x - c.x, l.y - c.y), l]).sort((x, y) => x[0] - y[0]).slice(0, 3).map(x => x[1])).map(l => plain(l.name));
    const text = a.replace(plain(place ? to.slice(1) : to) + ":", "·"), first = [...new Set(all.map(l => plain(l.name)))].map(n => [text.indexOf(n), n]).filter(x => x[0] >= 0).sort((x, y) => x[0] - y[0] || y[1].length - x[1].length)[0]?.[1];
    need(good.includes(first), `first names ${first}, should be ${[...new Set(good)].slice(0, 4).join(" / ")}`); need(pins.some(l => isCat(l, cat)), "nearest isn't pinned"); }
  return out;
}

/* ---------- the web app: a page for each part, side by side ---------- */
async function web(parts) {
  const PORT = +(process.env.PORT || 8791), CDP = process.env.CDP_PORT || 9351, TYPE = {".html": "text/html", ".js": "text/javascript", ".mjs": "text/javascript", ".css": "text/css", ".json": "application/json", ".webp": "image/webp", ".jpg": "image/jpeg", ".webmanifest": "application/manifest+json"};
  const srv = createServer((q, s) => { const f = join(ROOT, normalize(decodeURIComponent(new URL(q.url, "http://x").pathname)).replace(/\/$/, "/index.html"));
    if (!f.startsWith(ROOT) || !existsSync(f) || !statSync(f).isFile()) { s.writeHead(404); return s.end(); }
    s.writeHead(200, {"content-type": TYPE[extname(f)] || "application/octet-stream"}); s.end(q.method === "HEAD" ? undefined : readFileSync(f)); });
  await new Promise((r, no) => srv.on("error", no).listen(PORT, "127.0.0.1", r));
  const sleep = ms => new Promise(r => setTimeout(r, ms)), dir = `${process.env.TMPDIR || "/tmp"}/atlas-answers-${CDP}-${Date.now()}`;
  const chrome = spawn("/Applications/Google Chrome.app/Contents/MacOS/Google Chrome", ["--headless=new", `--remote-debugging-port=${CDP}`, `--user-data-dir=${dir}`, "--window-size=1200,800", "--use-angle=swiftshader", "--enable-unsafe-swiftshader", "--ignore-gpu-blocklist", "--disable-renderer-backgrounding", "--disable-backgrounding-occluded-windows", "about:blank"], {stdio: "ignore"});
  const errors = [], socks = [], end = () => { socks.forEach(w => w.close()); chrome.kill(); srv.close(); setTimeout(() => rmSync(dir, {recursive: true, force: true}), 300); };
  async function page(url, saved = {}) {
    const ws = new WebSocket(url); socks.push(ws); await new Promise(r => ws.onopen = r);
    let id = 0; const wait = new Map();
    ws.onmessage = e => { const m = JSON.parse(e.data); if (m.id) { wait.get(m.id)?.(m.result); wait.delete(m.id); }
      if (m.method === "Runtime.exceptionThrown") errors.push(m.params.exceptionDetails.exception?.description || m.params.exceptionDetails.text); };
    const cmd = (method, params = {}) => new Promise(r => { wait.set(++id, r); ws.send(JSON.stringify({id, method, params})); });
    const ev = async x => { const r = await cmd("Runtime.evaluate", {expression: x, awaitPromise: true, returnByValue: true}); if (r.exceptionDetails) throw new Error(r.exceptionDetails.exception?.description); return r.result.value; };
    await cmd("Runtime.enable"); await cmd("Page.enable"); await cmd("Emulation.setFocusEmulationEnabled", {enabled: true});
    await cmd("Page.addScriptToEvaluateOnNewDocument", {source: `localStorage.setItem("welcomed","1");localStorage.setItem("found",${JSON.stringify(JSON.stringify(FOUND))});localStorage.setItem("counts",${JSON.stringify(JSON.stringify(COUNTS))});${Object.entries(saved).map(([k, v]) => `localStorage.setItem("${k}",${JSON.stringify(v)});`).join("")}`});
    await cmd("Page.navigate", {url: `http://127.0.0.1:${PORT}/web/`});
    for (let i = 0; !(await ev(`!!window.atlas?.draw`)); i++) { if (i > 150) throw new Error("the app didn't start"); await sleep(100); }
    // note what each answer draws: "result" holds the pins
    await ev(`{const s = atlas.map.getSource("result"), set = s.setData.bind(s); window.drew = null; s.setData = d => { window.drew = d.features.flatMap(f => f.properties.refs ? f.properties.refs.split(",") : []); return set(d); }; atlas.map.fitBounds = atlas.map.flyTo = () => atlas.map;}`);
    return Object.assign(q => ev(`(async () => { window.drew = null; const t = document.getElementById("q"), t0 = performance.now(); t.value = ${JSON.stringify(q)}; document.getElementById("form").requestSubmit();
      const tick = new MessageChannel(); while (document.getElementById("send").disabled) await new Promise(r => { tick.port1.onmessage = r; tick.port2.postMessage(0); });
      return {a: [...document.querySelectorAll(".msg.bot")].pop()?.innerText || "", refs: window.drew || [], ms: Math.round(performance.now() - t0)}; })()`), {ev});
  }
  async function chip(url) { // the filters kept from last time: the chip on the map counts them on load, and again when the area changes
    const cats = L.categories.slice(0, 15).map(c => c.slug), n = d => pick(cats.join("|") + (d && "@" + d)).length.toLocaleString("en"), bad = [], {ev} = await page(url, {filters: JSON.stringify(cats)});
    for (const [d, want] of [["", n("")], ["Hamlet", `${n("Hamlet")} · Hamlet`]]) { if (d) await ev(`{const s = document.querySelector("[data-area]"); s.value = "${d}"; s.onchange({target: s});}`); const got = await ev(`document.querySelector("#pills .pill")?.innerText.replace(/\\s+/g, " ").trim()`); if (got !== `15 categories ${want}`) bad.push(`the filters chip says “${got}”, should be “15 categories ${want}”`); }
    return bad;
  }
  try {
    const api = p => fetch(`http://127.0.0.1:${CDP}/json${p}`).then(r => r.json()); let up; for (let i = 0; i < 80 && !up; i++) { await sleep(150); up = await api("/version").catch(() => null); }
    const top = new WebSocket(up.webSocketDebuggerUrl), got = new Map(); let n = 0; socks.push(top); await new Promise(r => top.onopen = r); top.onmessage = e => { const m = JSON.parse(e.data); got.get(m.id)?.(m.result); };
    const send = (method, params = {}) => new Promise(r => { got.set(++n, r); top.send(JSON.stringify({id: n, method, params})); });
    const ids = await Promise.all([...parts, "chip"].map(async () => (await send("Target.createTarget", {url: "about:blank", ...await send("Target.createBrowserContext")})).targetId)); // a window each: a tab behind another draws nothing
    const bad = chip(`ws://127.0.0.1:${CDP}/devtools/page/${ids.at(-1)}`), out = await Promise.all(parts.map(async (qs, i) => { const ask = await page(`ws://127.0.0.1:${CDP}/devtools/page/${ids[i]}`), rs = []; for (const q of qs) rs.push(await ask(q.q)); return rs; }));
    return {errors, bad: await bad, answers: new Map(parts.flatMap((qs, i) => qs.map((q, j) => [q, out[i][j]])))};
  } finally { end(); }
}

// every kind of place by its plain name, singular and plural
const flip = n => /[^s]s$/.test(n) ? n.replace(/ies$/, "y").replace(/(x|ch|sh)es$/, "$1").replace(/s$/, "") : /[^aeiou]y$/.test(n) ? n.replace(/y$/, "ies") : /(x|ch|sh|s)$/.test(n) ? n + "es" : n + "s";
if (wanted("names")) for (const c of [...L.categories, {slug: "roadworks", name: "Road works"}]) if (c.slug !== "other") for (const n of [c.name, flip(c.name)].map(n => n.toLowerCase())) {
  const k = c.name === "Landmark" ? "landmark|building:landmark" : c.slug === "treasure" ? "treasure|kenton" : c.slug; // the plain word means them all
  const asked = new Set(QS.map(q => q.q)); QS.push(...[{g: "names", q: n, pins: k}, {g: "names", q: "show all " + n, pins: k}, {g: "names", q: "how many " + n, pins: k, say: pick(k).length === 1 ? "\\bone\\b" : `{${k}}`}, {g: "names", q: `nearest ${n} to Vice Beach`, in: k.split("|"), max: 3, not: "to Vice Beach: Vice Beach( in| \\(|\\.)"}].filter(q => !asked.has(q.q)));
}

const t0 = Date.now(), saved = arg("-a") ? JSON.parse(readFileSync(arg("-a"))) : null, by = {}, log = [];
if (saved) QS.splice(0, QS.length, ...QS.filter(q => q.g !== "names" || saved.some(x => x.q === q.q))); // the Mac app is asked the written questions only
// the written questions are one conversation, so they stay together and in order; the plain names can be asked in any order
const names = QS.filter(q => q.g === "names"), third = Math.ceil(names.length / 3), parts = [QS.filter(q => q.g !== "names"), ...[0, 1, 2].map(i => names.slice(i * third, (i + 1) * third))].filter(p => p.length), app = saved ? null : await web(parts);
let good = 0;
for (const q of QS) {
  const r = saved ? saved.splice(saved.findIndex(r => r.q === q.q), 1)[0] || {a: "", refs: []} : app.answers.get(q), f = faults(q, r), g = by[q.g] ||= [0, 0];
  g[1]++; if (!f.length) { g[0]++; good++; }
  log.push({...r, q: q.q, faults: f});
  if (f.length || process.argv.includes("-v")) console.log(`${f.length ? "✗" : "✓"} [${q.g}] ${q.q}\n    ${plain(r.a).replace(/\n+/g, " / ").slice(0, 420)}  {${r.refs.length} pins}${f.length ? "\n    → " + f.join("; ") : ""}`);
}
for (const e of app?.bad || []) console.log("✗ [page]", e);
if (app) for (const e of app.errors) console.log("EXCEPTION", e);
if (arg("-o")) writeFileSync(arg("-o"), JSON.stringify(log, null, 1));
console.log(`\n${good} of ${QS.length} right (${Object.entries(by).map(([k, [a, b]]) => `${k} ${a}/${b}`).join(", ")}) in ${((Date.now() - t0) / 1000).toFixed(0)} s`);
process.exitCode = good === QS.length && !app?.errors.length && !app?.bad.length ? 0 : 1;
