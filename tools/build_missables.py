#!/usr/bin/env python3
"""Validate data/missables.json against data/locations.json.

Checks: unique ids, refs exist, sources present, notes <= 25 words,
chapter 1-5 or null, noReturn locks point at real missable ids. And that nothing
shown for a chapter gives away a later one: no later chapter, mission or person
in its texts, nor on the cards of the places it pins. What belongs to no chapter
is shown from chapter 1, or from its "from".
Usage: python3 tools/build_missables.py
"""
import json
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
KINDS = {"collectible", "mission", "vehicle", "weapon", "outfit", "trophy", "activity", "choice"}
CHARS = {"Jason", "Lucia", "either", None}

# people the story brings in after Chapter 1, and the chapter they turn up in
PEOPLE = {"Linda": 2, "Vicki": 2, "Bret": 2, "Moses": 2, "Dunk": 2, "Kyle": 3, "Tyrone": 3, "Yasmani": 3, "Randy": 3, "Yago": 3, "Andy": 3,
          "Halifax": 3, "Vanessa": 3, "Monty": 3, "Gil": 3, "Boobie": 3, "Nicole": 3, "Felipe": 4, "Shayna": 4, "Francisco": 4, "Mattia": 5, "Abe": 5}


def giveaways(chapter, missions, places):
    """What a text for this chapter may not say, as one pattern."""
    names = [m for c, ms in missions.items() if c > chapter for m in ms if m not in places]
    names += [n for n, c in PEOPLE.items() if c > chapter]
    late = [r"Chapters? (?:\d (?:to|and|or) )?[%d-9]" % (chapter + 1)] if chapter < 9 else []
    if chapter < 5:
        late += [r"(?i:credits|\bendings?\b|the finale|final choice)"]
    return re.compile("|".join(late + [r"\b%s\b" % re.escape(n) for n in names]))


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

    lists = json.loads((ROOT / "data/checklist.json").read_text())["lists"]
    story = next(x for x in lists if x["id"] == "story")["groups"]
    missions = {int(g["name"].split()[-1]): [i["name"] for i in g["items"]] for g in story}
    places = {s["name"] for s in loc["sections"]} | {x.get("district") for x in loc["landmarks"]}
    cards = {"g:" + x["id"]: x for x in loc["locations"]} | {"l:" + x["id"]: x for x in loc["landmarks"]}

    def check_quiet(where, chapter, *texts):
        for t in texts:
            hit = giveaways(chapter, missions, places).search(t or "")
            if hit:
                errs.append(f"{where}: gives away “{hit.group()}” in chapter {chapter}: {t}")

    for e in m["missables"]:
        if e.get("from") is not None and (e.get("chapter") is not None or e["from"] not in range(2, 6)):
            errs.append(f"missable {e['id']}: “from” is for what has no chapter, and 2 to 5")
        c = e.get("chapter") or e.get("from") or 1
        check_quiet("missable " + e["id"], c, e["name"], e["available"], e["deadline"], e["note"])
        for r in e.get("refs", []):
            check_quiet(f"missable {e['id']}, card of {r}", c, cards[r]["name"], cards[r].get("desc"))
    for n in m["noReturn"]:
        check_quiet("noReturn " + n["mission"], n["chapter"], n["mission"], n["note"])
    for t in m["tips"]:
        check_quiet("tip " + t["id"], t.get("from") or 1, t["text"])
    for s in m["sets"]:
        check_quiet("set " + s["id"], 1, s["name"], s["note"], s["reward"])

    if errs:
        print("\n".join(errs))
        sys.exit(1)
    print(f"OK: {len(m['missables'])} missables, {len(m['noReturn'])} noReturn, "
          f"{len(m['sets'])} sets, {len(m['tips'])} tips")


if __name__ == "__main__":
    main()
