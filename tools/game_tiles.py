#!/usr/bin/env python3
"""Register the "Game map" tile set (tiles/game) in tiles/index.json and make its two overview levels.

tiles/game/{2..5}/{X}_{Y}.jpg are gtadb.org's map tiles (CC BY 4.0; pictures of Rockstar Games' in-game map), in the
same 1024-px block scheme as our own tiles: at block zoom z the world is 2^z blocks across, z5 is 1 px per game metre.
They start at z2 and only cover the island, so this script
  - measures the open-sea colour along the outer edge of the covered area (the map background for everything else),
  - shrinks z2 into z1 (four blocks) and z0 (one block) so the whole-island view is a single small picture,
  - writes the "game" entries of tiles/index.json, leaving the day and night entries alone.

    python3 tools/game_tiles.py        # needs Pillow
"""
import collections, json, pathlib
from PIL import Image

ROOT = pathlib.Path(__file__).resolve().parent.parent / "tiles"
GAME, SIZE, SRC = ROOT / "game", 1024, (2, 3, 4, 5)
NIGHT = 0.5      # at night the same pictures are shown at this brightness

def blocks(z): return {tuple(map(int, p.stem.split("_"))) for p in (GAME / str(z)).glob("*.jpg")}

def sea_colour():
    seen = collections.Counter()
    for z in SRC:
        have = blocks(z)
        for x, y in have:
            im = None
            for dx, dy, box in ((-1, 0, (0, 0, 4, SIZE)), (1, 0, (SIZE - 4, 0, SIZE, SIZE)), (0, -1, (0, 0, SIZE, 4)), (0, 1, (0, SIZE - 4, SIZE, SIZE))):
                if (x + dx, y + dy) in have: continue
                im = im or Image.open(GAME / str(z) / f"{x}_{y}.jpg").convert("RGB")
                seen.update(im.crop(box).getdata())
    return seen.most_common(1)[0][0]

def overview(z, sea):
    """Level z from level z + 1: each block is its four children at half size, sea where there is none."""
    have = blocks(z + 1)
    (GAME / str(z)).mkdir(exist_ok=True)
    for X, Y in sorted({(x // 2, y // 2) for x, y in have}):
        im = Image.new("RGB", (SIZE * 2, SIZE * 2), sea)
        for dx in (0, 1):
            for dy in (0, 1):
                if (2 * X + dx, 2 * Y + dy) in have: im.paste(Image.open(GAME / str(z + 1) / f"{2 * X + dx}_{2 * Y + dy}.jpg").convert("RGB"), (dx * SIZE, dy * SIZE))
        im.resize((SIZE, SIZE), Image.LANCZOS).save(GAME / str(z) / f"{X}_{Y}.jpg", quality=88, optimize=True)

def main():
    sea = sea_colour()
    overview(1, sea); overview(0, sea)
    zs = range(0, max(SRC) + 1)
    path = ROOT / "index.json"
    index = json.loads(path.read_text()) if path.exists() else {"size": SIZE, "zmax": max(SRC), "sea": {}, "blocks": {}}
    index["sea"]["game"] = "#%02X%02X%02X" % sea
    index["blocks"]["game"] = {str(z): sorted(f"{x}_{y}" for x, y in blocks(z)) for z in zs}
    index.setdefault("sets", {})["game"] = {"ext": "jpg", "zmax": max(SRC), "night": NIGHT}
    path.write_text(json.dumps(index, separators=(",", ":")))
    print("game tiles:", {z: len(blocks(z)) for z in zs}, "sea", index["sea"]["game"])

if __name__ == "__main__": main()
