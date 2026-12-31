#!/usr/bin/env python3
"""Transparent terrain overlay tiles: soft hillshade + contour lines, drawn on land only.

Output: tiles/terrain/{z}/{X}_{Y}.webp (RGBA, 1024x1024 px), z = ZMIN..ZMAX (default 2..6).
At block zoom z a map unit is 2^z px, so tile (X, Y) covers map units
[1024X/2^z, 1024(X+1)/2^z) x the same for Y, i.e. map px [32768X/2^z, 32768(X+1)/2^z)
(map px = map units x 32 = game metres, y grows south). Tiles with no land are skipped.

What is drawn inside the "land" polygons of data/vector.json (even-odd fill; sea and lakes
stay fully transparent):
  1. Hillshade: height grid Gaussian-smoothed, slopes taken on the grid and resampled bilinearly
     to the tile, lit from 315 deg (NW) at 45 deg altitude with vertical exaggeration; shaded
     slopes get black alpha, lit slopes white alpha, flat ground none, capped so the map
     underneath stays readable. (Resampling the *slopes* rather than taking the gradient of the
     bilinearly resampled heights avoids 8 m facets in the shade at z5-z6.)
  2. Contours: 10 m lines (thin brown, alpha 140) and 50 m index lines (thicker, alpha 200),
     found with skimage.measure.find_contours on a 4 m lattice anchored to the map, so the
     same lines meet at every tile edge. Below z4 only the 50 m index lines are drawn.

Inputs:
  data/terrain.bin   ground height grid: int16 little-endian, decimetres above sea level
                     (negative = below sea, sea bed included), 8 m cells, 2048 columns x 2432
                     rows, row-major. Cell (i, j) covers map px
                     [5120+8i, 5120+8i+8) x [6144+8j, 6144+8j+8) (centre at +4).
  data/vector.json   "land": list of polygons, each a list of rings, vertices [u, v] in map
                     units (map px = units x 32); drawn with even-odd fill.

Every part is sampled in global map coordinates (slopes on the full grid, contours on a 4 m
lattice anchored to the map) and only land clipped at the tile, so hillshade and contour lines
continue across tile seams without breaks.

Heights: gtadb.org elevation grid (CC BY 4.0), resampled.

Needs: pip install numpy opencv-python scikit-image pillow skia-python
Usage: python3 tools/render_terrain.py [ZMAX=6] [ZMIN=2]
       ATLAS_JOBS=N overrides the worker count (default: CPU count - 2).
"""
import json
import math
import os
import sys
import time
from multiprocessing import Pool
from pathlib import Path

import cv2
import numpy as np
import skia
from PIL import Image
from skimage.measure import find_contours

ROOT = Path(__file__).resolve().parent.parent
DATA = ROOT / "data"
OUT = ROOT / "tiles" / "terrain"

CFG = {
    # --- layout (the input/output spec, kept here so no numbers hide in the code) ---
    "size": 1024,                 # tile edge in px, same as tools/render_tiles.py
    "cell_m": 8.0,                # metres per height-grid cell, as specified for terrain.bin
    "grid_ox": 5120.0,            # map px of grid column 0's left edge
    "grid_oy": 6144.0,            # map px of grid row 0's top edge
    "grid_cols": 2048,            # columns in terrain.bin, as specified
    "grid_rows": 2432,            # rows in terrain.bin, as specified
    "map_px_per_unit": 32.0,      # map px (= game metres) per map unit, as tools/render_tiles.py

    # --- hillshade ---
    "smooth_sigma_cells": 0.7,    # light Gaussian on the grid: hides 8 m cell steps, keeps ridges
    "shade_clamp_sea": True,      # clamp negative sea-bed heights to 0 so the coast is not a fake cliff
    "light_azimuth_deg": 315.0,   # sun from the NW: the conventional, readable relief lighting
    "light_altitude_deg": 45.0,   # mid-height sun: gentle slopes show, cliffs do not blow out
    "vertical_exaggeration": 1.0, # true slopes: the hills are steep enough to read without lifting
    "shade_k": 0.9,               # alpha per unit illumination change; soft enough that steep slopes do not saturate
    "shade_alpha_max": 60,        # cap shade alpha at 60/255: roads and labels under the overlay stay clear

    # --- contours ---
    "contour_step_m": 10.0,       # 10 m contour interval, the usual topographic spacing
    "contour_index_every": 5,     # every 5th line (50 m) is an index contour
    "contour_min_m": 10.0,        # first contour level; 0 m is the coastline, already in the map
    "contour_grid_m": 4.0,        # 4 m coarse resample for find_contours: smooth at z5-z6, still fast
    "contour_pad_samples": 4,     # coarse samples outside the tile so lines cross the edge cleanly
    "contour_rgb": 0x8A6A4A,      # muted brown: reads as a topo line over pale land and roads
    "contour_alpha": 140,         # thin line alpha/255: visible, lets the map show through
    "contour_index_alpha": 200,   # index line alpha/255: every 50 m line stands out
    # Stroke widths (thin, index) in tile px per zoom: gently thicker as zoom grows; 0 = skip thin.
    "contour_width_px": {2: (0.0, 0.9), 3: (0.0, 1.1), 4: (0.7, 1.4), 5: (1.0, 2.0), 6: (1.3, 2.5)},

    # --- sampling / output / workers ---
    "webp_quality": 90,           # WebP quality 90 keeps alpha and files small (matches the brief)
    "webp_method": 4,             # encoder effort: good size/speed balance over ~1000 tiles
    "jobs": int(os.environ.get("ATLAS_JOBS", max(1, (os.cpu_count() or 2) - 2))),  # leave 2 cores free
}

G = {}   # per-worker state, filled once by _init(): heights, land paths and reusable canvases


def _color(rgb, a=255):
    return skia.Color((rgb >> 16) & 255, (rgb >> 8) & 255, rgb & 255, a)


def _init():
    """Worker initialiser: load terrain grid and land polygons once, smooth grid, build skia paths."""
    c = CFG
    h = np.fromfile(DATA / "terrain.bin", "<i2").astype(np.float32).reshape(c["grid_rows"], c["grid_cols"]) / 10.0
    if c["shade_clamp_sea"]:
        h = np.maximum(h, 0.0)
    h = cv2.GaussianBlur(h, (0, 0), c["smooth_sigma_cells"])
    # slope fields (m/m) on the full grid, so a tile edge never truncates a difference stencil
    d_row, d_col = np.gradient(h, c["cell_m"])
    land = json.loads((DATA / "vector.json").read_text())["land"]
    paths, boxes = [], []
    for rings in land:
        p = skia.Path()
        p.setFillType(skia.PathFillType.kEvenOdd)
        for r in rings:
            p.addPoly([skia.Point(x, y) for x, y in r], True)
        b = p.computeTightBounds()
        paths.append(p)
        boxes.append((b.left(), b.top(), b.right(), b.bottom()))
    G["h"] = h
    G["dzdx"] = d_col.astype(np.float32)
    G["dzdy"] = d_row.astype(np.float32)
    G["hmax"] = float(h.max())
    G["paths"] = paths
    G["boxes"] = np.array(boxes, np.float64).reshape(-1, 4)
    G["land_surf"] = skia.Surface(c["size"], c["size"])
    G["line_surf"] = skia.Surface(c["size"], c["size"])
    # contour levels from CFG, split into thin and index groups (rows of the coarse grid)
    step = c["contour_step_m"]
    lv = np.arange(c["contour_min_m"], G["hmax"] + step, step)
    every = c["contour_index_every"]
    G["levels_thin"] = [float(v) for v in lv if round(v / step) % every != 0]
    G["levels_index"] = [float(v) for v in lv if round(v / step) % every == 0]


def _land_mask(z, X, Y):
    """Rasterise the land polygons for tile (z, X, Y) at tile resolution; returns float mask 0..1."""
    c = CFG
    S, s = c["size"], 1 << z
    surf = G["land_surf"]
    cv = surf.getCanvas()
    cv.clear(skia.Color(0, 0, 0, 0))
    cv.save()
    cv.translate(-X * S, -Y * S)
    cv.scale(s, s)
    box = (X * S / s, Y * S / s, (X + 1) * S / s, (Y + 1) * S / s)
    b = G["boxes"]
    hit = (b[:, 2] >= box[0]) & (b[:, 0] <= box[2]) & (b[:, 3] >= box[1]) & (b[:, 1] <= box[3])
    paint = skia.Paint(AntiAlias=True, Color=skia.Color(255, 255, 255, 255), Style=skia.Paint.kFill_Style)
    for i in np.nonzero(hit)[0]:
        cv.drawPath(G["paths"][int(i)], paint)
    cv.restore()
    arr = surf.makeImageSnapshot().toarray(colorType=skia.ColorType.kRGBA_8888_ColorType)
    return arr[:, :, 3].astype(np.float32) / 255.0


def _hillshade(z, X, Y):
    """Shaded/lit alpha overlay (white where lit, black where shaded) for tile (z, X, Y)."""
    c = CFG
    S = c["size"]
    mpp = c["map_px_per_unit"] / (1 << z)            # metres per tile px
    px0 = X * S * mpp
    py0 = Y * S * mpp
    tx = np.arange(S, dtype=np.float32) + 0.5         # sample centres in tile px
    gx = ((px0 + tx * mpp - (c["grid_ox"] + c["cell_m"] / 2)) / c["cell_m"]).astype(np.float32)
    gy = ((py0 + tx * mpp - (c["grid_oy"] + c["cell_m"] / 2)) / c["cell_m"]).astype(np.float32)
    map_x = np.broadcast_to(gx[None, :], (S, S))
    map_y = np.broadcast_to(gy[:, None], (S, S))
    # bilinear resample of the grid slopes; border replicate only matters off-grid (sea edge)
    dzdx = cv2.remap(G["dzdx"], map_x, map_y, cv2.INTER_LINEAR, borderMode=cv2.BORDER_REPLICATE)
    dzdy = cv2.remap(G["dzdy"], map_x, map_y, cv2.INTER_LINEAR, borderMode=cv2.BORDER_REPLICATE)
    dzdx = dzdx * c["vertical_exaggeration"]
    dzdy = dzdy * c["vertical_exaggeration"]
    inv = 1.0 / np.sqrt(dzdx * dzdx + dzdy * dzdy + 1.0)
    az, alt = math.radians(c["light_azimuth_deg"]), math.radians(c["light_altitude_deg"])
    lx, ly, lz = math.sin(az) * math.cos(alt), -math.cos(az) * math.cos(alt), math.sin(alt)
    lum = (-dzdx * lx - dzdy * ly + lz) * inv          # N.L with N = (-dzdx, -dzdy, 1)/|N|
    diff = lum - lz                                    # 0 on flat ground, + lit, - shaded
    a = np.clip(c["shade_k"] * np.abs(diff) * 255.0, 0.0, float(c["shade_alpha_max"])) / 255.0
    return a, (diff > 0)


def _contour_alpha(z, X, Y):
    """Draw 10 m / 50 m contours on the transparent line canvas; returns alpha 0..1 (S x S)."""
    c = CFG
    S = c["size"]
    s = 1 << z
    mpp = c["map_px_per_unit"] / s
    w_thin, w_index = c["contour_width_px"].get(z, c["contour_width_px"][max(c["contour_width_px"])])
    coarse = c["contour_grid_m"]
    px0, py0 = X * S * mpp, Y * S * mpp
    pad = c["contour_pad_samples"]
    # global 4 m lattice anchored at the grid origin, so all tiles/zooms share the same samples
    k0 = math.floor((px0 - c["grid_ox"]) / coarse) - pad
    k1 = math.ceil((px0 + S * mpp - c["grid_ox"]) / coarse) + pad
    l0 = math.floor((py0 - c["grid_oy"]) / coarse) - pad
    l1 = math.ceil((py0 + S * mpp - c["grid_oy"]) / coarse) + pad
    ks = np.arange(k0, k1 + 1)
    ls = np.arange(l0, l1 + 1)
    half = c["cell_m"] / 2.0
    src_x = (c["grid_ox"] + coarse * ks - (c["grid_ox"] + half)) / c["cell_m"]
    src_y = (c["grid_oy"] + coarse * ls - (c["grid_oy"] + half)) / c["cell_m"]
    map_x = np.broadcast_to(src_x.astype(np.float32)[None, :], (len(ls), len(ks)))
    map_y = np.broadcast_to(src_y.astype(np.float32)[:, None], (len(ls), len(ks)))
    hc = cv2.remap(G["h"], map_x, map_y, cv2.INTER_LINEAR, borderMode=cv2.BORDER_REPLICATE)
    hmin, hcmax = float(hc.min()), float(hc.max())
    # coarse grid sample -> tile px affine
    scale = coarse / mpp
    ox = (c["grid_ox"] + coarse * k0 - px0) / mpp
    oy = (c["grid_oy"] + coarse * l0 - py0) / mpp

    surf = G["line_surf"]
    cv = surf.getCanvas()
    cv.clear(skia.Color(0, 0, 0, 0))
    rgb = c["contour_rgb"]

    def style(levels, width, alpha):
        if width <= 0 or not levels:
            return
        path = skia.Path()
        for lv in levels:
            if lv <= hmin or lv > hcmax:
                continue
            for arr in find_contours(hc, lv):
                if len(arr) < 2:
                    continue
                xs = ox + arr[:, 1] * scale
                ys = oy + arr[:, 0] * scale
                path.moveTo(float(xs[0]), float(ys[0]))
                for x, y in zip(xs[1:].tolist(), ys[1:].tolist()):
                    path.lineTo(x, y)
        if path.countPoints() > 0:
            paint = skia.Paint(AntiAlias=True, Color=_color(rgb, alpha), Style=skia.Paint.kStroke_Style,
                               StrokeWidth=float(width), StrokeCap=skia.Paint.kRound_Cap,
                               StrokeJoin=skia.Paint.kRound_Join)
            cv.drawPath(path, paint)

    style(G["levels_thin"], w_thin, c["contour_alpha"])
    style(G["levels_index"], w_index, c["contour_index_alpha"])
    arr = surf.makeImageSnapshot().toarray(colorType=skia.ColorType.kRGBA_8888_ColorType)
    return arr[:, :, 3].astype(np.float32) / 255.0


def render(job):
    """Render one tile; returns (z, X, Y) when written, None for a tile with no land."""
    z, X, Y = job
    if not G:
        _init()
    c = CFG
    m = _land_mask(z, X, Y)
    if not m.any():
        return None
    shade_a, lit = _hillshade(z, X, Y)
    cont_a = _contour_alpha(z, X, Y)
    # composite: contours (brown, same colour for thin and index) over the hillshade, then clip to land
    shade_rgb = lit.astype(np.float32)                  # white where lit, black where shaded
    keep = 1.0 - cont_a
    out_a = (cont_a + shade_a * keep) * m
    brow = np.array([(c["contour_rgb"] >> 16) & 255, (c["contour_rgb"] >> 8) & 255, c["contour_rgb"] & 255],
                    np.float32)
    prem = cont_a[..., None] * brow + (shade_a * keep)[..., None] * shade_rgb[..., None] * 255.0
    prem *= m[..., None]
    rgba = np.zeros((c["size"], c["size"], 4), np.uint8)
    nz = out_a > 1e-4
    rgb = np.zeros_like(prem)
    rgb[nz] = prem[nz] / out_a[nz, None]
    rgba[..., :3] = np.clip(np.rint(rgb), 0, 255).astype(np.uint8)
    rgba[..., 3] = np.clip(np.rint(out_a * 255.0), 0, 255).astype(np.uint8)
    rgba[~nz] = 0
    path = OUT / str(z) / f"{X}_{Y}.webp"
    path.parent.mkdir(parents=True, exist_ok=True)
    Image.fromarray(rgba, "RGBA").save(path, "WEBP", quality=c["webp_quality"], method=c["webp_method"])
    return (z, X, Y)


def candidate_tiles(z, boxes):
    """Tiles at zoom z whose box overlaps any land polygon's bounding box (workers drop sea-only ones)."""
    px_per_tile = 32768.0 / (1 << z)                    # map px covered by one tile edge
    n = 1 << z
    xlo = max(0, math.floor(boxes[:, 0].min() / px_per_tile))
    xhi = min(n - 1, math.floor(boxes[:, 2].max() / px_per_tile))
    ylo = max(0, math.floor(boxes[:, 1].min() / px_per_tile))
    yhi = min(n - 1, math.floor(boxes[:, 3].max() / px_per_tile))
    jobs = []
    for X in range(xlo, xhi + 1):
        x0, x1 = X * px_per_tile, (X + 1) * px_per_tile
        xs = (boxes[:, 2] >= x0) & (boxes[:, 0] <= x1)
        if not xs.any():
            continue
        bx = boxes[xs]
        for Y in range(ylo, yhi + 1):
            y0, y1 = Y * px_per_tile, (Y + 1) * px_per_tile
            if ((bx[:, 3] >= y0) & (bx[:, 1] <= y1)).any():
                jobs.append((z, X, Y))
    return jobs


def main():
    zmax = int(sys.argv[1]) if len(sys.argv) > 1 else 6
    zmin = int(sys.argv[2]) if len(sys.argv) > 2 else 2
    c = CFG
    # land bounding boxes in map px, for candidate tile selection in the parent
    land = json.loads((DATA / "vector.json").read_text())["land"]
    boxes = []
    for rings in land:
        pts = np.asarray([pt for r in rings for pt in r], np.float64) * c["map_px_per_unit"]
        boxes.append((pts[:, 0].min(), pts[:, 1].min(), pts[:, 0].max(), pts[:, 1].max()))
    boxes = np.array(boxes, np.float64).reshape(-1, 4)
    t0 = time.time()
    tiles = {z: candidate_tiles(z, boxes) for z in range(zmin, zmax + 1)}
    print(f"terrain: {sum(len(v) for v in tiles.values())} candidate tiles, {c['jobs']} workers", flush=True)
    written = {}
    with Pool(c["jobs"], initializer=_init) as pool:
        for z in range(zmin, zmax + 1):
            tz, n = time.time(), 0
            for r in pool.imap_unordered(render, tiles[z], chunksize=max(1, len(tiles[z]) // (c["jobs"] * 8))):
                if r is not None:
                    n += 1
            written[z] = n
            print(f"  z{z}: {n} tiles in {time.time() - tz:.1f}s", flush=True)
    summary = " ".join(f"z{z}={written[z]}" for z in range(zmin, zmax + 1))
    print(f"terrain tiles: {summary} | {sum(written.values())} written in {time.time() - t0:.1f}s", flush=True)


if __name__ == "__main__":
    main()
