#!/usr/bin/env python3
"""The route network for the app, data/roads.json, from the roads the map is drawn with (data/map.json).
Lines that share a point are joined there, and where a street stops within 25 m of a road: a bridge or an underpass is no junction. A piece that touches nothing is tied to the nearest
street within 45 m. "edges" is a flat list of (from, to, kind): kind 0-3 is a highway, main road, street or track; 4 more means one-way, from -> to.
Route shields are kept from the file as it was. Usage: python3 tools/build_roads.py"""
import collections, json, math
from pathlib import Path
DATA = Path(__file__).resolve().parent.parent / "data"
KINDS = ["highway", "main", "street", "minor"]
CLASS = {"motorway": 0, "motorway_link": 0, "trunk": 1, "primary": 1, "secondary": 1, "tertiary": 2, "residential": 2, "service": 3, "track": 3}
FAR, TOL, TIE, ON = 100, 1., 45, 25

def simplify(p, tol):
    keep, todo = {0, len(p) - 1}, [(0, len(p) - 1)]
    while todo:
        i, j = todo.pop(); (ax, ay), (bx, by) = p[i], p[j]; dx, dy = bx - ax, by - ay; n = math.hypot(dx, dy); k, far = 0, tol
        for m in range(i + 1, j):
            x, y = p[m]; d = abs(dx * (y - ay) - dy * (x - ax)) / n if n else math.hypot(x - ax, y - ay)
            if d > far: k, far = m, d
        if k: keep.add(k); todo += [(i, k), (k, j)]
    return [p[i] for i in sorted(keep)]

m = json.loads((DATA / "map.json").read_text()); old = json.loads((DATA / "roads.json").read_text())
key = lambda q: (round(q[0], 2), round(q[1], 2))
lines = []
for c, k in CLASS.items():
    one = set(m["oneway"].get(c, []))
    for i, a in enumerate(m["roads"].get(c, [])):
        p = [key((32 * u - 16384, 16384 - 32 * v)) for u, v in zip(a[::2], a[1::2])]
        if len(p) > 1: lines.append((k, i in one, p))
use = collections.Counter(q for _, _, p in lines for q in set(p))
ids, pts, edges, kind_at = {}, [], {}, []
def node(q, k):
    if q not in ids: ids[q] = len(pts); pts.append(q); kind_at.append(k)
    kind_at[ids[q]] = max(kind_at[ids[q]], k); return ids[q]
for k, one, p in lines:
    cut = [0] + [i for i in range(1, len(p) - 1) if use[p[i]] > 1] + [len(p) - 1]
    for i, j in zip(cut, cut[1:]):
        q = simplify(p[i:j + 1], TOL)
        for a, b in zip(q, q[1:]):                    # a point at least every 100 m, so a trip can start near anywhere on the road
            n = max(1, math.ceil(math.dist(a, b) / FAR)); s = [a] + [key((a[0] + (b[0] - a[0]) * t / n, a[1] + (b[1] - a[1]) * t / n)) for t in range(1, n)] + [b]
            for x, y in zip(s, s[1:]):
                x, y = node(x, k), node(y, k)
                if x == y: continue
                if edges.get((y, x), 9) < 4: continue  # already there both ways
                if (y, x) in edges and one: edges[y, x] = k; continue
                edges[x, y] = k + 4 * one

# a street that stops at the edge of another road: you just drive on (the map draws no junction there, a trip may use it)
deg = collections.Counter(n for e in edges for n in e); segs = collections.defaultdict(set); ons = 0
def cells(e): (ax, ay), (bx, by) = pts[e[0]], pts[e[1]]; return {(i, j) for i in range(int(min(ax, bx) // 50), int(max(ax, bx) // 50) + 1) for j in range(int(min(ay, by) // 50), int(max(ay, by) // 50) + 1)}
for e in edges:
    for c in cells(e): segs[c].add(e)
for n in [n for n, d in deg.items() if d == 1 and kind_at[n] > 0]:
    x, y = pts[n]; best = (ON, None, None)
    for e in {e for i in (-1, 0, 1) for j in (-1, 0, 1) for e in segs[int(x // 50) + i, int(y // 50) + j]}:
        if n in e: continue
        (ax, ay), (bx, by) = pts[e[0]], pts[e[1]]; dx, dy = bx - ax, by - ay; t = max(0, min(1, ((x - ax) * dx + (y - ay) * dy) / (dx * dx + dy * dy))); q = (ax + dx * t, ay + dy * t); d = math.dist(q, pts[n])
        if d < best[0]: best = (d, e, q)
    d, e, q = best
    if not e or any(n in f and set(f) & set(e) for f in ((n, e[0]), (n, e[1]), (e[0], n), (e[1], n)) if f in edges): continue
    k = edges[e]; m_ = min(e, key=lambda v: math.dist(pts[v], q))
    if math.dist(pts[m_], q) > 3:
        m_ = node(key(q), k % 4); del edges[e]
        for c in cells(e): segs[c].discard(e)
        for f in ((e[0], m_), (m_, e[1])):
            edges[f] = k
            for c in cells(f): segs[c].add(f)
    if m_ != n: edges[n, m_] = 2; ons += 1
print(f"{ons} street ends lead onto the road they stop at")
root = list(range(len(pts)))
def find(x):
    while root[x] != x: root[x] = root[root[x]]; x = root[x]
    return x
for a, b in edges: root[find(a)] = find(b)
L = lambda a, b: math.dist(pts[a], pts[b])
def sizes():
    c = collections.Counter()
    for a, b in edges: c[find(a)] += L(a, b) / 1000
    return c
km = sizes(); whole = sum(km.values()); print(f"{len(lines)} lines, {len(pts)} points, {len(edges)} edges, {whole:.0f} km; joined to the main network as drawn: {max(km.values()) / whole:.1%}")
grid = collections.defaultdict(list)
for i, (x, y) in enumerate(pts):
    if kind_at[i] > 0: grid[int(x // TIE), int(y // TIE)].append(i)          # never tied to a highway
near = []
for i, (x, y) in enumerate(pts):
    if kind_at[i] == 0: continue
    g = find(i); X, Y = int(x // TIE), int(y // TIE)
    for u in (X - 1, X, X + 1):
        for v in (Y - 1, Y, Y + 1): near += [(L(i, j), i, j) for j in grid[u, v] if j > i and find(j) != g and L(i, j) <= TIE]
ties = 0
for d, i, j in sorted(near):
    if find(i) != find(j): root[find(i)] = find(j); edges[i, j] = 2; ties += 1
km = sizes(); print(f"{ties} ties; main network now {max(km.values()) / whole:.1%} of {len(km)} pieces")
json.dump({"credit": "Roads from Open GTA 6 Map (fbritoferreira), CC BY 4.0, re-traced on the in-game map (data/map.json). Game coordinates, metres.", "kinds": KINDS,
    "points": [round(c) for p in pts for c in p], "edges": [x for (a, b), k in edges.items() for x in (a, b, k)], "shields": old["shields"]}, (DATA / "roads.json").open("w"), separators=(",", ":"))
