#!/bin/sh
# Assemble _site/ for GitHub Pages: the web app flat, plus data/*.json (water.bin is only for the native app).
set -e
cd "$(dirname "$0")/.."
rm -rf _site && mkdir -p _site/data
cp -R web/. _site/
cp data/locations.json data/vector.json data/checklist.json data/missables.json data/roadworks.json _site/data/
cp -R tiles _site/tiles   # pre-rendered map (tools/render_tiles.py)
BUILD=$(git rev-parse --short HEAD 2>/dev/null || date +%Y%m%d%H%M)-$(date +%s)
sed -i.bak "s/__BUILD__/$BUILD/" _site/sw.js && rm _site/sw.js.bak
touch _site/.nojekyll
echo "built _site ($BUILD): $(du -sh _site | cut -f1)"
