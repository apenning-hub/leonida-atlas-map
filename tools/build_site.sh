#!/bin/sh
# Assemble _site/ for GitHub Pages: the web app flat, plus data/*.json (water.bin is only for the native app).
set -e
cd "$(dirname "$0")/.."
rm -rf _site && mkdir -p _site/data
cp -R web/. _site/
cp data/locations.json data/vector.json data/checklist.json data/missables.json data/roadworks.json data/roads.json _site/data/
cp -R tiles _site/tiles   # pre-rendered map (tools/render_tiles.py)
[ -d fanart ] && cp -R fanart _site/fanart   # Rockstar's art (fanart/README.md); the app works without it
python3 - <<'PY'
import hashlib, json, re
from pathlib import Path
S = Path("_site")
css = (S / "style.css").read_text(encoding="utf-8"); assert css.count("{") == css.count("}"), "style.css: a brace is missing"
# the web map shows the land as pictures and needs only the region names and road shields of vector.json: a few KB to download instead of 850
v = json.loads((S / "data/vector.json").read_text(encoding="utf-8")); v.pop("land", None)
for r in v["regions"]: r.pop("rings", None)
(S / "data/vector.json").write_text(json.dumps(v, ensure_ascii=False, separators=(",", ":")), encoding="utf-8")
# the places, the biggest download, column by column instead of row by row: the same data, a quarter smaller once compressed (app.js puts the rows back)
d = json.loads((S / "data/locations.json").read_text(encoding="utf-8"))
for part in ("locations", "landmarks"): d[part] = {k: [l.get(k) for l in d[part]] for k in dict.fromkeys(k for l in d[part] for k in l)}
(S / "data/places.json").write_text(json.dumps(d, ensure_ascii=False, separators=(",", ":")), encoding="utf-8")
# under its own name, so a browser still holding an older app.js finds locations.json as it expects it (it is not in sw.js, so nobody downloads both)
js = (S / "app.js").read_text(encoding="utf-8"); assert js.count('data("locations"') == 1
(S / "app.js").write_text(js.replace('data("locations"', 'data("places"'), encoding="utf-8")
# the fan art: app.js learns which kinds of pin have an icon and which areas their lettering there ("" when there is no folder, so it asks for nothing), and pics.json keeps only the pictures that are here
art = S / "fanart"; icons = sorted(p.stem.replace("_", ":") for p in art.glob("icons/*.webp")); pins = {p.stem: p for p in sorted(art.glob("pins/*.webp"))}
js = (S / "app.js").read_text(encoding="utf-8")
for name, ids in (("ICONS", icons), ("LETTERED", sorted(p.stem.removeprefix("title-") for p in art.glob("titles/title-*.webp")))):
    js, n = re.subn(f'^const {name} = "[^"]*";', f'const {name} = "{" ".join(ids)}";', js, flags=re.M); assert n == 1, f"app.js: {name}"
(S / "app.js").write_text(js, encoding="utf-8")
if art.exists():
    pics = {ref: i for ref, i in json.loads((art / "pics.json").read_text(encoding="utf-8")).items() if i in pins}
    pics["v"] = hashlib.sha256(b"".join(p.read_bytes() for p in pins.values())).hexdigest()[:8]
    (art / "pics.json").write_text(json.dumps(pics, separators=(",", ":")), encoding="utf-8")
# sw.js lists the files the app needs offline with a hash of each, so an update fetches only what changed
app = ["index.html", "app.js", "answers.js", "roads.js", "fun.js", "style.css", "manifest.webmanifest", "pins.json", "tiles/index.json", *(f"fonts/Noto Sans {w}/0-255.pbf" for w in ("Bold", "Regular")),
       *(p.relative_to(S).as_posix() for d in ("vendor", "data", "icons") for p in sorted((S / d).iterdir()) if p.name not in ("icon-512.png", "preview.jpg", "locations.json")),
       *(p.relative_to(S).as_posix() for p in sorted(art.rglob("*")) if p.suffix in (".webp", ".json") and p.parent.name != "pins")]
files = {p: hashlib.sha256((S / p).read_bytes()).hexdigest()[:12] for p in app}
sw = (S / "sw.js").read_text(encoding="utf-8"); assert "{/*FILES*/}" in sw
(S / "sw.js").write_text(sw.replace("{/*FILES*/}", json.dumps(files, indent=1)), encoding="utf-8")
PY
touch _site/.nojekyll
echo "built _site: $(du -sh _site | cut -f1)"
