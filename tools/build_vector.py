#!/usr/bin/env python3
"""Pack the Open GTA 6 Map coastline, regions and route shields (CC BY 4.0) into data/vector.json.

Coordinates stay in Open GTA 6 Map "map units": u in 0..1024 left->right, v in 0..1024 top->bottom.
Game units: x = 32u - 16384, y = 16384 - 32v.

Usage: tools/build_vector.py [SRC_DIR]   (SRC_DIR holds land/surface/roads/rails/districts/routes.json;
       defaults to downloading them from github.com/fbritoferreira/gta6)
"""
import json, sys, urllib.request
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
RAW = "https://raw.githubusercontent.com/fbritoferreira/gta6/HEAD/public/data/"
NAMES = ["land", "surface", "roads", "rails", "districts", "routes"]


def load(name):
    if len(sys.argv) > 1:
        return json.loads((Path(sys.argv[1]) / f"{name}.json").read_text())
    with urllib.request.urlopen(RAW + name + ".json") as r:
        return json.load(r)


def r2(pts):
    out, last = [], None
    for x, y in pts:
        p = [round(x, 2), round(y, 2)]
        if p != last:
            out.append(p)
        last = p
    return out


def main():
    src = {n: load(n) for n in NAMES}
    surface = {}
    for f in src["surface"]["features"]:
        surface.setdefault(f["properties"].get("layer", "other"), []).append([r2(r) for r in f["geometry"]["coordinates"]])
    roads = {}
    for f in src["roads"]["features"]:
        roads.setdefault(f["properties"].get("kind", "street"), []).append(r2(f["geometry"]["coordinates"]))
    out = {
        "credit": "Map data from Open GTA 6 Map (fbritoferreira), CC BY 4.0, https://github.com/fbritoferreira/gta6. Coordinates rounded to 0.01 map units.",
        "units": "map units: u 0..1024 left->right, v 0..1024 top->bottom; game x = 32u-16384, y = 16384-32v",
        "land": [[r2(r) for r in poly] for poly in src["land"]],
        # Roads, rails and surfaces are rough tracings that don't match the map imagery, so they are left out here (build_roads.py uses the roads for routing).
        "regions": [{"name": d["name"], "u": d["x"], "v": d["y"], "rings": [r2(r) for r in d["rings"]]} for d in src["districts"]],
        "routes": [{"ref": r["ref"], "kind": r["kind"], "u": r["x"], "v": r["y"]} for r in src["routes"]],
    }
    dst = ROOT / "data/vector.json"
    dst.write_text(json.dumps(out, separators=(",", ":")))
    print(dst, f"{dst.stat().st_size / 1e6:.1f} MB", {k: len(v) for k, v in surface.items()}, {k: len(v) for k, v in roads.items()})


if __name__ == "__main__":
    main()
