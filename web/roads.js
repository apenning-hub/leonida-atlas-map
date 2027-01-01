// The quickest way by car over data/roads.json (from tools/build_roads.py): the same sums as Roads.swift, and tools/check_routes.mjs holds the two to one list of answers.
// A trip goes from piece of road to piece of road, not from point to point, so that turning costs time. Never the wrong way down a one-way road: the file has only what can be reached without.
const GROUP = [0, 0, 1, 1, 1, 2, 2, 3, 3, 3, 3], GAP = 10; // kinds as people say them: highway, main road, street, track
const ON_FOOT = 6, CELL = 200, MAIN = 4; // metres a second off the road
const HIGHWAY = 150; // metres further a street may be than a highway and still be where you get on and off: nobody climbs the barrier

/** Seconds lost from one piece of road to the next, d degrees to the left (or right, below 0). `top` is the biggest kind of road that meets there, `arms` how many pieces do. */
export function turn(from, to, d, top, arms) {
  const a = Math.abs(d), sharp = a <= 30 ? 0 : a <= 60 ? 2.5 : a <= 100 ? 5 : a <= 135 ? 6 : 8;
  if (arms < 3) return sharp;
  return sharp + (d > 60 && top <= MAIN ? 1.5 : 0) // a left turn crosses the other side
    + (from === 1 && to === 0 ? 1.5 : from > 1 && top > 1 && from > top ? 2 : 0) // joining a highway; giving way to a bigger road
    + (from < 7 && to >= 7 ? 3 : 0); // yards, alleys and car parks are for getting there, not for cutting through
}
const BACK = [60, 60, 60, 45, 45, 35, 30, 20, 15, 15, 15]; // turning round on the spot

export function network(f) {
  const n = f.points.length / 2, m = f.edges.length / 7, X = new Float64Array(n), Y = new Float64Array(n), S = [], first = new Int32Array(n + 1), arms = new Uint8Array(n), top = new Uint8Array(n).fill(99);
  const kind = new Uint8Array(m), one = new Uint8Array(m), under = new Uint8Array(m), secs = new Float64Array(m), long = new Float64Array(m), ends = new Int32Array(2 * m), out = new Int16Array(2 * m), into = new Int16Array(2 * m), fast = Math.max(...f.pace);
  for (let i = 0; i < n; i++) { X[i] = f.points[2 * i] / 10; Y[i] = f.points[2 * i + 1] / 10; }
  const cells = new Map(), cell = (x, y) => Math.floor(x / CELL) * 4096 + Math.floor(y / CELL);
  for (let e = 0, s = 0; e < m; e++) {
    const [a, b, way, cs, h, g, k] = f.edges.slice(7 * e, 7 * e + 7), p = [[X[a], Y[a]]]; let x = f.points[2 * a], y = f.points[2 * a + 1], l = 0;
    for (let i = 0; i < k; i++) { x += f.shape[s++]; y += f.shape[s++]; p.push([x / 10, y / 10]); }
    p.push([X[b], Y[b]]); S.push(p); kind[e] = way % 16; one[e] = way & 16; under[e] = way & 32; secs[e] = cs / 100;
    for (let i = 1; i < p.length; i++) { const [u, v] = [p[i - 1], p[i]]; l += Math.hypot(v[0] - u[0], v[1] - u[1]);
      for (let c = Math.floor(Math.min(u[0], v[0]) / CELL); c <= Math.floor(Math.max(u[0], v[0]) / CELL); c++) for (let r = Math.floor(Math.min(u[1], v[1]) / CELL); r <= Math.floor(Math.max(u[1], v[1]) / CELL); r++) { const q = c * 4096 + r; cells.has(q) ? cells.get(q).push(e, i) : cells.set(q, [e, i]); } }
    long[e] = l; ends[2 * e] = a; ends[2 * e + 1] = b; out[2 * e] = h; into[2 * e] = g; out[2 * e + 1] = (g + 180) % 360; into[2 * e + 1] = (h + 180) % 360; // 2e drives piece e from a to b, 2e + 1 back again
    for (const q of [a, b]) { arms[q]++; top[q] = Math.min(top[q], kind[e]); first[q + 1]++; }
  }
  for (let i = 1; i <= n; i++) first[i] += first[i - 1];
  const fill = first.slice(), next = new Int32Array(2 * m); for (let e = 0; e < m; e++) { next[fill[ends[2 * e]]++] = 2 * e; next[fill[ends[2 * e + 1]]++] = 2 * e + 1; }

  /** The place on the road to start or stop at: {e: the piece, t: how far along it, 0 to 1, d: metres from p, x, y, i: the stretch of it} */
  function nearest(p) {
    let best = null, score = Infinity; const c = Math.floor(p.x / CELL), r = Math.floor(p.y / CELL);
    for (let ring = 0; ring < 80 && (ring - 1) * CELL < score; ring++) for (let i = -ring; i <= ring; i++) for (let j = -ring; j <= ring; j += Math.abs(i) === ring ? 1 : 2 * ring || 1) {
      const at = cells.get((c + i) * 4096 + r + j); if (at) for (let k = 0; k < at.length; k += 2) {
        const e = at[k], u = S[e][at[k + 1] - 1], v = S[e][at[k + 1]], dx = v[0] - u[0], dy = v[1] - u[1], t = Math.max(0, Math.min(1, ((p.x - u[0]) * dx + (p.y - u[1]) * dy) / (dx * dx + dy * dy || 1)));
        if (kind[e] === GAP || under[e]) continue;
        const x = u[0] + dx * t, y = u[1] + dy * t, d = Math.hypot(x - p.x, y - p.y), s = d + (kind[e] < 2 && d > 8 ? HIGHWAY : 0);
        if (s < score) { score = s; best = {e, d, x, y, i: at[k + 1]}; } } }
    let l = 0; const q = S[best.e]; for (let i = 1; i < best.i; i++) l += Math.hypot(q[i][0] - q[i - 1][0], q[i][1] - q[i - 1][1]);
    best.t = Math.min(1, (l + Math.hypot(best.x - q[best.i - 1][0], best.y - q[best.i - 1][1])) / long[best.e]); return best;
  }
  const part = (u, t) => (u & 1 ? 1 - t : t) * secs[u >> 1]; // seconds from where drive u begins to the place t along its piece
  /** Seconds to the end of every drive, or until it reaches `goal`, and the drive before each. */
  function spread(from, goal) {
    const time = new Float64Array(2 * m).fill(Infinity), back = new Int32Array(2 * m).fill(-1), H = [], gx = goal?.x, gy = goal?.y, G = 2 * m, left = u => goal ? Math.hypot(X[ends[u ^ 1]] - gx, Y[ends[u ^ 1]] - gy) / fast : 0;
    let end = Infinity, last = -1, final = -1, seen = 0;
    const push = v => { let i = H.push(v) - 1; for (let p; i && H[p = (i - 1) >> 1][0] > v[0]; i = p) H[i] = H[p]; H[i] = v; };
    const pop = () => { const o = H[0], v = H.pop(); if (H.length) { let i = 0; for (let c; (c = 2 * i + 1) < H.length; i = c) { if (c + 1 < H.length && H[c + 1][0] < H[c][0]) c++; if (v[0] <= H[c][0]) break; H[i] = H[c]; } H[i] = v; } return o; };
    for (const u of one[from.e] ? [2 * from.e] : [2 * from.e, 2 * from.e + 1]) { time[u] = secs[from.e] - part(u, from.t); push([time[u] + left(u), u]);
      if (goal?.e === from.e && part(u, goal.t) >= part(u, from.t)) { const s = part(u, goal.t) - part(u, from.t); if (s < end) { end = s; last = -2 - u; push([s, G]); } } }
    while (H.length) { const [f0, u] = pop(); if (u === G) break; if (f0 > time[u] + left(u) + 1e-9) continue; seen++;
      const v = ends[u ^ 1], a = kind[u >> 1];
      for (let i = first[v]; i < first[v + 1]; i++) { const w = next[i], e = w >> 1; if (w & 1 && one[e]) continue;
        const go = time[u] + (w === (u ^ 1) ? arms[v] < 2 ? Math.min(12, BACK[a]) : BACK[a] : turn(a, kind[e], (out[w] - into[u] + 540) % 360 - 180, top[v], arms[v]));
        if (goal && e === goal.e && go + part(w, goal.t) < end) { end = go + part(w, goal.t); last = u; final = w; push([end, G]); }
        if (go + secs[e] < time[w]) { time[w] = go + secs[e]; back[w] = u; push([time[w] + left(w), w]); } } }
    return {time, back, end, last, final, seen};
  }
  /** Seconds from a place on the road to another, after spread(from). */
  const until = (from, time, to) => { let s = Infinity; for (const u of one[to.e] ? [2 * to.e] : [2 * to.e, 2 * to.e + 1]) { const d = time[u] - secs[to.e] + part(u, to.t); if (to.e !== from.e || d >= 0) s = Math.min(s, d); } return s < Infinity ? s : spread(from, to).end; };
  const signs = f.shields.map(q => { const big = q.ref.startsWith("I-"); return {...q, on: kindsNear(q, k => big ? k < 2 : k > 1 && k <= MAIN)}; });
  function kindsNear(q, ok) { const on = new Set(); for (let i = -1; i < 2; i++) for (let j = -1; j < 2; j++) { const at = cells.get((Math.floor(q.x / CELL) + i) * 4096 + Math.floor(q.y / CELL) + j) || [];
    for (let k = 0; k < at.length; k += 2) { const e = at[k], u = S[e][at[k + 1] - 1], v = S[e][at[k + 1]], dx = v[0] - u[0], dy = v[1] - u[1], t = Math.max(0, Math.min(1, ((q.x - u[0]) * dx + (q.y - u[1]) * dy) / (dx * dx + dy * dy || 1))); if (ok(kind[e]) && Math.hypot(u[0] + dx * t - q.x, u[1] + dy * t - q.y) < 130) on.add(e); } } return on; }
  return {
    signs: f.shields, nearest, kind, one, ends, secs,
    trip(a, b) {
      const s = nearest(a), t = nearest(b), r = spread(s, t); if (r.end === Infinity) return null;
      const drives = []; if (r.last < -1) drives.push(-2 - r.last); else { drives.push(r.final); for (let u = r.last; u >= 0; u = r.back[u]) drives.push(u); drives.reverse(); }
      const path = [[s.x, s.y]], kinds = [0, 0, 0, 0], via = []; let m = 0;
      drives.forEach((u, k) => { const e = u >> 1, p = S[e], back = u & 1, lo = k ? back ? p.length - 1 : 0 : back ? s.i - 1 : s.i, hi = k < drives.length - 1 ? back ? 0 : p.length - 1 : back ? t.i : t.i - 1; let l = 0;
        const to = q => { const o = path.at(-1), d = Math.hypot(q[0] - o[0], q[1] - o[1]); l += d; if (d > .05) path.push(q); };
        if (back) for (let i = lo; i >= hi; i--) to(p[i]); else for (let i = lo; i <= hi; i++) to(p[i]);
        if (k === drives.length - 1) to([t.x, t.y]);
        m += l; kinds[GROUP[kind[e]]] += l; for (const q of signs) if (k && k < drives.length - 1 && q.on.has(e) && !via.includes(q.ref)) via.push(q.ref); });
      // an area (r: how far its middle reaches) is no address: the line starts at its edge and ends once it is in. The sums are to the middle
      const within = (p, v) => Math.hypot(v[0] - p.x, v[1] - p.y) < (p.r || 0); let on = path; let i = 0, j = on.length; while (j - i > 2 && within(b, on[j - 2])) j--; while (j - i > 2 && within(a, on[i + 1])) i++; on = on.slice(i, j);
      return {m: m + s.d + t.d, s: r.end + (s.d + t.d) / ON_FOOT, off: s.d, gap: t.d, via, kinds, drives, seen: r.seen, path: [...a.r == null ? [[a.x, a.y]] : [], ...on, ...b.r != null && t.d < 400 ? [] : [[b.x, b.y]]]};
    },
    times(p, all) { const s = nearest(p), {time} = spread(s); return all.map(q => { const t = nearest(q); return until(s, time, t) + (s.d + t.d) / ON_FOOT; }); }
  };
}
