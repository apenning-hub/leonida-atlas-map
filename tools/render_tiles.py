#!/usr/bin/env python3
"""Pre-render the map into image tiles so the apps only have to show pictures (fast to load, smooth to pan).

Draws data/map.json (roads, surfaces, rails) and data/vector.json (land) with Skia into 1024 px blocks:
    tiles/{theme}/{z}/{X}_{Y}.webp      theme: day | night,  z: 0..ZMAX
At block zoom z the world (map units u, v 0..1024) is 1024·2^z px, so px = u·2^z and block (X, Y) covers px [1024X, 1024X+1024).
z6 is 2 px per game metre. Sea-only blocks are skipped; tiles/index.json lists the blocks that exist.
Road widths are the ones measured per line (map.json "widths", metres) with a minimum in pixels, so nothing vanishes when zoomed out.

Needs: pip install skia-python pillow numpy
Usage: python3 tools/render_tiles.py [ZMAX=6] [themes=day,night]
"""
import hashlib, json, math, os, sys, time
from collections import Counter
from concurrent.futures import ProcessPoolExecutor
from pathlib import Path
import numpy as np, skia
from PIL import Image

ROOT = Path(__file__).resolve().parent.parent
OUT = ROOT / "tiles"
ZMAX = int(sys.argv[1]) if len(sys.argv) > 1 else 6
THEMES = (sys.argv[2] if len(sys.argv) > 2 else "day,night").split(",")
SIZE = 1024

PALETTE = {
    "day": dict(sea=0x8CC2DC, deep=0x7DB6D3, depth=(0x9FCDE2, 0xB3D8E9, 0xC7E3EF), land=0xF3F0E8, urban=0xECE8DF, paved=0xFDFCFA, apron=0xF2F1EC,
                park=0xD3E8C4, sand=0xF1E6C8, building=0xE4E0D7, buildingLine=0xD6D1C6, enterable=0xCBBFA9, enterableLine=0xB3A58B, coast=0x86B7CE, rail=0x8F96A3, railCase=0xF3F0E8, crossing=0x5E6470,
                road={"motorway": (0xF7C766, 0xD49A2E), "motorway_link": (0xF9D48A, 0xD9A845), "trunk": (0xF7C766, 0xD49A2E), "primary": (0xFFF4D6, 0xC9B98F),
                      "secondary": (0xFFFFFF, 0xC2B9A6), "tertiary": (0xFFFFFF, 0xC9C2B2), "residential": (0xFFFFFF, 0xCFC9BB),
                      "service": (0xFFFFFF, 0xD6D0C3), "track": (0xA88A5E, None), "path": (0x9C7B52, None), "footway": (0xFAF7EF, 0xDCD5C6),
                      "raceway": (0xEDEAE3, 0xA9A397), "runway": (0xD7DCD8, None), "taxiway": (0xCDD3CF, None), "pier": (0xF3F0E8, 0x86B7CE)}),
    "night": dict(sea=0x0A1C27, deep=0x07151E, depth=(0x0F2735, 0x153244, 0x1B3D51), land=0x23262A, urban=0x282B2F, paved=0x3F4348, apron=0x383C41,
                  park=0x22302A, sand=0x2E2D27, building=0x2E3238, buildingLine=0x383D44, enterable=0x4D4A45, enterableLine=0x625D55, coast=0x1B3B4C, rail=0x6C7480, railCase=0x23262A, crossing=0x9AA2AE,
                  road={"motorway": (0xB58A3A, 0x4A3A18), "motorway_link": (0x9C7836, 0x40321A), "trunk": (0xB58A3A, 0x4A3A18), "primary": (0x6A6656, 0x1A1C1F),
                        "secondary": (0x5A5F66, 0x1A1C1F), "tertiary": (0x50555B, 0x1A1C1F), "residential": (0x474B51, 0x1A1C1F),
                        "service": (0x3A3E43, 0x1F2124), "track": (0x6B5B45, None), "path": (0x6E5E48, None), "footway": (0x4A4E53, 0x1F2124),
                        "raceway": (0x4B4E52, 0x17191B), "runway": (0x4A504D, None), "taxiway": (0x434946, None), "pier": (0x23262A, 0x1B3B4C)}),
}
# Road width in game metres, the smallest it is drawn (px), and the first block zoom it appears at.
# OSM-style classes (highway=* / aeroway=*), drawn bottom to top in this order; motorways last so they pass over everything.
ROADS = {"runway": (45, 1.0, 1), "taxiway": (20, .8, 3), "track": (3, .7, 4), "path": (1.5, .6, 5), "footway": (2, .6, 5),
         "service": (6, .6, 4), "raceway": (12, .9, 3), "residential": (8, .8, 3), "tertiary": (10, .85, 3), "secondary": (11, .9, 2),
         "primary": (12, 1.0, 1), "motorway_link": (9, .9, 4), "trunk": (11, 1.3, 0), "motorway": (14, 1.1, 0)}
THIN = ("track", "path", "footway")            # drawn without casing, under every road
AERO = ("runway", "taxiway")                    # flat ends, no casing, under the roads
RAIL = {"main": (2.4, 1.1, 2), "tram": (1.0, .8, 4)}      # rail kind: metres, min px, first zoom; anything else (siding, yard, crossover) uses OTHER
RAIL_OTHER = (.9, .7, 4)
M = 1 / 32  # one game metre in map units

def color(c, a=255): return skia.Color((c >> 16) & 255, (c >> 8) & 255, c & 255, a)

G = {}
def load():
    """Parse the geometry once per worker: skia paths plus bounding boxes (map units) for quick culling."""
    m = json.loads((ROOT / "data" / "map.json").read_text()); v = json.loads((ROOT / "data" / "vector.json").read_text())
    def poly(rings):
        p = skia.Path(); p.setFillType(skia.PathFillType.kEvenOdd)
        for r in rings: p.addPoly([skia.Point(x, y) for x, y in r], True)
        return p
    def line(a):
        p = skia.Path(); p.moveTo(a[0], a[1])
        for i in range(2, len(a), 2): p.lineTo(a[i], a[i + 1])
        return p
    def boxed(paths):
        b = np.array([[r.left(), r.top(), r.right(), r.bottom()] for r in (p.computeTightBounds() for p in paths)]) if paths else np.zeros((0, 4))
        return paths, b
    G["land"] = boxed([poly(r) for r in v["land"]])
    G["surface"] = {k: boxed([poly(r) for r in ps]) for k, ps in m["surface"].items()}
    inside = set(m.get("enterable", []))                 # buildings you can walk into (map.json "enterable": indices of surface.building), drawn darker
    for name, want in (("enterable", True), ("building", False)):
        G["surface"][name] = boxed([poly(r) for i, r in enumerate(m["surface"].get("building", [])) if (i in inside) == want])
    # per class: paths of the lines with >= 2 points, and per path (by id) its width, kind and whether it is in a tunnel.
    # Every per-class list in map.json (widths, pairgap, oneway, tunnel, kind) is indexed like roads[class].
    G["roads"], G["width"], G["kind"], G["tunnel"], G["nogap"] = {}, {}, {}, set(), {}
    for k, ls in m["roads"].items():
        ws, gp = m.get("widths", {}).get(k, []), m.get("pairgap", {}).get(k, [])
        kinds, tun = m.get("kind", {}).get(k, {}), set(m.get("tunnel", {}).get(k, []))
        paths = []
        for i, a in enumerate(ls):
            if len(a) < 4: continue
            p = line(a); paths.append(p)
            if i < len(ws) and ws[i]: G["width"].setdefault(k, {})[id(p)] = ws[i] + (gp[i] if i < len(gp) and gp[i] else 0); G["nogap"].setdefault(k, {})[id(p)] = ws[i]
            if str(i) in kinds: G["kind"][id(p)] = kinds[str(i)]
            if i in tun: G["tunnel"].add(id(p))
        G["roads"][k] = boxed(paths)
    G["median"] = {k: boxed(v) for k, v in medians(m, line).items()}
    attrs = m.get("rail_attrs") or [{} for _ in m["rails"]]
    G["rails"], G["bridge_layers"], G["rail_spans"] = {}, {}, {}
    rail_entries = []   # (kind, bridge, path, sampled points) of every rail, for matching rail spans
    for a, t in zip(m["rails"], attrs):
        if len(a) < 4: continue
        kind, bridge, tunnel = t.get("kind") or "main", bool(t.get("bridge")), bool(t.get("tunnel"))
        p = line(a); xy = np.asarray(a, float).reshape(-1, 2)
        d = np.r_[0, np.cumsum(np.hypot(*np.diff(xy, axis=0).T))]; ts = np.arange(0, d[-1] + 1e-9, 0.5 * M)
        samples = np.c_[np.interp(ts, d, xy[:, 0]), np.interp(ts, d, xy[:, 1])]
        rail_entries.append((kind, bridge, p, samples))
        if not bridge:
            G["rails"].setdefault(("tunnel" if tunnel else "ground", kind), []).append(p)
    # bridges: the stretch of every way lying under a bridge span is drawn again after all roads, lowest layer first
    G["spans"], raw_rail_spans = {}, []
    for sp in m.get("spans", []):
        if sp.get("kind") != "bridge" or len(sp.get("line", [])) < 4: continue
        of = sp.get("of", "road")
        if of == "road":
            G["spans"].setdefault(int(sp.get("layer", 1)), []).append(sp["line"])
        elif of == "rail":
            raw_rail_spans.append((int(sp.get("layer", 1)), sp["line"]))
    G["span_paths"] = {}
    if G["spans"]:
        idx = []        # (class, path, Nx2 vertices) of every road, for the lookup
        for k, ls in m["roads"].items():
            if k in THIN or k in AERO or k == "pier": continue
            pk = iter(G["roads"][k][0])
            for a in ls:
                if len(a) < 4: continue
                idx.append((k, next(pk), np.asarray(a, float).reshape(-1, 2)))
        from scipy.spatial import cKDTree
        pts, own = [], []
        for j, (_, _, xy) in enumerate(idx):
            d = np.r_[0, np.cumsum(np.hypot(*np.diff(xy, axis=0).T))]; t = np.arange(0, d[-1] + 1e-9, 0.5 * M)
            s_ = np.c_[np.interp(t, d, xy[:, 0]), np.interp(t, d, xy[:, 1])]; pts.append(s_); own.append(np.full(len(s_), j))
        tree, own = cKDTree(np.vstack(pts)), np.concatenate(own)
        for layer, spans in G["spans"].items():
            out = []
            for sl in spans:
                xy = np.asarray(sl, float).reshape(-1, 2)
                cnt = Counter(j for qs in tree.query_ball_point(xy, 1.5 * M) for j in {int(own[q]) for q in qs})
                best = max(((n, j) for j, n in cnt.items() if n >= 0.6 * len(xy)), default=None)     # the way that follows the span
                if best is None: continue
                k = idx[best[1]][0]
                p = skia.Path(); p.moveTo(*xy[0])
                for x, y in xy[1:]: p.lineTo(x, y)
                out.append((k, p, idx[best[1]][1]))
            G["span_paths"][layer] = out
    # rail bridge spans: ground rails keep their line under the roads and redraw the span at its layer;
    # bridge-tagged rails move from the end to their span's layer, so a higher road bridge covers them
    if raw_rail_spans and rail_entries:
        from scipy.spatial import cKDTree
        rpts, rown = [], []
        for j, (_, _, _, samples) in enumerate(rail_entries):
            rpts.append(samples); rown.append(np.full(len(samples), j))
        rtree, rown = cKDTree(np.vstack(rpts)), np.concatenate(rown)
        spts, sown, layers = [], [], []
        for si, (layer, sl) in enumerate(raw_rail_spans):
            xy = np.asarray(sl, float).reshape(-1, 2)
            cnt = Counter(j for qs in rtree.query_ball_point(xy, 1.5 * M) for j in {int(rown[q]) for q in qs})
            best = max(((n, j) for j, n in cnt.items() if n >= 0.6 * len(xy)), default=None)
            d = np.r_[0, np.cumsum(np.hypot(*np.diff(xy, axis=0).T))]; ts = np.arange(0, d[-1] + 1e-9, 0.5 * M)
            ss = np.c_[np.interp(ts, d, xy[:, 0]), np.interp(ts, d, xy[:, 1])]
            if best is None:
                _, qi = rtree.query(xy)
                j = Counter(int(rown[q]) for q in qi).most_common(1)[0][0]
            else: j = best[1]
            spts.append(ss); sown.append(np.full(len(ss), si)); layers.append(layer)
            if not rail_entries[j][1]:
                p = skia.Path(); p.moveTo(*xy[0])
                for x, y in xy[1:]: p.lineTo(x, y)
                G["rail_spans"].setdefault(layer, {}).setdefault(rail_entries[j][0], []).append(p)
        stree, sown = cKDTree(np.vstack(spts)), np.concatenate(sown)
        for kind, bridge, p, samples in rail_entries:
            if not bridge: continue
            dd, ii = stree.query(samples); near = dd < 0.4
            if near.mean() >= 0.25:
                for lay in sorted({layers[int(sown[q])] for q in ii[near]}):
                    G["bridge_layers"].setdefault(lay, {}).setdefault(kind, []).append(p)
            else:
                G["rails"].setdefault(("bridge", kind), []).append(p)
    else:
        for kind, bridge, p, samples in rail_entries:
            if bridge: G["rails"].setdefault(("bridge", kind), []).append(p)
    for groups in (G["rail_spans"], G["bridge_layers"]):
        for layer, bykind in groups.items():
            groups[layer] = {k: boxed(ps) for k, ps in bykind.items()}
    G["rails"] = {k: boxed(ps) for k, ps in G["rails"].items()}
    G["points"] = [pt["at"] for pt in m.get("points", []) if pt.get("kind") == "level_crossing"]

def medians(m, line):
    """The line between the two carriageways of a motorway where their surfaces touch or overlap: {span layer (0 = ground): [path]}.
    Each point sits between the two centre lines, shared out by their widths, so it stays in the middle of the paved band."""
    from scipy.spatial import cKDTree
    pick = lambda d, c: list(d.get(c, [])) + [0] * (len(m["roads"].get(c, [])) - len(d.get(c, [])))
    big = ("motorway", "trunk")                          # a trunk road may be two carriageways as well
    ls, ws, gp = ([x for c in big for x in y(c)] for y in (lambda c: m["roads"].get(c, []), lambda c: pick(m.get("widths", {}), c), lambda c: pick(m.get("pairgap", {}), c)))
    P, H, W, own = [], [], [], []
    for i, a in enumerate(ls):
        xy = np.asarray(a, float).reshape(-1, 2) * 32
        d = np.r_[0, np.cumsum(np.hypot(*np.diff(xy, axis=0).T))]
        if len(xy) < 2 or d[-1] < 4: continue
        t = np.linspace(0, d[-1], max(2, int(d[-1] / 4) + 1)); q = np.c_[np.interp(t, d, xy[:, 0]), np.interp(t, d, xy[:, 1])]
        h = np.gradient(q, axis=0); h /= np.maximum(np.hypot(*h.T), 1e-6)[:, None]
        w = (ws[i] if i < len(ws) and ws[i] else 14) + (gp[i] if i < len(gp) and gp[i] else 0)
        P.append(q); H.append(h); W.append(np.full(len(q), w)); own.append(np.full(len(q), i))
    P, H, W, own = map(np.concatenate, (P, H, W, own)); tree = cKDTree(P)
    spans = [(int(s.get("layer", 1)), np.asarray(s["line"], float).reshape(-1, 2) * 32) for s in m.get("spans", []) if s.get("kind") == "bridge" and s.get("of", "road") == "road"]
    sp, sl = [], []
    for lay, xy in spans:
        d = np.r_[0, np.cumsum(np.hypot(*np.diff(xy, axis=0).T))]; t = np.arange(0, d[-1] + 1, 2.)
        sp.append(np.c_[np.interp(t, d, xy[:, 0]), np.interp(t, d, xy[:, 1])]); sl.append(np.full(len(t), lay))
    layer = np.zeros(len(P), int)
    if sp:
        dist, j = cKDTree(np.vstack(sp)).query(P); layer = np.where(dist < 1.5, np.concatenate(sl)[j], 0)
    out = {}
    side = np.full((len(P), 2), np.nan)                   # the median point beside each sample, on its left (driving on the right, the other direction is there)
    for i, qs in enumerate(tree.query_ball_point(P, 34)):
        best = None
        for j in qs:
            if own[j] == own[i] or H[i] @ H[j] > -.8: continue
            r = P[j] - P[i]; across = r[0] * H[i][1] - r[1] * H[i][0]; along = abs(r @ H[i])
            if along > 3 or across <= 2 or across > (W[i] + W[j]) / 2 + 1: continue        # v grows downwards: a positive cross product is the left side
            if best is None or across < best[0]: best = (across, j)
        if best: side[i] = P[i] + np.array([H[i][1], -H[i][0]]) * best[0] * W[i] / (W[i] + W[best[1]])
    for o in np.unique(own):
        ix = np.flatnonzero(own == o); run = []
        for i in list(ix) + [-1]:
            if i >= 0 and not np.isnan(side[i, 0]) and (not run or layer[i] == layer[run[-1]]): run.append(i); continue
            if len(run) >= 4: out.setdefault(int(layer[run[0]]), []).append(line(list((side[run] / 32).ravel())))
            run = [i] if i >= 0 and not np.isnan(side[i, 0]) else []
    return out

def pick(group, box, pad=0):
    paths, b = group
    if not len(paths): return []
    x0, y0, x1, y1 = box
    hit = (b[:, 2] >= x0 - pad) & (b[:, 0] <= x1 + pad) & (b[:, 3] >= y0 - pad) & (b[:, 1] <= y1 + pad)
    return [paths[i] for i in np.nonzero(hit)[0]]

NONE = ([], np.zeros((0, 4)))
def render(job):
    theme, z, X, Y = job
    if not G: load()
    P, s = PALETTE[theme], 2 ** z                       # px per map unit
    box = (X * SIZE / s, Y * SIZE / s, (X + 1) * SIZE / s, (Y + 1) * SIZE / s)
    if not pick(G["land"], box, 2) and not pick(G["surface"]["depth1"], box) and not pick(G["surface"].get("deep", NONE), box): return None
    surf = skia.Surface(SIZE, SIZE); c = surf.getCanvas()
    c.clear(color(P["sea"])); c.translate(-X * SIZE, -Y * SIZE); c.scale(s, s)
    px = 1 / s                                           # one pixel, in map units
    fill = lambda col: skia.Paint(AntiAlias=True, Color=color(col), Style=skia.Paint.kFill_Style)
    def stroke(col, w, dash=None, cap=skia.Paint.kRound_Cap):
        p = skia.Paint(AntiAlias=True, Color=color(col), Style=skia.Paint.kStroke_Style, StrokeWidth=w,
                       StrokeCap=cap, StrokeJoin=skia.Paint.kRound_Join)
        if dash: p.setPathEffect(skia.DashPathEffect.Make(dash, 0))
        return p
    surfp = lambda k: pick(G["surface"].get(k, NONE), box)
    for p in surfp("deep"): c.drawPath(p, fill(P["deep"]))     # deep channels, darker than the open sea
    for i, k in enumerate(("depth1", "depth2", "depth3")):    # shallows, lighter step by step towards land
        for p in surfp(k): c.drawPath(p, fill(P["depth"][i]))
    for p in surfp("water"): c.drawPath(p, fill(P["depth"][2]))
    land = pick(G["land"], box, 2)
    for p in land: c.drawPath(p, fill(P["land"]))
    for k in ("urban", "park", "sand"):
        for p in surfp(k): c.drawPath(p, fill(P[k]))
    cw = max(.6 * px, min(1.2 * px, 3 * M))
    for p in land: c.drawPath(p, stroke(P["coast"], cw))
    if z >= 4:                                           # piers and jetties: land-coloured, with a coast-coloured edge, over the water
        pe = stroke(P["coast"], max(.5 * px, M))
        for p in surfp("pier"): c.drawPath(p, fill(P["land"])); c.drawPath(p, pe)
        for p in pick(G["roads"].get("pier", NONE), box, 1):
            w = max(.6 * px, G["width"].get("pier", {}).get(id(p), 2) * M)
            c.drawPath(p, stroke(P["coast"], w + max(.5 * px, M), cap=skia.Paint.kButt_Cap)); c.drawPath(p, stroke(P["land"], w, cap=skia.Paint.kButt_Cap))
    if z >= 4:
        for k in ("building", "enterable"):
            bf, bl = fill(P[k]), stroke(P[k + "Line"], px)
            for p in surfp(k): c.drawPath(p, bf); c.drawPath(p, bl)
    # rails: solid lines, after buildings and before roads; bridges after the roads, tunnels dashed and faded
    def draw_rails(groups, casing=False, tunnel=False):
        for kind, grp in groups.items():
            mw, mpx, z0 = RAIL.get(kind, RAIL_OTHER)
            if z < z0: continue
            w = max(mpx * px, mw * M)
            for p in pick(grp, box, 1):
                if casing: c.drawPath(p, stroke(P["railCase"], w + 2 * px, cap=skia.Paint.kButt_Cap))
                if tunnel:
                    f = stroke(P["rail"], w, [max(3 * px, 6 * M), max(2 * px, 4 * M)], skia.Paint.kButt_Cap); f.setAlpha(110); c.drawPath(p, f)
                else: c.drawPath(p, stroke(P["rail"], w, cap=skia.Paint.kButt_Cap))
    def rails(where, casing=False):
        for (w_, kind), grp in G["rails"].items():
            if w_ == where: draw_rails({kind: grp}, casing=casing, tunnel=(where == "tunnel"))
    rails("tunnel"); rails("ground")
    order = [k for k in ROADS if z >= ROADS[k][2] and k in G["roads"]]
    width = {k: max(ROADS[k][1] * px, ROADS[k][0] * M) for k in order}
    edge = lambda w: w + (2 * px if w / px >= 4 else 1 * px if w / px >= 2 else .6 * px)
    lowmw = z < 4                                        # zoomed out: motorways thin, no casing, no median fill (as heavy as on the reference)
    def wk(k, p):
        if lowmw and k == "motorway": return max(.7 * px, G["nogap"].get(k, {}).get(id(p), ROADS[k][0]) * M)
        return max(ROADS[k][1] * px, G["width"][k][id(p)] * M) if id(p) in G["width"].get(k, {}) else width[k]
    roads = {k: [p for p in pick(G["roads"][k], box, 1) if z >= 5 or G["kind"].get(id(p)) != "parking_aisle"] for k in order}
    for k in AERO:                                       # runways and taxiways: flat ends, no casing, under everything
        if k == "runway" and "runway" in G["surface"]: continue      # their painted outline is drawn instead
        for p in roads.get(k, []): c.drawPath(p, stroke(P["road"][k][0], wk(k, p), cap=skia.Paint.kButt_Cap))
    if "track" in roads:                                 # dirt tracks: dashed, no casing, drawn lighter than their measured width
        for p in roads["track"]: c.drawPath(p, stroke(P["road"]["track"][0], max(ROADS["track"][1] * px, .6 * wk("track", p)), [max(3 * px, 6 * M), max(2 * px, 4 * M)]))
    if "path" in roads:                                  # footpaths in open country: dotted
        for p in roads["path"]: c.drawPath(p, stroke(P["road"]["path"][0], max(ROADS["path"][1] * px, .7 * M * 1.5), [max(.5 * px, M), max(2 * px, 3 * M)]))
    if "footway" in roads:                               # paved footways: thin solid
        for p in roads["footway"]: c.drawPath(p, stroke(P["road"]["footway"][1], max(ROADS["footway"][1] * px, wk("footway", p)) + .6 * px)); c.drawPath(p, stroke(P["road"]["footway"][0], max(ROADS["footway"][1] * px, wk("footway", p))))
    for k in order:                                      # tunnels: faded and dashed, under every road
        f = stroke(P["road"][k][0], 1, cap=skia.Paint.kButt_Cap); f.setAlpha(120)
        f.setPathEffect(skia.DashPathEffect.Make([max(3 * px, 8 * M), max(2 * px, 5 * M)], 0))
        for p in roads[k]:
            if id(p) in G["tunnel"]: f.setStrokeWidth(wk(k, p)); c.drawPath(p, f)
    roads = {k: [p for p in ps if id(p) not in G["tunnel"]] for k, ps in roads.items()}
    paved = [k for k in order if k not in THIN and k not in AERO]
    pv = surfp("paved") if z >= 3 else []
    ap = surfp("apron") if z >= 2 else []
    for p in ap: c.drawPath(p, fill(P["apron"]))
    def casing(k, p):
        return not (lowmw and k == "motorway")
    # all casings, then all fills with the biggest roads last: a side street opens into the main road without a line across it
    for k in paved:
        for p in roads[k]:
            if casing(k, p): c.drawPath(p, stroke(P["road"][k][1], edge(wk(k, p))))
    for p in pv: c.drawPath(p, stroke(P["road"]["residential"][1], 2 * px if z >= 5 else px))      # paved ground (plazas, car parks, junction aprons) is road surface: same casing, fill under the road fills
    for p in pv: c.drawPath(p, fill(P["paved"]))
    for p in surfp("runway"): c.drawPath(p, fill(P["road"]["runway"][0]))      # runways as painted, over the paving around them
    for k in paved:
        for p in roads[k]: c.drawPath(p, stroke(P["road"][k][0], wk(k, p)))
    def draw_medians(layer):
        if z >= 4 and layer in G["median"]:
            mp = stroke(P["road"]["motorway"][1], max(.8 * px, 1.2 * M), cap=skia.Paint.kButt_Cap)
            for p in pick(G["median"][layer], box, 1): c.drawPath(p, mp)
    draw_medians(0)
    # bridges: each way's stretch on a span drawn again, casing then fill, lowest layer first, so the upper way passes over
    if z >= 3:
        for layer in sorted(set(G["span_paths"]) | set(G["bridge_layers"]) | set(G["rail_spans"])):
            pieces = [(k, sp, base) for k, sp, base in G["span_paths"].get(layer, []) if k in order]
            bx = [(k, sp, base) for k, sp, base in pieces if sp.computeTightBounds().intersects(skia.Rect(*box))]
            for k, sp, base in bx:
                if casing(k, base): c.drawPath(sp, stroke(P["road"][k][1], edge(wk(k, base)), cap=skia.Paint.kButt_Cap))
            for k, sp, base in bx: c.drawPath(sp, stroke(P["road"][k][0], wk(k, base), cap=skia.Paint.kButt_Cap))
            draw_medians(layer)
            if layer in G["bridge_layers"]: draw_rails(G["bridge_layers"][layer], casing=True)
            if layer in G["rail_spans"]: draw_rails(G["rail_spans"][layer], casing=True)
    else:
        for layer in sorted(G["bridge_layers"]): draw_rails(G["bridge_layers"][layer], casing=True)
    rails("bridge", casing=True)
    if z >= 5 and G["points"]:                           # level crossings: a small cross
        r = max(2 * px, 3 * M); cp = stroke(P["crossing"], max(.8 * px, .5 * M))
        for u, v in G["points"]:
            if box[0] - r <= u <= box[2] + r and box[1] - r <= v <= box[3] + r:
                c.drawLine(u - r, v - r, u + r, v + r, cp); c.drawLine(u - r, v + r, u + r, v - r, cp)
    img = surf.makeImageSnapshot().toarray(colorType=skia.ColorType.kRGBA_8888_ColorType)
    path = OUT / theme / str(z) / f"{X}_{Y}.webp"; path.parent.mkdir(parents=True, exist_ok=True)
    Image.fromarray(img[:, :, :3]).save(path, "WEBP", quality=92, method=5)
    return (theme, z, X, Y)

if __name__ == "__main__":
    jobs = [(t, z, X, Y) for t in THEMES for z in range(ZMAX + 1) for X in range(2 ** z) for Y in range(2 ** z)]
    t0, done = time.time(), []
    with ProcessPoolExecutor(os.cpu_count()) as ex:
        for i, r in enumerate(ex.map(render, jobs, chunksize=4)):
            if r: done.append(r)
            if i % 500 == 0: print(f"{i}/{len(jobs)} {time.time() - t0:.0f}s", flush=True)
    index = {t: {str(z): sorted([f"{X}_{Y}" for tt, zz, X, Y in done if tt == t and zz == z]) for z in range(ZMAX + 1)} for t in THEMES}
    def rev(t):                    # a short hash of a set's pictures: the web app puts it in the tile address, so a new render is never hidden by an old cache
        h = hashlib.md5()
        for f in sorted((OUT / t).rglob("*.webp")): h.update(f.relative_to(OUT).as_posix().encode() + f.read_bytes())
        return h.hexdigest()[:10]
    path = OUT / "index.json"      # keep what other tools put there (the "game" set, tools/game_tiles.py)
    kept = json.loads(path.read_text()) if path.exists() else {}
    path.write_text(json.dumps({**kept, "size": SIZE, "zmax": ZMAX, "sea": {**kept.get("sea", {}), **{t: f"#{PALETTE[t]['sea']:06X}" for t in THEMES}},
                                "rev": {**kept.get("rev", {}), **{t: rev(t) for t in THEMES}},
                                "blocks": {**kept.get("blocks", {}), **index}}, separators=(",", ":")))
    total = sum(f.stat().st_size for f in OUT.rglob("*.webp"))
    print(f"{len(done)} blocks, {total / 1e6:.0f} MB, {time.time() - t0:.0f}s")
