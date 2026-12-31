#!/usr/bin/env python3
"""Validate data/roadworks.json against data/locations.json.

Checks: unique ids, required fields, known district, notes <= 25 words,
position in world bounds, refs exist and are within 150 m, https sources,
confidence and no gtabase.com sources.
Usage: python3 tools/build_roadworks.py [path]
"""
import json
import math
import sys
from pathlib import Path
from urllib.parse import urlparse

ROOT = Path(__file__).resolve().parent.parent


def words(s):
    return len(s.split())


def main():
    path = Path(sys.argv[1]) if len(sys.argv) > 1 else ROOT / "data/roadworks.json"
    r = json.loads(path.read_text())
    loc = json.loads((ROOT / "data/locations.json").read_text())
    places = {"g:" + x["id"]: x for x in loc["locations"]}
    places.update({"l:" + x["id"]: x for x in loc["landmarks"]})
    districts = {x.get("district") for x in loc["locations"] if x.get("district")}
    districts |= {s["name"] for s in loc["sections"]}
    errs = []
    seen = set()

    for e in r["roadworks"]:
        i = e.get("id", "")
        w = "roadwork " + (i or "?")
        if not i:
            errs.append(f"{w}: missing id")
        elif i in seen:
            errs.append(f"{w}: duplicate id {i}")
        else:
            seen.add(i)
        for field in ("name", "road", "note", "placed"):
            if not isinstance(e.get(field), str) or not e[field].strip():
                errs.append(f"{w}: missing {field}")
        if e.get("district") not in districts:
            errs.append(f"{w}: unknown district")
        note = e.get("note")
        if isinstance(note, str) and words(note) > 25:
            errs.append(f"{w}: note has {words(note)} words")
        x, y = e.get("x"), e.get("y")
        if (isinstance(x, bool) or not isinstance(x, (int, float)) or
                isinstance(y, bool) or not isinstance(y, (int, float))):
            errs.append(f"{w}: position must be numbers")
        elif not (-16384 <= x <= 16384 and -16384 <= y <= 16384):
            errs.append(f"{w}: position out of bounds")
        refs = e.get("refs") or []
        if not refs:
            errs.append(f"{w}: no refs")
        near = False
        known = 0
        for ref in refs:
            p = places.get(ref)
            if p is None:
                errs.append(f"{w}: unknown ref {ref}")
                continue
            known += 1
            if isinstance(x, (int, float)) and isinstance(y, (int, float)) and math.hypot(p["x"] - x, p["y"] - y) <= 150:
                near = True
        if known and not near:
            errs.append(f"{w}: no ref within 150 m")
        sources = e.get("sources") or []
        if not sources:
            errs.append(f"{w}: no sources")
        for s in sources:
            u = urlparse(s) if isinstance(s, str) else None
            if not u or u.scheme != "https" or not u.netloc:
                errs.append(f"{w}: bad source {s}")
            elif u.hostname == "gtabase.com" or (u.hostname or "").endswith(".gtabase.com"):
                errs.append(f"{w}: source on gtabase.com")
        conf = e.get("confidence")
        if conf not in ("high", "medium"):
            errs.append(f"{w}: bad confidence")
        elif conf == "high" and len(sources) < 2:
            errs.append(f"{w}: high confidence needs 2+ sources")

    if errs:
        print("\n".join(errs))
        sys.exit(1)
    print(f"OK: {len(r['roadworks'])} road works")


if __name__ == "__main__":
    main()
