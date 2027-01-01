#!/usr/bin/env python3
"""Export the map as layered GIS data: data/gis/*.geojson (one layer per file, consistent attributes).

Coordinates are WGS84 lon/lat in the same pseudo-projection the web map uses, so the layers line up with the
app's tiles in any web map or in QGIS (EPSG:4326, or EPSG:3857 on screen). Game metres convert as:
    u = (x + 16384) / 32,  v = (16384 - y) / 32        (map units, 0..1024)
    lon = u * 1.40625 / 1024,  lat = atan(sinh(-pi * v / 131072))   (degrees)
Every feature also carries game-metre values where they make sense (length_m, area_m2, x, y).

Usage: python3 tools/export_gis.py   (needs numpy, shapely)
"""
import json, math
from pathlib import Path
import numpy as np
from shapely.geometry import LineString, MultiPolygon, Point, Polygon, mapping, shape
from shapely.validation import make_valid
from shapely.strtree import STRtree

ROOT = Path(__file__).resolve().parent.parent
D, OUT = ROOT / "data", ROOT / "data" / "gis"
DEG = 180 / math.pi
def lonlat(u, v): return [round(u * 1.40625 / 1024, 7), round(math.atan(math.sinh(-math.pi * v / 131072)) * DEG, 7)]
def ring_ll(r): return [lonlat(u, v) for u, v in r] + ([lonlat(*r[0])] if list(r[0]) != list(r[-1]) else [])
def area_m2(rings):
    def a(r):
        r = np.asarray(r, float); x, y = r[:, 0], r[:, 1]
        return 0.5 * (np.dot(x, np.roll(y, -1)) - np.dot(y, np.roll(x, -1)))
    return round(abs(a(rings[0])) * 1024 - sum(abs(a(h)) * 1024 for h in rings[1:]), 1)   # 1 map unit = 32 m
def poly_feature(rings, props):
    """Polygon in map units -> valid GeoJSON Polygon/MultiPolygon (self-touching tracings are repaired)."""
    rings = [r for r in rings if len(r) >= 3]
    if not rings: return None
    g = Polygon(rings[0], rings[1:])
    if not g.is_valid:
        g = make_valid(g)
        parts = [p for p in getattr(g, "geoms", [g]) if isinstance(p, (Polygon, MultiPolygon))]
        parts = [q for p in parts for q in getattr(p, "geoms", [p]) if q.area > 1e-6]
        if not parts: return None
        g = parts[0] if len(parts) == 1 else MultiPolygon(parts)
    polys = list(getattr(g, "geoms", [g]))
    coords = [[ring_ll(list(p.exterior.coords)[:-1])] + [ring_ll(list(h.coords)[:-1]) for h in p.interiors] for p in polys]
    geom = {"type": "Polygon", "coordinates": coords[0]} if len(coords) == 1 else {"type": "MultiPolygon", "coordinates": coords}
    h = shape(geom)
    if not h.is_valid:                                   # rounding to 7 decimals can make a ring touch itself: repair in lon/lat
        parts = [q for q in getattr(make_valid(h), "geoms", [make_valid(h)]) for q in getattr(q, "geoms", [q]) if q.geom_type == "Polygon" and q.area > 0]
        if not parts: return None
        geom = mapping(parts[0] if len(parts) == 1 else MultiPolygon(parts))
    return {"type": "Feature", "properties": {**props, "area_m2": round(g.area * 1024, 1)}, "geometry": geom}
def write(name, feats, title):
    feats = [f for f in feats if f]
    for i, f in enumerate(feats): f["id"] = i + 1; f["properties"] = {"id": i + 1, **f["properties"]}
    (OUT / f"{name}.geojson").write_text(json.dumps({"type": "FeatureCollection", "name": name, "title": title, "features": feats}, separators=(",", ":")))
    print(f"{name:12s} {len(feats):6d} features")

m = json.loads((D / "map.json").read_text()); vec = json.loads((D / "vector.json").read_text()); loc = json.loads((D / "locations.json").read_text())
OUT.mkdir(exist_ok=True)

write("land", [poly_feature(p, {"class": "land"}) for p in vec["land"]], "Land (coastline) polygons")
DEPTH = {"deep": (0, "deep channel"), "depth1": (1, "shallow"), "depth2": (2, "shallower"), "depth3": (3, "very shallow")}
write("water", [poly_feature(p, {"class": "water", "depth": DEPTH[k][0], "depth_name": DEPTH[k][1]})
                for k in ("deep", "depth1", "depth2", "depth3") for p in m["surface"].get(k, [])],
      "Water shades. No feature = open sea. depth 0 = deep channels (darker than the open sea); 1 to 3 = shallows, lighter towards land. "
      "Bands 1 to 3 nest and include the land they surround, so draw 0, 1, 2, 3, then land.")
write("landcover", [poly_feature(p, {"class": k}) for k in ("urban", "paved", "apron", "runway", "raceway", "park", "bare", "lawn", "fairway", "sand") for p in m["surface"].get(k, [])],
      "Land cover: urban ground, street surface (paved: streets, yards, plazas and car parks in one, without highways), airport apron, runways, race and dirt tracks, parks and green space, sand and beaches. "
      "bare (brown-olive ground of mines and tips), lawn (golf courses, city parks) and fairway lie on top of park, which keeps its whole extent: draw them after it")
write("structures", [poly_feature(p, {"class": "structure"}) for p in m["surface"].get("structure", [])],
      "Long narrow structures: pipes, conveyors, gantries, boardwalks, platform roofs. They pass over roads and rails")
PIERW = dict(zip(range(len(m["roads"].get("pier", []))), m.get("widths", {}).get("pier", [])))
write("piers", [poly_feature(p, {"man_made": "pier"}) for p in m["surface"].get("pier", [])]
      + [{"type": "Feature", "properties": {"man_made": "pier", "width": PIERW.get(j), "length_m": round(LineString(np.asarray(a).reshape(-1, 2)).length * 32, 1)},
          "geometry": {"type": "LineString", "coordinates": [lonlat(a[i], a[i + 1]) for i in range(0, len(a), 2)]}}
         for j, a in enumerate(m["roads"].get("pier", [])) if len(a) >= 4],
      "Piers, jetties and marina fingers (man_made=pier): areas, and centre lines with their width")
AEROW = {"runway": 45.0, "taxiway": 20.0}
write("aeroways", [{"type": "Feature", "properties": {"aeroway": c, "width": (m.get("widths", {}).get(c) or [AEROW[c]] * (j + 1))[j],
                                                     "length_m": round(LineString(np.asarray(a).reshape(-1, 2)).length * 32, 1)},
                    "geometry": {"type": "LineString", "coordinates": [lonlat(a[i], a[i + 1]) for i in range(0, len(a), 2)]}}
                   for c in AEROW for j, a in enumerate(m["roads"].get(c, [])) if len(a) >= 4],
      "Runway and taxiway centre lines (aeroway=*), not part of the road network")
ENTER = set(m.get("enterable", []))
FOOT = STRtree([Polygon(b[0]) for b in m["surface"]["building"]])      # map.json "ships", "canopies": a point in each such footprint
SHIPS, ABOVE = ({int(i) for at in m.get(k, []) for i in FOOT.query(Point(at), predicate="within")} for k in ("ships", "canopies"))
write("buildings", [poly_feature(p, {"class": "ship" if j in SHIPS else "building", "enterable": j in ENTER, **({"over_road": True} if j in ABOVE else {})}) for j, p in enumerate(m["surface"]["building"])],
      "Building footprints and moored ships (class = building or ship). enterable = the in-game map paints the roof in its darker blue: buildings you can walk into. "
      "over_road = a roof above a road: toll plazas, petrol stations, gates")

# Road network, OSM style: one centre line per road, highway=* tags, split at junctions (shared from/to nodes) and at bridge
# ends. A motorway is two one-way lines, one per carriageway, drawn in the direction of travel (right-hand traffic); ramps
# are one-way where their direction is known. Any other road whose carriageways are under about 15 m apart is one line.
# Streets never join a motorway directly (it passes over them); ramps (motorway_link) do.
from shapely.ops import substring, unary_union
from shapely.prepared import prep
OSM = {"motorway": ("motorway", "asphalt"), "motorway_link": ("motorway_link", "asphalt"), "trunk": ("trunk", "asphalt"), "primary": ("primary", "asphalt"),
       "secondary": ("secondary", "asphalt"), "tertiary": ("tertiary", "asphalt"), "residential": ("residential", "asphalt"),
       "service": ("service", "asphalt"), "raceway": ("raceway", "asphalt"), "track": ("track", "dirt"), "footway": ("footway", "paved"), "path": ("path", "ground")}
WIDTH = {"motorway": 22.0, "motorway_link": 9.0, "trunk": 11.0, "primary": 12.0, "secondary": 11.0, "tertiary": 10.0, "residential": 8.0, "service": 6.0,
         "raceway": 12.0, "track": 3.0, "footway": 2.0, "path": 1.5}
KIND = {"roundabout": {"junction": "roundabout"}, "parking_aisle": {"service": "parking_aisle"}, "driveway": {"service": "driveway"}, "alley": {"service": "alley"}}
lines = []; tunnels = []; oneways = []; kinds = []   # tunnels[i]: line i runs underground (map.json "tunnel"); oneways[i]: one-way, drawn in the direction of travel (map.json "oneway")
for c in OSM:
    ws = m.get("widths", {}).get(c); tun = set(m.get("tunnel", {}).get(c, [])); one = set(m.get("oneway", {}).get(c, [])); kd = m.get("kind", {}).get(c, {})
    for j, a in enumerate(m["roads"].get(c, [])):
        if len(a) >= 4:
            g = LineString(np.asarray(a).reshape(-1, 2))
            if g.length * 32 >= 1: lines.append((c, g, ws[j] if ws and j < len(ws) else WIDTH[c])); tunnels.append(j in tun); oneways.append(j in one); kinds.append(kd.get(str(j)))
BIG = ("motorway", "motorway_link", "trunk")
def joins(ci, cj):
    mi, mj = ci == "motorway", cj == "motorway"
    return not ((mi and cj not in BIG) or (mj and ci not in BIG))
geoms = [g for _, g, _ in lines]; tree = STRtree(geoms)
cuts = [[] for _ in lines]
TOL = 0.5 / 32                                            # half a metre
# map.json "spans": stretches of a way on a bridge or in a tunnel, with their layer. The way under a span is the one that
# follows it (60 % or more of the span's vertices within 1.5 m); the span's ends, projected on it, cut it there.
SPANTOL = 1.5 / 32
span_iv = [[] for _ in lines]                             # per line: (from, to, kind, layer) along it
for sp in m.get("spans", []):
    if sp.get("of", "road") != "road" or len(sp.get("line", [])) < 4: continue
    xy = np.asarray(sp["line"], float).reshape(-1, 2); sl = LineString(xy)
    best = None
    for j in tree.query(sl.buffer(SPANTOL)):
        n = sum(geoms[j].distance(Point(q)) <= SPANTOL for q in xy)
        if n >= 0.6 * len(xy) and (best is None or n > best[0]): best = (n, j)
    if best is None: continue
    j = best[1]; d = sorted((geoms[j].project(Point(xy[0])), geoms[j].project(Point(xy[-1]))))
    if (d[1] - d[0]) * 32 >= 1: span_iv[j].append((d[0], d[1], sp.get("kind", "bridge"), int(sp.get("layer", 1))))
HAVE_SPANS = any(span_iv)
def in_span(j, d): return any(a - TOL <= d <= b + TOL and k == "bridge" for a, b, k, _ in span_iv[j])
for i, (ci, g, _) in enumerate(lines):
    for end in (Point(g.coords[0]), Point(g.coords[-1])):
        for j in tree.query(end.buffer(TOL)):
            if j == i or not joins(ci, lines[j][0]): continue
            d = geoms[j].project(end)
            if geoms[j].distance(end) <= TOL and TOL < d < geoms[j].length - TOL and not in_span(j, d) and not in_span(i, g.project(end)): cuts[j].append(d)
# bridges: over water, and motorways/ramps where they pass over another road
land = unary_union([Polygon(p[0], p[1:]).buffer(0) for p in vec["land"] if len(p[0]) >= 3]); pland = prep(land)
def bridge_spans(c, g, w):
    spans = []
    n = max(2, int(g.length * 32 / 4)); ds = np.linspace(0, g.length, n)
    wet = np.array([not pland.contains(g.interpolate(d)) for d in ds])
    i = 0
    while i < n:
        if wet[i]:
            j = i
            while j < n and wet[j]: j += 1
            if (ds[min(j, n - 1)] - ds[i]) * 32 >= 8: spans.append((max(0, ds[i] - 4 / 32), min(g.length, ds[min(j, n - 1)] + 4 / 32)))
            i = j
        else: i += 1
    if c.startswith("motorway") and not HAVE_SPANS:      # no spans in the data: guess that a motorway passes over every street it crosses
        for k in tree.query(g):
            ck = lines[k][0]
            if ck.startswith("motorway") or ck == "track": continue
            x = g.intersection(geoms[k])
            for p in getattr(x, "geoms", [x]):
                if p.geom_type != "Point": continue
                d = g.project(p); half = (lines[k][2] / 2 + 6) / 32
                spans.append((max(0, d - half), min(g.length, d + half)))
    spans.sort(); merged = []
    for a, b in spans:
        if merged and a <= merged[-1][1]: merged[-1] = (merged[-1][0], max(merged[-1][1], b))
        else: merged.append((a, b))
    return merged
roads, nodes = [], {}
def near_key(table, pt):
    """the 1 m grid cell to file a junction under: one already used within 0.75 m, else the point's own"""
    kx, ky = round(pt[0] * 32), round(pt[1] * 32)
    for dx in (0, -1, 1):
        for dy in (0, -1, 1):
            q = table.get((kx + dx, ky + dy))
            if q is not None and math.hypot(q[-1][0] - pt[0], q[-1][1] - pt[1]) * 32 <= 0.75: return (kx + dx, ky + dy)
    return (kx, ky)
def node(pt):
    k = near_key(nodes, pt)
    if k not in nodes: nodes[k] = (len(nodes) + 1, lonlat(*pt), pt)
    return nodes[k][0]
pieces = []                                              # (class, width, coords, bridge: True, False or "tunnel", one-way, layer, kind)
for li, ((c, g, w), ds, tn, ow, kd) in enumerate(zip(lines, cuts, tunnels, oneways, kinds)):
    wet = [] if tn else bridge_spans(c, g, w)            # over water (and the motorway guess when the data has no spans)
    sv = span_iv[li]
    marks = sorted(set([0.0, g.length] + [d for d in ds] + [x for s_ in wet for x in s_] + [x for a, b, _, _ in sv for x in (a, b)]))
    for a, b in zip(marks, marks[1:]):
        if (b - a) * 32 < 0.5: continue
        seg = substring(g, a, b); mid = (a + b) / 2
        hit = [(k, lay) for s0, s1, k, lay in sv if s0 <= mid <= s1]
        if tn: br, lay = "tunnel", -1
        elif hit: br, lay = ("tunnel" if hit[0][0] == "tunnel" else True), max(l for _, l in hit) if hit[0][0] != "tunnel" else min(l for _, l in hit)
        elif any(s0 <= mid <= s1 for s0, s1 in wet): br, lay = True, 1
        else: br, lay = False, 0
        pieces.append((c, w, list(seg.coords), br, ow, lay, kd))
for c, w, p, br, ow, lay, kd in pieces:
    hw, sf = OSM["raceway" if kd == "raceway" else c]
    props = {"highway": hw, "surface": sf, "width": w, "length_m": round(LineString(p).length * 32, 1),
             "bridge": "yes" if br is True else None, "tunnel": "yes" if br == "tunnel" else None, "layer": lay, "oneway": "yes" if ow else "no",
             **KIND.get(kd, {}), "from_node": node(p[0]), "to_node": node(p[-1])}
    roads.append({"type": "Feature", "properties": props, "geometry": {"type": "LineString", "coordinates": [lonlat(u, v) for u, v in p]}})
write("roads", roads, "Road centre lines, one per road, OSM tagging (highway, surface, bridge, tunnel, layer, width, oneway). Split at junctions (from_node/to_node) and bridge ends.")
# boundaries: neighbourhoods (sections), municipalities and counties merged from them, and the game's regions.
# OSM: boundary=administrative relations (admin_level 6 county, 8 municipality, 10 neighbourhood) and place=region for regions.
g2u = lambda pts: [[(x + 16384) / 32, (16384 - y) / 32] for x, y in pts]
def as_poly(rings):
    g = Polygon(rings[0], rings[1:]) if len(rings[0]) >= 3 else None
    return None if g is None else (g if g.is_valid else make_valid(g).buffer(0))
BOUND = []                                                # (level name, admin_level or None, name, shapely geometry in map units, extra tags)
secs = [(sx, as_poly([g2u(sx["points"])])) for sx in loc["sections"] if len(sx["points"]) >= 3]
for sx, g in secs:
    if g is not None and not g.is_empty: BOUND.append(("neighbourhood", 10, sx["name"], g, {"is_in:municipality": sx.get("municipality") or None, "is_in:county": sx.get("county") or None}))
for key, lvl, al in (("municipality", "municipality", 8), ("county", "county", 6)):
    groups = {}
    for sx, g in secs:
        if sx.get(key) and g is not None: groups.setdefault(sx[key], []).append(g.buffer(0.02))     # 0.6 m overlap closes slivers between neighbours
    for name, gs in sorted(groups.items()): BOUND.append((lvl, al, name, unary_union(gs).buffer(-0.02), {}))
for r in vec["regions"]:
    rings = r["rings"] if isinstance(r["rings"][0][0], list) else [r["rings"]]
    g = as_poly(rings)
    if g is not None and not g.is_empty: BOUND.append(("region", None, r["name"], g, {}))
def geom_rings(g):
    """outer and inner rings (lists of (u, v)) of a Polygon / MultiPolygon"""
    out = []
    for p in getattr(g, "geoms", [g]):
        if p.geom_type != "Polygon" or p.is_empty: continue
        out.append(("outer", list(p.exterior.coords)[:-1])); out += [("inner", list(h.coords)[:-1]) for h in p.interiors]
    return out
# places and landmarks as OSM nodes: a real-world OSM tag where one fits, and the game category as leonida:* tags
CATS = {c["slug"]: c for c in loc["categories"]}
POI = {"shop:atm": {"amenity": "atm"}, "food:bar": {"amenity": "bar"}, "food:caf-and-takeout": {"amenity": "cafe"}, "food:street-food": {"amenity": "fast_food"},
       "food:nightclub": {"amenity": "nightclub"}, "food:food-and-drink": {"amenity": "restaurant"}, "shop:gas-station": {"amenity": "fuel"},
       "shop:ev-charger": {"amenity": "charging_station"}, "bank": {"amenity": "bank"}, "civic:police-station": {"amenity": "police"},
       "civic:fire-station": {"amenity": "fire_station"}, "civic:hospital": {"amenity": "hospital"}, "transport:bus-stop": {"highway": "bus_stop"},
       "transport:helipad": {"aeroway": "helipad"}, "transport:parking-garage": {"amenity": "parking", "parking": "multi-storey"},
       "transport:station": {"railway": "station"}, "transport:marina": {"leisure": "marina"}, "transport:airport": {"aeroway": "aerodrome"},
       "transport:ferry": {"amenity": "ferry_terminal"}, "shop:clothes-shop": {"shop": "clothes"}, "clothing": {"shop": "clothes"},
       "store:convenience-store": {"shop": "convenience"}, "store:liquor-store": {"shop": "alcohol"}, "shop:ammu-nation": {"shop": "weapons"},
       "shop:hair-salon": {"shop": "hairdresser"}, "shop:electronics": {"shop": "electronics"}, "shop:shoe-shop": {"shop": "shoes"},
       "shop:mod-shop": {"shop": "car_repair"}, "shop:tattoo-parlour": {"shop": "tattoo"}, "shop:vehicle-rental": {"amenity": "car_rental"},
       "shop:car-wash": {"amenity": "car_wash"}, "shop:phone-store": {"shop": "mobile_phone"}, "leisure:gym": {"leisure": "fitness_centre"},
       "leisure:golf": {"leisure": "golf_course"}, "leisure:cinema": {"amenity": "cinema"}, "arcade": {"leisure": "amusement_arcade"},
       "building:landmark": {"tourism": "attraction"}, "building:city-town": {"place": "town"}, "streetart": {"tourism": "artwork", "artwork_type": "mural"},
       "mural": {"tourism": "artwork", "artwork_type": "mural"}, "range": {"leisure": "sports_centre", "sport": "shooting"}, "fishing": {"leisure": "fishing"},
       "safehouse": {"building": "residential"}, "bridge": {"man_made": "bridge"}}
def place_tags(l):
    c = l.get("cat") or "other"; cat = CATS.get(c, {})
    t = {"name": l.get("name"), **POI.get(c, {}), "leonida:category": c, "leonida:category_name": cat.get("name"), "leonida:group": cat.get("group"),
         "leonida:district": l.get("district"), "leonida:area": l.get("area"), "description": l.get("desc"), "leonida:id": l.get("id")}
    return {k: str(v) for k, v in t.items() if v not in (None, "")}
POINTS = [((l["x"] + 16384) / 32, (16384 - l["y"]) / 32, place_tags(l)) for l in loc["locations"]] + \
         [((l["x"] + 16384) / 32, (16384 - l["y"]) / 32, {k: str(v) for k, v in {"name": l.get("name"), "tourism": "attraction", "leonida:category": "landmark",
           "leonida:group": "Landmarks", "leonida:district": l.get("district"), "leonida:area": l.get("area"), "leonida:tags": ",".join(l.get("tags", [])) or None,
           "leonida:id": l.get("id")}.items() if v not in (None, "")}) for l in loc["landmarks"]]
# level crossings (map.json "points"): the crossing point becomes a vertex of the road piece and of the rail line, so in the
# .osm file both ways share it (a node tagged railway=level_crossing)
RA = m.get("rail_attrs") or [{} for _ in m["rails"]]
rails_xy = [np.asarray(a, float).reshape(-1, 2).tolist() for a in m["rails"]]
def insert_at(coords, pt):
    """put pt into the coords list on its nearest segment; returns the index it went to"""
    q = np.asarray(coords, float); a, b = q[:-1], q[1:]; ab = b - a; t = np.clip(((pt - a) * ab).sum(1) / np.maximum((ab * ab).sum(1), 1e-12), 0, 1)
    k = int(np.argmin(np.hypot(*(a + ab * t[:, None] - pt).T))); coords.insert(k + 1, [float(pt[0]), float(pt[1])]); return k + 1
LC = [np.asarray(pt["at"], float) for pt in m.get("points", []) if pt.get("kind") == "level_crossing"]
lc_pieces = STRtree([LineString(p) for _, _, p, *_ in pieces]) if pieces else None
lc_rails = STRtree([LineString(r) for r in rails_xy if len(r) >= 2]) if rails_xy else None
rail_idx = [i for i, r in enumerate(rails_xy) if len(r) >= 2]
crossings = []
for pt in LC:
    P0 = Point(pt); ok = False
    if lc_pieces is not None:
        j = lc_pieces.nearest(P0)
        if LineString(pieces[j][2]).distance(P0) * 32 <= 6:
            pieces[j] = (*pieces[j][:2], [list(x) for x in pieces[j][2]], *pieces[j][3:]); insert_at(pieces[j][2], pt); ok = True
    if lc_rails is not None:
        r = rail_idx[lc_rails.nearest(P0)]
        if LineString(rails_xy[r]).distance(P0) * 32 <= 6: insert_at(rails_xy[r], pt)
    crossings.append({"type": "Feature", "properties": {"railway": "level_crossing", "on_road": ok}, "geometry": {"type": "Point", "coordinates": lonlat(*pt)}})
LCKEYS = {(round(p[0] * 3200), round(p[1] * 3200)) for p in LC}
# the same network as an OpenStreetMap XML file (opens in JOSM, QGIS, osmium, routing engines)
from xml.sax.saxutils import quoteattr
nid = {}; out = ['<?xml version="1.0" encoding="UTF-8"?>', '<osm version="0.6" generator="leonida-atlas export_gis.py" upload="never">']
njunction = {}
def osm_node(pt, shared=True):
    """Way ends share a node (a junction). Points along a way get their own, so a road crossing over or under another does not join it.
    Level-crossing points are shared between the road and the rail way."""
    lk = (round(pt[0] * 3200), round(pt[1] * 3200))
    if lk in LCKEYS:
        k = ("lc",) + lk
        if k not in nid:
            nid[k] = -(len(nid) + 1); lon, lat = lonlat(*pt); out.append(f'  <node id="{nid[k]}" lat="{lat}" lon="{lon}" version="1"><tag k="railway" v="level_crossing"/></node>')
        return nid[k]
    if shared:
        k = near_key(njunction, pt); njunction.setdefault(k, (pt,))
    else: k = ("own", len(nid))
    if k not in nid:
        nid[k] = -(len(nid) + 1); lon, lat = lonlat(*pt); out.append(f'  <node id="{nid[k]}" lat="{lat}" lon="{lon}" version="1"/>')
    return nid[k]
ways = []
for c, w, p, br, ow, lay, kd in pieces:
    refs = []
    for q, pt in enumerate(p):
        r = osm_node(pt, q in (0, len(p) - 1))
        if not refs or refs[-1] != r: refs.append(r)
    if len(refs) >= 2: ways.append((refs, c, w, br, ow, lay, kd))
for i, (refs, c, w, br, ow, lay, kd) in enumerate(ways):
    hw, sf = OSM["raceway" if kd == "raceway" else c]
    tags = {"highway": hw, "surface": sf, "width": str(w), "oneway": "yes" if ow else "no", **KIND.get(kd, {})}
    if br == "tunnel": tags.update(tunnel="yes", layer=str(lay or -1))
    elif br: tags.update(bridge="yes", layer=str(lay or 1))
    out.append(f'  <way id="{-(i + 1)}" version="1">' + "".join(f'<nd ref="{r}"/>' for r in refs) + "".join(f"<tag k={quoteattr(k)} v={quoteattr(v)}/>" for k, v in tags.items()) + "</way>")
RJ = {}                                                   # rail junctions: rail lines that share a vertex share a node
def rail_node(pt):
    lk = (round(pt[0] * 3200), round(pt[1] * 3200))
    if lk in LCKEYS: return osm_node(pt)
    k = ("rail",) + (round(pt[0] * 320), round(pt[1] * 320))     # 0.1 m grid
    if k not in nid:
        nid[k] = -(len(nid) + 1); lon, lat = lonlat(*pt); out.append(f'  <node id="{nid[k]}" lat="{lat}" lon="{lon}" version="1"/>')
    return nid[k]
for i, (r, at) in enumerate(zip(rails_xy, RA)):
    if len(r) < 2: continue
    refs = [rail_node(pt) for pt in r]; refs = [x for q, x in enumerate(refs) if q == 0 or x != refs[q - 1]]
    if len(refs) < 2: continue
    tags = {"railway": "tram" if at.get("kind") == "tram" else "rail"}
    if at.get("kind") in ("siding", "yard", "crossover"): tags["service"] = at["kind"]
    if at.get("tracks"): tags["tracks"] = str(at["tracks"])
    if at.get("bridge"): tags.update(bridge="yes", layer="1")
    if at.get("tunnel"): tags.update(tunnel="yes", layer="-1")
    out.append(f'  <way id="{-(len(ways) + i + 1)}" version="1">' + "".join(f'<nd ref="{x}"/>' for x in refs) + "".join(f"<tag k={quoteattr(k)} v={quoteattr(v)}/>" for k, v in tags.items()) + "</way>")
for i, (u, v, tags) in enumerate(POINTS):
    lon, lat = lonlat(u, v); nid[("poi", i)] = -(len(nid) + 1)
    out.append(f'  <node id="{nid[("poi", i)]}" lat="{lat}" lon="{lon}" version="1">' + "".join(f"<tag k={quoteattr(k)} v={quoteattr(v)}/>" for k, v in tags.items()) + "</node>")
rel = 0
for lvl, al, name, g, extra in BOUND:
    members = []
    for role, ring in geom_rings(g):
        if len(ring) < 3: continue
        refs = []
        for pt in ring + [ring[0]]:
            k = ("b", len(nid)); nid[k] = -(len(nid) + 1); lon, lat = lonlat(*pt); out.append(f'  <node id="{nid[k]}" lat="{lat}" lon="{lon}" version="1"/>'); refs.append(nid[k])
        refs[-1] = refs[0]
        wid = -(len(ways) + len(m["rails"]) + 100000 + len(members) + rel * 1000)
        out.append(f'  <way id="{wid}" version="1">' + "".join(f'<nd ref="{r}"/>' for r in refs) + "</way>"); members.append((role, wid))
    if not members: continue
    rel += 1
    tags = {"type": "boundary", "name": name}
    if al: tags.update(boundary="administrative", admin_level=str(al))
    else: tags.update(boundary="place", place="region")
    tags.update({k: v for k, v in extra.items() if v}); tags["leonida:level"] = lvl
    out.append(f'  <relation id="{-rel}" version="1">' + "".join(f'<member type="way" ref="{w}" role="{r}"/>' for r, w in members) + "".join(f"<tag k={quoteattr(k)} v={quoteattr(v)}/>" for k, v in tags.items()) + "</relation>")
out.append("</osm>")
(OUT / "leonida.osm").write_text("\n".join(out))
print(f"leonida.osm  {len(nid)} nodes ({len(POINTS)} places and landmarks), {len(ways)} road ways, {rel} boundary relations")
write("rails", [{"type": "Feature", "properties": {"class": "rail", "kind": at.get("kind", "main"), "bridge": "yes" if at.get("bridge") else None,
                                                  "tunnel": "yes" if at.get("tunnel") else None, "tracks": at.get("tracks"), "length_m": round(LineString(r).length * 32, 1)},
                 "geometry": {"type": "LineString", "coordinates": [lonlat(u, v) for u, v in r]}}
                for r, at in zip(rails_xy, RA) if len(r) >= 2 and LineString(r).length > 0], "Railway lines (kind: main, siding, yard, crossover, tram)")
write("crossings", crossings, "Level crossings (railway=level_crossing)")
# unjoined ends of the big roads: an end that touches no other line (a check for the data, printed only)
ends = {}
for c, w, p, *_ in pieces:
    for e in (p[0], p[-1]): ends.setdefault(near_key(ends, e), ([], e))[0].append(c)
lone = {}
for k, (cs, _) in ends.items():
    if len(cs) == 1 and cs[0] in ("motorway", "motorway_link", "trunk"): lone[cs[0]] = lone.get(cs[0], 0) + 1
print("unjoined ends", lone)
g2u = lambda pts: [[(x + 16384) / 32, (16384 - y) / 32] for x, y in pts]
def bfeat(lvl, al, name, g, extra):
    parts = [poly_feature([list(p.exterior.coords)[:-1]] + [list(h.coords)[:-1] for h in p.interiors], {}) for p in getattr(g, "geoms", [g]) if p.geom_type == "Polygon" and not p.is_empty]
    parts = [q for q in parts if q]
    if not parts: return None
    geom = parts[0]["geometry"] if len(parts) == 1 else {"type": "MultiPolygon", "coordinates": [c for q in parts for c in ([q["geometry"]["coordinates"]] if q["geometry"]["type"] == "Polygon" else q["geometry"]["coordinates"])]}
    props = {"name": name, "level": lvl, "admin_level": al, **{k.split(":")[-1]: v for k, v in extra.items() if v}, "area_m2": round(g.area * 1024, 1)}
    return {"type": "Feature", "properties": props, "geometry": geom}
write("boundaries", [bfeat(*b) for b in sorted(BOUND, key=lambda b: (b[1] or 0, b[2]))],
      "Area boundaries: county (admin_level 6), municipality (8), neighbourhood (10), and the game's regions (level region). Turn levels on or off by the level field.")
write("districts", [poly_feature(r["rings"] if isinstance(r["rings"][0][0], list) else [r["rings"]], {"name": r["name"], "kind": "region"}) for r in vec["regions"]]
      + [poly_feature([g2u(sx["points"])], {"name": sx["name"], "kind": "neighbourhood", "municipality": sx.get("municipality"), "county": sx.get("county")}) for sx in loc["sections"]],
      "Regions and neighbourhoods (kind)")
pt = lambda x, y: {"type": "Point", "coordinates": lonlat((x + 16384) / 32, (16384 - y) / 32)}
write("places", [{"type": "Feature", "properties": {"name": l.get("name"), "category": l.get("cat"), "category_name": CATS.get(l.get("cat"), {}).get("name"),
                                                    "group": CATS.get(l.get("cat"), {}).get("group"), "description": l.get("desc"), "district": l.get("district"),
                                                    "area": l.get("area"), "municipality": l.get("municipality"), "community": l.get("community"),
                                                    **POI.get(l.get("cat"), {}), "precision": l.get("precision"), "x": l["x"], "y": l["y"], "source_id": l["id"]},
                  "geometry": pt(l["x"], l["y"])}
                 for l in loc["locations"]], "Places: every collectible, activity, mission and event start, shop and service, with its category and group "
                 "(Collectibles, Activities, Crime, Places, Other) and an OSM tag (amenity, shop, ...) where a real-world one fits")
for grp in sorted({c["group"] for c in loc["categories"]}):          # the same places split by group, for quick loading in a GIS
    write("places_" + grp.lower(), [{"type": "Feature", "properties": {"name": l.get("name"), "category": l.get("cat"), "category_name": CATS[l["cat"]]["name"],
                                                                       "description": l.get("desc"), "district": l.get("district"), "x": l["x"], "y": l["y"], "source_id": l["id"]},
                                     "geometry": pt(l["x"], l["y"])} for l in loc["locations"] if CATS.get(l.get("cat"), {}).get("group") == grp], f"{grp}: places in this group")
write("landmarks", [{"type": "Feature", "properties": {"name": l.get("name"), "district": l.get("district"), "area": l.get("area"), "tags": ",".join(l.get("tags", [])),
                                                       "x": l["x"], "y": l["y"], "source_id": l["id"]}, "geometry": pt(l["x"], l["y"])}
                    for l in loc["landmarks"]], "Landmarks")
