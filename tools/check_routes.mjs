#!/usr/bin/env node
// Several hundred drives, checked for sense and against tools/routes.json, which the Apple app's tests use too (RoadsTests): both must give the same minutes and kilometres.
//   node tools/check_routes.mjs            check        --write   keep today's answers as the right ones        --worst 30   list the oddest drives
import {readFileSync, writeFileSync} from "node:fs";
import {fileURLToPath} from "node:url";
import {network} from "../web/roads.js";
const at = p => fileURLToPath(new URL("../" + p, import.meta.url)), read = p => JSON.parse(readFileSync(at(p), "utf8")), args = process.argv.slice(2);
const f = read("data/roads.json"), N = network(f), L = read("data/locations.json"), all = [...L.locations, ...L.landmarks].filter(p => Number.isFinite(p.x)), crow = (a, b) => Math.hypot(a.x - b.x, a.y - b.y);
let seed = 20270101; const roll = n => (seed = seed * 48271 % 2147483647) % n, one = l => l[roll(l.length)], trips = [], add = (g, a, b) => a && b && crow(a, b) > 30 && trips.push({g, a: [Math.round(a.x), Math.round(a.y)], b: [Math.round(b.x), Math.round(b.y)]});
const named = r => all.filter(p => r.test(p.name || ""));
for (let i = 0; i < 120; i++) { const a = one(all), near = all.filter(p => crow(a, p) > 100 && crow(a, p) < 900); add("short", a, one(near)); }
for (let i = 0; i < 150; i++) add("any", one(all), one(all));
for (let n = 0; n < 80;) { const a = one(all), b = one(all); if (crow(a, b) > 7000) { add("across", a, b); n++; } }
for (const p of named(/\bairport\b|airfield/i).slice(0, 15)) { add("airport", p, one(all)); add("airport", one(all), p); }
for (const p of named(/\b(island|isle|key|keys)\b/i).slice(0, 30)) { add("island", one(all), p); add("island", p, one(all)); }
// every interchange: for each group of ramps, a drive over it each way between streets on either side
const mid = e => ({x: (f.points[2 * f.edges[7 * e]] + f.points[2 * f.edges[7 * e + 1]]) / 20, y: (f.points[2 * f.edges[7 * e] + 1] + f.points[2 * f.edges[7 * e + 1] + 1]) / 20}), hubs = [];
for (let e = 0; e < f.edges.length / 7; e++) if (N.kind[e] === 1 && !hubs.some(h => crow(h, mid(e)) < 400)) hubs.push(mid(e));
for (const h of hubs) for (const k of [0, 1]) { const u = k * Math.PI / 2 + .4, a = {x: h.x + 1500 * Math.cos(u), y: h.y + 1500 * Math.sin(u)}, b = {x: h.x - 1500 * Math.cos(u), y: h.y - 1500 * Math.sin(u)}, [p, q] = [a, b].map(z => { const s = N.nearest(z); return {x: s.x, y: s.y}; }); add("interchange", p, q); add("interchange", q, p); }

const P = ([x, y]) => ({x, y}), bad = [], rows = trips.map(t => {
  const a = P(t.a), b = P(t.b), r = N.trip(a, b), say = w => bad.push(`${t.g} ${t.a} -> ${t.b}: ${w}`); if (!r) { say("no route"); return {...t, r}; }
  r.drives.forEach((u, i) => { const v = r.drives[i - 1]; if (u & 1 && N.one[u >> 1]) say("the wrong way down a one-way road"); if (i && N.ends[v ^ 1] !== N.ends[u]) say("jumps"); if (i && v === (u ^ 1)) t.turns = (t.turns || 0) + 1; });
  let off = 0, hop = 0; r.drives.forEach((u, i) => { const k = N.kind[u >> 1], was = i && N.kind[r.drives[i - 1] >> 1]; if (i && was === 0 && k === 1) off = i; if (off && k === 0 && i > off && r.drives.slice(off, i).every(d => N.kind[d >> 1] === 1)) { const q = r.drives.slice(off, i).reduce((s, d) => s + N.secs[d >> 1], 0); if (q < 12) hop++; off = 0; } });
  const line = crow(a, b), v = (r.m - r.off - r.gap) / Math.max(1, r.s - (r.off + r.gap) / 6);
  if (v > 40.1) say(`${v.toFixed(1)} m/s`); if (r.m < line - 1) say("shorter than a straight line");
  return {...t, r, line, odd: (r.m - r.off - r.gap) / Math.max(line, 250), hop};
});
const sum = k => rows.reduce((s, t) => s + k(t), 0), group = g => rows.filter(t => t.g === g && t.r), km = rows.reduce((s, t) => s.map((x, i) => x + (t.r?.kinds[i] || 0)), [0, 0, 0, 0]);
for (const g of new Set(rows.map(t => t.g))) { const l = group(g), sorted = l.map(t => t.odd).sort((x, y) => x - y); console.log(`${g.padEnd(12)} ${String(l.length).padStart(4)} drives, highway ${Math.round(100 * l.reduce((s, t) => s + t.r.kinds[0], 0) / l.reduce((s, t) => s + t.r.m, 0))}%, ${(l.reduce((s, t) => s + t.r.m, 0) / l.reduce((s, t) => s + t.r.s, 0)).toFixed(1)} m/s, way round ${sorted[l.length >> 1].toFixed(2)} times the straight line, at most ${sorted.at(-1).toFixed(1)}`); }
console.log(`turning back on the road: ${sum(t => t.turns || 0)} in ${rows.length} drives`);
const w = args.indexOf("--worst"); if (w >= 0) for (const t of rows.filter(t => t.r).sort((x, y) => y.odd + 5 * (y.turns || 0) - x.odd - 5 * (x.turns || 0)).slice(0, +args[w + 1] || 30)) console.log(JSON.stringify({g: t.g, a: t.a, b: t.b, odd: +t.odd.toFixed(1), turns: t.turns || 0, m: Math.round(t.r.m), line: Math.round(t.line)}));
const now = rows.map(t => ({g: t.g, a: t.a, b: t.b, s: t.r && +t.r.s.toFixed(1), m: t.r && Math.round(t.r.m), h: t.r && Math.round(t.r.kinds[0])}));
if (args.includes("--write")) writeFileSync(at("tools/routes.json"), "[" + now.map(r => JSON.stringify(r)).join(",\n") + "]\n");
else { const was = read("tools/routes.json"); if (was.length !== now.length) bad.push("another list of drives: run with --write"); else now.forEach((r, i) => { const o = was[i]; if (Math.abs(r.s - o.s) > .2 || Math.abs(r.m - o.m) > 2 || String(r.a) !== String(o.a)) bad.push(`${r.g} ${r.a} -> ${r.b}: ${r.s} s, ${r.m} m; was ${o.s} s, ${o.m} m`); }); }
console.log(bad.length ? `${bad.length} wrong\n${bad.slice(0, 20).join("\n")}` : `${rows.length} of ${rows.length} drives right`); process.exitCode = bad.length ? 1 : 0;
