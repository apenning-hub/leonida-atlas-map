#!/usr/bin/env python3
"""Draw the map's pins, one for every kind of place in data/locations.json: web/pins.json, used by both apps.

Original artwork, drawn here from simple shapes: a thick black outline, one flat colour and a bold black drawing. The outline tells the group
(coin: collectibles, hexagon: activities, shield: crime, tile: places, bottle cap: secrets), the colour what sort of thing it is.

pins.json: "size" = the square a pin is drawn in, "grid" = path units per unit of it (paths as in titles.json); "pins" = {kind: [its layers, bottom to top, as path numbers and colours]};
"paths" and "colors" are shared. A kind that isn't listed uses the part before its colon, then "other".

Needs: pip install skia-python      Usage: python3 tools/build_pins.py [sheet.png]     also draws them all, large and at map size, to look at
"""
import json, math, sys
from pathlib import Path
import skia
from drawing import bend, both, curve, cut, disc, fat, join, line, moved, poly, rect, text

ROOT = Path(__file__).resolve().parent.parent
SIZE, GRID, INK, CREAM = 24, 25, "#1B1326", "#FFF4DC"
COLORS = {"yellow": "#FFCB3D", "cream": "#FFF1D6", "green": "#62D08B", "coral": "#FF7464", "blue": "#74B6FF", "violet": "#BC97FF", "pink": "#FF8DBB", "orange": "#FFA04A", "teal": "#4CCFC4"}

# ---------- outlines ----------
def rounded(p, r): return fat(p, r)
hexagon = lambda r: poly(*[(r * math.sin(math.radians(60 * i)), -r * math.cos(math.radians(60 * i))) for i in range(6)])
def shield(k):
    s = curve((0, -9.4), (4, -7.4, 8.6, -7.6), (9.4, 3.6, 0, 9.8), (-9.4, 3.6, -8.6, -7.6), (-4, -7.4, 0, -9.4)); return moved(s, 0, 0, 0, k)
def cap(r, n=10): return poly(*[((r + .75 * math.cos(n * a)) * math.sin(a), -(r + .75 * math.cos(n * a)) * math.cos(a)) for a in (math.pi * i / 90 for i in range(180))])
SHAPES = {"coin": (disc(0, 0, 11.4), disc(0, 0, 9.6)), "hex": (rounded(hexagon(9.6), 2.2), rounded(hexagon(9.6), .4)), "shield": (fat(shield(1), 2.1), fat(shield(1), .3)),
          "tile": (rect(-11, -11, 11, 11, 5.2), rect(-9.2, -9.2, 9.2, 9.2, 3.5)), "cap": (cap(11.2), cap(9.3))}

# ---------- drawings ("k" black, "w" cream, "f" the pin's own colour), about 14 units across ----------
K = lambda *ps: (join(*ps), "k")
W = lambda *ps: (join(*ps), "w")
F = lambda *ps: (join(*ps), "f")
def stroke(w, *pts): return line(poly(*pts, close=False), w)
def arc(w, *a): return line(curve(*a), w)
def star(r, x=0, y=0, inner=.45, n=5): return poly(*[(x + (r if i % 2 == 0 else r * inner) * math.sin(math.pi * i / n), y - (r if i % 2 == 0 else r * inner) * math.cos(math.pi * i / n)) for i in range(2 * n)])
def ring(x, y, r, w): return cut(disc(x, y, r), disc(x, y, r - w))
def tilt(d, *layers): return [(moved(p, 0, 0, d), c) for p, c in layers]
def at(x, y, k, layers): return [(moved(p, x, y, 0, k), c) for p, c in layers]
def bill(s="$"):
    """A dollar sign from two arcs and a bar."""
    return join(arc(1.9, (2.6, -2.4), (2, -4.2, -2.8, -4.4, -2.8, -1.9), (-2.8, .4, 2.8, -.4, 2.8, 2), (2.8, 4.4, -2.2, 4.2, -2.8, 2.4)), rect(-.8, -6.2, .8, 6.2, .5))

D = {}
# collectibles
D["loot"] = [K(rect(-7.2, -3.8, 7.2, 5.6, 1.3), line(curve((-2.6, -4), (-2.6, -6.8), (2.6, -6.8), (2.6, -4)), 1.6)), F(rect(-7.2, -.4, 7.2, .7)), W(rect(-5, -1.8, -2.6, 2.4, .5), rect(2.6, -1.8, 5, 2.4, .5))]
D["package"] = tilt(-6, K(rect(-6, -4.2, 6, 6, .9)), F(rect(-.9, -4.2, .9, 6), rect(-6, .1, 6, 1.7)), K(arc(1.6, (0, -4.6), (-1.6, -8.4, -5, -7, -3.6, -5), (-2.6, -4, -1, -4.4, 0, -4.6)), arc(1.6, (0, -4.6), (1.6, -8.4, 5, -7, 3.6, -5), (2.6, -4, 1, -4.4, 0, -4.6))))
D["scoop"] = [K(rect(-7.4, -4.6, 7.4, 4.8, .8)), F(*[rect(x, -3, x + 1.3, 3.2, .3) for x in (-5.9, -3.3)]), W(rect(-.6, -3, 5.9, 3.2, .3)), K(rect(2.1, -3, 3.1, 3.2), rect(.9, -.9, 1.7, 1.1), rect(3.6, -.9, 4.4, 1.1))]
D["card"] = tilt(9, K(rect(-4.9, -6.7, 4.9, 6.7, 1.4)), W(rect(-3.5, -5.3, 3.5, 5.3, .6)), K(star(3.3, 0, -.6)), K(rect(-2, 3.4, 2, 4.5, .4)))
D["magazine"] = [K(rect(-5, -6.6, 5, 6.6, .8)), W(rect(-3.6, -5.2, 3.6, -2.7, .3)), F(star(2.9, .4, 1.9, .6, 8)), K(disc(.4, 1.9, .8))]
D["flamingo"] = [K(line(curve((3.6, 7.4), (3.6, 3.4, -3.4, 4, -3.4, -.4), (-3.4, -5, 2, -6.4, 2.6, -3.6)), 2.7), disc(1.2, -4.6, 2.5), curve((2.4, -6.4), (6.6, -6, 6.8, -3.4), (6.6, -1, 5, .2), (4.8, -2, 2, -2.6))), W(curve((3.4, -5.6), (5.2, -5.4, 5.4, -4), (4.4, -3.4, 3, -3.6))), W(disc(.9, -5.1, .75))]
D["waink"] = [K(*[moved(join(rect(-7, -7, -2.8, -5.3, .4), rect(-7, -7, -5.3, -2.8, .4)), 0, 0, d) for d in (0, 90, 180, 270)]), K(curve((-5, 0), (0, -5.6, 5, 0), (0, 5.6, -5, 0))), W(disc(0, 0, 1.9)), K(disc(0, 0, .9))]
D["streetart"] = tilt(12, K(rect(-3.4, -2.6, 3.4, 7, 1), rect(-2.3, -5, 2.3, -2, .8), rect(-1, -6.8, 1, -4.4, .3)), W(rect(-3.4, .4, 3.4, 3.8)), K(disc(-3.4, -6.4, .8), disc(-5.6, -7.6, .8), disc(-5.8, -5.2, .8)))
D["mural"] = [K(rect(-6.6, -6.4, 4.4, -2, 1), arc(1.7, (4.4, -4.2), (6.9, -4.2), (6.9, -.4), (0, -.4), (0, 2)), rect(-1.4, 1.6, 1.4, 7, 1)), W(rect(-5.2, -5.2, 3, -4, .3))]
D["bookswap"] = [K(poly((0, -7.4), (7.2, -3), (7.2, -1.6), (-7.2, -1.6), (-7.2, -3)), rect(-5.8, -2, 5.8, 4.6, .5), rect(-1, 4, 1, 7.6)), W(rect(-4.4, -.8, -2.4, 3.4), rect(1, -.8, 2.4, 3.4)), F(rect(-2, .4, -.4, 3.4), rect(2.8, .2, 4.4, 3.4))]
D["playlist"] = [K(rect(-7.2, -4.8, 7.2, 4.9, 1.2)), W(rect(-5.6, -3.4, 5.6, .9, 1.6)), K(ring(-2.8, -1.2, 1.7, 1), ring(2.8, -1.2, 1.7, 1), rect(-1.2, -1.7, 1.2, -.7)), F(poly((-3.4, 4.9), (-2.5, 2.4), (2.5, 2.4), (3.4, 4.9)))]
D["watch"] = tilt(28, K(poly((-2.8, -7.6), (2.8, -7.6), (3.4, -3.6), (-3.4, -3.6)), poly((-2.8, 7.6), (2.8, 7.6), (3.4, 3.6), (-3.4, 3.6)), disc(0, 0, 5), rect(4.4, -.9, 6.2, .9, .4)), W(disc(0, 0, 3.4)), K(stroke(1.2, (0, -2), (0, 0), (1.6, .9))))
D["vehicle"] = [K(curve((-7, 5.4), (-7.4, -.2), (-6, -1.2, -5.2, -1.6), (-3.6, -5.6), (0, -6.4, 3.6, -5.6), (5.2, -1.6), (6, -1.2, 7.4, -.2), (7, 5.4)), rect(-6.4, 3, -3.4, 7, .7), rect(3.4, 3, 6.4, 7, .7)), W(poly((-3.6, -1.6), (-2.5, -4.3), (2.5, -4.3), (3.6, -1.6))), W(disc(-4.7, 1.6, 1.25), disc(4.7, 1.6, 1.25)), F(rect(-2.4, .9, 2.4, 2.3, .5))]
D["clothing"] = [K(poly((-2.6, -6), (-7.4, -3), (-5.4, .8), (-4, .2), (-4, 6.2), (4, 6.2), (4, .2), (5.4, .8), (7.4, -3), (2.6, -6))), F(disc(0, -6.4, 2.1, 1.7)), W(star(2.2, 0, 1.8))]
D["meteorite"] = [K(disc(-2, 2.2, 4.9), poly((-5.6, -1.2), (6.8, -7), (2.4, 4.4))), F(stroke(1.1, (1, -1.6), (4.4, -4.6)), disc(-3.4, .9, 1.5), disc(-.6, 4.2, 1.2))]
D["treasure"] = [K(poly((-7, -4.4), (-2.4, -6), (2.4, -4.4), (7, -6), (7, 4.6), (2.4, 6.2), (-2.4, 4.6), (-7, 6.2))), F(rect(-2.8, -5, -2, 5), rect(2, -5, 2.8, 5)), W(stroke(1.1, (-5.6, 3), (-4.4, .9)), stroke(1.1, (-1, .2), (.8, 1))), W(stroke(1.5, (3.8, -2.6), (6, .2)), stroke(1.5, (6, -2.6), (3.8, .2)))]
D["bottle"] = tilt(38, K(rect(-3.5, -1.6, 3.5, 7.6, 2), poly((-3.4, .4), (-1.5, -3), (1.5, -3), (3.4, .4)), rect(-1.5, -6, 1.5, -2)), F(rect(-1.5, -5, 1.5, -4.2)), W(rect(-1.7, .6, 1.7, 5.6, .5)), K(rect(-1, 1.9, 1, 2.6), rect(-1, 3.6, 1, 4.3)))
D["doubloon"] = [K(disc(2.4, -1.6, 5.3)), F(disc(-1.8, 1.4, 6.1)), K(disc(-1.8, 1.4, 5.3)), W(ring(-1.8, 1.4, 4, .8)), W(moved(join(rect(-.8, -2.4, .8, 2.4, .2), rect(-2.4, -.8, 2.4, .8, .2)), -1.8, 1.4, 20))]
D["kenton"] = [K(curve((-5, -6.4), (5, -6.4), (5.2, 0, 2.6, 1.6, 1.1, 1.9), (1.1, 4.6), (3.8, 5, 3.8, 6.8), (-3.8, 6.8), (-3.8, 5, -1.1, 4.6), (-1.1, 1.9), (-2.6, 1.6, -5.2, 0, -5, -6.4)), arc(1.4, (-4.6, -4.6), (-9, -5, -7.4, .4, -3.4, -.4)), arc(1.4, (4.6, -4.6), (9, -5, 7.4, .4, 3.4, -.4))), W(poly((0, -4.8), (1.9, -2.6), (0, -.4), (-1.9, -2.6)))]
D["underwater"] = [K(disc(0, -1, 6), rect(-7.4, -2.8, -4.6, .8, .6), rect(4.6, -2.8, 7.4, .8, .6), poly((-4.6, 3), (4.6, 3), (6.6, 6.8), (-6.6, 6.8))), W(disc(0, -1.4, 3.6)), K(rect(-.5, -5, .5, 2.2), rect(-3.6, -1.9, 3.6, -.9)), F(disc(-3.6, 5.2, .7), disc(0, 5.2, .7), disc(3.6, 5.2, .7))]
D["carpart"] = [K(*[moved(rect(-1.5, -7.2, 1.5, -4, .4), 0, 0, 45 * i) for i in range(8)], disc(0, 0, 5.3)), F(disc(0, 0, 2.5)), K(disc(0, 0, 1))]
D["noflusher"] = [K(rect(-5.6, -7, -2, 1, .8), curve((-4.4, -.6), (6.2, -.6), (6.2, 3, 3.4, 4, 2, 4.4), (2.8, 7), (-3.4, 7), (-2.8, 3), (-4.4, 1.4, -4.4, -.6))), W(rect(-2.6, -2.6, 6.8, -1, .8)), F(rect(-4.6, -5.6, -3, -4.6, .3))]
# activities
D["event"] = [K(poly((-2.1, -7), (2.1, -7), (1.3, 2), (-1.3, 2)), disc(0, 5.2, 1.9)), ]
D["stunt"] = [K(poly((-7, 6), (6.4, 6), (6.4, -.6))), F(poly((1.4, 4.4), (4.8, 4.4), (4.8, 2.4))), K(arc(1.9, (-6.4, 1.6), (-4.6, -5.2, 2, -5.2)), poly((1.4, -8), (6, -5), (1.4, -2.2)))]
D["race"] = tilt(8, K(rect(-6, -7, -4.3, 7.6, .6), bend(rect(-5, -6.4, 6.6, 1.8), lambda x, y: (x, y + .9 * math.sin(x / 2.1)))), W(*[bend(rect(x, y, x + 2.5, y + 2.05), lambda x, y: (x, y + .9 * math.sin(x / 2.1))) for x, y in ((-4, -5.6), (1, -5.6), (-1.5, -3.5), (3.5, -3.5), (-4, -1.4), (1, -1.4))]))
D["drone"] = [K(rect(-2.9, -1.8, 2.9, 2.6, 1.4), stroke(1.7, (-5.2, -2.6), (-2, 0)), stroke(1.7, (5.2, -2.6), (2, 0)), rect(-7.6, -4.6, -2.6, -3, .8), rect(2.6, -4.6, 7.6, -3, .8), rect(-5.9, -4, -4.5, -1.8), rect(4.5, -4, 5.9, -1.8), stroke(1.3, (-2.4, 2), (-4.2, 5.6)), stroke(1.3, (2.4, 2), (4.2, 5.6))), W(disc(0, .5, 1.25))]
D["range"] = [K(curve((-6.4, 7), (-6.4, 1.4, -2.4, 0), (-2.4, -1.4), (-3.4, -7.4, 0, -7.4), (3.4, -7.4, 2.4, -1.4), (2.4, 0), (6.4, 1.4, 6.4, 7))), W(ring(0, 3.6, 2.7, 1)), W(disc(0, -4.4, .9))]
D["bret"] = [K(ring(0, 0, 5.6, 1.6), *[moved(rect(-.8, -7.8, .8, -3.4, .3), 0, 0, 90 * i) for i in range(4)], disc(0, 0, 1.5))]
D["arcade"] = [K(poly((-4.8, -7.2), (4.2, -7.2), (4.2, -4.6), (2.6, -.2), (5.2, 1.4), (5.2, 3), (4.4, 3), (4.4, 7.2), (-4.8, 7.2))), W(poly((-3.2, -4.6), (2.5, -4.6), (1.1, -.6), (-3.2, -.6))), F(rect(-3.2, 1.6, .2, 2.7, .4), rect(1.2, 1.6, 2.6, 2.7, .4)), F(rect(-3.2, -6.4, 2.8, -5.6))]
D["bridge"] = [K(rect(-7.6, -2.2, 7.6, .2), rect(-5.2, -7, -3.6, 4.6), rect(3.6, -7, 5.2, 4.6), arc(1.2, (-4.4, -6.6), (0, .4, 4.4, -6.6)), arc(1.2, (-7.4, -2.4), (-5.6, -4, -4.4, -6.6)), arc(1.2, (7.4, -2.4), (5.6, -4, 4.4, -6.6)), poly((-2.6, 2.2), (2.6, 2.2), (0, 7.2)))]
D["knife"] = [K(rect(-7.6, -5.6, -4.2, 7), rect(4.2, -7, 7.6, 7)), F(*[rect(x, y, x + 1.2, y + 1.3) for x in (-6.5, 5.3) for y in (-3.6, -.6, 2.4)]), K(moved(join(disc(0, 0, 2.1), rect(-.75, -7.4, .75, 7.4, .7), rect(-3.2, -.55, 0, .55, .5)), 0, 0, 12)), W(disc(0, 0, .8))]
D["basejump"] = [K(cut(disc(0, -1.6, 7.4, 5.8), join(rect(-9, -1.4, 9, 9), *[disc(x, -1.2, 1.9, 1.3) for x in (-5, 0, 5)]))), W(both(cut(disc(0, -1.6, 2.5, 4.4), rect(-9, -2.6, 9, 9)), disc(0, -1.6, 7.4, 5.8))), K(stroke(1, (-6.8, -1.6), (0, 5)), stroke(1, (6.8, -1.6), (0, 5)), stroke(1, (0, -2), (0, 5)), rect(-1.7, 3.6, 1.7, 7.4, .8))]
D["hoop"] = [K(disc(0, 0, 6.8)), F(rect(-.6, -6.8, .6, 6.8), rect(-6.8, -.6, 6.8, .6), arc(1.2, (-4.6, -5.4), (-.6, 0, -4.6, 5.4)), arc(1.2, (4.6, -5.4), (.6, 0, 4.6, 5.4)))]
D["fishing"] = [K(curve((-7.2, .2), (-3.6, -5.4, 2.6, -3.8, 3.8, -.6), (7.4, -4.2), (6.4, .2, 7.4, 4.4), (3.8, 1.2), (2.4, 4.2, -3.8, 5.4, -7.2, .2)), poly((-2, -3), (1.4, -6.2), (2.4, -2.4))), W(disc(-4.2, -.6, .95)), F(arc(1, (-1.8, -2.4), (-.4, .2, -1.8, 2.8)))]
D["hunting"] = [K(curve((0, -.8), (3.4, -.8, 5.4, 3, 4.6, 5.4), (3.6, 7.4, 1.4, 5.8, 0, 5.8), (-1.4, 5.8, -3.6, 7.4, -4.6, 5.4), (-5.4, 3, -3.4, -.8, 0, -.8)), moved(disc(0, 0, 1.7, 2.5), -5.8, -.8, -24), moved(disc(0, 0, 1.7, 2.5), 5.8, -.8, 24), moved(disc(0, 0, 1.8, 2.7), -2.3, -4.6, -8), moved(disc(0, 0, 1.8, 2.7), 2.3, -4.6, 8))]
D["meditation"] = [K(*[moved(curve((0, 4), (-3 * k, -1, 0, -8 * h), (3 * k, -1, 0, 4)), 0, 1, d) for d, k, h in ((0, 1.1, .9), (-38, 1, .85), (38, 1, .85), (-72, .9, .85), (72, .9, .85))]), F(both(ring(0, 1, 9, .1), rect(0, 0, .1, .1))), W(curve((0, 3.6), (-1.6, 0, 0, -3.8), (1.6, 0, 0, 3.6)))]
D["portal"] = [K(line(curve((.4, .2), (.6, -2, 3.4, -1.4, 3, 1), (2.4, 4.6, -3.6, 4.2, -3.8, -.2), (-4, -5.4, 3.6, -7.2, 6.2, -2.4)), 2.1), line(curve((-6.6, 2.2), (-5, 7, 2.6, 8, 5.6, 3.6)), 2))]
D["carmeet"] = [K(disc(0, 0, 7)), W(ring(0, 0, 5.1, 1)), W(*[moved(poly((-.6, -1), (.6, -1), (1.2, -4.4), (-1.2, -4.4)), 0, 0, 72 * i) for i in range(5)]), W(disc(0, 0, 1.3))]
# crime
D["gang"] = [K(curve((-6, -2.6), (-6, -9.2, 6, -9.2, 6, -2.6), (6, .6, 4, 1.4, 3.6, 2.2), (3.6, 5.4), (-3.6, 5.4), (-3.6, 2.2), (-4, 1.4, -6, .6, -6, -2.6))), F(disc(-2.6, -2, 1.7), disc(2.6, -2, 1.7), poly((0, -.2), (1, 1.6), (-1, 1.6))), F(rect(-1.8, 3, -1, 5.6), rect(1, 3, 1.8, 5.6))]
D["bank"] = [K(curve((-2.4, -4), (-7, 0, -7.2, 6.4, 0, 6.4), (7.2, 6.4, 7, 0, 2.4, -4)), poly((-2.6, -4.6), (-3.6, -7.2), (-1, -6.4), (1, -6.4), (3.6, -7.2), (2.6, -4.6))), F(rect(-2.8, -4.7, 2.8, -3.8)), W(moved(bill(), 0, 1.4, 0, .66))]
D["safe"] = [K(disc(0, 0, 6.6), poly((-1.7, -8.2), (1.7, -8.2), (0, -5.6))), W(*[moved(rect(-.5, -5.5, .5, -3.6 if i % 3 else -3.1), 0, 0, 30 * i) for i in range(12)]), F(disc(0, 0, 2.5)), K(moved(rect(-.55, -2.1, .55, .4, .4), 0, 0, 40))]
D["smash"] = tilt(-40, K(rect(-5.2, -6.2, 4, -1.8, .7), poly((4, -5.6), (7, -4), (4, -2.4)), rect(-1.9, -2, .9, 8, .9)), W(rect(-4, -5, 2.6, -4, .3)))
D["store"] = [K(rect(-6, -1.6, 6, 5.8, .4)), W(*[both(poly((-6, -6.6), (6, -6.6), (7.4, -1.4), (-7.4, -1.4)), rect(x, -7, x + 3, 0)) for x in (-7.5, -1.5, 4.5)]), K(*[both(poly((-6, -6.6), (6, -6.6), (7.4, -1.4), (-7.4, -1.4)), rect(x, -7, x + 3, 0)) for x in (-4.5, 1.5)]), K(line(poly((-6, -6.6), (6, -6.6), (7.4, -1.4), (-7.4, -1.4)), 1)), F(rect(-4.4, .4, -.6, 3.6)), F(rect(1, .4, 4.2, 5.8))]
D["store:convenience-store"] = D["store"]
D["store:liquor-store"] = [K(rect(-3, -1.8, 3, 7, .9), poly((-3, -.6), (-1.2, -3.8), (1.2, -3.8), (3, -.6)), rect(-1.2, -7.6, 1.2, -3)), F(rect(-1.2, -6.1, 1.2, -5.3)), W(rect(-3, .8, 3, 4.8)), K(star(1.7, 0, 2.9))]
D["fence"] = [K(rect(-6.8, -7, 6.8, -5.2, .8), rect(-4.4, -6, -3, -2), rect(3, -6, 4.4, -2), rect(-.7, -6, .7, 3), disc(-3.7, -.9, 2.6), disc(3.7, -.9, 2.6), disc(0, 4.4, 2.6)), W(disc(-4.4, -1.6, .75), disc(3, -1.6, .75), disc(-.7, 3.7, .75))]
D["kittylab"] = [K(curve((-6.2, -7), (-2.4, -4.6), (0, -5.2, 2.4, -4.6), (6.2, -7), (6.2, 0), (6, 5.4, 0, 5.8), (-6, 5.4, -6.2, 0))), F(moved(disc(0, 0, 1.5, .95), -2.6, -.4, 14), moved(disc(0, 0, 1.5, .95), 2.6, -.4, -14)), W(poly((-1.1, 1.6), (1.1, 1.6), (0, 2.8))), F(stroke(.7, (-2.2, 2.8), (-6.6, 2.2)), stroke(.7, (2.2, 2.8), (6.6, 2.2)))]
D["towatm"] = [K(rect(-1.2, -7.4, 1.2, -4), ring(0, -3.2, 2, 1.2), arc(2.5, (0, -1.4), (0, 1), (4.4, 1.6, 4.2, 4.6, .4, 5.4), (-3, 5.6, -4.2, 4, -4, 2.2)), poly((-5.8, 3), (-3.8, -.8), (-1.8, 3)))]
D["payday"] = tilt(-10, K(rect(-7, -4.4, 7, 3.8, .7)), W(rect(-5.8, -3.2, 5.8, 2.6, .4)), K(disc(0, -.3, 2.2), disc(-4.2, -.3, .8), disc(4.2, -.3, .8)), F(moved(bill(), 0, -.3, 0, .28)))
D["weapon"] = [K(*[join(curve((x - 1.7, -2.6), (x - 1.7, -5.4, x, -7.4), (x + 1.7, -5.4, x + 1.7, -2.6)), rect(x - 1.7, -1.8, x + 1.7, 4.2), rect(x - 2, 4.8, x + 2, 6.2, .3)) for x in (-4.5, 0, 4.5)])]
# places
D["safehouse"] = [K(rect(-5.8, -1.4, 5.8, 6.8, .6)), W(rect(-4.3, -1.4, 4.3, 5.3)), K(line(poly((-7, -.8), (0, -6.2), (7, -.8), close=False), 2.5), poly((-5, -1.2), (0, -5), (5, -1.2))), K(curve((-1.7, 6), (-1.7, 3), (-1.7, 1, 0, 1), (1.7, 1, 1.7, 3), (1.7, 6))), W(disc(0, -2.6, .9))]
D["hotel"] = [K(rect(-7.4, -5, -5.6, 5.4, .5), rect(-7, .6, 7.4, 3.6, .8), rect(5.6, 1, 7.4, 5.4, .5), rect(-1.6, -3, 7, 1.4, 1.6), disc(-3.6, -1.4, 1.7))]
D["shop:ammu-nation"] = tilt(-8, K(rect(-7.6, -4.4, 1.4, -2.2, .4), rect(-7.2, -5.4, -6, -4), rect(-2, -4.8, 2.6, .2, .9), curve((1.4, -4.4), (3.6, -4.6, 4.4, -6.4), (5.6, -5.6), (5.2, -3.8, 4.8, -2.4), (7.6, 1, 7, 6), (3.6, 6.4), (3.4, 2.4, 1.6, .2)), line(curve((-1.4, .2), (-1.2, 3, 2.4, 2.2)), 1.1)), W(rect(-1, -3.7, 1.7, -2.9, .3), rect(-1, -1.9, 1.7, -1.1, .3)))
D["shop:atm"] = [K(rect(-6, -7, 6, 1.6, 1)), W(rect(-4.4, -5.4, 4.4, -1.4, .4)), K(rect(-3.2, -4.4, 1, -3.7), rect(-3.2, -3, -.6, -2.3)), F(rect(-4.2, -.4, 4.2, .4)), K(rect(-3.6, 1, 3.6, 7.2, .4)), W(rect(-2.5, 1, 2.5, 6.1)), K(moved(bill(), 0, 3.3, 0, .36))]
D["shop:clothes-shop"] = [K(arc(1.6, (-1.8, -5.2), (-1.8, -7.8, 1.8, -7.8, 1.6, -5.2), (1.4, -3.8, 0, -4, 0, -2)), line(poly((0, -2), (6.8, 3), (-6.8, 3)), 1.8)), K(rect(-3.6, 3.6, 3.6, 7, .4))]
D["shop:shoe-shop"] = [K(curve((-6.8, 2.6), (-7, -4.8), (-5.6, -5.4), (-4.6, -3.6, -2.4, -4), (-1.4, -5.4), (.2, -5), (2.2, -1, 6, -.4), (7.4, 0, 7.4, 2.6)), rect(-7.2, 3.4, 7.6, 5.8, 1)), W(stroke(1.1, (-1.4, -2.2), (.6, -3.4)), stroke(1.1, (.4, -.4), (2.2, -1.7))), F(rect(-6.9, .9, -3.6, 1.9, .4))]
D["shop:hair-salon"] = [K(ring(-4, 4.6, 2.7, 1.4), ring(4, 4.6, 2.7, 1.4), poly((-3.4, 2.2), (-1.8, 3), (5.4, -6.6), (3.4, -7)), poly((3.4, 2.2), (1.8, 3), (-5.4, -6.6), (-3.4, -7))), F(disc(0, -.4, .7))]
D["shop:tattoo-parlour"] = [K(curve((0, 6.8), (-9, 1, -7.4, -5.8, -3.6, -5.8), (-1.4, -5.8, -.4, -4.6, 0, -3.6), (.4, -4.6, 1.4, -5.8, 3.6, -5.8), (7.4, -5.8, 9, 1, 0, 6.8))), W(moved(rect(-7.8, -1.5, 7.8, 1.5, .3), 0, -.4, -10)), K(*[moved(rect(x, -.5, x + 2.2, .4), 0, -.4, -10) for x in (-5, -1.1, 2.8)])]
D["shop:gas-station"] = [K(rect(-6, -6.8, 2.2, 6.8, .9), arc(1.5, (2.4, .4), (4.8, .4), (4.8, 4), (4.8, 5.8, 6.4, 5.6, 6.4, 4), (6.4, -2.6), (4, -5.2))), W(rect(-4.5, -5.2, .7, -1.4, .4)), F(rect(-4.5, 4.4, .7, 5.2))]
D["shop:ev-charger"] = [K(poly((2.2, -7.6), (-5.4, 1.2), (-.8, 1.2), (-2.4, 7.6), (5.4, -1.6), (.6, -1.6)))]
D["shop:mod-shop"] = tilt(45, K(rect(-1.6, -3, 1.6, 7.6, 1.5), cut(disc(0, -4, 3.9), rect(-1.5, -9, 1.5, -4))), F(disc(0, 5.6, .7)))
D["shop:car-wash"] = [K(curve((-7, 6.8), (-7, 3), (-5.2, 2), (-3.4, -1, 0, -1), (3.4, -1, 5.2, 2), (7, 3), (7, 6.8))), W(poly((-3.4, 2.2), (-2.1, .5), (2.1, .5), (3.4, 2.2))), W(disc(-4.8, 4.5, .9), disc(4.8, 4.5, .9)), K(*[curve((x, y - 3.4), (x + 2, y - .6, x, y), (x - 2, y - .6, x, y - 3.4)) for x, y in ((-4.8, -3.2), (0, -4), (4.8, -3.2))])]
D["shop:vehicle-rental"] = tilt(-38, K(disc(-4.2, 0, 3.8), rect(-1, -1.2, 7.8, 1.2, .3), rect(3, .4, 4.6, 3.4, .2), rect(6, .4, 7.8, 3.8, .2)), F(disc(-4.9, 0, 1.4)))
D["shop:vehicle-request"] = [K(rect(-5.4, -5.6, 5.4, 7, .9), rect(-2.4, -7.2, 2.4, -4, .7)), W(rect(-4, -3.4, 4, 5.6, .3)), K(rect(-2.8, -1.9, 2.8, -.9), rect(-2.8, .6, 2.8, 1.6), rect(-2.8, 3.1, .8, 4.1))]
D["shop:electronics"] = [K(rect(-7, -4, 7, 5.8, 1.1), stroke(1.4, (-3, -7), (0, -4), (3.4, -7.4))), W(rect(-5.4, -2.4, 3, 4.2, .8)), K(disc(4.9, -1.2, 0.01)), F(disc(5, -1.3, .8), disc(5, 1.4, .8))]
D["shop:phone-store"] = tilt(10, K(rect(-3.9, -7.2, 3.9, 7.2, 1.5)), W(rect(-2.6, -5.4, 2.6, 4, .3)), F(disc(0, 5.6, .8)))
D["shop"] = [K(poly((-5.6, -2.4), (5.6, -2.4), (6.4, 6.6), (-6.4, 6.6)), arc(1.5, (-2.8, -2), (-2.8, -7.8, 2.8, -7.8, 2.8, -2))), F(arc(1.1, (-2.8, .6), (0, 4.4, 2.8, .6)))]
D["food:street-food"] = [K(rect(-7.2, .6, 7.2, 5.4, 2.4), rect(-7, -4.6, 7, .6, 2.6)), F(rect(-7.6, -1.5, 7.6, 1.5, 1.5)), K(rect(-6.8, -1, 6.8, 1.1, 1)), W(arc(1, (-5.8, 0), (-4.4, -2, -2.9, 0), (-1.4, 2, 0, 0), (1.4, -2, 2.9, 0), (4.4, 2, 5.8, 0)))]
D["food:bar"] = [K(poly((-6.8, -5.6), (6.8, -5.6), (.9, 1.2), (.9, 5.2), (3.8, 6.8), (-3.8, 6.8), (-.9, 5.2), (-.9, 1.2)), stroke(1.1, (2, -4), (4.8, -8))), F(poly((-3.6, -4.2), (3.6, -4.2), (2.4, -2.8), (-2.4, -2.8)))]
D["food:caf-and-takeout"] = [K(poly((-4.6, -3), (4.6, -3), (3.4, 7), (-3.4, 7)), rect(-5.6, -5.8, 5.6, -3.4, .7), rect(-4, -7.2, 4, -5, .6)), W(poly((-4.2, -.6), (4.2, -.6), (3.7, 3.4), (-3.7, 3.4))), K(disc(0, 1.4, 1.3))]
D["food:food-and-drink"] = [K(curve((-6.8, -1.6), (-6.6, -6.8, 0, -6.8), (6.6, -6.8, 6.8, -1.6)), rect(-7.2, -.6, 7.2, 1.7, 1), rect(-6.8, 2.7, 6.8, 6.2, 1.6)), W(*[moved(disc(0, 0, .85, .5), x, y, d) for x, y, d in ((-3, -3.8, -25), (0, -5, 0), (3, -3.8, 25))])]
D["food:nightclub"] = [K(rect(-.7, -7.8, .7, -5), disc(0, .8, 6.3)), F(*[both(disc(0, .8, 5.1), rect(x, y, x + 1.9, y + 1.9)) for x, y in ((-3.9, -1.7), (.9, -1.7), (-1.5, -4.1), (-1.5, .7), (3.3, .7), (.9, 3.1), (-3.9, 3.1))]), W(star(2, 5, -4.2, .28, 4))]
D["food"] = D["food:food-and-drink"]
D["transport:bus-stop"] = [K(rect(-5.8, -6.8, 5.8, 5, 1.6), rect(-4.8, 4, -2.6, 7, .5), rect(2.6, 4, 4.8, 7, .5), rect(-7.4, -3.4, -5.6, .2, .5), rect(5.6, -3.4, 7.4, .2, .5)), W(rect(-4.4, -4.6, 4.4, .4, .6)), F(disc(-3.3, 2.7, .95), disc(3.3, 2.7, .95))]
D["transport:station"] = [K(rect(-5.2, -7, 5.2, 4.2, 2.6), poly((-4.4, 4.8), (-2.6, 4.8), (-4.8, 7.6), (-6.8, 7.6)), poly((4.4, 4.8), (2.6, 4.8), (4.8, 7.6), (6.8, 7.6))), W(rect(-3.7, -4, -.5, -.4, .5), rect(.5, -4, 3.7, -.4, .5)), F(disc(0, 1.9, 1.2)), F(rect(-2, -6, 2, -5.2, .3))]
D["transport:airport"] = tilt(45, K(rect(-1.4, -8, 1.4, 7, 1.4), poly((-1, -2.6), (-7.8, 2), (-7.8, 3.8), (-1, 1.8)), poly((1, -2.6), (7.8, 2), (7.8, 3.8), (1, 1.8)), poly((-.8, 4.2), (-3.4, 6.2), (-3.4, 7.4), (0, 6.6), (3.4, 7.4), (3.4, 6.2), (.8, 4.2))))
D["transport:helipad"] = [K(ring(0, 0, 7.4, 1.5), rect(-3.6, -4, -1.6, 4, .3), rect(1.6, -4, 3.6, 4, .3), rect(-2.6, -1, 2.6, 1))]
D["transport:parking-garage"] = [K(cut(join(rect(-4.2, -6.6, -1.2, 6.8, .4), rect(-4.2, -6.6, 5, 2.2, 4.2), rect(-4.2, -6.6, 0, 2.2, .4)), rect(-1.4, -3.8, 2.3, -.6, 1.6)))]
D["transport:marina"] = [K(poly((-.7, -7.6), (-.7, 1.8), (-6.4, 1.8)), poly((.9, -5.6), (6, 1.8), (.9, 1.8)), curve((-7.2, 3.2), (7.2, 3.2), (5.6, 6.8, 3.6, 6.8), (-4, 6.8), (-6, 6.8, -7.2, 3.2)))]
D["transport:ferry"] = [K(poly((-7.4, .6), (7.4, .6), (4.8, 4.2), (-4.8, 4.2)), rect(-4.8, -3, 4.8, 1, .6), rect(-1.8, -7, 1.6, -2, .4), arc(1.6, (-7.2, 6.4), (-5.2, 4.8, -3.4, 6.4), (-1.6, 8, 0, 6.4), (1.6, 4.8, 3.4, 6.4), (5.2, 8, 7.2, 6.4))), W(disc(-2.8, -.9, .85), disc(0, -.9, .85), disc(2.8, -.9, .85))]
D["transport"] = D["transport:bus-stop"]
D["civic:police-station"] = [K(rounded(star(6.6, inner=.62, n=6), .7)), W(ring(0, 0, 3.4, 1)), W(star(1.9))]
D["civic:fire-station"] = [K(curve((.6, -7.8), (1.4, -4, 6.2, -2, 6, 2.6), (5.8, 5.8, 3, 7.4, 0, 7.4), (-3.4, 7.4, -6, 5.6, -6, 2.2), (-6, -.6, -4.4, -2, -4, -4), (-2.6, -3, -2, -2, -1.8, -.8), (.2, -2.4, 1, -5, .6, -7.8))), F(curve((.2, .6), (1.4, 2, 3, 2.8, 2.6, 4.6), (2.2, 6.2, -2.2, 6.2, -2.6, 4.4), (-2.8, 2.8, -.4, 2.4, .2, .6)))]
D["civic:hospital"] = [K(rect(-2.4, -7, 2.4, 7, .8), rect(-7, -2.4, 7, 2.4, .8))]
D["civic"] = [K(poly((0, -7.4), (7.2, -3.2), (7.2, -1.8), (-7.2, -1.8), (-7.2, -3.2)), *[rect(x, -1, x + 2, 4.4) for x in (-5.6, -1, 3.6)], rect(-7, 5, 7, 7, .3))]
D["leisure:gym"] = [K(rect(-4, -1.1, 4, 1.1), rect(-5.6, -5, -3, 5, .8), rect(3, -5, 5.6, 5, .8), rect(-7.8, -3, -6.1, 3, .6), rect(6.1, -3, 7.8, 3, .6))]
D["leisure:golf"] = [K(rect(-2.6, -7.4, -1.1, 5.2, .4), poly((-1.6, -7.4), (6, -4.4), (-1.6, -1.4)), disc(-1.6, 5.6, 5.6, 1.7)), W(disc(4.4, 3.2, 1.7))]
D["leisure:cinema"] = [K(rect(-6.8, -1.6, 6.8, 6.6, .7), moved(rect(-6.8, -1.4, 7, 1.4, .3), 0, -4.4, -10)), W(*[moved(poly((x, -1.4), (x + 2.2, -1.4), (x + 1, 1.4), (x - 1.2, 1.4)), 0, -4.4, -10) for x in (-4.6, -.2, 4.2)]), F(poly((-1.6, .4), (2.6, 2.6), (-1.6, 4.8)))]
D["leisure"] = [K(rounded(star(6.2, inner=.5), .7))]
D["building:landmark"] = [K(rect(-1, -8, 1, -5), poly((-2.4, -5.4), (2.4, -5.4), (3, -1.4), (-3, -1.4)), rect(-4.4, -1.8, 4.4, .2, .3), poly((-3, .6), (3, .6), (4.2, 7), (-4.2, 7))), F(rect(-.9, -4, .9, -2.2), rect(-1.2, 4, 1.2, 7))]
D["building:city-town"] = [K(rect(-7.2, -.6, -2.6, 6.8), rect(-3, -7.2, 2.4, 6.8), rect(2, -3, 7.2, 6.8)), F(*[rect(x, y, x + 1.2, y + 1.4) for x, y in ((-5.6, 1), (-5.6, 3.8), (-1.6, -5.4), (.2, -5.4), (-1.6, -2.6), (.2, -2.6), (-1.6, .2), (.2, .2), (4, -1.2), (4, 1.6), (4, 4.2))])]
D["building"] = D["building:city-town"]
D["nature"] = [K(poly((0, -7.6), (4.6, -1.8), (2.8, -1.8), (6, 3.6), (1.1, 3.6), (1.1, 7), (-1.1, 7), (-1.1, 3.6), (-6, 3.6), (-2.8, -1.8), (-4.6, -1.8)))]
D["roadworks"] = [K(poly((-1.5, -7.2), (1.5, -7.2), (4.9, 4.4), (-4.9, 4.4)), rect(-7, 4.2, 7, 6.8, .7)), W(poly((-2.5, -3.6), (2.5, -3.6), (3.1, -1.5), (-3.1, -1.5)), poly((-3.6, .4), (3.6, .4), (4.2, 2.5), (-4.2, 2.5)))]
D["landmarks"] = [K(rounded(star(6.4, y=.5), .6))]
# secrets
egg = curve((0, -7.2), (3.6, -7.2, 5.8, -1.4, 5.8, 1.6), (5.8, 5.2, 3.2, 7, 0, 7), (-3.2, 7, -5.8, 5.2, -5.8, 1.6), (-5.8, -1.4, -3.6, -7.2, 0, -7.2))
D["easteregg"] = [K(egg), F(both(egg, line(poly((-7, 1.4), (-4.2, -1), (-1.4, 1.4), (1.4, -1), (4.2, 1.4), (7, -1), close=False), 1.5))), W(disc(-2.2, 4.2, .8), disc(.4, 4.6, .8), disc(2.8, 3.8, .8), disc(0, -4.2, .8))]
D["other"] = [K(disc(-4.6, 0, 1.8), disc(0, 0, 1.8), disc(4.6, 0, 1.8))]

GROUPS = {"collectibles": "coin", "activities": "hex", "crime": "shield", "places": "tile", "other": "cap"}
TINT = {"yellow": "loot doubloon bank transport:airport shop:vehicle-rental building:city-town safehouse", "cream": "magazine waink streetart mural bookswap playlist noflusher treasure gang payday meditation building:landmark landmarks shop:vehicle-request other building civic",
        "green": "scoop watch safe shop:atm leisure:golf hunting nature shop:ev-charger", "coral": "weapon shop:ammu-nation bret range civic:fire-station civic:hospital", "blue": "package towatm race drone knife basejump transport hotel civic:police-station shop:electronics shop:phone-store shop:car-wash",
        "violet": "event easteregg portal meteorite kenton food:nightclub leisure:cinema store:liquor-store", "pink": "flamingo clothing carmeet arcade kittylab shop:clothes-shop shop:hair-salon shop:tattoo-parlour shop:shoe-shop shop",
        "orange": "vehicle hoop smash store stunt bridge carpart roadworks food shop:gas-station shop:mod-shop leisure", "teal": "card fence bottle underwater fishing transport:marina transport:ferry leisure:gym"}
KINDS = json.loads((ROOT / "data" / "locations.json").read_text())["categories"]
GROUP = {c["slug"]: c["group"].lower() for c in KINDS} | {k: "places" for k in ("roadworks", "landmarks", "shop", "food", "transport", "civic", "leisure", "building", "nature", "hotel")} | {"store": "crime"} if sys.version_info >= (3, 9) else {}

def build():
    tint = {k: c for c, ks in TINT.items() for k in ks.split()}; paths, colors, pins = [], [INK, CREAM, *COLORS.values()], {}
    def n(p):
        t = text(moved(p, SIZE / 2, SIZE / 2), GRID)
        if t not in paths: paths.append(t)
        return paths.index(t)
    for kind, drawing in D.items():
        outer, inner = SHAPES[GROUPS[GROUP[kind]]]; c = 2 + list(COLORS).index(tint.get(kind) or tint[kind.split(":")[0]])
        up = -.5 if GROUPS[GROUP[kind]] == "shield" else 0; k = {"shield": .86, "hex": .9, "cap": .86, "coin": .92, "tile": .96}[GROUPS[GROUP[kind]]]
        pins[kind] = [[n(outer), 0], [n(inner), c]] + [[n(moved(p, 0, up, 0, k)), {"k": 0, "w": 1, "f": c}[t]] for p, t in drawing if text(p, GRID)]
    pins["landmark"] = pins["landmarks"]                      # the Apple app's name for it
    missing = [c["slug"] for c in KINDS if c["slug"] not in pins and c["slug"].split(":")[0] not in pins]; assert not missing, missing
    return {"credit": "Pins drawn for Leonida Atlas by tools/build_pins.py.", "size": SIZE, "grid": GRID, "colors": colors, "paths": paths, "pins": pins}

def sheet(a, out):
    import re
    def path(d):
        p = skia.Path()
        for run in filter(None, d.split("z")):
            v = [int(x) / a["grid"] for x in re.findall(r"-?\d+", run)]; x, y = v[:2]; p.moveTo(x, y)
            for i in range(2, len(v), 2): x += v[i]; y += v[i + 1]; p.lineTo(x, y)
            p.close()
        return p
    P = [path(d) for d in a["paths"]]; rgb = lambda h: skia.Color(int(h[1:3], 16), int(h[3:5], 16), int(h[5:7], 16)); kinds = list(a["pins"]); cols = 11; cw, ch = 176, 150
    s = skia.Surface(cols * cw, math.ceil(len(kinds) / cols) * ch); c = s.getCanvas(); c.clear(rgb("#D9E3C9")); f = skia.Font(skia.Typeface("Helvetica"), 13)
    for i, k in enumerate(kinds):
        x, y = i % cols * cw, i // cols * ch
        for dx, dy, px in ((8, 8, 96), (112, 14, 52), (118, 78, 26), (150, 82, 18)):
            c.save(); c.translate(x + dx, y + dy); c.scale(px / a["size"], px / a["size"])
            for p, t in a["pins"][k]: c.drawPath(P[p], skia.Paint(AntiAlias=True, Color=rgb(a["colors"][t])))
            c.restore()
        c.drawString(k, x + 8, y + 126, f, skia.Paint(AntiAlias=True, Color=rgb("#1B1326")))
    s.makeImageSnapshot().save(out)

if __name__ == "__main__":
    a = build(); f = ROOT / "web" / "pins.json"; f.write_text(json.dumps(a, separators=(",", ":")) + "\n"); print(f.relative_to(ROOT), f.stat().st_size // 1024, "KB,", len(a["pins"]), "kinds")
    if len(sys.argv) > 1: sheet(a, sys.argv[1])
