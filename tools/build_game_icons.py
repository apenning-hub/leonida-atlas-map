#!/usr/bin/env python3
"""Put the game's map icons on our own pin shapes: fanart/icons/<kind>.webp (":" in a kind is "_" in the file name), used by both apps.

The icons are Rockstar Games' (fanart/README.md). They come from GTAVIMap by jeanropke: https://jeanropke.github.io/GTAVIMap/images/icons/<name>.png
ICONS below says which one each kind of place wears. A kind that isn't listed keeps the pin drawn by tools/build_pins.py.

Needs: pip install pillow      Usage: python3 -I tools/build_game_icons.py <folder with the icons>
"""
import json, re, sys
from pathlib import Path
from PIL import Image, ImageChops, ImageDraw, ImageFilter

ROOT = Path(__file__).resolve().parent.parent
ICONS = {
    "package": "blip_ambient_drugs_package", "scoop": "scoop_containers_blip", "card": "delights_blip", "magazine": "magazines_blip", "waink": "curiosities_blip", "streetart": "ahol_street_art_blip",
    "mural": "1010_murals_blip", "bookswap": "book_swaps_blip", "playlist": "unique_playlists_blip", "watch": "luxury_watches_blip", "vehicle": "standout_vehicles_blip", "clothing": "casual_street_blip",
    "meteorite": "meteorites_blip", "treasure": "blip_ambient_treasure_chest", "doubloon": "blip_ambient_treasure_chest", "kenton": "kentons_treasures_blip", "bottle": "blip_ambient_collectible_bottle_message",
    "underwater": "underwater_discoveries_blip", "carpart": "blip_collectible_wyman", "noflusher": "no_flusher_tags_blip",
    "event": "random_encounters_blip", "stunt": "stunt_jumps_blip", "race": "racing_challenges_blip", "drone": "top_fun_drones_blip", "range": "shooting_ranges_blip", "arcade": "arcade_machines_blip",
    "bridge": "under_bridges_blip", "knife": "knife_flights_blip", "basejump": "base_jumps_blip", "hoop": "basketball_hoops_blip", "fishing": "fishing_hotspots_blip", "meditation": "meditations_blip",
    "gang": "criminals_blip", "bank": "banks_blip", "safe": "safes_blip", "smash": "high_end_jewelry_stores_blip", "fence": "pawn_shops_blip", "kittylab": "blip_location_synthetic_lab",
    "towatm": "atm_towables_blip", "payday": "payday_loans_blip", "weapon": "blip_ambient_weapon", "store": "convenience_stores_blip", "store:convenience-store": "convenience_stores_blip", "store:liquor-store": "liquor_stores_blip",
    "shop:ammu-nation": "ammu_nations_blip", "shop:atm": "atms_blip", "shop:clothes-shop": "casual_street_blip", "shop:shoe-shop": "footwear_blip", "shop:hair-salon": "hair_beauty_blip", "shop:tattoo-parlour": "tattoos_blip",
    "shop:gas-station": "gas_stations_blip", "shop:ev-charger": "electric_chargers_blip", "shop:mod-shop": "mod_shops_blip", "shop:car-wash": "car_washes_blip", "shop:vehicle-rental": "rental_vehicles_blip",
    "shop:electronics": "electronics_blip", "shop:phone-store": "blip_ambient_phone",
    "food": "fast_food_blip", "food:food-and-drink": "fast_food_blip", "food:caf-and-takeout": "cafes_takeout_blip", "food:street-food": "hot_dog_stands_blip", "food:bar": "bars_blip", "food:nightclub": "clubs_blip",
    "transport:bus-stop": "bus_stops_blip", "transport:station": "train_stations_blip", "transport:helipad": "blip_location_helipad", "transport:parking-garage": "garages_blip", "transport:ferry": "ferry_terminals_blip",
    "leisure:gym": "gyms_blip", "leisure:golf": "golf_courses_blip",
}
# the pins' own colours, deep enough for a white icon
DEEP = {"#FFCB3D": "#D98E00", "#FFF1D6": "#6B7488", "#62D08B": "#25A05A", "#FF7464": "#E2493B", "#74B6FF": "#2F80E0", "#BC97FF": "#8A5BE0", "#FF8DBB": "#E34D8F", "#FFA04A": "#E97A1A", "#4CCFC4": "#1B9F96"}
OWN = {"bookswap": "#1B9F96", "food:food-and-drink": "#C9661A"}  # the same icon on the same shape as another kind: told apart by colour
SIDE, INK = 144, "#1B1326"

def build(src, out, deep=True):
    a = json.loads((ROOT / "web/pins.json").read_text()); big = SIDE * 4; k = big / a["size"] / a["grid"]; out.mkdir(parents=True, exist_ok=True)
    for f in out.glob("*.webp"): f.unlink()
    def outline(im, d, color):
        m = Image.new("1", im.size)
        for run in filter(None, d.split("z")):                       # shapes here are single outlines: filled one over the other, holes cut
            v = [int(x) for x in re.findall(r"-?\d+", run)]; x, y = v[:2]; p = [(x * k, y * k)]
            for i in range(2, len(v), 2): x += v[i]; y += v[i + 1]; p.append((x * k, y * k))
            one = Image.new("1", im.size); ImageDraw.Draw(one).polygon(p, fill=1); m = ImageChops.logical_xor(m, one)
        im.paste(Image.new("RGBA", im.size, color), (0, 0), m)
    for kind, name in ICONS.items():
        pin = Image.new("RGBA", (big, big)); (p0, _), (p1, c) = a["pins"][kind][:2]; fill = a["colors"][c]
        outline(pin, a["paths"][p0], INK); outline(pin, a["paths"][p1], OWN.get(kind) or (DEEP[fill] if deep else fill)); pin = pin.resize((SIDE, SIDE), Image.LANCZOS)
        icon = Image.open(src / f"{name}.png").convert("RGBA"); solid = icon.getchannel("A").point(lambda v: 255 if v > 40 else 0); icon = icon.crop(solid.getbbox())
        room = SIDE * (.66 if a["pins"][kind][0][0] in (a["pins"]["package"][0][0], a["pins"]["food"][0][0]) else .61); z = room / max(icon.size); icon = icon.convert("RGBa").resize((round(icon.width * z), round(icon.height * z)), Image.LANCZOS).convert("RGBA")
        at = ((SIDE - icon.width) // 2, (SIDE - icon.height) // 2); layer = Image.new("RGBA", pin.size); layer.paste(icon, at)
        edge = layer.getchannel("A").filter(ImageFilter.MaxFilter(7)).filter(ImageFilter.GaussianBlur(1)); dark = Image.new("RGBA", pin.size, INK); dark.putalpha(edge)
        inside = Image.new("L", pin.size); inside.paste(pin.getchannel("A"))
        pin = Image.alpha_composite(Image.alpha_composite(pin, dark), layer); pin.putalpha(ImageChops.lighter(pin.getchannel("A"), inside))
        pin.save(out / f"{kind.replace(':', '_')}.webp", quality=88, method=6, alpha_quality=95)
    fs = list(out.glob("*.webp")); print(len(fs), "icons,", sum(f.stat().st_size for f in fs) // 1024, "KB")

if __name__ == "__main__": build(Path(sys.argv[1]), ROOT / "fanart/icons")
