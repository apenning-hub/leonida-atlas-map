# Data and third-party licences

The code in this repository is MIT licensed (see `LICENSE`). The data in `data/` and the map tiles in `tiles/` are not ours alone; they keep the licence of where they came from.

| File | What | Source | Licence |
|---|---|---|---|
| `data/locations.json` → `locations`, `categories` | 10,102 places with positions and short descriptions; 206 of the descriptions are rewritten in our own words | [Open GTA 6 Map](https://github.com/fbritoferreira/gta6) by fbritoferreira | [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/) |
| `data/locations.json` → `landmarks`, `sections` | Landmarks and 103 district outlines | [gtadb.org](https://gtadb.org) | CC BY 4.0, per gtadb's [LICENSE-DATA](https://github.com/rolux/gtadb.org/blob/main/LICENSE-DATA) (its FAQ says "public domain, unless otherwise stated", and LICENSE-DATA states otherwise for landmarks.json). Credit: "GTA VI Landmarks Data (CC BY 4.0) — https://map.gtadb.org" |
| `data/vector.json` | Coastline (see below), region names, route shields | Open GTA 6 Map, coastline re-derived (see below) | CC BY 4.0 |
| `data/map.json` | Roads (OSM classes), buildings, parks, sand, urban ground, water depth bands and rail lines the map is drawn from | Open GTA 6 Map, corrected and completed (see below) | CC BY 4.0 |
| `data/gis/` | The same map as GIS layers (GeoJSON) and an OpenStreetMap-format road file, generated from the files above by `tools/export_gis.py` | As above | CC BY 4.0 |
| `data/roads.json` | Simplified road network used for routes and drive times, built from `data/map.json` by `tools/build_roads.py`; route shields from Open GTA 6 Map | Open GTA 6 Map, corrected (see below) | CC BY 4.0 |
| `data/water.bin` | Sea grid for boat routes | Open GTA 6 Map | CC BY 4.0 |
| `data/missables.json` | Missables, points of no return, extra sets, tips | Facts from GTA Wiki (gta.wiki) and public player guides; each entry lists its sources. Notes are our own words; no text or images copied | CC BY 4.0 (our text) |
| `data/roadworks.json` | Road-works sites | Facts from GTA Wiki and public player guides; notes are our own words; positions set by hand guided by Open GTA 6 Map stunt jump pins | CC BY 4.0 (our text) |
| `tiles/game/` | Map tiles: the "Game map" style (a choice in Settings), 1024-px JPEG blocks, zoom 2 to 5 as published, zoom 0 and 1 scaled down from them by `tools/game_tiles.py` | Map tiles: [gtadb.org](https://gtadb.org) | CC BY 4.0 (images of Rockstar Games' in-game map; Rockstar owns the underlying art) |
| `tiles/day/`, `tiles/night/` | The "Atlas drawn" style, rendered from `data/map.json` and `data/vector.json` by `tools/render_tiles.py`, with hill shading from `data/terrain.bin` | Open GTA 6 Map, corrected (see below); heights: gtadb.org | CC BY 4.0. Credit for the hills: "Elevation: gtadb.org (CC BY 4.0)" |
| `data/checklist.json` | 100% checklist lines, mission, challenge and trophy names | Facts cross-checked across public guides; notes are our own words | CC BY 4.0 (our text) |
| `data/terrain.bin`, `data/gis/contours.geojson`, `tiles/terrain/` | Ground heights (8 m grid, decimetres), 10 m contour lines, hillshade + contour overlay tiles, built by `tools/export_contours.py` and `tools/render_terrain.py` | Elevation grid: [gtadb.org](https://gtadb.org) (`maps/data/6/elevation.bin` at [b79b580](https://github.com/rolux/gtadb.org/tree/b79b580)) | CC BY 4.0, per gtadb's [LICENSE-DATA](https://github.com/rolux/gtadb.org/blob/main/LICENSE-DATA). Changed: resampled to 8 m, contoured, shaded. gtadb rebuilt the grid from a height map that became available in August 2026 (see their FAQ). Credit: "Elevation: gtadb.org (CC BY 4.0)" |
| `fanart/` | Postcards and their lettering, Cal Hampton and other key art; map icons; pictures of vehicles, weapons and animals | Rockstar Games: its own [Artwork & Wallpapers](https://www.rockstargames.com/VI/media); icons from [GTAVIMap](https://jeanropke.github.io/GTAVIMap/) by jeanropke; pictures of the game's models from [GTA VI Explorer](https://six.mics.dev) by Mic Scripts | **None. © Rockstar Games / Take-Two Interactive, all rights reserved.** Not covered by this repository's licences; see `fanart/README.md` |
| `web/pins.json` | The pins, one for each kind of place, drawn by `tools/build_pins.py`; both apps use them | Our own artwork, made of simple shapes | CC BY 4.0 |

**Changes made to Open GTA 6 Map data:** coordinates converted to game units (x = 32·x′ − 16384, y = 16384 − 32·y′), each place assigned to a district by position, roads joined into a routable network, loose road ends extended to the road they meet (map.json), ring direction normalised, sea rasterised into a grid. Suggested credit: "Map data from Open GTA 6 Map (fbritoferreira), CC BY 4.0".

**Geometry corrected against the in-game map:** the road network was re-traced as centre lines of the roads shown on the in-game map (one line per road, with its measured width; road classes above residential were set from how much traffic simulated trips put on each road and how wide it is), motorways were drawn as two one-way centre lines, one per carriageway, ramps, unsealed roads and tracks were added, and the coastline, water shades (deep channels and three shallow bands), parks, sand, urban ground, paved ground and buildings were re-traced. Buildings are marked `enterable` where the in-game map paints the roof in its darker tone. Rail lines were re-traced along the lines the in-game map draws, starting from Open GTA 6 Map's. This was done programmatically, using images of the in-game map as a reference on the maintainer's machine. The vector data and the Atlas drawn tiles can be used and rebuilt without those images.

**Map imagery from the game is included.** The optional "Game map" style (`tiles/game/`) is gtadb.org's map tiles, which are images of Rockstar Games' in-game map: gtadb.org publishes them under CC BY 4.0, and Rockstar Games owns the underlying map art. That licence can only cover what gtadb.org is able to license; it is not a licence from Rockstar Games or Take-Two Interactive. Suggested credit: "Map tiles: gtadb.org, CC BY 4.0 (images of Rockstar Games' in-game map)". The "Atlas drawn" style (`tiles/day/`, `tiles/night/`) is drawn from the vector data above and contains no game imagery; to distribute without game imagery, delete `tiles/game` and its entries in `tiles/index.json` and the apps use Atlas drawn.

**Artwork from the game is included.** The `fanart/` folder holds Rockstar Games' artwork and pictures made from the game's icons and models, used without a licence in a free, unofficial fan project. The MIT and CC BY 4.0 licences here don't cover it, so you can't reuse it on the strength of them. Delete the folder to distribute without it; the apps then use plain names and their own pins.

## Bundled software

- MapLibre GL JS 5.6.0 (`web/vendor/`), BSD-3-Clause, https://github.com/maplibre/maplibre-gl-js
- Noto Sans glyphs (`web/fonts/`), SIL Open Font License 1.1

Optional on-device model runtimes and models are downloaded at run time from their own hosts under their own licences; see the README.

## Not affiliated

Leonida Atlas is an unofficial fan project. It is not affiliated with, endorsed by or sponsored by Rockstar Games or Take-Two Interactive. Grand Theft Auto, GTA and related names and marks belong to Take-Two Interactive Software, Inc. Place names are used only to describe locations in the game.
