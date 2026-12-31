#!/usr/bin/env python3
"""Give every polygon ring a consistent direction: outer rings one way, holes the other.
Map renderers (MapLibre, Core Graphics non-zero fill) decide what is a hole from ring direction; the source data mixes them.
Usage: python3 tools/rewind.py   (fixes data/vector.json land and data/map.json surface in place)"""
import json
from pathlib import Path
D = Path(__file__).resolve().parent.parent / "data"
def area(r): return sum(x1 * y2 - x2 * y1 for (x1, y1), (x2, y2) in zip(r, r[1:] + r[:1])) / 2
def fix(poly): return [r if (area(r) > 0) == (i == 0) else r[::-1] for i, r in enumerate(poly)]
v = json.loads((D / "vector.json").read_text()); v["land"] = [fix(p) for p in v["land"]]
(D / "vector.json").write_text(json.dumps(v, separators=(",", ":")))
m = json.loads((D / "map.json").read_text()); m["surface"] = {k: [fix(p) for p in ps] for k, ps in m["surface"].items()}
(D / "map.json").write_text(json.dumps(m, separators=(",", ":")))
print("rewound", len(v["land"]), "land polygons and", sum(map(len, m["surface"].values())), "surface polygons")
