#!/bin/sh
# Assemble _site/ for GitHub Pages: the web app flat, plus data/*.json (water.bin is only for the native app).
set -e
cd "$(dirname "$0")/.."
rm -rf _site && mkdir -p _site/data
cp -R web/. _site/
cp data/locations.json data/vector.json data/checklist.json data/missables.json data/roadworks.json data/roads.json _site/data/
cp -R tiles _site/tiles   # pre-rendered map (tools/render_tiles.py)
python3 - <<'PY'
import hashlib, json
from pathlib import Path
S = Path("_site")
# the web map shows the land as pictures and needs only the region names and road shields of vector.json: a few KB to download instead of 850
v = json.loads((S / "data/vector.json").read_text(encoding="utf-8")); v.pop("land", None)
for r in v["regions"]: r.pop("rings", None)
(S / "data/vector.json").write_text(json.dumps(v, ensure_ascii=False, separators=(",", ":")), encoding="utf-8")
# sw.js lists the files the app needs offline with a hash of each, so an update fetches only what changed
app = ["index.html", "app.js", "answers.js", "style.css", "manifest.webmanifest", "tiles/index.json", *(f"fonts/Noto Sans {w}/0-255.pbf" for w in ("Bold", "Regular")),
       *(p.relative_to(S).as_posix() for d in ("vendor", "data", "icons") for p in sorted((S / d).iterdir()) if p.name not in ("icon-512.png", "preview.jpg"))]
files = {p: hashlib.sha256((S / p).read_bytes()).hexdigest()[:12] for p in app}
sw = (S / "sw.js").read_text(encoding="utf-8"); assert "{/*FILES*/}" in sw
(S / "sw.js").write_text(sw.replace("{/*FILES*/}", json.dumps(files, indent=1)), encoding="utf-8")
PY
touch _site/.nojekyll
echo "built _site: $(du -sh _site | cut -f1)"
