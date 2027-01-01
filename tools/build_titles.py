#!/usr/bin/env python3
"""Draw the ten areas' lettered titles for the opening view: web/titles.json, used by both apps.

Original artwork: each name is set in a typeface with an open licence (SIL OFL 1.1, listed in FONTS and DATA_LICENSES.md), turned into outlines,
then bent, tilted, coloured, outlined and given a small drawn motif here. No font files are shipped, and nothing is taken from the game's own art.

titles.json: "scale" = [zoom, size] stops (straight lines between them); "fade" = the zooms over which the plain names take over; per title its
"name", "box" [x, y, width, height] round the area's own point (screen points at size 1) and "layers", bottom to top: [path, day colour, night colour].
"grid": path units per point. Paths are "M x y l dx dy dx dy … z" in whole numbers and nothing else, so either app can read them in a few lines.

Needs: pip install skia-python      Usage: python3 tools/build_titles.py [folder for the downloaded fonts]
"""
import json, math, sys, tempfile, urllib.request
from pathlib import Path
import skia
from drawing import bend, both, curve, cut, disc, fat, join, line, moved, plate, poly, rect, text

ROOT = Path(__file__).resolve().parent.parent
CACHE = Path(sys.argv[1]) if len(sys.argv) > 1 else Path(tempfile.gettempdir()) / "atlas-fonts"
FONTS = {"Bungee": "bungee/Bungee-Regular", "Righteous": "righteous/Righteous-Regular", "Pacifico": "pacifico/Pacifico-Regular", "Alfa Slab One": "alfaslabone/AlfaSlabOne-Regular",
         "Shrikhand": "shrikhand/Shrikhand-Regular", "Spicy Rice": "spicyrice/SpicyRice-Regular", "Carter One": "carterone/CarterOne", "Saira Stencil One": "sairastencilone/SairaStencilOne-Regular",
         "Rye": "rye/Rye-Regular", "Titan One": "titanone/TitanOne-Regular"}
INK, CREAM, GRID = "#1B1326", "#FFF4DC", 10
SCALE = [[7, .17], [8, .365], [9, .74], [10, 1], [11, 1.2]]      # whole zooms: MapLibre looks at no others
FADE = [10.4, 10.7]

def face(name):
    f = CACHE / (FONTS[name].split("/")[1] + ".ttf")
    if not f.exists():
        CACHE.mkdir(parents=True, exist_ok=True)
        f.write_bytes(urllib.request.urlopen(f"https://raw.githubusercontent.com/google/fonts/main/ofl/{FONTS[name]}.ttf", timeout=40).read())
    return skia.Typeface.MakeFromFile(str(f))

# ---------- lettering ----------
def word(font, text, size, track=0, grow=0, letters=None, gap=1.3):
    """A word as one shape, its baseline at 0 and its middle at 0. `letters`: {place: (dx, dy, degrees, size)} shifts single letters. `gap` 0: joined-up writing."""
    f = skia.Font(face(font), size); x, parts = 0, []
    for i, (g, w) in enumerate(zip(f.textToGlyphs(text), f.getWidths(f.textToGlyphs(text)))):
        dx, dy, deg, k = (letters or {}).get(i, (0, 0, 0, 1))
        p = skia.Path(f.getPath(g) or skia.Path()); x += dx
        parts.append(moved(moved(p, -w / 2, 0), x + w * k / 2, dy, deg, k)); x += w * k + track
    parts = [fat(q, grow) if grow else skia.Simplify(q) or q for q in parts]
    if gap: parts = [apart(q, n, gap) for q, n in zip(parts, parts[1:])] + parts[-1:]
    p = join(*parts); return moved(p, -p.computeTightBounds().centerX(), 0)
def apart(p, over, gap=1.3): return cut(p, fat(over, gap))          # a line of outline is left between two shapes that would touch
def top(p): return p.computeTightBounds().top()
def low(p): return p.computeTightBounds().bottom()
def left(p): return p.computeTightBounds().left()
def right(p): return p.computeTightBounds().right()
def arch(r): return lambda x, y: (math.sin(x / r) * (r - y), r - math.cos(x / r) * (r - y))
def rise(k, grow=0): return lambda x, y: (x, y * (1 + grow * x) - k * x)      # climbs to the right; `grow`: and gets taller
def wave(a, l, at=0): return lambda x, y: (x, y + a * math.sin((x + at) / l * 2 * math.pi))

def sign(body, face_layers, edge=3.8, drop=(1.9, 3.8), rim=2, motif=None, night=None):
    """A title from its lettering: rim, black outline with a solid shadow to the lower right, then the colours. `motif`: the drawing that goes with it, behind the letters."""
    out = fat(join(body, motif) if motif else body, edge); ink = plate(join(out, *[moved(out, drop[0] * t, drop[1] * t) for t in (.25, .5, .75, 1)])); n = 0
    while motif and face_layers[n][0] is not body: n += 1
    return [(fat(ink, rim), CREAM, night or "#3B2A4D"), (ink, INK, INK)] + face_layers[:n] + ([(both(fat(body, 1.5), motif), INK, INK)] if motif else []) + face_layers[n:]
def lit(body, color, night=None, by=(1.5, 1.9)): return (cut(body, moved(body, *by)), color, night or color)      # light on the upper left edges

# ---------- the ten ----------
def vice_city():
    """Block capitals like a hotel sign, in the bands of a sunset, a half sun behind."""
    a, b = word("Bungee", "VICE", 46, -1), word("Bungee", "CITY", 46, -1)
    b = moved(b, 0, 38, sx=(right(a) - left(a)) / (right(b) - left(b)), sy=1); t = bend(join(a, b), rise(.09))
    sun = cut(disc(18, -34, 25), rect(-60, -33, 90, 60)); rays = [(sun, "#FFC93C", "#FFC93C")]
    bands = [both(t, bend(rect(-90, y0, 90, y1), rise(.09))) for y0, y1 in ((-14, 6), (6, 22), (22, 60))]
    return sign(t, rays + [(t, "#FFB14A", "#FFB84F"), (bands[0], "#FF8552", "#FF8D58"), (bands[1], "#FF5C7A", "#FF6885"), (bands[2], "#F0428F", "#F7559D"), lit(t, "#FFE9B8")], motif=sun)
def vice_beach():
    """Rounded deco letters in pool blue, a parasol beside the short word."""
    a, b = word("Righteous", "Vice", 44, 3.6, .9), word("Righteous", "Beach", 44, 2.6, .9)
    a, b = moved(a, -20, 0), moved(b, 4, 37); t = join(apart(a, b), b); low_half = both(t, join(rect(-90, -13, 90, 6), rect(-90, 23, 90, 60)))
    at = lambda p: moved(p, 45, -13, 18); dome = cut(disc(0, 0, 17, 18), join(rect(-30, 0, 30, 30), *[disc(x, 1.5, 3.1, 3.6) for x in (-14, -4.7, 4.7, 14)])); pole = at(rect(-1.4, -3, 1.4, 15, 1.4))
    gore = both(dome, disc(0, 0, 6.6, 18)); sides = cut(both(dome, disc(0, 0, 12.5, 18)), gore)
    return sign(t, [(pole, CREAM, CREAM), (at(dome), "#FF7D6B", "#FF8877"), (at(sides), CREAM, CREAM), (at(gore), "#FF7D6B", "#FF8877"), (t, "#86E6DA", "#86E9DD"), (low_half, "#35BFC6", "#3AC9CF"), lit(t, "#F3FFF6")], motif=join(pole, at(dome)))
def palm(x, y, k=1, lean=5):
    """A palm: trunk and five leaves."""
    trunk = line(curve((x, y), (x + lean * .1 * k, y - 11 * k, x + lean * k, y - 22 * k)), 3.4 * k); cx, cy = x + lean * k, y - 22 * k; leaves = []
    for dx, dy, h in ((-15, 5, -9), (-10, 12, -3), (15, 6, -9), (11, 13, -3), (3, -9, -9)):
        tip = (cx + dx * k, cy + dy * k); leaves.append(curve((cx, cy + 1.5 * k), (cx + dx * .45 * k, cy + (h - 2) * k, *tip), (cx + dx * .55 * k, cy + (h + 6.5) * k, cx, cy + 1.5 * k)))
    return trunk, join(*leaves)
def gloriana_key():
    """Brush script in sunshine yellow, climbing, with a palm by the short word."""
    a, b = word("Pacifico", "Gloriana", 36, 0, .9, gap=0), word("Pacifico", "Key", 36, 0, .9, gap=0)
    b = moved(b, 18, 33); t = bend(join(apart(a, b), b), rise(.12)); trunk, leaves = palm(-27, 40, 1.0, 4)
    return sign(t, [(trunk, "#C98A54", "#C98A54"), (leaves, "#3FB573", "#45C07C"), (t, "#FFD447", "#FFD84F"), (both(t, bend(join(rect(-90, -7, 90, 10), rect(-90, 26, 90, 70)), rise(.12))), "#FFB02E", "#FFB636"), lit(t, "#FFF6CF")], edge=3.6, motif=join(trunk, leaves))
def hamlet():
    """Fat slab letters on an arch, as on a fruit crate, with a tomato under it."""
    t = bend(word("Alfa Slab One", "Hamlet", 39, 1), arch(150)); f = disc(0, 17.5, 9.5, 8.2)
    leaf = join(*[moved(poly((0, 0), (2.2, -6.5), (-2.2, -6.5)), 0, 12.5, d) for d in (-80, -35, 0, 35, 80)])
    return sign(t, [(f, "#FF6B4A", "#FF7657"), (leaf, "#4FB36A", "#58BF74"), (t, "#FF6B4A", "#FF7657"), (both(t, bend(rect(-90, -13, 90, 20), arch(150))), "#E0402F", "#E94D3B"), lit(t, "#FFD9B0")], motif=join(f, leaf))
def capri():
    """Heavy italics in lemon with a lemon and two leaves."""
    t = bend(word("Shrikhand", "Capri", 44, .5), rise(.07)); f = moved(join(disc(0, 0, 10, 7.2), disc(9.6, 0, 3, 2.6), disc(-9.6, 0, 2.4, 2.2)), 12, -39, -14)
    leaf = lambda d: moved(curve((0, 0), (7, -7, 15, 0), (7, 6, 0, 0)), 3, -36, d)
    leaves = join(leaf(-158), leaf(-212))
    return sign(t, [(leaves, "#3FA866", "#49B571"), (f, "#FFE34D", "#FFE555"), (t, "#FFE34D", "#FFE555"), (both(t, bend(rect(-90, -11, 90, 30), rise(.07))), "#F7BE2B", "#F9C536"), lit(t, "#FFFBDD")], motif=join(f, leaves))
def key_lento():
    """Round, unhurried letters in lime, each at its own lean, with a slice of lime."""
    a = word("Titan One", "Key", 37, .5, 0, {0: (0, 1, -5, 1), 1: (0, 0, 3, 1), 2: (0, -2, 6, 1)}); b = word("Titan One", "Lento", 37, .5, 0, {0: (0, 1, -4, 1), 1: (0, 0, 3, 1), 2: (0, 1, -3, 1), 3: (0, 0, 3, 1), 4: (0, 0, 5, 1)})
    a, b = moved(a, -17, 0), moved(b, 0, 34); t = join(apart(a, b), b); f = disc(38, -14, 13)
    wedges = join(*[moved(poly((0, -1.6), (-3.1, -8), (3.1, -8)), 38, -14, d) for d in range(0, 360, 60)])
    return sign(t, [(f, "#6DBE45", "#76C94D"), (disc(38, -14, 10.6), "#F4FFD0", "#F4FFD0"), (wedges, "#A9DD4E", "#B0E555"), (t, "#C6EE5B", "#CCF262"), (both(t, join(rect(-90, -13, 90, 8), rect(-90, 21, 90, 60))), "#8FCF3C", "#98D945"), lit(t, "#F8FFD9")], motif=f)
def watson_bay():
    """Soft signwriter's letters riding a swell, darker below the waterline, with a wave underneath."""
    a, b = word("Carter One", "Watson", 36, 0, .6), word("Carter One", "Bay", 36, 0, .6)
    swell = wave(2.6, 74, 10); b = moved(b, -8, 32); t = bend(join(apart(a, b), b), swell); sea = bend(join(rect(-90, -9, 90, 9), rect(-90, 23, 90, 60)), wave(2.4, 26))
    crest = lambda x, y: curve((x, y), (x + 5, y - 9, x + 13, y - 10, x + 16, y - 3), (x + 12, y - 5, x + 9, y - 2, x + 12, y), (x + 6, y + 3, x, y))
    w = join(crest(27, 26), crest(39, 33), crest(24, 38))
    return sign(t, [(w, "#A5E3FF", "#A5E3FF"), (t, "#7CC8FF", "#84CDFF"), (both(t, sea), "#3E8EE0", "#4B99E8"), lit(t, "#EAF8FF")], motif=w)
def port_gellhorn():
    """Shipping-container stencil: two lines the same width on one plate, sea green."""
    a, b = word("Saira Stencil One", "PORT", 40, 2), word("Saira Stencil One", "GELLHORN", 30, .5)
    a = moved(a, 0, 0, sx=(right(b) - left(b)) * .72 / (right(a) - left(a)), sy=.92); a = moved(a, left(b) - left(a), 0); b = moved(b, 0, 26); t = join(a, b)
    x = right(b) - 11; ring = cut(disc(x, -25, 4.6), disc(x, -25, 2)); shank = rect(x - 1.7, -21, x + 1.7, -1); bar = rect(x - 6, -18, x + 6, -15, 1.4)
    arms = line(curve((x - 10, -9), (x - 7, 1, x, 0), (x + 7, 1, x + 10, -9)), 3.4); anchor = join(ring, shank, bar, arms)
    return sign(t, [(anchor, "#FFC857", "#FFCE63"), (t, "#5FE0B0", "#66E5B6"), (both(t, join(rect(-90, -14, 90, 4), rect(-90, 15.5, 90, 40))), "#27B58B", "#30BF94"), lit(t, "#EDFFF2")], motif=anchor)
def ambrosia():
    """Fairground letters bowed like the patch on a jacket, cream on plum, a drop of honey in the middle."""
    t = bend(word("Rye", "AMBROSIA", 30, 1.2, .8), arch(118)); y = 15; drop = curve((0, y - 11), (6.5, y - 2, 7, y + 7, 0, y + 7), (-7, y + 7, -6.5, y - 2, 0, y - 11))
    wing = lambda s: join(*[moved(rect(0, -1.7, 24 - 6 * i, 1.7, 1.7), 11 * s, y - 3 + 4.6 * i, 0, s, 1) for i in range(3)]); wings = join(wing(1), wing(-1))
    return sign(t, [(wings, "#C08BE8", "#C08BE8"), (drop, "#FFB62E", "#FFBC3A"), (t, "#FFE6B0", "#FFE9BA"), (both(t, bend(rect(-120, -11, 120, 12), arch(118))), "#F0A94E", "#F4B15A"), lit(t, "#FFFDF0")], motif=join(drop, wings), night="#5A2D7A") 
def waning_sands():
    """Tall letters that go out as the sun does: strips across the lower word, wider towards the bottom, and a gull."""
    a, b = word("Spicy Rice", "Waning", 41, .5, .3), word("Spicy Rice", "Sands", 41, .5, .3)
    a, b = bend(moved(a, -4, 0), rise(-.05)), bend(moved(b, 8, 35), rise(-.05)); t = join(apart(a, b), b); strips = join(*[rect(-90, y, 90, y + h) for y, h in ((24.4, 1.9), (29.6, 3.2))])
    gull = line(curve((-39, 18), (-34, 9, -28, 15), (-23, 8, -17, 16)), 3.2); band = lambda y0, y1: bend(rect(-90, y0, 90, y1), rise(-.05))
    return sign(t, [(gull, CREAM, CREAM), (t, "#F8CB92", "#FAD19C"), (both(t, band(-15, 12)), "#EE9BB0", "#F2A5B9"), (b, "#E79CC4", "#ECA6CD"), (both(b, band(21, 60)), "#C68AD3", "#CF95DB"),
                    lit(t, "#FFF3DA"), (both(b, bend(strips, rise(-.05))), "#8450B0", "#8F5BBB")], motif=gull)

# where each title sits: its middle, as shares of its own size from the area's point; worked out for zooms 7.6 to 9, where it is tightest, so that no two ever touch
TITLES = [("Vice City", vice_city, 1, (-0.38, 0)), ("Vice Beach", vice_beach, .98, (0.2, 0.02)), ("Gloriana Key", gloriana_key, .92, (0.23, 0.28)), ("Hamlet", hamlet, .76, (0.2, 0)), ("Capri", capri, .9, (0.05, 0)),
          ("Key Lento", key_lento, .92, (0, 0)), ("Watson Bay", watson_bay, .92, (-0.27, -0.1)), ("Port Gellhorn", port_gellhorn, .84, (-0.15, 0.08)), ("Ambrosia", ambrosia, .79, (-0.02, -0.04)), ("Waning Sands", waning_sands, .92, (0.27, 0.07))]

def build():
    out = []
    for name, draw, size, (ax, ay) in TITLES:
        layers = draw(); b = layers[0][0].computeTightBounds(); w, h = b.width() * size, b.height() * size
        m = lambda p: moved(p, ax * w - b.centerX() * size, ay * h - b.centerY() * size, 0, size)
        out.append({"name": name, "box": [round(v, 1) for v in (ax * w - w / 2, ay * h - h / 2, w, h)], "layers": [[text(m(p), GRID), *([day] if day == night else [day, night])] for p, day, night in layers]})
    return {"credit": "Lettering drawn for Leonida Atlas by tools/build_titles.py, from typefaces under the SIL Open Font License: " + ", ".join(FONTS), "grid": GRID, "scale": SCALE, "fade": FADE, "titles": out}

if __name__ == "__main__":
    f = ROOT / "web" / "titles.json"; f.write_text(json.dumps(build(), separators=(",", ":")) + "\n")
    print(f.relative_to(ROOT), f.stat().st_size // 1024, "KB")
