#!/usr/bin/env python3
"""Export contour lines of the island as data/gis/contours.geojson (one LineString feature per contour piece).

Heights: gtadb.org elevation grid (CC BY 4.0), resampled to 8 m.
Source grid: data/terrain.bin, int16 little-endian decimetres above sea level, 2048 cols x 2432 rows, cell 8 m,
row-major; cell (i, j) centre at map px (5120 + 8i + 4, 6144 + 8j + 4), where map px = map units * 32.
Land: data/vector.json "land" polygons (map units, even-odd rings); every contour is clipped to their union.

Coordinates are WGS84 lon/lat in the same pseudo-projection as tools/export_gis.py (EPSG:4326):
    u = px / 32,  v = py / 32
    lon = u * 1.40625 / 1024,  lat = atan(sinh(-pi * v / 131072))   (degrees)
lonlat() is copied from tools/export_gis.py line 22; the map px -> (u, v) rule is export_gis.py g2u (line 192)
with game metres = map px - 16384 (x) and 16384 - map px (y). Numbers are rounded to 7 decimals like the
other data/gis/*.geojson layers.

Usage: python3 tools/export_contours.py
"""
import json
import math
import sys
from pathlib import Path

import numpy as np
from shapely import prepare, union_all
from shapely.geometry import LineString, Polygon
from skimage.filters import gaussian
from skimage.measure import find_contours

ROOT = Path(__file__).resolve().parent.parent

CFG = {
    # paths, relative to the repo root
    "terrain": "data/terrain.bin",       # input elevation grid (int16 decimetres, source data)
    "vector": "data/vector.json",        # input land polygons ("land" key) used to clip contours to land
    "out": "data/gis/contours.geojson",  # output layer, alongside the other data/gis layers
    # grid layout (fixed by data/terrain.bin)
    "cols": 2048,                        # grid width in cells
    "rows": 2432,                        # grid height in cells
    "cell_m": 8.0,                       # cell size in game metres
    "origin_px": (5120.0, 6144.0),       # map px of the grid's top-left corner
    "units_per_px": 1.0 / 32.0,          # map units per map px (export_gis.py g2u: 32 m per unit)
    "m_per_unit": 32.0,                  # game metres per map unit (export_gis.py)
    "dm_per_m": 10.0,                    # terrain.bin stores decimetres above sea level
    # contouring
    "sigma_cells": 0.7,                  # light Gaussian smoothing (cells) removes 8 m grid stair-stepping
    "level_step_m": 10,                  # contour interval in metres
    "index_every_m": 50,                 # index contour interval in metres (index=True)
    "simplify_m": 2.0,                   # shapely simplify tolerance (m): keeps the file small, visually unchanged
    "min_length_m": 40.0,                # drop contour pieces shorter than this (m): specks, not useful lines
    "band_m": 50,                        # report total contour length per this elevation band (m)
}

DEG = 180 / math.pi


def lonlat(u, v):
    """map units -> [lon, lat], rounded to 7 decimals. Copied from tools/export_gis.py line 22."""
    return [round(u * 1.40625 / 1024, 7), round(math.atan(math.sinh(-math.pi * v / 131072)) * DEG, 7)]


def load_land(path):
    """data/vector.json "land" polygons (map units, even-odd rings) -> valid shapely union, repaired like export_gis.poly_feature."""
    vec = json.loads(path.read_text())
    parts = []
    for rings in vec["land"]:
        rings = [r for r in rings if len(r) >= 3]
        if not rings:
            continue
        g = Polygon(rings[0], rings[1:])
        if not g.is_valid:
            g = g.buffer(0)                       # repair self-touching tracings (same repair as export_gis.py poly_feature)
        for q in getattr(g, "geoms", [g]):
            if q.geom_type == "Polygon" and not q.is_empty and q.area > 1e-6:
                parts.append(q)
    return union_all(parts)


def main():
    cfg = CFG
    raw = np.fromfile(ROOT / cfg["terrain"], dtype="<i2")
    if raw.size != cfg["cols"] * cfg["rows"]:
        sys.exit(f"{cfg['terrain']}: expected {cfg['cols'] * cfg['rows']} cells, found {raw.size}")
    elev_m = raw.reshape(cfg["rows"], cfg["cols"]).astype(np.float32) / cfg["dm_per_m"]
    smooth = gaussian(elev_m, sigma=cfg["sigma_cells"], mode="nearest", preserve_range=True)

    step = cfg["level_step_m"]
    top = math.floor(float(smooth.max()) / step) * step
    levels = range(step, top + 1, step)

    land = load_land(ROOT / cfg["vector"])
    prepare(land)
    tol = cfg["simplify_m"] / cfg["m_per_unit"]
    min_len = cfg["min_length_m"] / cfg["m_per_unit"]
    ox, oy = cfg["origin_px"]
    cell, upp = cfg["cell_m"], cfg["units_per_px"]

    feats = []
    km = {}
    for level in levels:
        index = (level % cfg["index_every_m"] == 0)
        for c in find_contours(smooth, float(level)):
            if len(c) < 2:
                continue
            # find_contours gives (row, col) at cell centres -> map px -> map units
            u = (ox + cell * (c[:, 1] + 0.5)) * upp
            v = (oy + cell * (c[:, 0] + 0.5)) * upp
            line = LineString(np.column_stack([u, v]))
            if line.length < min_len:
                continue
            line = line.simplify(tol, preserve_topology=True)
            clipped = line.intersection(land)
            for part in getattr(clipped, "geoms", [clipped]):
                if part.geom_type != "LineString" or part.is_empty or part.length < min_len:
                    continue
                length_m = part.length * cfg["m_per_unit"]
                feats.append({
                    "type": "Feature",
                    "properties": {"elevation_m": int(level), "index": bool(index), "length_m": round(length_m, 1)},
                    "geometry": {"type": "LineString", "coordinates": [lonlat(x, y) for x, y in part.coords]},
                })
                band = (level // cfg["band_m"]) * cfg["band_m"]
                km[band] = km.get(band, 0.0) + length_m / 1000.0

    # same feature envelope as export_gis.py write(): top-level id + properties.id, compact JSON
    for i, f in enumerate(feats):
        f["id"] = i + 1
        f["properties"] = {"id": i + 1, **f["properties"]}
    title = ("Contour lines, 10 m interval (index every 50 m); heights from gtadb.org elevation grid (CC BY 4.0), "
             "resampled to 8 m; clipped to land")
    out = ROOT / cfg["out"]
    out.parent.mkdir(exist_ok=True)
    out.write_text(json.dumps({"type": "FeatureCollection", "name": "contours", "title": title, "features": feats},
                              separators=(",", ":")))

    print(f"contours     {len(feats):6d} features")
    for band in sorted(km):
        lo = max(band, step)
        print(f"  {lo:3d}-{band + cfg['band_m'] - 1:3d} m: {km[band]:7.1f} km")
    size = out.stat().st_size
    print(f"file size: {size:,} bytes ({size / 1e6:.2f} MB)")


if __name__ == "__main__":
    main()
