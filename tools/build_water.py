"""Where a boat can go: data/water.bin, one bit per 64 m square, from the coastline in vector.json (Open GTA 6 Map, CC BY 4.0).
Layout, little-endian int32: west edge, south edge, square size, columns, rows; then rows from the south, 1 = water, 8 to a byte, first square in the high bit."""
import json, os, struct
from PIL import Image, ImageDraw
ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."); CELL = 64
land = json.load(open(ROOT + "/data/vector.json"))["land"]
land += json.load(open(ROOT + "/data/map.json"))["surface"].get("pier", [])     # piers and jetties block boats too
g = lambda p: (32 * p[0] - 16384, 16384 - 32 * p[1])
rings = [[[g(p) for p in r] for r in poly] for poly in land]
xs, ys = zip(*(p for poly in rings for p in poly[0]))
x0, y0 = (int(min(v)) // CELL * CELL - 20 * CELL for v in (xs, ys)); w, h = (int((max(v) - o) // CELL) + 22 for v, o in ((xs, x0), (ys, y0)))
w += -w % 8
K = 4                                                            # drawn finer, then a square is water only if nearly all of it is
im = Image.new("L", (w * K, h * K), 255); d = ImageDraw.Draw(im)
for poly in sorted(rings, key=lambda r: -len(r[0])):
    for i, r in enumerate(poly):
        if len(r) > 2: d.polygon([((x - x0) * K / CELL, (y - y0) * K / CELL) for x, y in r], fill=255 if i else 0)
im = im.resize((w, h), Image.BOX).point(lambda v: 255 * (v > 190))
open(ROOT + "/data/water.bin", "wb").write(struct.pack("<5i", x0, y0, CELL, w, h) + im.convert("1").tobytes())
