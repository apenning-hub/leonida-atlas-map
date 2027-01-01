# Leonida Atlas

A free, open-source map companion for exploring Leonida. Ask a question like *"where are the gun shops near Vice Beach?"* or *"what can I miss before Tourist Trap?"* and the answer is pinned on the map.

- **Works on** iPhone, iPad, Mac and any web browser.
- **10,100+ places**, 100% checklist, missables and points of no return, roadworks, routes and drive times.
- **Two map styles**: *Atlas drawn* (our own map, drawn from open data, the default) or the *Game map* (the in-game map). Switch with the map button; both have a night look.
- **Bring your own brain**: instant offline answers, Apple Intelligence, a model you download onto your device, or your own API key (Claude, OpenAI, OpenRouter, Ollama, LM Studio).
- **Private by default**: no accounts and no tracking. Progress and keys stay on your device.

> Unofficial fan project. Not affiliated with or endorsed by Rockstar Games or Take-Two Interactive. See [DATA_LICENSES.md](DATA_LICENSES.md).

---

## Start here (no coding needed)

### iPhone or iPad

1. Open the web app in **Safari**: `https://apenning-hub.github.io/leonida-atlas-map/`
2. Tap the **Share** button, then **Add to Home Screen**, then **Add**.
3. Open **Leonida Atlas** from your Home Screen. It runs full screen and works offline after the first load. For a sharp map everywhere without a connection, open **Settings** and tap **Save Whole Map for Offline Use** (about 18 MB for the Game map).

Your ticks are kept on the device, and Safari and the Home Screen app keep separate lists. **Settings → Your progress** saves a copy you can add to the other one.

### Mac

- **Safari**: open the link above, then choose **File → Add to Dock**.
- **Chrome or Edge**: open the link, then click the install icon in the address bar.

### Any other browser

Just open the link. Everything works in the browser.

### Pick how it answers

Tap the **gear** icon. You can change this any time.

| Option | Cost | Private? | Good for |
|---|---|---|---|
| **Quick answers** (default) | Free | Yes, offline | "Where is…", "nearest…", "how many…", drive times, "what can I miss before…", what's left. Instant. |
| **Apple Intelligence** (native app only) | Free | Yes, on device | Natural questions on iPhone 15 Pro or later, iPad or Mac with M1 or later, with Apple Intelligence turned on. |
| **Download a model** | Free | Yes, on device | Natural questions with no internet. Downloads 0.5–2 GB once. Best on a recent Mac, iPad Pro or iPhone Pro. Start with the smallest model. |
| **Your own API key** | You pay the provider per question (usually cents) | Your question goes to that provider | The best answers. Claude, OpenAI or OpenRouter. |
| **Ollama / LM Studio** | Free | Stays on your network | Run a model on your own Mac or PC and point the app at it. |

**Getting an API key:** [Anthropic Console](https://console.anthropic.com/settings/keys) (Claude), [OpenAI](https://platform.openai.com/api-keys) or [OpenRouter](https://openrouter.ai/keys). Paste it into settings. It is stored only on your device and sent only to the provider you chose.

---

## The native Apple app (iPhone, iPad, Mac)

The native app adds Apple Intelligence and a smoother map. Until it's on TestFlight you build it yourself. It takes about 15 minutes the first time.

1. Install **Xcode** from the Mac App Store and open it once.
2. Install [Homebrew](https://brew.sh), then run in Terminal:
   ```sh
   brew install xcodegen
   git clone https://github.com/apenning-hub/leonida-atlas-map.git
   cd leonida-atlas-map/apple
   xcodegen generate
   open LeonidaAtlas.xcodeproj
   ```
3. In Xcode, click **LeonidaAtlas** in the sidebar, then **Signing & Capabilities**, and choose your **Team**. A free Apple ID works. If Xcode complains, change the Bundle Identifier to something unique such as `com.yourname.leonidaatlas`.
4. The first time, Xcode asks you to trust the MLX package's build plugin (it's used for on-device models): click **Trust & Enable**.
5. Pick **My Mac**, or plug in your iPhone or iPad and pick it, then press **▶ Run**.
6. On iPhone or iPad the first time: **Settings → General → VPN & Device Management**, then trust your developer profile. Also turn on **Developer Mode** if asked.

Apps signed with a free Apple ID stop opening after 7 days; just press Run again. A paid developer account lasts a year and is needed for the larger memory limit that bigger downloaded models use on iPhone and iPad.

Needs iOS / iPadOS / macOS 26 and Xcode 26 or later.

---

## Host your own copy of the web app

1. **Fork** this repo on GitHub.
2. In your fork: **Settings → Pages → Source: GitHub Actions**.
3. Push any change, or run the **Deploy to GitHub Pages** workflow under **Actions**. Your copy appears at `https://<you>.github.io/leonida-atlas-map/`.

Run it locally:

```sh
python3 -m http.server 8765      # from the repo root
open http://localhost:8765/web/
```

Ask by link: `…/web/#q=where-are-the-ammu-nations`.

That runs the files as they are. `sh tools/build_site.sh` makes `_site/`, the version that is published: it cuts the map data down to what the web app uses, and gives `web/sw.js` the list of files (with a hash of each) that make the app work offline and update itself. After a new map render, run `python3 tools/build_preview.py` to refresh the picture shown in link previews; its address, and the site's, are near the top of `web/index.html`.

---

## What's inside

```
web/      the web app: MapLibre map, chat, PWA (installable, offline)
fanart/   Rockstar Games' art: postcards, lettering, Cal, map icons, vehicles, weapons, animals (not ours, not licensed)
apple/    SwiftUI app for iPhone, iPad and Mac (xcodegen)
data/     places, landmarks, districts, roads, coastline, checklist, missables, roadworks
tiles/    the map as pictures: game/ (Game map), day/ and night/ (Atlas drawn), index.json
tools/    scripts that build and check the data
```

**Coordinates:** game units, x east and y north, the world is 32,768 units square centred on 0. Map units u, v (0–1024) convert as x = 32u − 16384, y = 16384 − 32v.

**Data:** `data/locations.json` and the map geometry come from [Open GTA 6 Map](https://github.com/fbritoferreira/gta6) (CC BY 4.0) and [gtadb.org](https://gtadb.org) (CC BY 4.0). `data/missables.json` is compiled from facts on public wikis and guides, written in our own words; every entry lists its sources. Run `python3 tools/build_missables.py` to check it after editing. `data/roadworks.json` lists road-works sites, compiled the same way; run `python3 tools/build_roadworks.py` to check it. `data/map.json` and the coastline in `data/vector.json` are the corrected map (see DATA_LICENSES.md); edit those, not the raw source. `tools/build_map.py` only re-downloads the uncorrected Open GTA 6 Map geometry.

## Contributing

Corrections are very welcome, especially missables, roadworks and positions. Edit the JSON in `data/`, keep notes short and in your own words, add a source URL, and run the checker. Please don't add text copied from wikis or guides, or any game art or screenshots.

## Licence

Code: [MIT](LICENSE). Data: see [DATA_LICENSES.md](DATA_LICENSES.md).

## Map data for GIS

`data/gis/` has the whole map as layers you can open in QGIS, geojson.io, Mapbox/MapLibre or any GIS tool:

| Layer | What | Key attributes |
|---|---|---|
| `roads.geojson` | Every road as one centre line (motorways: one per carriageway), split at junctions | `highway` (motorway, motorway_link, trunk, primary, secondary, tertiary, residential, service, raceway, track, footway, path), `surface` (asphalt, dirt, paved, ground), `bridge`, `tunnel`, `layer`, `oneway`, `junction` (roundabout), `service` (parking_aisle, driveway), `width` (measured per road, metres), `from_node`, `to_node`, `length_m` |
| `leonida.osm` | The same roads plus rail, every place and landmark as a tagged node, and area boundaries as `boundary=administrative` / `place=region` relations (`name`, OSM tags, `leonida:category`, `leonida:group`), in OpenStreetMap XML, for JOSM, osmium or routing engines (level crossings are nodes shared by the road and the rail) | OSM tags as above |
| `land.geojson` | Coastline polygons | `area_m2` |
| `water.geojson` | Water shades (no feature = open sea; 0 = deep channels, darker than the open sea; 1 to 3 = shallows; draw 0, 1, 2, 3, then land) | `depth`, `depth_name` |
| `landcover.geojson` | Urban ground, street surface (`paved`: streets, yards, plazas and car parks in one, without highways), airport apron, runways, race and dirt tracks (`raceway`), parks and green space, sand. `bare` (mines, tips), `lawn` (golf courses, city parks) and `fairway` lie on top of `park` | `class` |
| `structures.geojson` | Pipes, conveyors, gantries, boardwalks and platform roofs, which pass over roads and rails | `area_m2` |
| `piers.geojson` | Piers, jetties and marina fingers (`man_made=pier`): areas and centre lines | `width` (lines) |
| `aeroways.geojson` | Runway and taxiway centre lines | `aeroway`, `width` |
| `buildings.geojson` | Building footprints and moored ships | `class` (building, ship), `area_m2`, `over_road` (true = a roof above a road), `enterable` (true = the in-game map draws the roof in its darker blue, the tone of buildings you can walk into) |
| `rails.geojson` | Railway lines | `kind`, `bridge`, `tunnel`, `tracks`, `length_m` |
| `crossings.geojson` | Level crossings | `railway` |
| `boundaries.geojson` | Area boundaries at every level: county (`admin_level` 6), municipality (8), neighbourhood (10) and the game's regions; filter by `level` to turn each on or off | `name`, `level`, `admin_level`, `municipality`, `county`, `area_m2` |
| `districts.geojson` | Regions and neighbourhoods | `name`, `kind`, `municipality`, `county` |
| `places.geojson` | Every collectible, activity, mission and event start, shop and service (10,102) | `name`, `category`, `category_name`, `group`, `description`, `district`, OSM tags such as `amenity` / `shop` where one fits, `x`, `y` (game metres) |
| `places_<group>.geojson` | The same, one file per group: collectibles, activities, crime, places, other | as above |
| `landmarks.geojson` | Landmarks | `name`, `district`, `tags`, `x`, `y` |

Coordinates are WGS84 longitude/latitude in the same pseudo-projection the web map uses, so layers line up with the app's tiles. To convert from game metres: `u = (x + 16384) / 32`, `v = (16384 - y) / 32`, `lon = u * 1.40625 / 1024`, `lat = atan(sinh(-π v / 131072))` in degrees. Distances and areas in the attributes are game metres.

Routes (`data/roads.json`, `web/roads.js`, `Roads.swift`) take the quickest legal way: never the wrong way down a one-way road, and time for bends, turns, giving way and joining a highway. Speeds start from the limits in the game's own road data and are set so that the far south to the far north takes about 12 to 13 minutes by highway; two magazines timed that drive at 10:53 flat out in an ordinary car and 8:00 in a fast one. The split between the smaller roads is estimated, and the Apple app then learns how you drive.

Roads are OSM-style centre lines: one line down the middle of each road, ending at a shared node wherever roads join. A motorway is two lines, one per carriageway, each `oneway=yes` and drawn in its direction of travel (right-hand traffic); where the two directions touch with no median they are split down the middle. Ramps (`motorway_link`) join the carriageway they serve and are `oneway=yes` where the direction could be worked out (about three quarters of them by length; the rest, and a few short motorway stubs, are `oneway=no`). Any other road whose two carriageways are less than about 15 m apart is one two-way line; no other road has a median wide enough to be mapped as two. Where two roads cross without meeting, the upper one is `bridge=yes` with `layer=1` (or `layer=2` over another bridge), read from which road the in-game map draws on top, and the two share no node; streets never join a motorway directly, only ramps do. Roads and rails over water are bridges too. `tunnel=yes`, `layer=-1` marks the few places where a road or rail passes under something that hides it on the in-game map.

## Map styles and tiles

Both apps show the map as 1024-px picture blocks from `tiles/{set}/{z}/{X}_{Y}`: at block zoom z the world is 2^z blocks across, and `tiles/index.json` lists the blocks each set has (the rest is open sea) and its sea colour.

| Style (the map button) | Tiles | What it is |
|---|---|---|
| **Game map** | `tiles/game/`, JPEG, zoom 0 to 5 (1 px per game metre), about 18 MB | The in-game map: map tiles from [gtadb.org](https://gtadb.org), CC BY 4.0. They are images of Rockstar Games' in-game map; Rockstar owns the underlying art (see DATA_LICENSES.md). At night the same pictures are shown darker. |
| **Atlas drawn** (default) | `tiles/day/`, `tiles/night/`, WebP, zoom 0 to 6, about 87 MB | Our own map, pre-rendered from `data/map.json` and `data/vector.json` by `tools/render_tiles.py`. Buildings you can enter are the darker, warmer ones. Ships, race tracks, golf courses and bare ground have colours of their own. The green land has soft hill shading from `data/terrain.bin`. |

Place names, district lines and road shields are drawn over either style by the apps. `rev` in `tiles/index.json` is a hash of each drawn set; the web app puts it in the tile address, so a new render is picked up at once. `tools/game_tiles.py` registers `tiles/game` in the index (sea colour measured from the tiles' outer edge) and makes its two overview levels (z0, z1) from z2. To ship without the game tiles, delete `tiles/game` and the `game` entries in `tiles/index.json`; the apps fall back to Atlas drawn.

### Area names and pins

Six areas wear the lettering of their postcards from far out; the others, and all of them close up or with a filter on, have plain names written by the apps. Kinds of place the game has an icon for wear that icon on our own coloured shape (`fanart/icons/`, made by `tools/build_game_icons.py`). All other pins are our own drawings, kept as outlines in `web/pins.json`, which both apps read. To change them, edit `tools/build_pins.py` and run it; a new category needs a drawing there, or it gets its group's.

```sh
python3 -m venv .venv && .venv/bin/pip install skia-python
.venv/bin/python tools/build_pins.py sheet.png          # sheet.png: every pin, large and at map size
```

### The game's art

Everything in `fanart/` is © Rockstar Games / Take-Two Interactive. Nobody gave us a licence for it, and the licences of this repository don't cover it. It comes from three places: Rockstar's own [Artwork & Wallpapers](https://www.rockstargames.com/VI/media) (postcards, lettering, Cal and the other characters), [GTAVIMap](https://jeanropke.github.io/GTAVIMap/) by jeanropke (map icons) and [GTA VI Explorer](https://six.mics.dev) by Mic Scripts (vehicles, weapons and animals). [fanart/README.md](fanart/README.md) has the details. The apps work without the folder: delete it to share them without the game's art.

### Rebuilding the Atlas drawn tiles

After changing `data/map.json` or `data/vector.json`:

```sh
python3 -m venv .venv && .venv/bin/pip install skia-python pillow numpy scipy
.venv/bin/python tools/render_tiles.py 6 day,night     # about a minute
.venv/bin/pip install shapely && .venv/bin/python tools/export_gis.py   # refresh data/gis/
python3 tools/build_water.py                            # boat-route grid from the coastline
python3 tools/build_roads.py                            # the app's route network from the roads
node tools/check_routes.mjs                            # 752 drives: legal, sensible, and the same minutes as last time (--write after a change; the Apple app's tests use the same list)
```
