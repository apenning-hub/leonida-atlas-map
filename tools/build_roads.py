#!/usr/bin/env python3
"""The route network for the apps, data/roads.json, from the roads the map is drawn with (data/map.json).
Lines that share a point are joined there: a bridge or an underpass is no junction. A street that stops at the edge of another road leads onto it when the two surfaces touch, and a piece
that touches nothing is tied to the nearest street within 45 m, at walking pace; neither is ever done to a highway or a ramp. What can't be driven to and away from again without going the
wrong way down a one-way road is left out, so every trip has a legal route.
  points  x, y of each junction or end, in tenths of a metre
  edges   7 numbers each: from, to, kind (16 more when one-way, from -> to; 32 more in a tunnel, where no trip starts or stops), hundredths of a second, heading it leaves `from` with, heading it reaches `to` with (degrees, 0 east, 90 north),
          how many points it has in between
  shape   those points, as steps from the one before
Seconds allow for bends. What a turn costs is in web/roads.js and Roads.swift. Route shields are kept from the file as it was. Usage: python3 tools/build_roads.py"""
import collections, json, math
from pathlib import Path
DATA = Path(__file__).resolve().parent.parent / "data"
KINDS = ["motorway", "ramp", "trunk", "primary", "secondary", "tertiary", "street", "service", "aisle", "track", "gap"]
# metres a second on each when it's straight. The game's own road data has 30 on a highway, 26.8 on a road in between and 17-18 on streets (a small sample: x3GPS notes), and players go well
# over that where the road is clear. Set so that the far south to the far north takes about 12 minutes: timed at 10:53 flat out in an ordinary car (Kotaku), 8:00 in a fast one (Journal du
# Geek). The split between the smaller roads is estimated
PACE = [40, 25, 33, 27, 24, 21, 18, 8, 5, 12, 5]
CLASS = {"motorway": 0, "motorway_link": 1, "trunk": 2, "primary": 3, "secondary": 4, "tertiary": 5, "residential": 6, "service": 7, "track": 9}
GAP, TOL, TIE = 10, .7, 45
GRIP, SPEED_UP, BRAKE = 8, 4, 8     # metres a second squared: round a bend, pulling away, slowing down
WINDOW = 24                         # a bend is measured over this many metres, so that a wobble in the line is none

def simplify(p, tol):
    keep, todo = {0, len(p) - 1}, [(0, len(p) - 1)]
    while todo:
        i, j = todo.pop(); (ax, ay), (bx, by) = p[i], p[j]; dx, dy = bx - ax, by - ay; n = math.hypot(dx, dy); k, far = 0, tol
        for m in range(i + 1, j):
            x, y = p[m]; d = abs(dx * (y - ay) - dy * (x - ax)) / n if n else math.hypot(x - ax, y - ay)
            if d > far: k, far = m, d
        if k: keep.add(k); todo += [(i, k), (k, j)]
    return [p[i] for i in sorted(keep)]
length = lambda p: sum(map(math.dist, p, p[1:]))
def along(p, step):
    """points every `step` metres or so, the ends too"""
    whole = length(p); n = max(1, round(whole / step)); out, i, gone = [p[0]], 0, 0.
    for t in range(1, n):
        want = whole * t / n
        while i < len(p) - 2 and gone + math.dist(p[i], p[i + 1]) < want: gone += math.dist(p[i], p[i + 1]); i += 1
        d = math.dist(p[i], p[i + 1]); f = (want - gone) / d if d else 0; out.append((p[i][0] + (p[i + 1][0] - p[i][0]) * f, p[i][1] + (p[i + 1][1] - p[i][1]) * f))
    return out + [p[-1]]
def seconds(p, kind):
    """time along a line: no faster round a bend than the tyres hold, with room to brake before it and pull away after"""
    q = along(p, 6); top = PACE[kind]; v = [top] * len(q); w = max(1, round(WINDOW / 2 / 6)); step = length(p) / (len(q) - 1)
    for i in range(1, len(q) - 1):
        a, b = q[max(0, i - w)], q[min(len(q) - 1, i + w)]; c = q[i]; u, t = math.atan2(c[1] - a[1], c[0] - a[0]), math.atan2(b[1] - c[1], b[0] - c[0])
        turn = abs((t - u + math.pi) % (2 * math.pi) - math.pi); r = (math.dist(a, c) + math.dist(c, b)) / 2 / turn if turn > .05 else 1e9
        v[i] = max(4, min(top, math.sqrt(GRIP * r)))
    for i in range(1, len(q)): v[i] = min(v[i], math.sqrt(v[i - 1] ** 2 + 2 * SPEED_UP * step))
    for i in range(len(q) - 2, -1, -1): v[i] = min(v[i], math.sqrt(v[i + 1] ** 2 + 2 * BRAKE * step))
    return sum(2 * step / (a + b) for a, b in zip(v, v[1:]))
def heading(a, b): return round(math.degrees(math.atan2(b[1] - a[1], b[0] - a[0]))) % 360
def ahead(p, far=15):
    """the point `far` metres along a line"""
    for a, b in zip(p, p[1:]):
        d = math.dist(a, b)
        if d >= far: return (a[0] + (b[0] - a[0]) * far / d, a[1] + (b[1] - a[1]) * far / d)
        far -= d
    return p[-1]

m = json.loads((DATA / "map.json").read_text()); old = json.loads((DATA / "roads.json").read_text())
key = lambda q: (round(q[0], 2), round(q[1], 2))
lines = []                      # kind, 16 if one-way and 32 if in a tunnel, half its width, points
for c, k in CLASS.items():
    one = set(m["oneway"].get(c, [])); under = set(m["tunnel"].get(c, [])); what = m["kind"].get(c, {})
    for i, a in enumerate(m["roads"].get(c, [])):
        p = [key((32 * u - 16384, 16384 - 32 * v)) for u, v in zip(a[::2], a[1::2])]; p = [q for j, q in enumerate(p) if not j or q != p[j - 1]]
        w = what.get(str(i))
        if len(p) > 1: lines.append([8 if w in ("parking_aisle", "driveway") else k, 16 * (i in one or w == "roundabout") + 32 * (i in under), (m["widths"][c][i] or 7) / 2, p])
km = sum(length(l[3]) for l in lines) / 1000

# a street that stops at the edge of another road: you just drive on (the map draws no junction there, a trip may use it)
use = collections.Counter(q for l in lines for q in set(l[3])); segs = collections.defaultdict(list); add = collections.defaultdict(dict); ends = []; no = 0
for n, l in enumerate(lines):
    for i, (a, b) in enumerate(zip(l[3], l[3][1:])):
        for x in range(int(min(a[0], b[0]) // 50), int(max(a[0], b[0]) // 50) + 1):
            for y in range(int(min(a[1], b[1]) // 50), int(max(a[1], b[1]) // 50) + 1): segs[x, y].append((n, i))
for n, (k, one, half, p) in enumerate(lines):
    if k < 2: continue
    for q, r in ((p[0], ahead(p, 8)), (p[-1], ahead(p[::-1], 8))):
        if use[q] > 1: continue
        best = (1e9,)
        for c in {(int(q[0] // 50) + u, int(q[1] // 50) + v) for u in (-1, 0, 1) for v in (-1, 0, 1)}:
            for o, i in segs[c]:
                if o == n: continue
                a, b = lines[o][3][i:i + 2]; dx, dy = b[0] - a[0], b[1] - a[1]; t = max(0, min(1, ((q[0] - a[0]) * dx + (q[1] - a[1]) * dy) / (dx * dx + dy * dy))); z = (a[0] + dx * t, a[1] + dy * t); d = math.dist(z, q)
                if d < best[0]: best = (d, o, i, t, z)
        if len(best) < 2: continue
        d, o, i, t, z = best
        if d > half + lines[o][2] + 1.5 or d > GAP: continue
        if lines[o][0] < 2: no += 1; continue        # a highway passes over, under or behind a barrier
        if d > 2 and (q[0] - r[0]) * (z[0] - q[0]) + (q[1] - r[1]) * (z[1] - q[1]) < 0: continue    # it would have to double back
        a, b = lines[o][3][i:i + 2]; z = a if math.dist(z, a) < 2 else b if math.dist(z, b) < 2 else key(z)
        if z not in (a, b): add[o].setdefault(i, []).append((t, z))
        if z != q: ends.append((k, 0, half, [q, z]))
for o, at in add.items():
    p = lines[o][3]; lines[o][3] = [q for i, a in enumerate(p) for q in [a] + [z for _, z in sorted(at.get(i, []))]]
print(f"{len(ends)} street ends lead onto the road they stop at; {no} stop at a highway and stay dead ends")
lines = [list(l) for l in lines] + [list(l) for l in ends]

def split(lines):
    """pieces from junction to junction; through a point where only two alike meet, it's one piece"""
    use = collections.Counter(q for l in lines for q in l[3]); out = []
    for k, way, _, p in lines:
        cut = [0] + [i for i in range(1, len(p) - 1) if use[p[i]] > 1] + [len(p) - 1]
        out += [(k, way, p[i:j + 1]) for i, j in zip(cut, cut[1:])]
    at = collections.defaultdict(list); gone = set()
    for n, e in enumerate(out): at[e[2][0]].append(n); at[e[2][-1]].append(n)
    for q, ns in at.items():
        if len(ns) != 2 or ns[0] == ns[1]: continue
        a, b = out[ns[0]], out[ns[1]]
        if a[:2] != b[:2]: continue
        pa, pb = a[2], b[2]
        if a[1] & 16:
            if pb[-1] == q and pa[0] == q: ns = ns[::-1]; pa, pb = pb, pa
            if pa[-1] != q or pb[0] != q: continue
        else:
            if pa[-1] != q: pa = pa[::-1]
            if pb[0] != q: pb = pb[::-1]
        whole = pa + pb[1:]
        out[ns[0]] = (a[0], a[1], whole); gone.add(ns[1]); z = pb[-1]; at[z][at[z].index(ns[1])] = ns[0]
    return [e for n, e in enumerate(out) if n not in gone]
pieces = {}
for k, one, p in split(lines): pieces.setdefault((k, one, tuple(p)), (k, one, p))
pieces = list(pieces.values())

def parts(pieces):
    root = {}
    def find(x):
        root.setdefault(x, x)
        while root[x] != x: root[x] = root[root[x]]; x = root[x]
        return x
    for _, _, p in pieces: root[find(p[0])] = find(p[-1])
    size = collections.Counter()
    for _, _, p in pieces: size[find(p[0])] += length(p)
    return find, size
find, size = parts(pieces); print(f"{len(lines)} lines, {km:.0f} km; joined to the main network as drawn: {max(size.values()) / sum(size.values()):.1%}")
grid = collections.defaultdict(list); near = []; alias = {}
low = collections.defaultdict(lambda: 99)
for k, _, p in pieces:
    for q in (p[0], p[-1]): low[q] = min(low[q], k)
spots = sorted(q for q, k in low.items() if k > 1)
for q in spots: grid[int(q[0] // TIE), int(q[1] // TIE)].append(q)
for q in spots:
    for u in (-1, 0, 1):
        for v in (-1, 0, 1): near += [(math.dist(q, z), q, z) for z in grid[int(q[0] // TIE) + u, int(q[1] // TIE) + v] if z > q and math.dist(q, z) <= TIE and find(z) != find(q)]
top = lambda x: alias[x] if x in alias else x
def group(x):
    x = find(x)
    while x in alias: x = alias[x]
    return x
ties = 0
for d, a, b in sorted(near):
    if group(a) != group(b): alias[group(a)] = group(b); pieces.append((10, 0, [a, b])); ties += 1

# only what can be driven to and away from again
out, back = collections.defaultdict(list), collections.defaultdict(list)
for _, way, p in pieces:
    a, b = p[0], p[-1]; out[a].append(b); back[b].append(a)
    if not way & 16: out[b].append(a); back[a].append(b)
def reach(s, g):
    seen, todo = {s}, [s]
    while todo:
        for y in g[todo.pop()]:
            if y not in seen: seen.add(y); todo.append(y)
    return seen
best = set()
for s in sorted(out, key=lambda q: -len(out[q]))[:20]:
    if s in best: continue
    both = reach(s, out) & reach(s, back)
    if len(both) > len(best): best = both
lost = [e for e in pieces if e[2][0] not in best or e[2][-1] not in best]; left = collections.Counter()
for k, _, p in lost: left[KINDS[k]] += length(p) / 1000
pieces = [(k, one, 0, p) for k, one, p in pieces if p[0] in best and p[-1] in best]; whole = sum(length(l[3]) for l in pieces) / 1000
print(f"{ties} ties; {whole:.0f} km in the network, {whole / km:.1%}; left out: " + ", ".join(f"{k} {v:.1f} km" for k, v in left.most_common()))

ids, pts, edges, shape = {}, [], [], []
def node(q):
    if q not in ids: ids[q] = len(ids); pts.extend((round(q[0] * 10), round(q[1] * 10)))
    return ids[q]
done = split(pieces)
for k, one, p in done:
    a, b = node(p[0]), node(p[-1]); q = simplify(p, TOL); at = [round(c * 10) for c in p[0]]
    if a == b and length(p) < 1: continue
    edges += [a, b, k + one, max(1, round(100 * seconds(p, k))), heading(p[0], ahead(p)), heading(ahead(p[::-1]), p[-1]), len(q) - 2]
    for x, y in q[1:-1]: x, y = round(x * 10), round(y * 10); shape += [x - at[0], y - at[1]]; at = [x, y]
print(f"{len(pts) // 2} junctions and ends, {len(edges) // 7} pieces, {len(shape) // 2} points between")
(DATA / "roads.json").write_text(json.dumps({"credit": "Roads from Open GTA 6 Map (fbritoferreira), CC BY 4.0, re-traced on the in-game map (data/map.json). Game coordinates.", "kinds": KINDS, "pace": PACE,
    "points": pts, "edges": edges, "shape": shape, "shields": [{k: s[k] for k in ("ref", "x", "y")} for s in old["shields"]]}, separators=(",", ":")))
