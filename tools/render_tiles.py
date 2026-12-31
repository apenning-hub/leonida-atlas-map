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
    "day": dict(sea=0x8CC2DC, deep=0x7DB6D3, depth=(0x9FCDE2, 0xB3D8E9, 0xC7E3EF), land=0xF1EDE4, urban=0xE7E3DA, paved=0xFDFCFA, apron=0xF8F7F4,
                park=0xCDE5BC, sand=0xF3E5BF, building=0xD3CFC6, buildingLine=0xBFB9AD, enterable=0xCFB992, enterableLine=0xA9936C, coast=0x86B7CE,
                rail=0xB3BCCB, railCase=0x8B95A6, railLine=0x7D8798, far=0xFFFFFF, crossing=0x5E6470, glow=(0xD3EAF4, .85),
                road={"motorway": (0xF7C766, 0xD49A2E), "motorway_link": (0xF7C766, 0xD49A2E), "trunk": (0xF7C766, 0xD49A2E), "primary": (0xFFF0C4, 0xC9B587),
                      "secondary": (0xFFFFFF, 0xBDB4A0), "tertiary": (0xFFFFFF, 0xC3BBA9), "residential": (0xFFFFFF, 0xC6BFB0),
                      "service": (0xFFFFFF, 0xCDC6B8), "track": (0xA88A5E, None), "path": (0x9C7B52, None), "footway": (0xFAF7EF, 0xD3CBBA),
                      "raceway": (0xEDEAE3, 0xA9A397), "runway": (0xFFFFFF, 0xAEB8B2), "taxiway": (0xF8F7F4, None), "pier": (0xF1EDE4, 0x86B7CE)}),
    "night": dict(sea=0x0A1C27, deep=0x07151E, depth=(0x0F2735, 0x153244, 0x1B3D51), land=0x282C31, urban=0x2D3137, paved=0x565B63, apron=0x4A5057,
                  park=0x223A2D, sand=0x3D3829, building=0x3D434C, buildingLine=0x4B525C, enterable=0x665A46, enterableLine=0x85765A, coast=0x1B3B4C,
                  rail=0x6B7689, railCase=0x3C434F, railLine=0x7C879A, far=0x7E858F, crossing=0x9AA2AE, glow=(0x2C6280, .72),
                  road={"motorway": (0xBE9240, 0x4A3A18), "motorway_link": (0xBE9240, 0x4A3A18), "trunk": (0xBE9240, 0x4A3A18), "primary": (0x7F7860, 0x1A1C1F),
                        "secondary": (0x686E77, 0x1A1C1F), "tertiary": (0x60666E, 0x1A1C1F), "residential": (0x585D65, 0x1A1C1F),
                        "service": (0x4E535B, 0x1F2124), "track": (0x7A6950, None), "path": (0x7A6950, None), "footway": (0x555A61, 0x1F2124),
                        "raceway": (0x5A5E63, 0x17191B), "runway": (0x757D79, 0x2A2E33), "taxiway": (0x4A5057, None), "pier": (0x282C31, 0x1B3B4C)}),
}
# Road width in game metres, the smallest it is drawn (px), and the first block zoom it appears at.
# OSM-style classes (highway=* / aeroway=*), drawn bottom to top in this order; motorways last so they pass over everything.
ROADS = {"runway": (45, 1.0, 1), "taxiway": (20, .8, 3), "track": (3, .7, 4), "path": (1.5, .6, 5), "footway": (2, .6, 5),
         "service": (6, .8, 3), "raceway": (12, .9, 2), "residential": (8, .8, 2), "tertiary": (10, .85, 2), "secondary": (11, .9, 2),
         "primary": (12, 1.0, 1), "motorway_link": (9, .9, 3), "trunk": (11, 1.3, 0), "motorway": (14, 1.3, 0)}
THIN = ("track", "path", "footway")            # drawn without casing, under every road
AERO = ("runway", "taxiway")                    # flat ends, no casing, under the roads
HIGH = ("motorway_link", "trunk", "motorway")   # one colour and one weight; streets pass under them
FLAT = ("primary",) + HIGH                      # coloured roads: the colour ends in a straight cut, not a round cap
RAIL = {"main": (3, 1.2, 2), "tram": (3, .9, 4)}          # rail kind: metres, min px, first zoom; anything else (siding, yard, crossover) uses OTHER
RAIL_OTHER = (2.6, .8, 4)
VIADUCT = 2.3                                   # a guideway (metro, people mover) is drawn this much wider: a deck of about 7 m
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
    G["light"] = m.get("light")                          # the light on the water: centre and strength by distance
    G["surface"] = {k: boxed([poly(r) for r in ps]) for k, ps in m["surface"].items()}
    inside = set(m.get("enterable", []))                 # buildings you can walk into (map.json "enterable": indices of surface.building), drawn darker
    G["surface"]["apron"], G["surface"]["paved"] = (boxed([poly(r) for r in rs]) for rs in airfield(m))
    for name, want in (("enterable", True), ("building", False)):
        G["surface"][name] = boxed([poly(r) for i, r in enumerate(m["surface"].get("building", [])) if (i in inside) == want])
    G["roofs"] = {name: boxed([poly(m["surface"]["building"][i]) for i in m.get("roofs", []) if (i in inside) == want]) for name, want in (("enterable", True), ("building", False))}      # station halls and sheds over the tracks (map.json "roofs")
    # per class: paths of the lines with >= 2 points, and per path (by id) its width, kind and whether it is in a tunnel.
    # Every per-class list in map.json (widths, pairgap, oneway, tunnel, kind) is indexed like roads[class].
    G["roads"], G["width"], G["kind"], G["tunnel"], G["nogap"] = {}, {}, {}, set(), {}
    G["ends"], G["joins"], through, streets = {}, {}, [], []
    ends = road_ends(m); alone = scraps(m); G["alone"] = {z: set() for z in alone}
    for k, ls in m["roads"].items():
        ws, gp = m.get("widths", {}).get(k, []), m.get("pairgap", {}).get(k, [])
        kinds, tun = m.get("kind", {}).get(k, {}), set(m.get("tunnel", {}).get(k, []))
        paths = []
        for i, a in enumerate(ls):
            if len(a) < 4: continue
            e = ends.get((k, i))
            if e: a = e["line"]; streets += e["stubs"]
            p = line(a); paths.append(p)
            if e: G["ends"][id(p)] = [(*a[:2], *a[2:4]), (*a[-2:], *a[-4:-2])]
            if i < len(ws) and ws[i]: G["width"].setdefault(k, {})[id(p)] = ws[i] + (gp[i] if i < len(gp) and gp[i] else 0); G["nogap"].setdefault(k, {})[id(p)] = ws[i]
            if str(i) in kinds: G["kind"][id(p)] = kinds[str(i)]
            if i in tun: G["tunnel"].add(id(p))
            for z in alone:
                if (k, i) in alone[z]: G["alone"][z].add(id(p))
        G["roads"][k] = paths
    for k, (a, w) in [("residential", x) for x in streets]: p = line(a); G["roads"][k].append(p); G["width"].setdefault(k, {})[id(p)] = G["nogap"].setdefault(k, {})[id(p)] = w
    G["roads"] = {k: boxed(ps) for k, ps in G["roads"].items()}
    for k, u, v, w in ends["joins"]: G["joins"].setdefault(k, []).append((u, v, w))
    G["tapers"] = {k: boxed([poly([r]) for c, r in ends["tapers"] if c == k]) for k in FLAT}
    G["through"] = boxed([line(a) for a in through_links(m)])
    G["median"] = {k: boxed(v) for k, v in medians(m, line).items()}
    G["whole"] = bool(m.get("street_surface"))           # surface.paved is the whole street surface and surface.main the yellow of the main roads on it
    G["sides"] = {tuple(sp["line"]): sp["sides"] for sp in m.get("spans", []) if "sides" in sp}      # a street on a bridge: its right and its left edge; [] = the street surface is the bridge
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
                G["ends"][id(p)] = [(*xy[0], *xy[1]), (*xy[-1], *xy[-2])]
                deck = G["sides"].get(tuple(sl)); out.append((k, p, idx[best[1]][1], deck and (line(deck[0]), line(deck[1]), line(deck[0] + [x for i in range(len(deck[1]) - 2, -1, -2) for x in deck[1][i:i + 2]]))))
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

def sampled(m, classes, step=1.5):
    """Points every few metres along the lines of some road classes (metres): xy, unit heading, half width, class and line number of each."""
    P, H, W, K, I = [], [], [], [], []
    for k in classes:
        ws, gp = m.get("widths", {}).get(k, []), m.get("pairgap", {}).get(k, [])
        for i, a in enumerate(m["roads"].get(k, [])):
            xy = np.asarray(a, float).reshape(-1, 2) * 32
            if len(xy) < 2: continue
            d = np.r_[0, np.cumsum(np.hypot(*np.diff(xy, axis=0).T))]; t = np.linspace(0, d[-1], max(2, int(d[-1] / step) + 1))
            q = np.c_[np.interp(t, d, xy[:, 0]), np.interp(t, d, xy[:, 1])]; h = np.gradient(q, axis=0); h /= np.maximum(np.hypot(*h.T), 1e-6)[:, None]
            w = (ws[i] if i < len(ws) and ws[i] else ROADS[k][0]) + (gp[i] if i < len(gp) and gp[i] else 0)
            P.append(q); H.append(h); W.append(np.full(len(q), w)); K += [k] * len(q); I.append(np.full(len(q), i))
    return np.vstack(P), np.vstack(H), np.concatenate(W), np.array(K), np.concatenate(I)

def road_ends(m):
    """Where the coloured roads (FLAT) end. {(class, i): the line, cut back to the edge of the street it runs into, and the rest of it as a street};
    "joins": (class, u, v, metres) of a round dot that closes the corner where one coloured road carries on as another, as wide as the narrower of the two.
    "tapers": (class, outline) of the stretch over which a road narrows after a wider one that it carries on, as a road does; without it there is a step."""
    from scipy.spatial import cKDTree
    P, H, W, K, I = sampled(m, [k for k in ROADS if k in m["roads"] and k not in THIN and k not in AERO]); tree = cKDTree(P)
    pale = {(k, i) for k, ix in m.get("pale", {}).items() for i in ix}      # ramps the game paints like a street (map.json "pale"): drawn as streets, so the highway's colour ends at its edge
    for k, i in pale: K[(K == k) & (I == i)] = "residential"
    out = {"joins": [], "tapers": []}; tip = np.r_[True, (I[1:] != I[:-1]) | (K[1:] != K[:-1])]; tip |= np.r_[tip[1:], True]
    for k in FLAT:
        ws, gp = m.get("widths", {}).get(k, []), m.get("pairgap", {}).get(k, [])
        for i, a in enumerate(m["roads"].get(k, [])):
            xy = np.asarray(a, float).reshape(-1, 2) * 32
            if len(xy) < 2: continue
            w = (ws[i] if i < len(ws) and ws[i] else ROADS[k][0]) + (gp[i] if i < len(gp) and gp[i] else 0)
            d = np.r_[0, np.cumsum(np.hypot(*np.diff(xy, axis=0).T))]; cut = [0., 0.]
            if (k, i) in pale: out[(k, i)] = dict(line=(np.vstack([xy[-1], xy[-1]]) / 32).ravel().tolist(), stubs=[((xy / 32).ravel().tolist(), w)]); continue
            at = lambda t: [np.interp(t, d, xy[:, 0]), np.interp(t, d, xy[:, 1])]
            for e, p in enumerate((xy[0], xy[-1])):
                near = {}                                 # the other lines that touch this end, each by its nearest point
                for q in tree.query_ball_point(p, 2.5):
                    key = (K[q], I[q])
                    if key != (k, i) and (key not in near or np.hypot(*(P[q] - p)) < np.hypot(*(P[near[key]] - p))): near[key] = q
                same = [q for (c, _), q in near.items() if c in (HIGH if k in HIGH else FLAT)]
                inner = np.array(at(min(d[-1], 8) if e == 0 else max(0, d[-1] - 8))); h = p - inner; h /= max(np.hypot(*h), 1e-6)
                if same:
                    out["joins"].append((k, *(p / 32), min(w, max(W[q] for q in same))))
                    wide = max((W[q] for q in same if tip[max(0, q - 1):q + 2].any() and abs(H[q] @ h) > .9), default=0)
                    if wide > w + 1:
                        t = np.linspace(0, min(6 * (wide - w), .8 * d[-1]), 12); c = np.array([at(x if e == 0 else d[-1] - x) for x in t]); n = np.gradient(c, axis=0)
                        n = np.c_[-n[:, 1], n[:, 0]] / np.maximum(np.hypot(*n.T), 1e-6)[:, None] * ((wide + (w - wide) * t / t[-1]) / 2)[:, None]
                        out["tapers"].append((k, (np.vstack([c + n, (c - n)[::-1]]) / 32).tolist()))
                    continue
                for q in near.values():
                    across = abs(h[0] * H[q][1] - h[1] * H[q][0])      # sine of the angle to the street: a street that carries straight on needs no cut
                    if across > .5: cut[e] = max(cut[e], W[q] / 2 / across)
                cut[e] = min(cut[e], .4 * d[-1])
            t0, t1 = cut[0], d[-1] - cut[1]
            if (cut[0] or cut[1]) and t1 - t0 < 2.5 * w: t0 = t1 = d[-1]; cut = [t0, 0]       # hardly any road left between the streets: all of it is street
            part = lambda a, b: (np.vstack([at(a), xy[(d > a + .3) & (d < b - .3)], at(b)]) / 32).ravel().tolist()
            out[(k, i)] = dict(line=part(t0, t1), stubs=[(part(*r), w) for r, c in (((0, t0), cut[0]), ((t1, d[-1]), cut[1])) if c])
    return out

def through_links(m):
    """Ramps that a highway goes on over: from every motorway or trunk end where neither carries on, the straightest way along the ramps to the next one.
    Zoomed out, where ramps are not drawn, these keep the highway in one piece."""
    from scipy.sparse import coo_matrix
    from scipy.sparse.csgraph import dijkstra
    from scipy.spatial import cKDTree
    big = [k for k in ("motorway", "trunk") if m["roads"].get(k)]
    if not big or not m["roads"].get("motorway_link"): return []
    P, H, _, K, I = sampled(m, big); tree = cKDTree(P)
    Q, _, _, _, J = sampled(m, ["motorway_link"], 4); links = cKDTree(Q); n = len(Q)
    a = np.flatnonzero(J[1:] == J[:-1]); pairs = [np.c_[a, a + 1]]
    first = np.r_[0, np.flatnonzero(J[1:] != J[:-1]) + 1]; tips = np.r_[first, first[1:] - 1, n - 1]
    for t in tips: pairs.append(np.array([(t, q) for q in links.query_ball_point(Q[t], 4) if J[q] != J[t]]).reshape(-1, 2))
    E = np.vstack(pairs).astype(int); vec = Q[E[:, 1]] - Q[E[:, 0]]; size = np.maximum(np.hypot(*vec.T), .1)
    hit = tree.query(Q)[0] < 3                            # ramp points on a motorway or trunk
    out = []
    for k in big:
        for i, line in enumerate(m["roads"][k]):
            xy = np.asarray(line, float).reshape(-1, 2) * 32
            if len(xy) < 2: continue
            for p, inner in ((xy[0], xy[min(1, len(xy) - 1)]), (xy[-1], xy[-2])):
                if any((K[q], I[q]) != (k, i) for q in tree.query_ball_point(p, 4)): continue
                start = links.query_ball_point(p, 4)
                if not start: continue
                h = (p - inner) / max(np.hypot(*(p - inner)), 1e-6)
                along = (vec * h).sum(1) / size; turn = lambda s: size * (3 - 2 * s * along)      # going straight on is cheapest
                g = coo_matrix((np.r_[turn(1), turn(-1)], (np.r_[E[:, 0], E[:, 1]], np.r_[E[:, 1], E[:, 0]])), (n, n)).tocsr()
                dist, prev, _ = dijkstra(g, indices=start, min_only=True, return_predecessors=True, limit=3000)
                far = np.hypot(*(Q - p).T) > 15
                goal = np.flatnonzero(hit & far & np.isfinite(dist))
                if not len(goal): continue
                j = goal[np.argmin(dist[goal])]; way = [j]
                while prev[way[-1]] >= 0: way.append(prev[way[-1]])
                out.append((np.vstack([p, Q[way[::-1]]]) / 32).ravel().tolist())
    return out

def scraps(m):
    """{block zoom: {(class, i)}}: streets left standing alone when the smaller roads that join them are not drawn yet; they are left out as well."""
    from scipy.sparse import coo_matrix
    from scipy.sparse.csgraph import connected_components
    from scipy.spatial import cKDTree
    out = {}
    for z, least in ((2, 1000), (3, 500)):               # metres of road that may stand alone
        P, _, _, K, I = sampled(m, [k for k in ROADS if k in m["roads"] and ROADS[k][2] <= z and k not in AERO], 3)
        new = np.r_[True, (I[1:] != I[:-1]) | (K[1:] != K[:-1])]; own = np.cumsum(new) - 1; first = np.flatnonzero(new); tips = np.r_[first, first[1:] - 1, len(P) - 1]
        E = np.array([(own[t], own[q]) for t, qs in zip(tips, cKDTree(P).query_ball_point(P[tips], 4)) for q in qs])
        group = connected_components(coo_matrix((np.ones(len(E)), E.T), (len(first), len(first))))[1]
        size = np.bincount(group, np.bincount(own) * 3.)
        out[z] = {(K[f], int(I[f])) for j, f in enumerate(first) if size[group[j]] < least and K[f] not in HIGH}
    return out

def airfield(m):
    """(apron, paved): paving that lies wholly along a runway belongs to the airfield, so it is drawn like the rest of it and not like a street."""
    paved = m["surface"].get("paved", []); apron = list(m["surface"].get("apron", []))
    if not m["roads"].get("runway"): return apron, paved
    from scipy.spatial import cKDTree
    P, _, W, _, _ = sampled(m, ["runway"], 5); tree = cKDTree(P); rest = []
    for rings in paved:
        d, j = tree.query(np.asarray(rings[0], float) * 32)
        (apron if (d < W[j] / 2 + 15).all() else rest).append(rings)
    return apron, rest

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
            if i >= 0 and not np.isnan(side[i, 0]): run.append(i); continue
            if len(run) >= 15:                            # 60 m or more: shorter bits look like scratches on the road
                cuts = [0] + [n for n in range(1, len(run)) if layer[run[n]] != layer[run[n - 1]]] + [len(run)]
                cuts = [0] + [a for a, b in zip(cuts[1:], cuts[2:]) if b - a > 5] + [len(run)]      # a bridge that is only crossed does not change the level
                for a, b in zip(cuts, cuts[1:]):
                    q = run[a:b + 1]                      # one point into the next piece, so they meet
                    if len(q) > 1: out.setdefault(int(layer[q[0]]), []).append(line(list((side[q] / 32).ravel())))
            run = []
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
    if G["light"]:                                       # the game lights its water from the middle of the island: bright lakes, canals and bays, dark channels far out
        l, (gc, ga) = G["light"], P["glow"]; at = skia.Point(l["u"], l["v"]); R = l["stops"][-1][0]
        glow = skia.GradientShader.MakeRadial(center=at, radius=R, colors=[color(gc, round(255 * ga * a)) for _, a in l["stops"]], positions=[r / R for r, _ in l["stops"]])
        c.drawCircle(at, R, skia.Paint(Shader=glow, Dither=True))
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
    if z >= 3:
        for k in ("building", "enterable"):
            bf, bl = fill(P[k]), stroke(P[k + "Line"], px)
            for p in surfp(k):
                c.drawPath(p, bf)
                if z >= 4: c.drawPath(p, bl)
    # rails: pale bands with an edge, over the streets and under the highways; bridges after the roads, tunnels dashed and faded
    def draw_rails(groups, casing=False, tunnel=False, wide=1):
        todo = [(p, max(mpx * px, mw * M * wide)) for kind, grp in groups.items() for mw, mpx, z0 in [RAIL.get(kind, RAIL_OTHER)] if z >= z0 for p in pick(grp, box, 1)]
        butt = dict(cap=skia.Paint.kButt_Cap)
        if tunnel:
            for p, w in todo: f = stroke(P["railLine"], min(w, 3 * M + px), [max(3 * px, 6 * M), max(2 * px, 4 * M)], **butt); f.setAlpha(110); c.drawPath(p, f)
            return
        if casing:                                       # a bridge: a gap on both sides, so it stands clear of what it crosses
            for p, w in todo: c.drawPath(p, stroke(P["urban"], w + 3.5 * px, **butt))
        for p, w in todo: c.drawPath(p, stroke(*((P["railCase"], w + 1.6 * px) if w >= 2.5 * px else (P["railLine"], w)), **butt))
        for p, w in todo:                                # tracks side by side lie 4.6 m apart: a thin line stays between them
            if w >= 2.5 * px: c.drawPath(p, stroke(P["rail"], w, **butt))
    def rails(where, casing=False): draw_rails({kind: grp for (w_, kind), grp in G["rails"].items() if w_ == where}, casing=casing, tunnel=where == "tunnel", wide=VIADUCT if where == "bridge" else 1)
    rails("tunnel")
    order = [k for k in ROADS if z >= ROADS[k][2] and k in G["roads"]]
    width = {k: max(ROADS[k][1] * px, ROADS[k][0] * M) for k in order}
    low = z < 4                                          # zoomed out: every highway is as wide as its own carriageway, without the gap to the other one
    edge = lambda w, k=None: w + (2 * px if w / px >= 4 else 1.1 * px if low and k in HIGH else 1 * px if w / px >= 2 else .6 * px)      # a highway keeps an outline that shows
    def wk(k, p):
        if low and k in HIGH: return max(ROADS[k][1] * px, G["nogap"].get(k, {}).get(id(p), ROADS[k][0]) * M)
        return max(ROADS[k][1] * px, G["width"][k][id(p)] * M) if id(p) in G["width"].get(k, {}) else width[k]
    roads = {k: [p for p in pick(G["roads"][k], box, 1) if (z >= 5 or G["kind"].get(id(p)) != "parking_aisle") and id(p) not in G["alone"].get(z, ())] for k in order}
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
    for p in surfp("apron"): c.drawPath(p, fill(P["apron"]))
    def tips(p, by, paint):                              # a flat end drawn a little longer
        for x, y, x1, y1 in G["ends"].get(id(p), []):
            d = max(math.hypot(x - x1, y - y1), 1e-9); hx, hy = (x - x1) / d, (y - y1) / d
            c.drawLine(x - hx * px / 2, y - hy * px / 2, x + hx * by, y + hy * by, paint)
    def draw_surface(ks):
        """streets and yards in one, with the edges the game gives them (map.json "street_surface"): the colour of each street stays inside the surface"""
        for p in pv: c.drawPath(p, stroke(P["road"]["residential"][1], 2 * px if z >= 5 else px))
        c.saveLayer(None, None)
        for p in pv: c.drawPath(p, fill(P["paved"]))
        def inside(q): q.setBlendMode(skia.BlendMode.kSrcATop); return q
        for k in ks:
            if k == "primary":
                for p in surfp("main"): c.drawPath(p, inside(fill(P["road"][k][0])))
            else:
                for p in roads[k]: c.drawPath(p, inside(stroke(P["road"][k][0], wk(k, p) + 2 * M)))
        c.restore()
    def draw_roads(ks, ground=False):
        """all casings, then all fills with the biggest roads last: a side street opens into the main road without a line across it"""
        whole = [k for k in ks if k != "raceway"] if ground and G["whole"] and not low else []; ks = [k for k in ks if k not in whole]      # zoomed out, streets are lines as before
        if whole: draw_surface(whole)
        for part in (1, 0):
            for k in ks:
                cap = skia.Paint.kButt_Cap if k in FLAT else skia.Paint.kRound_Cap; col = P["road"][k][part] if part or low <= (k in FLAT) else P["far"]      # streets are hairlines when zoomed out, so they are brighter there
                for p in roads[k]:
                    w = wk(k, p); q = stroke(col, edge(w, k) if part else w, cap=cap); c.drawPath(p, q)
                    if part and k in FLAT: tips(p, (edge(w, k) - w) / 2, q)
                for u, v, w in G["joins"].get(k, []) if k in FLAT else []:
                    w = max(ROADS[k][1] * px, w * M)
                    if box[0] - w <= u <= box[2] + w and box[1] - w <= v <= box[3] + w: c.drawCircle(u, v, (edge(w, k) if part else w) / 2, fill(col))
                for p in pick(G["tapers"][k], box, 1) if k in FLAT and not low else []: c.drawPath(p, stroke(col, 2 * px) if part else fill(col))
            for p in surfp("highway") if not ground and z >= 4 else []:      # the straight end of a highway that goes on as a street
                c.drawPath(p, stroke(P["road"]["motorway"][1], 2 * px) if part else fill(P["road"]["motorway"][0]))
            if part and ground:                          # paved ground (plazas, car parks, junction aprons) is road surface: same casing, fill under the road fills
                for p in pv if not whole else []: c.drawPath(p, stroke(P["road"]["residential"][1], 2 * px if z >= 5 else px))
                for p in pv if not whole else []: c.drawPath(p, fill(P["paved"]))
                for p in surfp("runway"): c.drawPath(p, stroke(P["road"]["runway"][1], px if z < 4 else 2 * px)); c.drawPath(p, fill(P["road"]["runway"][0]))      # runways as painted, over the paving around them
    draw_roads([k for k in paved if k not in HIGH], ground=True)
    rails("ground")
    if z < ROADS["motorway_link"][2]:                    # the ramps a highway goes on over, before ramps are drawn
        w = max(ROADS["trunk"][1] * px, ROADS["motorway_link"][0] * M); ps = pick(G["through"], box, 1)
        for p in ps: c.drawPath(p, stroke(P["road"]["trunk"][1], edge(w, "trunk")))
        for p in ps: c.drawPath(p, stroke(P["road"]["trunk"][0], w))
    draw_roads([k for k in paved if k in HIGH])
    def draw_medians(layer):
        if z >= 4 and layer in G["median"]:
            mp = stroke(P["road"]["motorway"][1], max(.8 * px, 1.2 * M), cap=skia.Paint.kButt_Cap)
            clear = stroke(P["road"]["motorway"][0], 6 * M, cap=skia.Paint.kButt_Cap)      # first over the edges of the two bridges, which meet here
            for q in (clear, mp) if layer else (mp,):
                for p in pick(G["median"][layer], box, 1): c.drawPath(p, q)
    draw_medians(0)
    # bridges: each way's stretch on a span drawn again, casing then fill, lowest layer first, so the upper way passes over
    if z >= 3:
        for layer in sorted(set(G["span_paths"]) | set(G["bridge_layers"]) | set(G["rail_spans"])):
            bx = [x for x in G["span_paths"].get(layer, []) if x[0] in order and (low or x[3] != []) and x[1].computeTightBounds().intersects(skia.Rect(*box))]
            for k, sp, base, deck in bx:
                if deck and not low: [c.drawPath(e, stroke(P["road"][k][1], 2 * px if z >= 5 else px, cap=skia.Paint.kButt_Cap)) for e in deck[:2]]
                else: c.drawPath(sp, stroke(P["road"][k][1], edge(wk(k, base)), cap=skia.Paint.kButt_Cap))
            for k, sp, base, deck in bx:                 # the fill runs a little over the end, or a fine line shows across the road there
                if deck and not low: c.drawPath(deck[2], fill(P["road"][k][0])); continue
                q = stroke(P["road"][k][0], wk(k, base), cap=skia.Paint.kButt_Cap); c.drawPath(sp, q); tips(sp, px, q)
            draw_medians(layer)
            if layer in G["bridge_layers"]: draw_rails(G["bridge_layers"][layer], casing=True, wide=VIADUCT)
            if layer in G["rail_spans"]: draw_rails(G["rail_spans"][layer], casing=True)
    else:
        for layer in sorted(G["bridge_layers"]): draw_rails(G["bridge_layers"][layer], casing=True, wide=VIADUCT)
    rails("bridge", casing=True)
    if z >= 3:                                           # roofs over the tracks: a train goes in under them
        for k, group in G["roofs"].items():
            for p in pick(group, box):
                c.drawPath(p, fill(P[k]))
                if z >= 4: c.drawPath(p, stroke(P[k + "Line"], px))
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
