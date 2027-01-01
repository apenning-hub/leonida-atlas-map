"""Shapes for the two drawing tools (build_titles.py, build_pins.py): simple outlines, joined, cut and bent with Skia, y running downwards. Needs: pip install skia-python"""
import math
import skia

def op(a, b, how): return skia.Op(a, b, how) or skia.Path()
def join(*ps):
    out = skia.Path()
    for p in ps: out = op(out, p, skia.kUnion_PathOp)
    return out
def cut(a, b): return op(a, b, skia.kDifference_PathOp)
def both(a, b): return op(a, b, skia.kIntersect_PathOp)
def moved(p, x=0, y=0, deg=0, sx=1, sy=None):
    m = skia.Matrix(); m.preTranslate(x, y); m.preRotate(deg); m.preScale(sx, sx if sy is None else sy)
    out = skia.Path(p); out.transform(m); return out
def line(p, w, cap=skia.Paint.kRound_Cap):
    out = skia.Path(); skia.Paint(Style=skia.Paint.kStroke_Style, StrokeWidth=w, StrokeJoin=skia.Paint.kRound_Join, StrokeCap=cap).getFillPath(p, out)
    return skia.Simplify(out) or out
def fat(p, r): return join(p, line(p, 2 * r))
def poly(*pts, close=True):
    p = skia.Path(); p.addPoly([skia.Point(*q) for q in pts], close); return p
def disc(x, y, r, ry=None): p = skia.Path(); p.addOval(skia.Rect(x - r, y - (ry or r), x + r, y + (ry or r))); return p
def rect(x0, y0, x1, y1, r=0): p = skia.Path(); p.addRoundRect(skia.Rect(x0, y0, x1, y1), r, r); return p
def curve(*pts):          # start, then (control, control, end) or (control, end) groups given as one flat list per step
    p = skia.Path(); p.moveTo(*pts[0])
    for s in pts[1:]: (p.cubicTo if len(s) == 6 else p.quadTo if len(s) == 4 else p.lineTo)(*s)
    return p
def bend(p, f):
    """Every point of a path through f(x, y), long pieces cut up first so straight strokes bend too."""
    out, it = skia.Path(), skia.Path.Iter(p, False); lerp = lambda a, b, t: (a[0] + (b[0] - a[0]) * t, a[1] + (b[1] - a[1]) * t)
    while True:
        verb, pts = it.next(); q = [(v.x(), v.y()) for v in pts]
        if verb == skia.Path.kDone_Verb: return out
        if verb == skia.Path.kMove_Verb: out.moveTo(*f(*q[0]))
        elif verb == skia.Path.kClose_Verb: out.close()
        else:
            if verb == skia.Path.kLine_Verb: q = [q[0], lerp(q[0], q[1], 1 / 3), lerp(q[0], q[1], 2 / 3), q[1]]
            elif verb in (skia.Path.kQuad_Verb, skia.Path.kConic_Verb): q = [q[0], lerp(q[0], q[1], 2 / 3), lerp(q[2], q[1], 2 / 3), q[2]]
            n = max(1, round(math.dist(q[0], q[3]) / 25))
            for i in range(n):          # each piece by De Casteljau
                a, b, c, d = q; t = 1 / (n - i)
                ab, bc, cd = lerp(a, b, t), lerp(b, c, t), lerp(c, d, t); abc, bcd = lerp(ab, bc, t), lerp(bc, cd, t); m = lerp(abc, bcd, t)
                out.cubicTo(*f(*ab), *f(*abc), *f(*m)); q = [m, bcd, cd, d]
def plate(p):          # without its holes
    out, it = skia.Path(), skia.Path.Iter(p, True); one = None
    while True:
        verb, q = it.next()
        if verb in (skia.Path.kMove_Verb, skia.Path.kDone_Verb):
            if one is not None: out = join(out, one)
            if verb == skia.Path.kDone_Verb: return out
            one = skia.Path(); one.moveTo(q[0])
        elif verb == skia.Path.kLine_Verb: one.lineTo(q[1])
        elif verb == skia.Path.kQuad_Verb: one.quadTo(q[1], q[2])
        elif verb == skia.Path.kConic_Verb: one.conicTo(q[1], q[2], it.conicWeight())
        elif verb == skia.Path.kCubic_Verb: one.cubicTo(q[1], q[2], q[3])
        elif verb == skia.Path.kClose_Verb: one.close()

def text(p, grid):
    """A path as whole numbers on a fine grid, its curves cut into short straight pieces (within .05 of a point): M x y, then l and the steps from point to point, then z."""
    out, it, runs = [], skia.Path.Iter(p, True), []
    while True:
        verb, pts = it.next(); q = [(v.x(), v.y()) for v in pts]
        if verb == skia.Path.kDone_Verb: break
        if verb == skia.Path.kMove_Verb: runs.append([q[0]])
        elif verb == skia.Path.kLine_Verb: runs[-1].append(q[1])
        elif verb != skia.Path.kClose_Verb:
            w = it.conicWeight() if verb == skia.Path.kConic_Verb else 1; k = {3: (1, 2 * w, 1), 4: (1, 3, 3, 1)}[len(q)]; n = max(2, math.ceil(sum(math.dist(a, b) for a, b in zip(q, q[1:])) / .8))
            for i in range(1, n + 1):
                t = i / n; b = [c * (1 - t) ** (len(q) - 1 - m) * t ** m for m, c in enumerate(k)]; s = sum(b); runs[-1].append(tuple(sum(u * v[a] for u, v in zip(b, q)) / s for a in (0, 1)))
    def thin(r):          # Douglas-Peucker
        (x0, y0), (x1, y1) = r[0], r[-1]; l = math.hypot(x1 - x0, y1 - y0)
        d = [abs((x - x0) * (y1 - y0) - (y - y0) * (x1 - x0)) / l if l else math.hypot(x - x0, y - y0) for x, y in r[1:-1]]
        if not d or max(d) < .45 / grid: return [r[0], r[-1]]
        i = d.index(max(d)) + 1; return thin(r[:i + 1])[:-1] + thin(r[i:])
    turn = lambda r: sum(a[0] * b[1] - b[0] * a[1] for a, b in zip(r, r[1:] + r[:1]))
    inside = lambda q, r: sum((a[1] > q[1]) != (b[1] > q[1]) and q[0] < (b[0] - a[0]) * (q[1] - a[1]) / (b[1] - a[1]) + a[0] for a, b in zip(r, r[1:] + r[:1])) % 2
    runs = [r for r in runs if abs(turn(r)) >= 1.2]          # without specks
    holes = [sum(inside(r[0], o) for o in runs if o is not r) % 2 for r in runs]
    for r, hole in zip(runs, holes):
        if (turn(r) < 0) != hole: r = r[::-1]          # a hole runs the other way round, so that it stays open however a path is filled
        r = [(round(x * grid), round(y * grid)) for x, y in thin(r + r[:1])[:-1]]; r = [a for a, b in zip(r, r[1:] + r[:1]) if a != b]
        if len(r) > 2: out.append(f"M{r[0][0]} {r[0][1]}l" + " ".join(f"{b[0] - a[0]} {b[1] - a[1]}" for a, b in zip(r, r[1:])).replace(" -", "-") + "z")
    return "".join(out)
