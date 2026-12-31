#!/usr/bin/env python3
"""Write data/map.json: everything the map draws, from Open GTA 6 Map (CC BY 4.0), in map units (u, v 0..1024).

Roads keep their full traced shape (data/roads.json is a simplified copy joined up for route-finding, not for drawing).
Format: {"credit", "roads": {kind: [[u0,v0,u1,v1,...], ...]}, "surface": {layer: [[ring, ...], ...]}, "rails": [[u0,v0,...], ...]}
Usage: python3 tools/build_map.py [directory holding roads.json, surface.json, rails.json]   (default: download them)
"""
import json, sys, urllib.request
from pathlib import Path

RAW = "https://raw.githubusercontent.com/fbritoferreira/gta6/HEAD/public/data/"
def load(n): return json.loads((Path(sys.argv[1]) / n).read_text()) if len(sys.argv) > 1 else json.load(urllib.request.urlopen(RAW + n))
def flat(coords): return [round(c, 3) for p in coords for c in p]
def ring(coords): return [[round(u, 2), round(v, 2)] for u, v in coords]

roads, surface, rails = load("roads.json"), load("surface.json"), load("rails.json")
out = {"credit": "Map data from Open GTA 6 Map (fbritoferreira), CC BY 4.0, https://github.com/fbritoferreira/gta6. Coordinates rounded to 0.01 map units.",
       "roads": {}, "surface": {}, "rails": []}
for f in roads["features"]:
    out["roads"].setdefault(f["properties"]["kind"], []).append(flat(f["geometry"]["coordinates"]))
# Highways and main roads are traced in short pieces (median 83 m) with gaps where they pass under or over something.
# Chain each loose end to the next piece of the same kind that continues straight ahead: within 160 m, the gap pointing
# along this piece (within 30 degrees) and the other piece leading on in the same direction. Each end is used once, closest first.
import math
def chain(kind, reach=5.0, cos_gap=math.cos(math.radians(30)), cos_turn=math.cos(math.radians(45))):
    ls = out["roads"].get(kind, [])
    pts = [[(a[i], a[i + 1]) for i in range(0, len(a), 2)] for a in ls]
    ends = []                                            # (piece, which end, point, outward unit heading)
    for i, p in enumerate(pts):
        if len(p) < 2: continue
        for e, q, b in ((0, p[0], p[1]), (1, p[-1], p[-2])):
            hx, hy = q[0] - b[0], q[1] - b[1]; n = math.hypot(hx, hy) or 1; ends.append((i, e, q, (hx / n, hy / n)))
    pairs = []
    for a in range(len(ends)):
        i, e, q, h = ends[a]
        for b in range(a + 1, len(ends)):
            j, f, r, g = ends[b]
            if i == j: continue
            d = math.dist(q, r)
            if d > reach or d < 1e-3: continue
            u = ((r[0] - q[0]) / d, (r[1] - q[1]) / d)
            if u[0] * h[0] + u[1] * h[1] < cos_gap or -(u[0] * g[0] + u[1] * g[1]) < cos_gap or -(h[0] * g[0] + h[1] * g[1]) < cos_turn: continue
            pairs.append((d, a, b))
    used, links = set(), 0
    for d, a, b in sorted(pairs):
        if a in used or b in used: continue
        used |= {a, b}; i, e, q, _ = ends[a]; j, f, r, _ = ends[b]
        if e == 1: pts[i].append(r)
        else: pts[i].insert(0, r)
        links += 1
    out["roads"][kind] = [[round(v, 3) for p in pp for v in p] for pp in pts]
    print(f"chained {links} {kind} gaps")
chain("highway"); chain("main", reach=2.5)

# The tracing stops short of the road it meets at about a third of junctions (2-64 m gaps). Extend each loose end to the
# nearest point on another road when that point lies ahead of it (within 50 degrees of the road's direction), so junctions
# join up; genuine dead ends (nothing ahead within reach) are left alone.
import math, collections
REACH, SNAP, CELL = 1.6, 0.3, 1.0                     # map units (1 = 32 game metres): reach 51 m; always join under 10 m
lines = [(k, [(a[i], a[i + 1]) for i in range(0, len(a), 2)]) for k, ls in out["roads"].items() for a in ls]
grid = collections.defaultdict(list)
for r, (_, pts) in enumerate(lines):
    for s in range(len(pts) - 1):
        (ax, ay), (bx, by) = pts[s], pts[s + 1]
        for i in range(int(min(ax, bx) // CELL), int(max(ax, bx) // CELL) + 1):
            for j in range(int(min(ay, by) // CELL), int(max(ay, by) // CELL) + 1): grid[i, j].append((r, s))
def target(q, back, me):
    hx, hy = q[0] - back[0], q[1] - back[1]; hn = math.hypot(hx, hy) or 1
    best = None
    for i in range(int((q[0] - REACH) // CELL), int((q[0] + REACH) // CELL) + 1):
        for j in range(int((q[1] - REACH) // CELL), int((q[1] + REACH) // CELL) + 1):
            for r, s in grid[i, j]:
                if r == me: continue
                (ax, ay), (bx, by) = lines[r][1][s], lines[r][1][s + 1]; dx, dy = bx - ax, by - ay; L = dx * dx + dy * dy
                t = 0 if L == 0 else max(0, min(1, ((q[0] - ax) * dx + (q[1] - ay) * dy) / L)); c = (ax + t * dx, ay + t * dy); d = math.dist(q, c)
                if d < 0.002 or d > REACH or (best and d >= best[0]): continue
                if d > SNAP and ((c[0] - q[0]) * hx + (c[1] - q[1]) * hy) / (d * hn) < math.cos(math.radians(50)): continue
                best = (d, c)
    return best
joined = 0
for r, (k, pts) in enumerate(lines):
    if len(pts) < 2: continue
    for end in (0, -1):
        q, back = pts[end], pts[1 if end == 0 else -2]
        t = target(q, back, r)
        if t:
            c = (round(t[1][0], 3), round(t[1][1], 3)); joined += 1
            if end == 0: pts.insert(0, c)
            else: pts.append(c)
out["roads"] = {}
for k, pts in lines: out["roads"].setdefault(k, []).append([v for p in pts for v in p])
print("joined", joined, "loose road ends to the road they meet")
for f in surface["features"]:
    out["surface"].setdefault(f["properties"]["layer"], []).append([ring(r) for r in f["geometry"]["coordinates"]])
for f in rails["features"]:
    out["rails"].append(flat(f["geometry"]["coordinates"]))
p = Path(__file__).resolve().parent.parent / "data" / "map.json"
p.write_text(json.dumps(out, separators=(",", ":")))
print(p, f"{p.stat().st_size / 1e6:.1f} MB", {k: len(v) for k, v in out["roads"].items()}, {k: len(v) for k, v in out["surface"].items()}, len(out["rails"]), "rails")
