#!/usr/bin/env python3
"""The picture shown when someone shares a link to the web app: web/icons/preview.jpg, 1200 x 630, cut from our own drawn map (tiles/day).
Run it again after tools/render_tiles.py.

Needs: pip install pillow
Usage: python3 tools/build_preview.py [X=-700] [Y=1100] [METRES=9000]     centre in game units, width of the view
"""
import sys
from pathlib import Path
from PIL import Image

ROOT = Path(__file__).resolve().parent.parent
X, Y, WIDTH = [float(a) for a in sys.argv[1:4]] + [-700, 1100, 9000][len(sys.argv) - 1:]
OUT = Path(sys.argv[4]) if len(sys.argv) > 4 else ROOT / "web/icons/preview.jpg"
Z = 5; PX = 1024 * 2 ** Z / 32768                                  # tile level, pixels per game unit
w, h = WIDTH * PX, WIDTH * PX * 630 / 1200
x0, y0 = (X + 16384) * PX - w / 2, (16384 - Y) * PX - h / 2
im = Image.new("RGB", (round(w), round(h)), (0x8C, 0xC2, 0xDC))    # open sea has no tiles
for bx in range(int(x0 // 1024), int((x0 + w) // 1024) + 1):
    for by in range(int(y0 // 1024), int((y0 + h) // 1024) + 1):
        f = ROOT / f"tiles/day/{Z}/{bx}_{by}.webp"
        if f.exists():
            im.paste(Image.open(f).convert("RGB"), (round(bx * 1024 - x0), round(by * 1024 - y0)))
im.resize((1200, 630), Image.LANCZOS).save(OUT, quality=82, optimize=True, progressive=True)
print(OUT, OUT.stat().st_size // 1024, "KB")
