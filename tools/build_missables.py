#!/usr/bin/env python3
"""Validate data/missables.json against data/locations.json.

Checks: unique ids, refs exist, sources present, notes <= 25 words,
chapter 1-5 or null, noReturn locks point at real missable ids.
Usage: python3 tools/build_missables.py
"""
import json
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
KINDS = {"collectible", "mission", "vehicle", "weapon", "outfit", "trophy", "activity", "choice"}
CHARS = {"Jason", "Lucia", "either", None}


def words(s):
    return len(s.split())


def main():
    m = json.loads((ROOT / "data/missables.json").read_text())
    loc = json.loads((ROOT / "data/locations.json").read_text())
    valid = {"g:" + x["id"] for x in loc["locations"]} | {"l:" + x["id"] for x in loc["landmarks"]}
    errs = []

    def check_note(where, text):
        if words(text) > 25:
            errs.append(f"{where}: note has {words(text)} words")

    seen = set()

    def uniq(where, i):
        if i in seen:
            errs.append(f"{where}: duplicate id {i}")
        seen.add(i)

    for e in m["missables"]:
        w = "missable " + e.get("id", "?")
        uniq(w, e["id"])
        if e.get("kind") not in KINDS:
            errs.append(f"{w}: bad kind")
        if e.get("character") not in CHARS:
            errs.append(f"{w}: bad character")
        if e.get("chapter") is not None and e["chapter"] not in range(1, 6):
            errs.append(f"{w}: bad chapter")
        if e.get("confidence") not in ("high", "medium"):
            errs.append(f"{w}: bad confidence")
        if not e.get("sources"):
            errs.append(f"{w}: no sources")
        if e.get("confidence") == "high" and len(e.get("sources", [])) < 2:
            errs.append(f"{w}: high confidence needs 2+ sources")
        check_note(w, e["note"])
        for r in e.get("refs", []):
            if r not in valid:
                errs.append(f"{w}: unknown ref {r}")
    ids = {e["id"] for e in m["missables"]}
    for n in m["noReturn"]:
        w = "noReturn " + n["mission"]
        if n.get("chapter") not in range(1, 6):
            errs.append(f"{w}: bad chapter")
        check_note(w, n["note"])
        for i in n["locks"]:
            if i not in ids:
                errs.append(f"{w}: unknown lock {i}")
    for s in m["sets"]:
        w = "set " + s["id"]
        uniq(w, s["id"])
        if not s.get("sources"):
            errs.append(f"{w}: no sources")
        check_note(w, s["note"])
        for r in s.get("refs", []):
            if r not in valid:
                errs.append(f"{w}: unknown ref {r}")
    for t in m["tips"]:
        w = "tip " + t["id"]
        uniq(w, t["id"])
        if not t.get("sources"):
            errs.append(f"{w}: no sources")
        check_note(w, t["text"])

    if errs:
        print("\n".join(errs))
        sys.exit(1)
    print(f"OK: {len(m['missables'])} missables, {len(m['noReturn'])} noReturn, "
          f"{len(m['sets'])} sets, {len(m['tips'])} tips")


if __name__ == "__main__":
    main()
