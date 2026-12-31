// Quick answers: the rules that answer without any language model. The web app imports this file; the Apple app runs the same file in JavaScriptCore
// (apple/Sources/Chat/QuickAnswers.swift), so it touches nothing but the data it is given: no page, no network, no imports.
// tidy() straightens out slang and spelling, parse() finds the kinds of place, areas, places and missions in a question, and the first of WAYS that
// understands it answers with {t: text, d: what to draw}. tools/check_answers.mjs asks a few hundred questions and checks the answers against data/.
export const fold = s => /[^\x00-\x7f]/.test(s) ? s.normalize("NFD").replace(/[\u0300-\u036f]/g, "") : s; // é as e
const NORMS = new Map(); // searching compares the same 11,000 names and notes on every key press
export const norm = s => { s = String(s || ""); let n = NORMS.get(s); if (n === undefined) NORMS.set(s, n = fold(s).toLowerCase().replace(/[’']/g, "").replace(/[^a-z0-9]+/g, " ").trim()); return n; };

/* ---------- the data, and what the app around it knows ---------- */
export let D = null, MS = null, CK = {lines: [], lists: []}; export const LOC = new Map(), CAT = new Map(), SEC = new Map(), MSBY = new Map();
const HOST = {FOUND: new Set(), official: null, lineValue: null, counts: null, roads: null}; // what's ticked off, the 100% sums, which kinds count towards it, and drive times
export function load({places, works, missables, checklist}, host) {
  Object.assign(HOST, host); D = places; CK = checklist || CK; MS = missables; MS?.missables.forEach(m => MSBY.set(m.id, m));
  if (works?.roadworks?.length) {
    D.categories.push({slug: "roadworks", name: "Road works", group: "Places", count: works.roadworks.length, source: "atlas"});
    for (const w of works.roadworks) D.locations.push({id: "roadworks-" + w.id, cat: "roadworks", name: w.name, district: w.district, area: w.district, municipality: "", x: w.x, y: w.y, precision: "exact", desc: `${w.note} ${w.placed}.`, src: "atlas", sources: w.sources});
  }
  D.locations.forEach(l => { l.ref = "g:" + l.id; LOC.set(l.ref, l); });
  D.landmarks = D.landmarks.filter(l => norm(l.name));
  D.landmarks.forEach(l => { l.ref = "l:" + l.id; l.precision = "exact"; LOC.set(l.ref, l); });
  D.categories.forEach(c => CAT.set(c.slug, c));
  D.sections.forEach(s => { SEC.set(norm(s.name), s); });
}
const inRing = (r, x, y) => { let c = false; for (let i = 0, j = r.length - 1; i < r.length; j = i++) if ((r[i][1] > y) !== (r[j][1] > y) && x < (r[j][0] - r[i][0]) * (y - r[i][1]) / (r[j][1] - r[i][1]) + r[i][0]) c = !c; return c; };
const sectionOf = l => SEC.get(norm(l.district)) || (l.sec ??= D.sections.find(s => inRing(s.points, l.x, l.y)) || {}); // half the landmarks give a street, city or county as their district: go by where they stand
export const dkey = l => l.dk ??= (({name, municipality, county}) => [l.district, name, municipality, county, l.municipality, l.area].map(norm).filter((n, i, a) => n && a.indexOf(n) === i).join("|"))(sectionOf(l));
export const inDistrict = (l, d) => dkey(l).includes(norm(d));
const km = m => m < 995 ? Math.round(m / 10) * 10 + " m" : (m / 1000).toFixed(1) + " km";
const mins = s => s < 50 ? "under a minute" : `about ${Math.max(1, Math.round(s / 60))} min`;
export const fmtLine = (l, v) => l.unit === "$" ? "$" + v.toLocaleString() : v.toLocaleString();

const FOOD = "food:street-food|food:caf-and-takeout|food:food-and-drink", STORES = "store:convenience-store|store:liquor-store", ROB = "bank|store:convenience-store|store:liquor-store|smash|payday|towatm", SHOPS = "shop:clothes-shop|shop:shoe-shop|shop:ammu-nation|shop:hair-salon|shop:tattoo-parlour|shop:electronics|shop:phone-store|shop:mod-shop|store:convenience-store|store:liquor-store", BROAD = [ROB, SHOPS], PAWN = "smash~pawn|fence~pawn|shop:ammu-nation~pawn";
// what players call things. A key is a category, several ("a|b"), a whole group ("#Crime"), or only the names with a word in them ("arcade~pool")
const CALLED = {
  "shop:ammu-nation": "gun, gun store, gun shop, weapon shop, weapon store, firearm, ammo, ammo shop, ammunition, ammunation, ammu nation, buy weapon, gat", weapon: "weapon, free weapon, free gun, melee weapon", "weapon~sniper": "sniper, sniper rifle", "weapon~shotgun": "shotgun",
  "weapon~rocket launcher": "rocket launcher, rpg, bazooka", "weapon~pistol": "pistol, handgun", "weapon~rifle": "rifle, assault rifle", "weapon~grenade": "grenade", "other~armor|weapon~armor": "body armor, body armour, armor, armour, bulletproof vest",
  "shop:atm": "atm, cash machine, cashpoint, cash point", towatm: "towable, towable atm, tow atm", loot: "loot, loot box, lootbox, yellow box, yellow loot, yellow crate, yellow", package: "package, hidden package, drug package", "shop:clothes-shop": "clothes, clothes store, clothing store, clothing shop, outfit, drip, fashion, suit",
  clothing: "clothing, free clothes", "clothing~scuba": "scuba, scuba gear, diving gear, wetsuit", "shop:gas-station": "gas, petrol, fuel, petrol station, servo, service station", "shop:ev-charger": "ev, charger, charging station, electric charger, charge my car",
  "civic:hospital": "doctor, medical, clinic, medic, emergency room", "civic:police-station": "police, cop, cop shop, police department, sheriff, five o, feds", "civic:fire-station": "fire department, firefighter", safehouse: "safe house, crib, hideout, garage, property, apartment, buy house, buy a house, buy property, house to buy, house for sale, property for sale",
  "transport:parking-garage": "parking, car park, parking lot, do i park, can i park, park my car", "transport:airport": "airfield, airstrip, runway, hangar", "transport:bus-stop": "bus", "transport:station~train": "train, train station, railway station", "transport:station~metro": "metro, metro station, subway, subway station, metromover, tram",
  "store:convenience-store": "grocery, grocery store, supermarket, corner store, corner shop, 24 7, 247, minimart, mini mart", [STORES]: "stick up, stickup, hold up, rob store, rob a store, rob a shop, store i can rob, shop i can rob, store to rob, shop to rob, can i rob store, can i rob shop, can i rob a store, can i rob a shop", "store:liquor-store": "liquor, off licence, bottle shop", ["food:bar|store:liquor-store"]: "booze, alcohol",
  "food:bar": "pub, beer, drink, cocktail", "food:nightclub": "club, night club, strip club, strip joint, stripper, cabaret, clubbing", [FOOD]: "food, eat, restaurant, diner, grub, hungry, lunch, dinner, breakfast, takeaway, takeout, fast food, snack, feed", "leisure:gym": "workout, work out, lift weights", "leisure:golf": "golf course",
  "arcade~golf": "mini golf, minigolf, crazy golf, adventure golf", "arcade~pool": "pool, pool table, billiards", "arcade~arcade": "arcade, video game, arcade game, arcade machine", "leisure:cinema": "movie, movie theater, movie theatre, theater, theatre, film", "shop:hair-salon": "hair, haircut, barber, hairdresser, beard",
  "shop:tattoo-parlour": "tattoo, tattoo shop, tattoo parlor, ink", "shop:mod-shop": "mod my car, mod my, mod, car mod, customise, customize, los santos customs, lsc, tune, tuning, mechanic, upgrade my car", "fence~spray": "pay n spray, pay and spray, respray, repair, fix my car, car fixed", fence: "fence, fencing, sell, who buys, who will buy, buyer, offload", "fence~cars": "chop shop, sell car, sell stolen car, sell vehicle, sell stolen vehicle, buys car, buys stolen car, buy stolen car",
  smash: "jewelry, jewellery, jewelry store, jewellery store, jeweler, jeweller, smash and grab, smash grab, bling", [PAWN]: "pawn shop, pawnshop, pawn", bank: "bank, bank job, bank vault, vault location", gang: "gang, gang op, gang hideout", payday: "payday, loan", kittylab: "kitty litter, kitty lab, meth lab, drug lab", safe: "safecracking, crack a safe",
  underwater: "dive, diving, go diving, shipwreck, wreck, underwater, sunken ship, dive site", kenton: "kenton", doubloon: "gold doubloon, gold coin", flamingo: "flamingo, coke flamingo, pink flamingo", card: "card, trading card, collector card", magazine: "magazine, comic, book", bookswap: "book exchange", waink: "waink", streetart: "street art, graffiti, ahol", mural: "mural",
  meteorite: "meteor, meteorite fragment, space rock", watch: "watch, rolex", bottle: "message bottle, message in bottle, bottle", stunt: "stunt, stunt jump, ramp", bridge: "bridge flight, fly under bridge", knife: "knife flight", basejump: "base jump, skydive, skydiving", hoop: "hoop, basketball, basketball court, bball", drone: "drone, drone trial, drone race, top fun drone",
  race: "street race, racing, race track", range: "gun range, target practice", fishing: "fish, fishing, go fishing", hunting: "hunt, animal, wildlife", meditation: "meditate, meditation, yoga", vehicle: "car, vehicle, rare car, unique car, special car, sports car, supercar, whip, motorbike, motorcycle, bike", "vehicle~helicopter|vehicle~maverick": "helicopter, chopper, heli",
  "vehicle~jet ski|vehicle~seashark": "jet ski, jetski, seashark", "vehicle~boat|transport:marina": "boat", "vehicle~plane|transport:airport": "plane, airplane, aeroplane", "transport:marina": "dock, harbor, harbour", "transport:helipad": "heliport, landing pad", "shop:vehicle-rental": "rental, car rental, rent a car, rent, bike rental", "shop:vehicle-request": "car request, wish list, randys wish list",
  "shop:electronics": "electronic store", "shop:phone-store": "phone, phone shop, cell phone", "shop:shoe-shop": "shoe, sneaker, trainer, kicks", event: "event, encounter", easteregg: "easter egg, secret, reference, gta reference", carpart: "car part, wyman, wyman car part", noflusher: "no flusher", portal: "portal, substation", scoop: "scoop, container", "building:city-town": "town, cities", landmarks: "landmark, sight, tourist attraction", "landmarks~hotel|landmarks~motel": "hotel, motel, place to stay", "landmarks~church": "church", "landmarks~enterable": "enterable, enterable building, enterable place, building can i enter, building i can enter, building can i go in, building i can go in, place can i enter, place i can enter, place i can go in, can i enter, can i go in, can i go inside, building with interior, interior, dark roof", "landmarks~casino": "casino, gamble, gambling",
  playlist: "playlist", roadworks: "roadwork, road work, roadworks, road construction, construction, construction site, road closure, roadblock", "#Collectibles": "collectible, collectable", "#Activities": "activity, thing to do", "#Crime": "crime, crime spot", [SHOPS]: "shop, store, shopping", [ROB]: "robbery, heist, place to rob, place i can rob, spot to rob, somewhere to rob, thing to rob, can i rob, can you rob, i can rob, to rob"};
const NICK = {"Jason's House": "jasons place, jasons safehouse, jasons crib, jasons home, jason house", "Vice City International Airport": "vcia, international airport", "Vice City": "vc, miami", "Vice Beach": "miami beach", "Ocean Beach": "south beach, sobe", "Leonida Keys": "florida keys", Grassrivers: "everglades, everglade", "Lake Leonida": "lake okeechobee, okeechobee"}; // and the real places they stand for
// [one, many] where the category's own name doesn't read well in a sentence
const UNIT = {"food:street-food": ["street food stand"], "food:food-and-drink": ["place to eat", "places to eat"], "food:caf-and-takeout": ["café or takeout", "cafés and takeouts"], "leisure:golf": ["golf course"], "shop:electronics": ["electronics store"], bridge: ["bridge to fly under", "bridges to fly under"], basejump: ["BASE jump"], hunting: ["hunting spot"],
  arcade: ["game or pool table", "video games, pool tables and mini golf courses"], "arcade~arcade": ["arcade game"], "arcade~pool": ["pool table"], "arcade~golf": ["mini golf course"], magazine: ["magazine", "magazines, books and comics"], easteregg: ["secret", "secrets and easter eggs"], fence: ["fence", "fences and Pay 'n' Sprays"], "fence~spray": ["Pay 'n' Spray"], "fence~cars": ["place that buys cars", "places that buy cars"], carpart: ["Wyman car part"],
  bottle: ["message in a bottle", "messages in a bottle"], "shop:ammu-nation": ["Ammu-Nation"], roadworks: ["road works site"], stunt: ["stunt jump", "stunts and stunt jumps"], smash: ["Smash 'n' Grab store"], streetart: ["Ahol street art piece"], other: ["other place"], [FOOD]: ["place to eat", "places to eat"], [STORES]: ["store to rob", "stores to rob"], "food:bar|store:liquor-store": ["bar or liquor store", "bars and liquor stores"], [PAWN]: ["pawn shop"],
  "#Collectibles": ["collectible"], "#Activities": ["activity"], "#Crime": ["crime spot"], [ROB]: ["place to rob", "places to rob"], [SHOPS]: ["shop"], landmarks: ["landmark"], "landmarks~enterable": ["building you can enter", "buildings you can enter"], "landmarks~hotel|landmarks~motel": ["hotel or motel", "hotels and motels"], bank: ["bank"], "weapon~rocket launcher": ["rocket launcher"], "other~armor|weapon~armor": ["body armor pickup"], "vehicle~boat|transport:marina": ["boat or marina", "boats and marinas"], "vehicle~plane|transport:airport": ["plane or airport", "planes and airports"], "vehicle~jet ski|vehicle~seashark": ["jet ski"], "transport:station~metro": ["metro station"], "transport:station~train": ["train station"], "clothing~scuba": ["scuba gear pickup"]};
const words = s => s.split(/[,|] */).filter(Boolean), num = n => n.toLocaleString("en"), and = a => a.length < 2 ? a.join("") : a.slice(0, -1).join(", ") + " and " + a.at(-1), firstUp = s => s.replace(/^(\**)([a-z])/, (_, b, c) => b + c.toUpperCase());
const stem = w => w.length < 4 || /^(movie|cookie|selfie|zombie)$/.test(w) ? w : /^(movie|cookie|selfie|zombie)s$/.test(w) ? w.slice(0, -1) : w.endsWith("ies") ? w.slice(0, -3) + "y" : /(x|ch|sh|ss|[gt]o)es$/.test(w) ? w.slice(0, -2) : /[^s]s$/.test(w) ? w.slice(0, -1) : w;
const pluralOf = w => /[^aeiou]y$/.test(w) ? w.slice(0, -1) + "ies" : /(x|ch|sh|s)$/.test(w) ? w + "es" : w + "s";
function unit(t, n = 2) { // "3 cocaine flamingos", "1 hospital"
  const u = UNIT[t], own = CAT.get(t)?.name || (t.includes("~") ? t.split("|")[0].split("~")[1] : t), low = own.replace(/^([A-Z])(?=[a-zé])/, c => /^(Ahol|Kenton|Wyman|Vice|Ammu|Kitty|No F)/.test(own) ? c : c.toLowerCase()), one = u?.[0] || (/s$/.test(low) ? low.replace(/\S+$/, stem) : low);
  return n === 1 ? one : u?.[1] || (u || !/s$/.test(low) ? one.replace(/\S+$/, pluralOf) : low);
}
const ART = new Set(["the", "a", "an", "my", "our"]), PREP = new Set(["in", "near", "to", "at", "around", "from", "by", "inside", "outside", "nearby"]);
const STOP = new Set(("where is are am i you we us he she me your his her their its it that this these those they them there here can could would should will do does did done has have had be been was were not no yes find show see look looking list give tell get got getting buy take bring go going need want know think like for of on in at to from by with into onto up out off over and or but if so as about how many much number count total what which who when why whats any some all every each everything anything something someone " +
  "near nearest nearby closest close around next inside outside between located location locations place places spot spots thing things kind kinds type types area areas district districts region zone map game gta vi 6 leonida most more best good nice cool fun great only just also still again now currently right away really actually even please thanks grab steal nick nab rob robbing hit pick picking collect use visit play playing start stuff lot lots bunch other others same one ones let lets try beat win complete start started begin rare unique special happen happens after thank new pass way available exist exists somewhere anywhere pin pins pinned free real actual another around").split(" "));
const SWAP = {whats: "what is", wats: "what is", wat: "what", wheres: "where is", wher: "where", wer: "where", wers: "where is", hows: "how is", whos: "who is", whens: "when is", theres: "there is", im: "i am", ive: "i have", dont: "do not", doesnt: "does not", havent: "have not", hasnt: "has not", cant: "can not", isnt: "is not", r: "are", u: "you", ur: "your", da: "the", gimme: "give me", lemme: "let me", wanna: "want to", gotta: "have to", closet: "closest", chap: "chapter", ch: "chapter",
  pls: "", plz: "", please: "", asap: "", bro: "", dude: "", mate: "", fam: "", lol: "", um: "", uh: ""};
const NUMBER = {one: 1, two: 2, three: 3, four: 4, five: 5, six: 6};
const mem = {cats: [], areas: [], list: [], at: 0, place: null, me: null, ask: null, trip: null, last: null, from: null, d: null, turn: 0}; // what the conversation is about, so "it", "next one" and "what about Capri" mean something

let BOOK = null, SPELL = null; const JOINED = new Map(); // "burgershot", "keylento"
export const keyOf = s => norm(s).split(" ").filter(w => !ART.has(w)).map(stem).join(" ");
export const missionName = n => n.mission.split(" (")[0];
const facts = () => MS ? [...MS.tips.map(t => t.text), ...MS.sets.filter(x => x.note).map(x => `${x.name}: ${x.note}${x.reward ? ` Reward: ${x.reward}.` : ""}`)] : [];
export function book() { // every phrase we understand: areas first, then kinds of place, then names, then missions
  if (BOOK) return BOOK;
  const B = new Map(), put = (p, v) => { const k = keyOf(p); if (k && !B.has(k) && (v.cat && k.includes(" ") || !k.split(" ").every(w => STOP.has(w)))) B.set(k, v); };
  const areas = new Set([...D.sections.map(s => s.name), ...D.sections.flatMap(s => [s.municipality, s.county]).filter(Boolean)]), base = {};
  for (const s of D.sections) { const b = s.name.replace(/^(North|South|East|West|North East|South West) | (North|South|East|West)$/g, ""); if (b !== s.name) base[b] = (base[b] || 0) + 1; }
  for (const b in base) if (base[b] > 1) areas.add(b); // "Ocean Beach" is Ocean Beach North and South
  for (const a of areas) { put(a, {area: a}); if (a.includes(" & ")) a.split(" & ").forEach(x => put(x, {area: a})); }
  for (const [t, ps] of Object.entries(CALLED)) if (t[0] === "#" || t.startsWith("landmarks") || t.split("|").some(x => CAT.has(x.split("~")[0]))) words(ps).forEach(p => put(p, {cat: t}));
  for (const c of D.categories) if (c.slug !== "other") put(c.name, {cat: c.slug});
  for (const [n, ps] of Object.entries(NICK)) words(ps).forEach(p => put(p, areas.has(n) ? {area: n} : {place: [...LOC.values()].filter(l => l.name === n)}));
  const names = new Map(), name = (p, l) => { const k = keyOf(p); if (k.length > 2) (names.get(k) || names.set(k, []).get(k)).push(l); };
  for (const l of LOC.values()) {
    const auto = l.cat && l.name.match(/^(.+?)(?:: | - )(.+?)(?: #\d+)?$/); if (auto && B.get(keyOf(auto[1]))?.cat && B.get(keyOf(auto[2]))?.area) continue; // "Safe: La Perle #2" is just a safe in La Perle
    const forms = new Set([l.name, l.name.replace(/\s*\(.*?\)/g, ""), l.name.split(" - ")[0], l.name.split(", ")[0], l.name.replace(/^Easter Egg: /, "")]); new Set([...forms].map(keyOf)).forEach(k => name(k, l));
  }
  for (const [k, ls] of names) if (!B.has(k) && !k.split(" ").every(w => STOP.has(w) || /^\d+$/.test(w))) B.set(k, {place: ls});
  for (const L of CK.lists) for (const g of L.groups) g.items.forEach((i, n) => put(i.name, {mission: {...i, list: L, group: g, n}}));
  for (const [k, v] of B) if (k.includes(" ") && k.length > 6) JOINED.set(k.replaceAll(" ", ""), v);
  return BOOK = B;
}
function spelling() { // known words, commonest meaning first: ours, then missions, then names. Words that turn up in descriptions are left alone
  if (SPELL) return SPELL;
  const B = book(), tiers = [new Set("nearest closest where what which hospital chapter missable missables before return found progress".split(" ")), new Set(), new Set()], seen = new Map(), fine = new Set([...STOP, ...ART, ...PREP, ...Object.keys(NUMBER)]);
  for (const [k, v] of B) for (const w of k.split(" ")) if (w.length > 3) tiers[v.area || v.cat ? 0 : v.mission ? 1 : 2].add(w);
  MS?.missables.forEach(m => norm(m.name).split(" ").forEach(w => w.length > 3 && tiers[1].add(stem(w))));
  for (const l of LOC.values()) if (l.desc) for (const w of new Set(norm(l.desc).split(" "))) seen.set(w, (seen.get(w) || 0) + 1);
  for (const [w, n] of seen) if (n > 1) fine.add(w);
  for (const t of [...facts(), ...TOPICS.map(x => x[0].source), "paying story horse money cheat code online price cost worth crash trevor michael franklin finish finished ending mission missions replay save slot weather hour open bored idea help hello map size romance walkthrough hiking hike camping camp climbing swimming diving sailing surfing skating cycling driving guide platinum reward died alone done"]) for (const w of norm(t).split(" ")) fine.add(w);
  return SPELL = {tiers, fine: w => fine.has(w) || JOINED.has(stem(w)) || fine.has(stem(w)) || tiers.some(t => t.has(stem(w)))};
}
function apart(a, b, most) { // edits between two words (a swap of neighbours is one), or more than `most`
  if (Math.abs(a.length - b.length) > most) return 9; let p2 = null, p = [...Array(b.length + 1).keys()];
  for (let i = 1; i <= a.length; i++) { const c = [i]; for (let j = 1; j <= b.length; j++) { c[j] = Math.min(p[j] + 1, c[j - 1] + 1, p[j - 1] + (a[i - 1] === b[j - 1] ? 0 : 1)); if (p2 && a[i - 1] === b[j - 2] && a[i - 2] === b[j - 1]) c[j] = Math.min(c[j], p2[j - 2] + 1); } p2 = p; p = c; }
  return p[b.length];
}
function fixWord(w) {
  if (w.length < 4 || /\d/.test(w)) return w; const {tiers, fine} = spelling(); if (fine(w)) return w;
  const s = stem(w), most = s.length > 7 ? 2 : 1;
  for (const [i, t] of tiers.entries()) { if (s.length < [4, 6, 6][i]) break; let best = null, d = (i > 1 ? 1 : most) + 1; for (const x of t) { const e = x[0] !== s[0] && (s.length < 7 || i > 1) ? 9 : apart(s, x, most) + (x[0] !== s[0]); if (e < d) { d = e; best = x; } } if (best) return best; }
  return w;
}
function tidy(q) {
  let s = norm(q).split(" ").flatMap(w => w in SWAP ? SWAP[w].split(" ") : w).filter(Boolean).join(" ");
  for (let was; was !== s;) { was = s; s = s.replace(/^(?:hey|yo|hi|hello|ok|okay|so|well|man|and then|then|can you|could you|would you|do you know|please|atlas|tell me(?= (?:where|how|what|which|when|the)\b)|i want to know) (?=\S)/, "").replace(/(?<=\S) (?:man|thanks|thank you|please|though|tho|later|later on|anymore)$/, ""); }
  return s.split(" ").map(fixWord).join(" ").replace(/\bchapter (one|two|three|four|five|six)\b/, (_, n) => "chapter " + NUMBER[n]).replace(/\bact (\d)\b/, "chapter $1").replace(/\bwhere (?:does|do) (.+?) live$/, "where is $1 house").replace(/(?<!bank )\bvaults\b/, "bank vaults");
}
function parse(s) {
  const B = book(), w = s.split(" ").filter(t => t && t !== "a" && t !== "an"), out = {s, cats: [], areas: [], places: [], missions: [], rest: [], lost: "", said: []}; let lostAt = -9;
  for (let i = 0; i < w.length;) {
    let hit = null, n = Math.min(9, w.length - i);
    if (!ART.has(w[i])) for (; n > 0; n--) if (!ART.has(w[i + n - 1]) && (hit = B.get(w.slice(i, i + n).filter(t => !ART.has(t)).map(stem).join(" ")))) break;
    if (!hit && (hit = JOINED.get(stem(w[i])))) n = 1;
    if (!hit) { if (!STOP.has(w[i]) && !ART.has(w[i])) { let p = i - 1; while (ART.has(w[p])) p--; if (PREP.has(w[p]) || lostAt === i - 1) { out.lost = (out.lost + " " + w[i]).trim(); lostAt = i; } out.rest.push(w[i]); } i++; continue; }
    if (hit.cat) { out.said.push({t: hit.cat, w: w.slice(i, i + n).join(" "), i, n}); let p = i - 1; while (ART.has(w[p])) p--;
      if (hit.cat === "transport:airport" && out.cats.length && (ART.has(w[i - 1]) || PREP.has(w[p]))) out.areas.push("Vice City International Airport"); // "near the airport"
      else if (!out.cats.includes(hit.cat)) out.cats.push(hit.cat); }
    else if (hit.area) { if (!out.areas.includes(hit.area)) out.areas.push(hit.area); } else if (hit.place) out.places.push({name: w.slice(i, i + n).join(" "), items: hit.place}); else out.missions.push(hit.mission);
    i += n;
  }
  if (/\bwatch (a|the|some)\b/.test(s)) out.cats = out.cats.filter(c => c !== "watch"); // a film, not a wristwatch
  if (/\b(rob|robbed|robbing|steal|stealing)\b|\btow/.test(s) && out.cats.includes("shop:atm")) out.cats[out.cats.indexOf("shop:atm")] = "towatm"; // "ATMs I can tow", "rob an ATM"
  if (/\brob/.test(s) && out.cats.includes(SHOPS)) out.cats[out.cats.indexOf(SHOPS)] = STORES; // "shops I haven't robbed"
  out.cats = [...new Set(out.cats)];
  if (out.cats.length > 1) out.cats = out.cats.filter(c => !out.cats.some(k => k !== c && (c[0] === "#" ? CAT.get(k)?.group === c.slice(1) : BROAD.includes(c) && k.split("|").every(x => ["shop:atm", ...c.split("|")].includes(x.split("~")[0]))))); // "collectable cards" are cards, "banks to rob" banks
  if (out.cats.includes("fence") && /\b(sell|buys|buy|buyer)/.test(s)) out.cats = [out.cats.includes("vehicle") || out.cats.includes("fence~cars") ? "fence~cars" : "fence"];            // "sell stolen cars" isn't about where cars are
  return out;
}
export const matchCategory = q => { const c = parse(tidy(q)).cats.find(t => CAT.has(t)); return c || null; };
export const matchDistrict = q => parse(tidy(q)).areas[0] || null;

/* what a parsed question is about */
const ABOUT = {cars: /\bbuys? .*\bvehicles\b/}; // told by the description, not the name
const itemsOf = t => t === "landmarks" ? [...D.landmarks, ...itemsOf("building:landmark")] : t[0] === "#" ? D.locations.filter(l => CAT.get(l.cat)?.group === t.slice(1)) : t.split("|").flatMap(p => { const [c, w] = p.split("~"); return (c === "landmarks" ? D.landmarks : D.locations).filter(l => (c === "landmarks" || l.cat === c && !(c === "bank" && /^ATM/.test(l.name))) && (!w || ABOUT[w]?.test(l.desc) || norm(l.name).includes(w) || l.tags?.includes(w) || l.id?.startsWith(w + "-"))); }); // the banks list holds some ATMs
const within = (items, areas) => areas.length ? items.filter(l => areas.some(a => inDistrict(l, a))) : items;
const uniq = a => [...new Map(a.map(l => [l.ref, l])).values()];
const same = ls => ls.filter((l, i) => !ls.slice(0, i).some(k => Math.hypot(k.x - l.x, k.y - l.y) < 200)); // a landmark and a place can be the same spot
const b = s => `**${String(s).replace(/^"(.*)"$/, "$1")}**`, inArea = a => a.length ? ` in ${and(a.map(b))}` : "";
const borders = areas => areas.flatMap(a => D.sections.filter(s => [s.name, s.municipality, s.county].includes(a) || (!SEC.has(norm(a)) && norm(s.name).includes(norm(a)))).map(s => s.name));
const middle = a => { const p = D.sections.filter(s => borders([a]).includes(s.name)).flatMap(s => s.points); return p.length ? {name: a, area: a, x: p.reduce((t, v) => t + v[0], 0) / p.length, y: p.reduce((t, v) => t + v[1], 0) / p.length} : null; };
const crow = (a, c) => Math.hypot(a.x - c.x, a.y - c.y);
const clipText = (s, n = 240) => { s = String(s || "").replace(/\.?; (?=[A-Z][\w ]*:)/g, ". ").replace(/\.;/g, ".").trim(); if (s.length <= n) return s && /[.!?…)]$/.test(s) ? s : s && s + "."; const cut = s.slice(0, n), e = cut.lastIndexOf(". "); return e > 80 ? cut.slice(0, e + 1) : cut.replace(/\s\S*$/, "") + "…"; };
const kindOf = l => l.cat ? unit(l.cat, 1) : "landmark", an = s => (/^(?:[aeiou]|ATM|EV)/i.test(s) && !/^u[nt]i/i.test(s) ? "an " : "a ") + s;
const districtOf = l => sectionOf(l).name || l.district || "";
const plainName = l => norm(l.name) === norm(kindOf(l)); // an ATM called "ATM"
const named = ls => ls.map(l => `${b(l.name)}${districtOf(l) ? ` (${districtOf(l)})` : ""}`);
const TRY = "Try a place name, a kind of place like “gas stations in Hamlet”, a drive like “Hamlet to Capri”, or “what can I miss in Chapter 1?”";
const noSuch = what => ({t: `I can't find “${what}” on this map. ${TRY}`});
function counted(cats, areas, s) { // how many of these there are, and where
  const each = cats.map(t => [t, uniq(within(itemsOf(t), areas))]), all = uniq(each.flatMap(x => x[1])), yes = "";
  Object.assign(mem, {cats, areas, list: all, at: 0, place: all.length === 1 ? all[0] : null});
  const d = {title: and(cats.map(t => unit(t))) + (areas.length ? " in " + and(areas) : ""), refs: all.map(l => l.ref), highlight: borders(areas)};
  if (!all.length) { const c = areas[0] && middle(areas[0]), near = c && cats.flatMap(itemsOf).sort((x, y) => crow(x, c) - crow(y, c))[0]; // none here: say where the closest one is
    if (near) { mem.list = [near]; mem.place = near; }
    return {t: `There are no ${and(cats.map(t => unit(t))).replace(/ and (?=[^,]*$)/, " or ")}${inArea(areas)}.${near ? ` The closest is${plainName(near) ? "" : ` ${b(near.name)}`}${districtOf(near) ? ` in ${b(districtOf(near))}` : ""}, ${km(crow(near, c))} away.` : ""}`, d: near && {title: "closest " + unit(cats[0], 1), refs: [near.ref]}}; }
  if (cats.length > 1) { const some = each.filter(x => x[1].length), none = each.filter(x => !x[1].length).map(([t]) => t), c = none.length && areas[0] && middle(areas[0]), near = c && itemsOf(none[0]).sort((x, y) => crow(x, c) - crow(y, c))[0];
    return {t: `${and(some.map(([t, ls]) => b(`${num(ls.length)} ${unit(t, ls.length)}`)))}${inArea(areas)}${all.length > 1 ? ", all pinned" : ""}.${none.length ? ` There are no ${and(none.map(t => unit(t))).replace(/ and (?=[^,]*$)/, " or ")} there${near ? `; the closest is ${b(near.name)} in ${b(districtOf(near))}` : ""}.` : ""}`, d}; }
  const n = all.length, head = b(`${num(n)} ${unit(cats[0], n)}`), tell = new Set(all.map(l => l.name)).size > n * .7 && all.filter(plainName).length < 2;
  if (n === 1 && plainName(all[0])) return {t: `There's one ${unit(cats[0], 1)}${inArea(areas)}, pinned${districtOf(all[0]) && !areas.includes(districtOf(all[0])) ? ` in ${b(districtOf(all[0]))}` : ""}. ${clipText(all[0].desc)}`.trim(), d};
  if (n === 1) return {t: `${yes}${yes ? "" : `One ${unit(cats[0], 1)}${inArea(areas)}: `}${b(all[0].name)}${districtOf(all[0]) && !areas.includes(districtOf(all[0])) ? ` in ${b(districtOf(all[0]))}` : yes ? inArea(areas) : ""}. ${clipText(all[0].desc)}`.trim(), d};
  const own = cats.length === 1 && !areas.length && /\b(how many|number of|total)\b/.test(s) && CK.lines.find(l => l.map?.length === 1 && l.map[0] === cats[0] && l.unit !== "$" && !NOTSAME.has(l.id)); // the checklist knows the game's own total
  if (own) return {t: `${own.total && own.total !== n ? `${b(`${num(own.total)} ${unit(cats[0], own.total)}`)} by the game's own count, and you need ${num(own.target)} for 100%. The map has ${num(n)}, all pinned` : `${head} on the map, all pinned. You need ${own.target === n ? "them all" : num(own.target)} for 100%`}.`, d};
  if (areas.length > 1) return {t: `${yes}${head}: ${and(areas.map(a => `${within(all, [a]).length || "none"} in ${b(a)}`))}. All pinned.`, d};
  if (n <= 9 && tell) return {t: `${yes}${head}${inArea(areas)}: ${and(areas.length ? all.map(l => b(l.name)) : named(all))}.`, d};
  const by = {}, group = cats[0][0] === "#" || BROAD.includes(cats[0]); all.forEach(l => { const k = group ? l.cat : districtOf(l); if (k && !(k === areas[0])) by[k] = (by[k] || 0) + 1; });
  const top = Object.entries(by).sort((x, y) => y[1] - x[1]).slice(0, 5).filter(x => group || x[1] > 1), more = group ? ` That's ${top.map(([k, c]) => `${num(c)} ${unit(k, c)}`).join(", ")}${Object.keys(by).length > 5 ? " and more" : ""}.` : top.length > 1 ? ` Most are in ${top.slice(0, 4).map(([k, c]) => `${k} (${num(c)})`).join(", ")}.` : "";
  return {t: `${yes}${head}${areas.length ? inArea(areas) : " on the map"}, all pinned.${more}`, d};
}
function about(items, name) { // one named place, or every place with that name
  const ls = same(uniq(items)).sort((x, y) => !!y.cat - !!x.cat); Object.assign(mem, {place: ls[0], list: ls, at: 0, cats: [], areas: []});
  const l = ls[0], d = {title: ls.length === 1 ? l.name : name, refs: ls.map(x => x.ref)};
  if (ls.length === 1) return {t: `${b(l.name)} is ${an(kindOf(l))}${districtOf(l) ? ` in ${b(districtOf(l))}` : ""}. ${clipText(l.desc)}`.trim(), d};
  return {t: `${num(ls.length)} places match ${b(name)}: ${and(ls.slice(0, 6).map(x => `${b(x.name)}, ${an(kindOf(x))}${districtOf(x) ? ` in ${districtOf(x)}` : ""}`)).replaceAll(", a", " (a").replace(/( \(an? [^*]*?)(?=, \*\*| and \*\*|$)/g, "$1)")}${ls.length > 6 ? ", and more" : ""}. All pinned.`, d};
}
const ownName = l => l.nm ??= (([a, z]) => keyOf(z && book().get(keyOf(z.replace(/^near | #\d+$/g, "")))?.area ? a : [a, z].join(" ")))(l.name.replace(/\(.*?\)/g, "").split(/: | - (.*)/).filter(Boolean)); // without its district
function inNames(ws) { // names with every one of these words, not counting what's in brackets
  const st = ws.map(stem), end = st.join(" "); if (!st.length) return null;
  const hits = [...LOC.values()].filter(l => { const n = ` ${ownName(l)} `; return st.every(w => n.includes(` ${w} `)); }); if (!hits.length) return null;
  const last = hits.filter(l => (" " + ownName(l)).endsWith(" " + end)); return {hits: last.length ? last : hits, sure: last.length > 0}; // "thrax" is a Truffade Thrax; "dragon" isn't a Dragon Pipe
}
function byWords(ws) {
  const r = inNames(ws); if (!r) return null; if (r.sure) return about(r.hits, ws.join(" "));
  const ls = same(uniq(r.hits)); Object.assign(mem, {list: ls, at: 0, place: ls[0]});
  return {t: `Nothing on the map is called just “${ws.join(" ")}”, but ${ls.length === 1 ? "one name includes" : `${num(ls.length)} names include`} it: ${and(named(ls.slice(0, 5)))}${ls.length > 5 ? " and more" : ""}.`, d: {title: ws.join(" "), refs: ls.map(l => l.ref)}};
}
function spot(t, near) { // one point for a few words: "it", an area, a name, "the nearest hospital"
  t = t.replace(/^(?:the |a |my |nearest |closest )+/, "").replace(/ (?:by car|by road|away|please)$/, "");
  if (/^(here|me|where i am|my location|location)$/.test(t)) return mem.me; if (/^(it|that|there|this|that place|that one|this place)$/.test(t)) return mem.last || mem.place || mem.areas[0] && middle(mem.areas[0]) || null;
  const P = parse(t), pick = ls => ls.slice().sort((x, y) => near ? crow(x, near) - crow(y, near) : !!y.cat - !!x.cat)[0];
  if (P.places.length) return pick(P.places[0].items);
  if (P.cats[0] === "transport:airport" && !P.areas.length) return D.locations.find(l => l.cat === "transport:airport" && /International/.test(l.name));
  if (P.cats.length) { const all = P.cats.flatMap(itemsOf), ls = within(all, P.areas), c = P.areas[0] && middle(P.areas[0]); return near ? pick(ls.length ? ls : all) : ls.length === 1 ? ls[0] : c ? all.sort((x, y) => crow(x, c) - crow(y, c))[0] || null : null; } // "rockridge police station": the one closest to there
  if (P.areas.length) return middle(P.areas[0]);
  const r = P.rest.length && inNames(P.rest); return r && r.sure ? pick(r.hits) : null;
}
const way8 = (a, c) => ["east", "north-east", "north", "north-west", "west", "south-west", "south", "south-east"][(Math.round(Math.atan2(c.y - a.y, c.x - a.x) / (Math.PI / 4)) + 8) % 8];
async function drive(a, c) {
  Object.assign(mem, {place: c.ref ? c : mem.place, ask: null, trip: {from: a, to: c}}); const R = await HOST.roads(), t = R?.trip(a, c), d = {title: `${a.name} to ${c.name}`, refs: [a, c].map(p => p.ref).filter(Boolean), highlight: borders([a, c].map(p => p.area).filter(Boolean)), path: t?.path, trip: t && {from: a, to: c}};
  if (crow(a, c) < 30) return {t: `${b(c.name)} is right there.`, d};
  if (!t) return {t: `${b(c.name)} is ${km(crow(a, c))} ${way8(a, c)} of ${b(a.name)} in a straight line. I couldn't work out the drive.`, d};
  return {t: `${b(c.name)} is ${km(t.m)} from ${b(a.name)} by road, ${mins(t.s)} by car. Head ${way8(a, c)}${t.via.length ? `, then take ${t.via.slice(0, 3).join(", then ")}` : ""}.${t.gap > 400 ? ` The road stops ${km(t.gap)} short, so finish by boat or helicopter.` : t.gap > 60 ? ` The last ${km(t.gap)} is off-road.` : ""}`, d};
}
async function closest(pool, label, from, many) {
  const few = uniq(pool).filter(l => l.ref !== from.ref && norm(l.name) !== norm(from.name)) /* the town nearest to Vice Beach isn't Vice Beach */.sort((x, y) => crow(x, from) - crow(y, from)).slice(0, 14); if (!few.length) return null;
  const R = await HOST.roads(), time = R?.times(from, few), inside = l => from.area && inDistrict(l, from.area) ? 0 : 1;
  const rows = few.map((l, i) => ({l, s: time?.[i], m: crow(l, from)})).sort((x, y) => inside(x.l) - inside(y.l) || (time ? x.s - y.s : x.m - y.m)).slice(0, many ? 5 : 3);
  Object.assign(mem, {list: rows.map(r => r.l), at: 0, place: rows[0].l, ask: null, cats: mem.cats, from});
  if ((rows.length > 1 ? rows.every(r => r.l.name === rows[0].l.name) : norm(rows[0].l.name) === norm(label)) && rows.sort((x, y) => x.m - y.m)) return {t: `The nearest ${label} to ${b(from.name)} is ${km(rows[0].m)} away${districtOf(rows[0].l) !== from.name && districtOf(rows[0].l) ? ` in ${b(districtOf(rows[0].l))}` : ""}.${rows.length > 1 ? ` The next ${rows.length === 2 ? "is" : "are"} ${and(rows.slice(1).map(r => r.m).sort((x, y) => x - y).map(km))} away.` : ""} All pinned.`, d: {title: "nearest " + label, refs: rows.map(r => r.l.ref)}};
  const say = r => `${b(r.l.name)}${r.l.district && r.l.district !== from.area && !r.l.name.includes(r.l.district) ? ` in ${r.l.district}` : ""} (${km(r.m)}${time && r.m > 500 ? ", " + mins(r.s).replace("about ", "") + " by car" : ""})`;
  return {t: `Nearest ${label} to ${b(from.name)}: ${say(rows[0])}.${rows.length > 1 ? ` Then ${and(rows.slice(1).map(say))}.` : ""}`, d: {title: "nearest " + label, refs: rows.map(r => r.l.ref)}};
}
function around(c) { // what's within a short drive of a place
  let r = 700, all; const of = () => D.locations.filter(l => l.ref !== c.ref && l.name !== c.name && crow(l, c) < r); while ((all = of()).length < 3 && r < 3000) r *= 1.5;
  if (!all.length) return {t: `Nothing on the map within ${km(r)} of ${b(c.name)}.`}; const by = {}; all.forEach(l => by[l.cat] = (by[l.cat] || 0) + 1);
  Object.assign(mem, {list: all.sort((x, y) => crow(x, c) - crow(y, c)), at: 0, place: c.ref ? c : mem.place});
  return {t: `${b(`${num(all.length)} places`)} within ${km(r)} of ${b(c.name)}: ${Object.entries(by).sort((x, y) => y[1] - x[1]).slice(0, 6).map(([k, n]) => `${n} ${unit(k, n)}`).join(", ")}${Object.keys(by).length > 6 ? " and more" : ""}. The closest is ${b(mem.list[0].name)}, ${km(crow(mem.list[0], c))} away.`, d: {title: "near " + c.name, refs: all.map(l => l.ref)}};
}
const PLACE = "Name a place, like “to Hamlet”, or tell me “I'm in Hamlet”.";

const PLAIN = /^(?!(good|nice|cool|big|small|little|new|old|open|other|different|main|real|actual|single|random|certain|more|stolen|fun|all|every|any|cheap|buy|sell|find|get|use|steal|rob|visit|see|go|play)$)\w{3,}$/; // not "horse" in "horse races"
const saidOf = l => ` ${keyOf(l.name + " " + (l.desc || ""))} `;
const sortOf = P => { const w = P.s.split(" ").filter(t => t && t !== "a" && t !== "an"), v = P.said[0] && w[P.said[0].i - 1]; return v && P.rest.includes(v) && PLAIN.test(v) ? v : ""; }; // "surf" in "surf shop"
const pairOf = P => { const [x, y] = P.said; return P.said.length === 2 && P.cats.length === 2 && x.i + x.n === y.i && y.t !== "vehicle" && !/[^s]s$/.test(x.w) ? [x, y] : null; }; // "boat races" are races
/* things players ask that nothing in data/ can answer */
const TOPICS = [[/^where (is|are|did i (leave|put|park)) my (own |personal |last |parked )?(car|cars|bike|boat|truck|vehicle|ride|stuff|money|cash|guns?|weapons?|plane)\b/, "your own things: I can't see your game", 1], [/\b(cheats?|cheat codes?|glitch|glitches|exploits?|hacks?|mod menu)\b/, "cheats or glitches"], [/\b(price|prices|cost|costs|worth|expensive|cheap|cheapest)\b|\bhow much (is|are|does|do)\b/, "prices"],
  [/\b(best|fastest|strongest|quickest|worst|coolest|top) (car|cars|gun|guns|weapon|weapons|vehicle|vehicles|bike|motorbike|boat|plane|outfit|loadout|sniper|pistol|rifle|shotgun|helicopter|setup)\b/, "stats or rankings", 1], [/\b(make|earn|get) (more |easy |fast |quick |some |lots of )*(money|cash|rich)\b|\bmoney (fast|method|guide)\b|\b(easy|fast|quick) (money|cash)\b/, "money-making guides"],
  [/\b(release|released|coming out|come out|pc|ps5|ps4|xbox|switch|platform|dlc|update|patch|online|multiplayer|co op|coop|gta 5|gta v)\b/, "release dates, platforms or online play", 1], [/\b(crash|crashes|crashing|lag|fps|graphics|settings|controls|button|controller|keyboard|install|download)\b/, "settings, controls or crashes", 1],
  [/\bwhat time\b|\bopening (hours|times)\b|\bwhen (does|do) .* (open|close|shut)\b/, "opening hours"], [/^(is|are) (?!there).* (open|closed|shut)( now| today| yet| at night)?$/, "what's open or closed", 1], [/\b(weather|rain|hurricane|storm|night time|day time)\b/, "the weather or time of day", 1], [/\b(biggest|smallest|largest) (district|area|county|map|island|city|town|state|building)\b|\bhow (big|large|tall|high|deep|wide) \b|\b(map size|size of the map)\b/, "sizes or heights", 1], [/\b(girlfriend|boyfriend|romance|marry|sex)\b/, "relationships", 1], [/^what happens\b|\bhow does (it|the story|the game) end\b|\bspoil/, "the story itself, only the mission names in the 100% tab", 1]];
const HOWTO = /^(how (do|can|should|to|would)\b|(what is|whats) the (best|easiest) way to\b|(any )?tips\b|(walkthrough|guide)\b)|\b(walkthrough|how to)\b/;

/* 100% */
const NOTSAME = new Set(["cards", "kenton", "vaults", "racegold", "range", "playlists"]); // lines that count sets, medals or vaults, not the pins themselves
const LINE = {story: "story, main story", animals: "animal, wildlife", weapons: "weapon", scan: "scan, scanned, base model", styles: "style", vaults: "vault", challenges: "challenge", bret: "bret, target deck", pool: "pool", golf: "mini golf", games: "video game", racegold: "gold medal", range: "shooting range", optional: "optional task", stickup: "stick up", bills: "marked bill", narcotics: "narcotic", cards: "card set", kenton: "kenton"};
const lineFor = P => { const s = " " + P.s.split(" ").map(stem).join(" ") + " ", id = Object.keys(LINE).find(k => words(LINE[k]).some(w => s.includes(` ${keyOf(w)} `))), c = P.cats[0]; return CK.lines.find(l => l.id === id) || c && CK.lines.find(l => l.map?.includes(c.split("~")[0])); };
const unfound = ls => ls.filter(l => !HOST.FOUND.has(l.ref));
function lineSays(l, P) {
  const v = HOST.lineValue(l), cats = (l.map || []).filter(c => !P.cats.length || P.cats.includes(c)), all = (cats.length ? cats : l.map || []).flatMap(itemsOf), left = unfound(all), amt = n => fmtLine(l, n);
  const t = `${b(l.name)}: you have ${amt(v)} of the ${amt(l.target)} you need for 100%${v >= l.target ? ", so that's done" : ` (${amt(l.target - v)} to go)`}.${l.total ? ` The game has ${amt(l.total)}.` : ""}${all.length && HOST.counts(all[0].cat) ? ` ${num(left.length)} of the ${num(all.length)} ${unit(all[0].cat)} on the map ${left.length === 1 ? "isn't" : "aren't"} ticked off yet.` : ""}${l.note ? " " + l.note : ""}`;
  return {t, d: left.length ? {title: l.name + " left", refs: left.map(x => x.ref)} : null};
}

/* the ways to answer, tried in order; each takes a parsed question and returns an answer or null */
const WAYS = {
  small({s}) {
    if (/^(hi|hello|hey|yo|sup|gday|good (morning|evening)|hiya)( there)?$/.test(s)) return {t: "Hi. Ask me where something is, how far it is, what you can still miss, or what's left for 100%."};
    if (/^(thanks|thank you|thx|ta|cheers|nice|cool|great|ok|okay|awesome|perfect|got it|lol|good|yes|no|nah|yeah)( so much| a lot)?$/.test(s)) return {t: "Anytime."};
    if (/^(you |this |it |that |thats |your )?(is |are |app |answer )*(so |really )?(suck|sucks|useless|stupid|dumb|trash|garbage|rubbish|shit|crap|wrong|bad|not (right|true|correct|it))$/.test(s)) return {t: `Sorry about that. ${TRY}`};
    if (/^(show|list|pin|find)( me)? (everything|all|all places|all of it|every place|the map|all pins)$|^((the )?(whole )?(map|state)( of)? ?)?leonida$/.test(s)) return {t: `That's ${num(LOC.size)} places, too many to pin at once. Ask for a kind of place, an area, or both, like “everything in Hamlet” or “all flamingos”.`};
    if (/\bcounties\b/.test(s)) { const cs = [...new Set(D.sections.map(x => x.county).filter(Boolean))]; return {t: `Leonida has ${b(`${cs.length} counties`)}: ${and(cs.map(c => `${b(c)} (${borders([c]).length} districts)`))}.`, d: {title: "counties", highlight: cs.flatMap(c => borders([c]))}}; }
    if (/^(reset|clear|delete|undo|mark|tick|untick|check off|add)\b/.test(s)) return {t: "I can't change what you've ticked off. Do that on a place's card, or in the 100% and Missables tabs."};
    if (MS && /\b(just started|started playing|new to|beginner|beginners|starting out|should i know|advice)\b/.test(s)) { const n = MS.noReturn[0]; return {t: `Worth knowing early on:\n- ${b(missionName(n))} is the first point of no return: it locks ${n.locks.length} things in Chapter ${n.chapter}. Ask “what can I miss before ${missionName(n)}?”\n${MS.tips.slice(0, 3).map(t => "- " + t.text).join("\n")}`}; }
    if (!s || /^(help|help me|what (can|do) (you|i) (do|ask|say|know)( here)?|how does this work|what is this|where|what|how|show|show me|find|who are you|commands)$/.test(s)) return {t: "Ask me things like:\n- Where are the flamingos?\n- Nearest gas station to Hamlet\n- How far is Capri from Key Lento?\n- What can I miss in Chapter 1?\n- What's left in Key Lento?"};
    if (/\b(kinds? of|types? of|which|what|list|all) (the )?(places?|categories|things)\b.*\b(have|know|there|map)\b|^categories$|\bhow many (kinds|types|categories)\b/.test(s)) return {t: `I know ${b(`${D.categories.length} kinds of place`)}. The biggest: ${D.categories.map(c => [itemsOf(c.slug).length, c.slug]).sort((x, y) => y[0] - x[0]).slice(0, 10).map(([n, c]) => `${unit(c)} (${num(n)})`).join(", ")}. Ask for any of them, with an area if you like. The Filters tab lists them all.`};
  },
  here(P) { // an answer to "where from?", or telling us where they are
    const m = P.s.match(/^(?:i am|we are|put me|start me) (?:at|in|by|near|on|outside|around) (.+)$/), ask = /\b(where|what|how|which|show|find|any|is|are)\b/.test(P.s) ? null : mem.ask, only = !P.cats.length && !P.rest.length && !P.missions.length && P.areas.length + P.places.length === 1; if (!m && !(ask && only)) return null;
    const c = spot(m ? m[1] : P.s.replace(/^(?:from|to|near|in|at|around) /, "")); if (!c) return m ? noSuch(m[1]) : null;
    if (m) mem.me = c; mem.ask = null; if (ask) return ask(c); mem.place = c.ref ? c : mem.place;
    return {t: `Got it, you're ${c.area ? "in" : "at"} ${b(c.name)}. Now ask for the nearest anything, or how far a place is.`, d: {title: c.name, refs: c.ref ? [c.ref] : [], highlight: borders(c.area ? [c.area] : [])}};
  },
  facts(P) { // tips we do have: saves, replays, dying, fences, the credits
    const loose = /^who\b|\bpays?\b|\btroph|\bachievement/.test(P.s); if (P.cats.length && !loose || P.areas.length || !/\b(after (the |main )*(story|credits|end|ending)|counts? (toward|against|for)|replay|save|saves|saving|slots?|die|died|dead|death|arrested|busted|wasted|credits|endings?|final chapter|buys?|buyers?|pays?|registrations?|register|jammer|percentage|trophy|achievement)\b/.test(P.s)) return null; const like = {money: "cash", story: "credits", buys: "pays", buy: "pays", drugs: "narcotics", drug: "narcotics", lose: "lost", losing: "lost", dead: "die", death: "die", missing: "missable", redo: "replay", saving: "save", saves: "save"};
    const said = [...new Set(P.s.split(" ").filter(w => !ART.has(w) && (!STOP.has(w) || w === "save")).map(w => stem(like[w] || w)))], ws = said.length > 1 && /\bpays?\b/.test(P.s) ? said.filter(w => !BOOK.get(w)?.cat || w === "narcotic" || w === "jewelry") : said; if (!ws.length || P.missions.length) return null;
    const best = facts().map(t => { const h = new Set(norm(t).split(" ").map(stem)); return [ws.filter(w => h.has(w)).length, t]; }).sort((x, y) => y[0] - x[0])[0];
    return best && (best[0] >= (P.places.length ? 3 : 2) || best[0] === ws.length) && best[0] * 2 >= ws.length ? {t: best[1]} : null;
  },
  missable(P) {
    if (!MS) return null; const s = P.s, pad = ` ${norm(s)} `, ask = /\bbefore\b.*\bchapter \d\b|\bmiss(able|ables|ed)?\b|\b(lose|lost|locks?|locked|permanent|permanently|last chance|cut ?off|expires?)\b/.test(s), before = s.match(/\b(?:before|until|prior to)\b(?: i)?(?: (?:start|starting|do|doing|begin|play|playing|finish|go to|the mission))? (.+)$/);
    const wordsOf = t => keyOf(t).split(" ").filter(w => !STOP.has(w)), has = (hay, ws) => ws.length && ws.every(w => ` ${hay} `.includes(` ${w} `));
    const nr = MS.noReturn.find(n => pad.includes(` ${norm(missionName(n))} `)) || before && MS.noReturn.find(n => has(keyOf(n.mission), wordsOf(before[1]))), ch = +(s.match(/\bchapter (\d+)\b/)?.[1] || 0), who = /\bjason\b/.test(s) ? "Jason" : /\blucia\b/.test(s) ? "Lucia" : "", top = Math.max(...MS.noReturn.map(n => n.chapter));
    const rows = (list, skip) => list.slice(0, 7).map(m => { const by = m.deadline || m.available || ""; return `- ${b(m.name)}${m.character !== "either" && m.character !== who ? ` (${m.character})` : ""}${by && !(skip && by.includes(skip)) ? `: ${by}` : ""}`; }).join("\n") + (list.length > 7 ? `\n…and ${list.length - 7} more in the Missables tab.` : "\nTick them off in the Missables tab. Contains story spoilers.");
    const pins = (list, title) => { const refs = list.flatMap(m => m.refs || []).filter(r => LOC.has(r)); return refs.length ? {title, refs} : null; };
    if (ch > top && (ask || /no return/.test(s))) return {t: `The story has ${top} chapters, so there's no Chapter ${ch}. Ask about Chapter 1 to ${top}.`};
    if (/\bno return\b/.test(s) && !nr) { const ns = MS.noReturn.filter(n => !ch || n.chapter === ch); return {t: `${ns.length === 1 ? "The point of no return" : "Points of no return"}${ch ? ` in Chapter ${ch}` : ""}:\n${ns.map(n => `- Chapter ${n.chapter}: ${b(n.mission)}, which locks ${n.locks.length} things. ${ns.length === 1 ? n.note || "" : ""}`.trim()).join("\n")}\nMake a manual save before ${ns.length === 1 ? "it" : "each one"}.`}; }
    if (nr && (ask || before || /\b(no return|ready|prepare|do first)\b/.test(s))) { const list = nr.locks.map(i => MSBY.get(i)).filter(Boolean); return {t: `Before you start ${b(missionName(nr))} (Chapter ${nr.chapter}) there ${list.length === 1 ? "is 1 thing" : `are ${list.length} things`} you can lose. ${nr.note || ""}\n${rows(list, missionName(nr))}`, d: pins(list, "before " + missionName(nr))}; }
    if (before && P.missions[0]) { const n = P.missions[0].name, list = MS.missables.filter(m => norm([m.name, m.available, m.deadline].join(" ")).includes(norm(n))); return {t: list.length ? `${b(n)} affects ${list.length === 1 ? "1 thing" : `${list.length} things`} you can miss:\n${rows(list)}` : `Nothing on my missables list depends on ${b(n)}.`, d: pins(list, "before " + n)}; }
    const ws = [...new Set(s.split(" ").filter(w => !STOP.has(w) && !ART.has(w) && !/^(chapter|\d+|miss|missable|missables|missed|lose|lost|left|remaining|ticked|before|away|gone|leave|leaving|end|ends|ending|finish|finishing|over|move|moving|jason|lucia)$/.test(w)).map(stem))];
    const KIND = {vehicle: "vehicle", car: "vehicle", trophy: "trophy", achievement: "trophy", weapon: "weapon", gun: "weapon", mission: "mission", choice: "choice", decision: "choice", collectible: "collectible", activity: "activity"};
    const one = ws.some(w => !KIND[w]) && (ask || !P.places.length && !P.areas.length && (/\bstill\b/.test(s) || !P.cats.length && !P.missions.length && ws.length > 1)) ? MS.missables.filter(m => has(keyOf(m.name), ws)) : [];
    if (one.length === 1) { const m = one[0], done = HOST.FOUND.has("m:" + m.id); return {t: `${/^(can|could|is|are|will|do|does|did)\b/.test(s) ? "Yes, " : ""}${b(m.name)} can be missed${m.chapter ? ` (Chapter ${m.chapter})` : ""}. ${clipText(m.deadline || m.available)} ${m.note || ""}${done ? " You've ticked it off." : ""}`.replace(/ {2,}/g, " "), d: pins(one, m.name)}; }
    if (!ask) return null;
    const kind = ws.map(w => KIND[w]).find(Boolean), other = ws.filter(w => !KIND[w]);
    let list = MS.missables.filter(m => (!ch || m.chapter === ch) && (!who || m.character === "either" || m.character === who) && (!kind || m.kind === kind)), odd = "";
    if (other.length) { const f = list.filter(m => has(keyOf([m.name, m.note, m.kind, m.available, m.deadline, m.district].join(" ")), other)); if (f.length) list = f; else odd = `Nothing on my missables list mentions “${other.join(" ")}”. `; }
    const mark = m => HOST.FOUND.has("m:" + m.id), done = /\b(done|ticked|handled|finished|got|have i)\b/.test(s) && /\b(have i|i have|did i|ive)\b/.test(s), rest = /\b(left|remaining|still)\b/.test(s) && !/\bcan i still\b/.test(s);
    if (done || rest) { const all = list.length; list = list.filter(m => mark(m) === done); if (!list.length) return {t: done ? "You haven't ticked off any missables yet." : "Nothing left: every missable is ticked off."}; return {t: `${b(`${list.length} of ${all} missables`)} ${done ? "ticked off" : "left"}${ch ? ` in Chapter ${ch}` : ""}.\n${rows(list)}`, d: pins(list, "missables " + (done ? "done" : "left"))}; }
    if (kind === "trophy" && !ch) return {t: list.map(m => `${b(m.name)}. ${m.note || m.deadline || ""}`).join("\n")};
    if (odd) return {t: `${odd}Ask “what can I miss in Chapter 1?”, or open the Missables tab for all ${MS.missables.length}.`};
    const label = {mission: "missions", vehicle: "vehicles", weapon: "weapons", trophy: "trophies", choice: "choices", collectible: "collectibles", activity: "activities"}[kind] || "things", ns = ch ? MS.noReturn.filter(n => n.chapter === ch) : [];
    return {t: list.length ? `${b(`${list.length} ${list.length === 1 ? label.replace(/ies$/, "y").replace(/s$/, "") : label}`)} you can miss${who ? ` as ${who}` : ""}${ch ? ` in Chapter ${ch}` : ""}.${ns.length ? ` The point of no return is ${b(missionName(ns[0]))}.` : ""}\n${rows(list)}` : `No ${label} on my missables list${ch ? ` for Chapter ${ch}` : ""}${who ? ` as ${who}` : ""}.`, d: pins(list, "missables")};
  },
  async trip(P) {
    const s = P.s.replace(/ (?:by car|by road|driving)$/, ""), go = /\b(how|distance|time|drive|driving|route|way|directions|long|far|get|go|take|trip)\b|^(from|between)\b/.test(s); let m, a = "", c = "";
    if (go && (m = s.match(/\b(?:from|between) (.+?) (?:to|and|till|until) (?:get to |reach )?(.+)$/))) [, a, c] = m;
    else if (m = s.match(/^(?:(?:and|now|then|ok|okay) )?(?:back )?to (.+)$/)) c = m[1];
    else if (m = s.match(/^how (?:far|long)(?: away)? (?:is|to get to|to) (?:it|that|there)(?: from| to)? (.+)$/)) { if (/^how (far|long) is (it|that) to /.test(s) && (mem.me || !mem.place)) c = m[1]; else { a = m[1]; c = "it"; } } else if (/^(?:how (?:far|long)(?: away)?(?: is)?(?: (?:it|that|there))?|is (?:it|that) far)$/.test(s)) c = "it";
    else if (m = s.match(/^how (?:far|long|many (?:minutes|km|miles))(?: away)?(?: of a drive)? (?:is|are|does it take|would it take|will it take|to)(?: to)?(?: (?:get|drive|go|travel|reach|walk|fly))?(?: to)? (.+?)(?: (?:from|away from|to) (.+))?$/)) [, c, a = ""] = m;
    else if ((m = s.match(/^is (.+?) (?:far|close|a long way) (?:from|to) (.+)$/)) && !/^there\b/.test(m[1])) [, c, a] = m;
    else if (m = s.match(/^(?:how (?:do|can) i (?:get|go|drive)|how to get|(?:get|take|drive|bring) me|go|drive|navigate|directions|route|(?:what is the )?(?:best|quickest|fastest|shortest) (?:way|route)) to (?:get to )?(.+?)(?: from (.+))?$/)) [, c, a = ""] = m;
    else if (m = s.match(/^(?:drive time|driving time|distance|drive|travel time) (.+?) (?:to|and) (.+)$/)) [, a, c] = m;
    else if ((m = s.match(/^(\S.*?) to (\S.*)$/)) && [m[1], m[2]].every(x => { const p = parse(x); return !p.rest.length && !p.cats.length && p.areas.length + p.places.length === 1; }) && !/\b(nearest|closest|near)\b/.test(s)) [, a, c] = m; // "hamlet to capri"
    if (!c) return null; if (a) a = a.replace(/ (?:and|then) .*$/, "");
    if (/^(here|me|my location|where i am)$/.test(a)) a = ""; const from = a ? spot(a) : mem.me, to = spot(c, from);
    if (!to && !a) return c === "it" ? {t: "How far is what? Name a place, like “how far is Capri from Hamlet?”"} : null;
    if (!to || a && !from) return noSuch(!to ? c : a);
    if (from) return drive(from, to);
    if (to.ref) mem.place = to; mem.ask = p => drive(p, to);
    return {t: `Where are you starting from? ${b(to.name)} is ${to.area ? "outlined" : districtOf(to) === to.name ? "pinned" : `in ${b(districtOf(to))}, pinned`}. Name a place, like “from ${to.name === "Hamlet" ? "Capri" : "Hamlet"}”.`, d: {title: to.name, refs: to.ref ? [to.ref] : [], highlight: borders(to.area ? [to.area] : [])}};
  },
  progress(P) {
    const s = P.s, full = /\b(100|hundred|completion|platinum)\b|\b(finish|finishing|complete|completing|beat|beating) the game\b/.test(s), left = /\b(left|remaining|missing|unfound|to go|still need)\b|\bnot (found|done|got|get|collected|finished|robbed|visited|been to|shot|picked up|ticked)\b|\b(the|my) (last|rest of the|rest of my|other) (?!one)/.test(s), mine = /\bmy progress\b|\bhow (far|close) am i\b|\bhow far (along|through)\b|\bhow am i (doing|going)\b/.test(s), got = /\b(have i|i have|did i) (found|got|done|collected|find|finished)\b/.test(s), need = /\bhow many\b.*\b(do i|i) need\b/.test(s);
    if (!(full || left || mine || got || need) || !CK.lines.length) return null;
    if (/\b(reward|get for|give|gives|unlock|unlocks|happens)\b/.test(s)) { const r = MS?.sets.find(x => /100%/.test(x.reward || "")); if (r) return {t: `Reaching 100% earns the ${r.reward.replace(/ at 100%/, "")}. I don't know of any other reward for it.`}; }
    const line = lineFor(P);
    if (line && !P.areas.length) return lineSays(line, P);
    if (P.areas.length || P.cats.length) {
      const all = uniq(within(P.cats.length ? P.cats.flatMap(itemsOf) : D.locations.filter(l => HOST.counts(l.cat)), P.areas)), rest = unfound(all), by = {}; rest.forEach(l => by[l.cat] = (by[l.cat] || 0) + 1); Object.assign(mem, {cats: P.cats, areas: P.areas, list: rest, at: 0});
      if (got) return {t: `You've found ${b(num(all.length - rest.length))} of the ${num(all.length)} ${P.cats.length === 1 ? unit(P.cats[0], all.length) : "things"}${inArea(P.areas)}.${rest.length ? " The rest are pinned." : ""}`, d: {title: "left" + (P.areas.length ? " in " + and(P.areas) : ""), refs: rest.map(l => l.ref), highlight: borders(P.areas)}};
      if (!rest.length) return {t: all.length ? `Nothing left${inArea(P.areas)}: you've found all ${num(all.length)}.` : `There's nothing to collect${inArea(P.areas)}.`};
      return {t: `${b(`${num(rest.length)} ${P.cats.length === 1 ? unit(P.cats[0], rest.length) : rest.length === 1 ? "thing" : "things"}`)} left${inArea(P.areas)}, all pinned (${num(all.length - rest.length)} of ${num(all.length)} found).${P.cats.length === 1 ? "" : ` That's ${Object.entries(by).sort((x, y) => y[1] - x[1]).slice(0, 6).map(([k, n]) => `${num(n)} ${unit(k, n)}`).join(", ")}${Object.keys(by).length > 6 ? " and more" : ""}.`}`, d: {title: "left" + (P.areas.length ? " in " + and(P.areas) : ""), refs: rest.map(l => l.ref), highlight: borders(P.areas)}};
    }
    if (got || /\bfound\b/.test(s) && !left && !full) { const ls = [...HOST.FOUND].map(r => LOC.get(r)).filter(Boolean), by = {}, ms = [...HOST.FOUND].filter(r => r.startsWith("m:")).length, cs = [...HOST.FOUND].filter(r => r.startsWith("c:")).length; ls.forEach(l => by[l.cat] = (by[l.cat] || 0) + 1);
      return {t: ls.length + ms + cs ? `You've ticked off ${and([ls.length && b(`${num(ls.length)} ${ls.length === 1 ? "place" : "places"}`), ms && b(`${ms} ${ms === 1 ? "missable" : "missables"}`), cs && b(`${cs} ${cs === 1 ? "mission or challenge" : "missions and challenges"}`)].filter(Boolean))}.${ls.length ? ` That's ${Object.entries(by).sort((x, y) => y[1] - x[1]).slice(0, 6).map(([k, n]) => `${num(n)} ${unit(k, n)}`).join(", ")}, all pinned.` : ""} You're at about ${HOST.official().percent.toFixed(1)}% of the game's own list.` : "You haven't ticked anything off yet. Open a place and tap Found, or use the 100% tab.", d: ls.length ? {title: "found", refs: ls.map(l => l.ref)} : null}; }
    const o = HOST.official(), todo = o.lines.filter(l => l.value < l.target), frac = l => l.value / l.target, cats = [...new Set(todo.flatMap(l => l.map || []))], show = todo.sort((x, y) => frac(y) - frac(x)).slice(0, 6);
    return {t: `You're at about ${b(`${o.percent.toFixed(o.percent && o.percent < 10 ? 1 : 0)}%`)} of the game's own list: ${o.done} of ${o.lines.length} requirements done.${todo.length ? ` Still to do:\n${show.map(l => `- ${b(l.name)}: ${fmtLine(l, l.value)} of ${fmtLine(l, l.target)}`).join("\n")}${todo.length > 6 ? `\n…and ${todo.length - 6} more in the 100% tab, where you can type in your numbers.` : ""}` : " That's everything."}`, d: {title: "left for 100%", refs: unfound(cats.flatMap(itemsOf)).map(l => l.ref)}};
  },
  totals(P) { // things we can count that aren't on the map
    const s = P.s, ch = +(s.match(/\bchapter (\d+)\b/)?.[1] || 0), L = id => CK.lists.find(x => x.id === id), size = l => l.groups.reduce((n, g) => n + g.items.length, 0); if (!/\bhow many\b|\bnumber of\b|\btotal\b|\b(list|show|all|what are)\b.*\b(missions|trophies|achievements|challenges|chapters)\b|^(side |story |main )?(missions|trophies|achievements|challenges|chapters)( list)?$|\bwhat missions\b/.test(s) || !CK.lists.length) return null;
    const story = L("story"), side = L("side");
    if (/\bchapters\b/.test(s)) return {t: `The story has ${b(`${story.groups.length} chapters`)}: ${story.groups.map(g => `${g.items.length} missions in ${g.name}`).join(", ")}.`};
    if (/\bmissions?\b/.test(s)) { if (ch) { const g = story.groups.find(x => x.name === "Chapter " + ch); return {t: g ? `${b(`${g.items.length} story missions`)} in ${g.name}. The 100% tab lists them (names may spoil the story).` : `The story has ${story.groups.length} chapters, so there's no Chapter ${ch}.`}; }
      return {t: /\bside\b/.test(s) ? `${b(`${size(side)} side missions`)}. The 100% tab lists them.` : `${b(`${size(story)} story missions`)} in ${story.groups.length} chapters, plus ${b(`${size(side)} side missions`)}. The 100% tab lists them all.`}; }
    if (/\b(trophies|trophy|achievements?)\b/.test(s)) return {t: `${b(`${size(L("trophies"))} trophies`)}. The 100% tab lists them.`};
    if (/\bchallenges?\b/.test(s)) { const l = CK.lines.find(x => x.id === "challenges"); return {t: `${b(`${size(L("challenges"))} challenges`)}: ${and(L("challenges").groups.map(g => `${g.items.length} ${g.name.toLowerCase()}`))}. You need ${l.target} for 100%.`}; }
    if (/\b(districts?|areas?|regions?)\b/.test(s) && P.areas.length && !P.cats.length) { const ds = borders([P.areas[0]]); return {t: `${b(P.areas[0])} has ${b(`${ds.length} ${ds.length === 1 ? "district" : "districts"}`)}: ${and(ds)}.`, d: {title: P.areas[0], highlight: ds}}; }
    if (/\b(districts?|areas?|regions?)\b/.test(s) && !P.cats.length) return {t: `${b(`${D.sections.length} districts`)} in ${new Set(D.sections.map(x => x.county).filter(Boolean)).size} counties, including the open sea.`};
    if (/\b(places|pins|locations|things)\b/.test(s) && !P.cats.length && !P.areas.length && !P.rest.length) return {t: `${b(`${num(LOC.size)} places`)}: ${num(D.locations.length)} in ${D.categories.length} categories, plus ${num(D.landmarks.length)} landmarks.`};
    const l = lineFor({...P, cats: []}), sum = l && (l.total || NOTSAME.has(l.id) && l.target); if (!sum || P.areas.length || ["pool", "golf", "kenton"].includes(l.id)) return null;
    const c = P.cats.length === 1 && itemsOf(P.cats[0]).length ? counted(P.cats, [], "") : null; // "weapon pickups": the checklist's number and the map's
    return {t: `${b(l.name)}: ${l.total ? `${fmtLine(l, l.total)} in the game, and you need ${fmtLine(l, l.target)} for 100%` : `you need ${fmtLine(l, l.target)} for 100%`}.${l.note ? " " + l.note : ""}${c ? ` The map has ${b(`${num(c.d.refs.length)} ${unit(P.cats[0], c.d.refs.length)}`)}, all pinned.` : ""}`, d: c?.d};
  },
  most(P) {
    if (/\bpays?\b/.test(P.s) || !/\bmost\b(?! (expensive|valuable|money|dangerous))|\bbest (place|area|spot|district|town|part)\b|\bhighest (number|count|amount|density)\b/.test(P.s) || P.cats.length !== 1 || P.areas.length) return null;
    const all = itemsOf(P.cats[0]), by = {}; all.forEach(l => l.district && (by[l.district] = (by[l.district] || 0) + 1)); const top = Object.entries(by).sort((x, y) => y[1] - x[1]); Object.assign(mem, {cats: P.cats, areas: [], list: all, at: 0});
    return {t: `${b(top[0][0])} has the most ${unit(P.cats[0])}: ${top[0][1]}.${top.length > 1 ? ` Then ${and(top.slice(1, 6).map(([d, n]) => `${d} (${n})`))}.` : ""}`, d: {title: unit(P.cats[0]), refs: all.map(l => l.ref)}};
  },
  topic(P) {
    if (P.missions[0]?.list.id === "trophies") return null; // we know how to earn some
    const hit = TOPICS.find(([re]) => re.test(P.s)), how = HOWTO.test(P.s) && !/^how (do|can) i (get|find|go) (to|a|an|the|some)\b/.test(P.s), who = /^(who|why)\b/.test(P.s) && !P.cats.some(c => c.startsWith("fence")); if (!hit && !how && !who) return null;
    const no = hit ? `I don't know about ${hit[1]}.` : who ? "I don't know about characters or the story: I only know places, distances and what you can miss." : "I don't have how-to guides or walkthroughs.";
    if (hit?.[2] || who || P.missions.length && !P.cats.length) { const m = how && WAYS.mission({...P, cats: [], places: [], areas: []}); if (m) return {t: `${no} ${m.t}`}; return {t: `${no} ${TRY}`}; }
    const r = P.cats.length ? counted(P.cats, P.areas, "") : P.places.length && !hit?.[0].exec(P.s)[0].includes(P.places[0].name) ? about(P.places[0].items, P.places[0].name) : P.rest.length && inNames(P.rest)?.sure ? byWords(P.rest) : null;
    return r ? {t: `${no} Here's where to go, though: ${r.t}`, d: r.d} : {t: `${no} ${TRY}`};
  },
  async near(P) {
    const s = P.s, near = /\b(nearest|closest|near|nearby|close to|around|next to)\b/.test(s) || (P.cats.length && P.places.length && /\b(by|at|outside|behind|beside|from)\b/.test(s)); if (!near) return null;
    const it = /\b(it|there|here|me|that)\b/.test(s), mineAt = /\b(here|me)\b/.test(s) ? mem.me : it ? spot("it") : null, many = !/\b(nearest|closest)\b/.test(s);
    if (/^(?:which|what|where)(?: one)?(?: is| are)?(?: the)? (?:nearest|closest)(?: one)?$|^(?:nearest|closest)(?: one)?$/.test(s) && mem.list.length > 1) { if (mem.me) return closest(mem.list, "one", mem.me); const l = mem.list; mem.ask = c => closest(l, "one", c); return {t: `Closest to where? ${PLACE}`}; }
    const one = mem.list.length > 1 && s.match(/^(?:(?:which|what) (?:one )?is )?(?:the )?(?:nearest|closest)(?: one)? (?:to|from) (.+)$/), at = one && spot(one[1]); if (at) return mem.cats.length === 1 ? closest(itemsOf(mem.cats[0]), unit(mem.cats[0], 1), at) : closest(mem.list, "one", at); // "closest one to the airport"
    const two = s.match(/^(?:.*\b(?:nearest|closest) )(.+?) (?:to|from|near|around) (.+)$/) || s.match(/^(.*?\S) (?:nearest to|closest to|near to|near|nearby|close to|next to|around|beside|outside|behind|by) (.+)$/), L = two && parse(two[1]), to = two && !it && (L.cats.length || L.places.length) && spot(two[2]);
    const pair = to && pairOf(L); if (pair) Object.assign(L, {cats: [pair[1].t], said: [pair[1]]});
    if (to) { P = {...P, cats: L.cats, places: L.places, areas: []}; mem.cats = L.cats; if (L.cats.length > 1 && !many) { const rows = L.cats.map(t => [t, uniq(itemsOf(t)).sort((x, y) => crow(x, to) - crow(y, to))[0]]).filter(r => r[1]); Object.assign(mem, {list: rows.map(r => r[1]), at: 0, place: rows[0][1]}); return {t: `Nearest to ${b(to.name)}: ${and(rows.map(([t, l]) => `${b(l.name)} (${unit(t, 1)}, ${km(crow(l, to))})`))}.`, d: {title: "nearest to " + to.name, refs: rows.map(r => r[1].ref)}}; }
      const sort = pair ? pair[0].w : L.cats.length === 1 && sortOf(L), all = L.cats.length ? L.cats.flatMap(itemsOf) : L.places[0].items, some = sort ? all.filter(l => saidOf(l).includes(` ${keyOf(sort)} `)) : [], own = sort && !some.length && inNames([sort, ...L.said[0].w.split(" ")])?.hits, label = L.cats.length ? and(L.cats.map(t => unit(t, 1))) : L.places[0].name; // "surf shop near Capri"
      const r = await closest(some.length ? some : own || all, some.length || own ? `${sort} ${label}` : label, to, many); return sort && !some.length && !own ? {...r, t: `No ${label} here mentions “${sort}”. ${r.t}`} : r; }
    const K = two && !it && L.cats.length === 1 && !L.areas.length && parse(two[2]); if (K && K.cats.length === 1 && !K.areas.length && !K.places.length && !K.rest.length) { // "parking near the casino": the closest pairs
      const at = itemsOf(K.cats[0]), rows = uniq(itemsOf(L.cats[0])).map(l => at.reduce((o, c) => { const m = crow(l, c); return l.ref !== c.ref && m < o.m ? {l, c, m} : o; }, {l, m: 1 / 0})).filter(r => r.c && r.m < 1000).sort((x, y) => x.m - y.m), top = rows.slice(0, 5);
      if (top.length) { Object.assign(mem, {cats: L.cats, areas: [], list: rows.map(r => r.l), at: 0, place: top[0].l}); return {t: `${b(`${num(rows.length)} ${unit(L.cats[0], rows.length)}`)} ${rows.length === 1 ? "is" : "are"} within 1 km of ${an(unit(K.cats[0], 1))}. Closest: ${and(top.map(r => `${b(r.l.name)} (${km(r.m)} from ${r.c.name})`))}.`, d: {title: `${unit(L.cats[0])} near ${unit(K.cats[0])}`, refs: rows.map(r => r.l.ref)}}; }
      return {t: `No ${unit(L.cats[0], 1)} is within 1 km of ${an(unit(K.cats[0], 1))}.`}; }
    let pool = null, label = "", base = null, places = P.places.slice();
    if (P.cats.length) { pool = P.cats.flatMap(itemsOf); label = and(P.cats.map(t => unit(t, 1))); } else if (places.length > 1 || places.length && P.areas.length) { const p = places.shift(); pool = p.items; label = p.name; }
    else if (/\b(nearest|closest)\b/.test(s) && places.length) { const p = places.shift(); pool = p.items; label = p.name; }
    else if (/\b(which|one)\b/.test(s) && P.areas.length && mem.list.length > 1) { pool = mem.list; label = "one"; }
    base = places.length ? places[0].items.slice().sort((x, y) => !!y.cat - !!x.cat)[0] : P.areas.length ? middle(P.areas.at(-1)) : mineAt;
    if (!pool && P.cats.length === 0 && !base && P.rest.length) { const r = inNames(P.rest); if (r?.sure && !P.lost) { pool = r.hits; label = P.rest.join(" "); } }
    if (!base && P.lost) return noSuch(P.lost);
    if (P.cats[0] === "transport:airport" && P.cats.length === 1 && !base && many) return around(spot("airport"));
    if (!pool && base && P.rest.length && !/^(what|anything|whats|show|things|is there anything)\b/.test(s)) { const r = inNames(P.rest); if (!r?.sure) return noSuch(P.rest.join(" ")); pool = r.hits; label = P.rest.join(" "); }
    if (!pool) return base ? around(base) : it || /^(what|anything|whats)/.test(s) ? (mem.ask = around, {t: `Around where? ${PLACE}`}) : null;
    if (P.cats[0]?.[0] === "#" && P.areas.length) return counted(P.cats, P.areas, s);
    base ||= mem.me; mem.cats = P.cats; mem.areas = [];
    if (base) return closest(pool, label, base, many);
    mem.ask = c => closest(pool, label, c); mem.list = uniq(pool);
    return {t: `Nearest to where? ${PLACE} All ${num(uniq(pool).length)} are pinned for now.`, d: {title: label, refs: uniq(pool).map(l => l.ref)}};
  },
  follow(P) { // "in Capri?", "and police stations?", "how many?", "next one"
    const s = P.s, to = P.trip && s.match(/^(?:and|what about|how about|and what about)(?: to)? (.+)$/), next = to && !P.cats.length && spot(to[1], P.trip.from); if (next) return drive(P.trip.from, next);
    const lead = /^(and|what about|how about|same|also|now|in|only|just|ok|or)\b/.test(s), bare = !P.places.length && !P.missions.length && !P.rest.length, i = /^(?:the )?(?:next|another|next one|another one|the next one|what else)$/.test(s) ? mem.at + 1 : ["first", "second", "third", "fourth", "fifth"].indexOf(s.match(/^(?:the |show me the )?(first|second|third|fourth|fifth)(?: one)?$/)?.[1]);
    if (i >= 0 && mem.list.length > 1) { const l = mem.list[i], list = mem.list; if (!l) return {t: "That was the last one."}; const r = about([l], l.name); if (mem.me) r.t += ` ${km(crow(l, mem.me)).replace(/^/, "It's ")} from ${b(mem.me.name)}.`; Object.assign(mem, {list, at: i}); return r; }
    if (/^(previous|the previous one|previous one|back|go back|last one|the one before)$/.test(s) && mem.list.length > 1) { const i = Math.max(0, mem.at - 1), list = mem.list, r = about([list[i]], list[i].name); Object.assign(mem, {list, at: i}); return r; }
    if (/^(where|what|show me|tell me about) (is )?(it|that|this)( place)?( again)?$/.test(s) && mem.place) { const {list, at} = mem, r = about([mem.place], mem.place.name); if (list.includes(mem.place)) Object.assign(mem, {list, at}); return r; }
    if (!bare || /\b(everything|anything)\b|\bwhat is (in|at)\b/.test(s)) return null;
    if (P.areas.length && !P.cats.length && mem.cats.length && (lead || /\b(how many|any|are there|show)\b/.test(s))) return counted(mem.cats, P.areas, s);
    if (P.from && P.cats.length && !P.areas.length && /^(and|what about|how about|also)\b/.test(s) && !/\b(how many|all)\b/.test(s)) return mem.cats = P.cats, closest(P.cats.flatMap(itemsOf), and(P.cats.map(t => unit(t, 1))), P.from);
    if (P.cats.length && !P.areas.length && mem.areas.length && /^(and|what about|how about|also|or)\b/.test(s)) return counted(P.cats, mem.areas, s);
    if (!P.cats.length && !P.areas.length && mem.cats.length && /^(and )?(how many|show (me )?(them|those|these|all)|show (them|those|all of them)|where are (they|those)|where|list them|pin them)\b/.test(s)) return counted(mem.cats, mem.areas, s);
  },
  mission(P) { // a mission, challenge or trophy isn't a place: say so instead of pinning lookalikes
    const m = P.missions.toSorted((x, y) => y.name.length - x.name.length)[0]; if (!m || P.cats.length || P.places.length || P.areas.length) return null;
    const story = m.list.id === "story", all = m.list.groups.flatMap(g => g.items), k = all.findIndex(i => i.ref === m.ref), next = /\b(after|next|follows)\b/.test(P.s) && all[k + 1], prev = /\bbefore\b/.test(P.s) && all[k - 1], one = {side: "a side mission", challenges: `a ${m.group.name.toLowerCase()} challenge`, trophies: "a trophy"}[m.list.id];
    const miss = (MS?.missables || []).filter(x => norm([x.name, x.available, x.deadline].join(" ")).includes(norm(m.name))), nr = MS?.noReturn.some(n => missionName(n) === m.name);
    return {t: `${b(m.name)} is ${story ? `mission ${m.n + 1} of ${m.group.items.length} in ${b(m.group.name)}` : one}${next ? `. Next is ${b(next.name)}` : prev ? `. Before it is ${b(prev.name)}` : ""}.${HOST.FOUND.has(m.ref) ? " You've ticked it off." : ""}${m.list.id === "trophies" || m.list.id === "challenges" ? (MS?.sets.filter(x => x.reward?.includes(m.name)).map(x => ` ${x.note}`)[0] || "") + " It isn't a place on the map." : " I don't know where it starts, so there's no pin."}${nr ? ` It's a point of no return: ask “what can I miss before ${m.name}?”` : miss.length ? ` You can miss ${and(miss.slice(0, 3).map(x => b(x.name)))} around it.` : ""}`};
  },
  kinds(P) {
    if (!P.cats.length) return null; const m = P.cats.length > 1 && P.cats.includes("vehicle") && P.s.match(/\b(\w+) (?:cars?|trucks?|vehicles?|bikes?|boats?)\b/), like = m && parse(m[1]).cats.length && within(itemsOf("vehicle"), P.areas).filter(l => ` ${keyOf(l.name + " " + (l.desc || ""))} `.includes(` ${stem(m[1])} `)); // "police car"
    if (like) return like.length ? {t: `${b(`${like.length} ${unit("vehicle", like.length)}`)}${inArea(P.areas)} ${like.length === 1 ? "mentions" : "mention"} “${m[1]}”: ${and(named(like.slice(0, 5)))}${like.length > 5 ? " and more" : ""}.`, d: {title: m[0], refs: like.map(l => l.ref)}} : {t: `None of the ${num(itemsOf("vehicle").length)} standout vehicles is a “${m[0]}”.`}; const own = P.cats.length === 1 && P.places.length ? P.places[0].items.filter(l => itemsOf(P.cats[0]).includes(l)) : []; if (own.length) return about(own, P.places[0].name);
    const [x, y] = pairOf(P) || []; if (x) { const all = uniq(within(itemsOf(y.t), P.areas)), f = all.filter(l => saidOf(l).includes(` ${keyOf(x.w)} `));
      if (!f.length && BROAD.includes(y.t)) return noSuch(`${x.w} ${y.w}`); if (!f.length) { const r = counted([y.t], P.areas, ""); return {...r, t: r.d && all.length ? `${r.t} None of them mentions “${x.w}”.` : r.t}; } Object.assign(mem, {cats: [y.t], areas: P.areas, list: f, at: 0, place: f[0]});
      return f.length === 1 ? about(f, f[0].name) : {t: `${b(`${num(f.length)} of the ${num(all.length)} ${unit(y.t)}`)}${inArea(P.areas)} mention “${x.w}”: ${and(named(f.slice(0, 5)))}${f.length > 5 ? " and more" : ""}.`, d: {title: `${x.w} ${unit(y.t)}`, refs: f.map(l => l.ref), highlight: borders(P.areas)}}; }
    const extra = P.rest.filter(w => !/^(\w{3,7}est|paying|expensive|valuable)$/.test(w)); if (extra.length && /\b(set|deck|medal|task)s?\b/.test(P.s) && P.cats.length === 1 && !P.areas.length) { const r = WAYS.totals({...P, s: "how many " + P.s}); if (r) return r; } if (extra.length) { const st = extra.map(stem), all = uniq(within(P.cats.flatMap(itemsOf), P.areas)), f = all.filter(l => { const h = ` ${keyOf(l.name + " " + (l.desc || ""))} `; return st.every(w => h.includes(` ${w} `)); });
      if (f.length && f.length < all.length) { Object.assign(mem, {cats: P.cats, areas: P.areas, list: f, at: 0, place: f[0]}); if (f.length === 1) return about(f, f[0].name); return {t: `${b(`${num(f.length)} of the ${num(all.length)} ${unit(P.cats[0])}`)}${inArea(P.areas)} mention “${P.rest.join(" ")}”: ${and(named(f.slice(0, 5)))}${f.length > 5 ? " and more" : ""}.`, d: {title: P.rest.join(" "), refs: f.map(l => l.ref), highlight: borders(P.areas)}}; }
      if (!f.length) { const r = inNames(P.s.split(" ").filter(w => !STOP.has(w) && !ART.has(w))); if (r) return byWords(P.s.split(" ").filter(w => !STOP.has(w) && !ART.has(w))); if (P.rest.includes("chapter")) { const r = counted(P.cats, P.areas, ""); return {...r, t: `I don't know which ${unit(P.cats[0])} belong to a chapter. ${r.t}`}; } if (P.lost && !P.areas.length && !P.places.length) return noSuch(P.lost); } } // "power station", "hospital in Narnia"
    const what = P.cats.length === 1 && !P.areas.length && /^(explain|what does|what (is|are) (?!there|the (nearest|closest))[^?]*?( for)?$)/.test(P.s) && !/\b(in|on|near|left|there)\b/.test(P.s) && CK.lines.find(l => l.map?.[0] === P.cats[0].split("~")[0]);
    if (what) { const c = counted(P.cats, [], ""); return {...c, t: `${c.t} The 100% checklist wants ${fmtLine(what, what.target)}${what.note ? `. ${clipText(what.note)}` : "."}`}; }
    const r = counted(P.cats, P.areas, P.s), rank = P.s.match(/\b(best|worst|easiest|hardest|biggest|largest|smallest|richest|safest|cheapest|fastest|coolest|rarest|strongest|hardest|toughest|highest paying|most expensive|most valuable|most money)\b/)?.[0], odd = P.rest.filter(w => w !== rank && !spelling().fine(w)), last = P.s.split(" ").at(-1), only = !odd.length && !P.areas.length && (sortOf(P) || P.said.length === 1 && P.rest.includes(last) && PLAIN.test(last) && P.s.endsWith(`${P.said[0].w} ${last}`) && last); // "phone booths"
    if (BROAD.includes(P.cats[0]) && P.cats.length === 1 && !rank && sortOf(P)) return noSuch(`${sortOf(P)} ${P.said[0].w}`); // 257 shops are no answer to "toy shop"
    if (rank && r.d) return {...r, t: `I can't rank them, so I don't know which is ${rank}. ${firstUp(r.t)}`}; return odd.length ? {...r, t: `${r.t} I didn't recognise “${odd.join(" ")}”.`} : only && r.d ? {...r, t: `${r.t} None of them mentions “${only}”.`} : r;
  },
  place(P) {
    if (!P.places.length) return null; const p = P.places.toSorted((x, y) => y.name.length - x.name.length)[0], pre = P.s.slice(0, P.s.indexOf(p.name)).trim().split(" "), own = [], post = P.s.slice(P.s.indexOf(p.name) + p.name.length).trim().split(" "); while (P.rest.includes(pre.at(-1))) own.unshift(pre.pop()); const end = P.rest.includes(post[0]) ? " " + post[0] : ""; // "dog park" isn't any park
    if ((own.length || end) && !P.areas.length) { const full = [...own, p.name].join(" ") + end, r = inNames(full.split(" ")), l = !r && about(p.items, p.name); return r ? about(r.hits, full) : {...l, t: `I can't find “${full}”, but ${l.t}`}; }
    const all = /[^s]s$/.test(p.name) ? [...p.items, ...inNames(p.name.split(" "))?.hits || []] : p.items, here = within(all, P.areas); if (!here.length && P.areas.length && !P.areas.every(a => all.some(l => crow(l, middle(a) || l) < 1500))) { const c = middle(P.areas[0]), l = c && all.slice().sort((x, y) => crow(x, c) - crow(y, c))[0]; if (l) return {t: `I don't have any “${p.name}”${inArea(P.areas)}. The closest is ${b(l.name)} in ${b(districtOf(l))}, ${km(crow(l, c))} away.`, d: {title: p.name, refs: [l.ref]}}; }
    return about(here.length ? here : all, p.name); // "the lighthouses" is every one
  },
  area(P) {
    if (!P.areas.length) return null;
    const left = P.rest.filter(w => !/^(county|counties|district|districts|state|stuff|cool|interesting|fun|info|information|about|there|live|main|big|whole|entire)$/.test(w));
    if (left.length) { const r = inNames([...left, ...norm(P.areas[0]).split(" ")]) || inNames(left), ls = r && within(r.hits, P.areas); if (ls?.length) return about(ls, left.join(" ")); return {t: `I can't find any “${left.join(" ")}”${inArea(P.areas)}.${r?.sure ? ` There ${r.hits.length === 1 ? "is one" : `are ${r.hits.length}`} elsewhere: ${and(named(r.hits.slice(0, 3)))}.` : ` ${TRY}`}`, d: r?.sure && {title: left.join(" "), refs: r.hits.map(l => l.ref)}}; }
    const a = P.areas[0], secs = D.sections.filter(x => borders([a]).includes(x.name)), all = within(D.locations, [a]), by = {}; all.forEach(l => by[l.cat] = (by[l.cat] || 0) + 1); Object.assign(mem, {areas: P.areas, list: all, at: 0});
    const whole = secs.length > 1, s0 = secs[0] || {}, up = [!whole && s0.municipality !== a && s0.municipality, s0.county !== a && s0.county].filter(Boolean), marks = D.landmarks.filter(l => inDistrict(l, a) && l.name.length > 3 && !/[?(]|^(tank|atm|bus stop|church|building)/i.test(l.name)).slice(0, 5).map(l => l.name);
    if (whole && /\b(districts?|areas?|parts?|neighbou?rhoods?)\b/.test(P.s)) return {t: `${b(a)} has ${b(`${secs.length} districts`)}: ${and(secs.map(x => x.name))}.`, d: {title: a, highlight: borders([a])}};
    return {t: `${b(a)} is ${whole ? `${secs.length} districts` : "a district"}${up.length ? ` in ${up.join(", ")}` : ""}, with ${b(`${num(all.length)} places`)}${all.length ? `: ${Object.entries(by).sort((x, y) => y[1] - x[1]).slice(0, 5).map(([k, n]) => `${num(n)} ${unit(k, n)}`).join(", ")} and more` : ""}.${marks.length ? ` Landmarks: ${marks.join(", ")}.` : ""}`, d: {title: a, highlight: borders([a]), refs: all.map(l => l.ref)}};
  },
  idea({s}) { // no particular question: suggest something they haven't found
    if (!/^(what (should|can|do|could) i do|i am bored|bored|any (ideas|suggestions)|surprise me|random|what (is )?next|give me something to do|something (cool|fun|random))\b|\bsomething (cool|fun|weird|interesting|random)\b/.test(s)) return null;
    const pool = unfound([...itemsOf("easteregg"), ...itemsOf("waink"), ...itemsOf("basejump")]).filter(l => l.desc), l = pool[mem.turn++ * 37 % pool.length]; if (!l) return null; const r = about([l], l.name); return {t: `How about this? ${r.t} Ask again for another, or “what's left in ${l.district || "Hamlet"}?”`, d: r.d};
  },
  words(P) { if (!P.rest.length) return null; const r = byWords(P.rest), p = ` ${P.rest.map(stem).join(" ")} `; if (r) return r;
    const ls = p.length > 5 ? D.locations.filter(l => l.desc && ` ${l.dw ??= keyOf(l.desc)} `.includes(p)) : []; if (!ls.length) return null; Object.assign(mem, {list: ls, at: 0, place: ls[0]});
    return {t: `Nothing on the map is called “${P.rest.join(" ")}”, but ${ls.length === 1 ? "one description mentions" : `${num(ls.length)} descriptions mention`} it: ${and(named(ls.slice(0, 5)))}${ls.length > 5 ? " and more" : ""}.`, d: {title: P.rest.join(" "), refs: ls.map(l => l.ref)}}; }
};
const OPENS = "(?:where|how|what|which|is there|are there|nearest|closest|show|find|can i|do i|when)\\b";
export async function quick(q) {
  const parts = q.split(new RegExp(`(?:[?!.;]+\\s*|,?\\s+)(?:and\\s+|also\\s+|then\\s+|plus\\s+)?(?=${OPENS})`, "i")), asks = []; // two questions in one: "how far is X and where is Y"
  for (const p of parts) { const joined = q.slice(0, q.indexOf(p)).match(/(?:[?!.;]|\b(?:and|also|then|plus))\s*$/i); if (asks.length && !joined) asks[asks.length - 1] += " " + p; else asks.push(p); }
  if (asks.length === 1) { const [, x, y] = tidy(q).match(/^(.+?) (?:and|or) (.+)$/) || [], a = x && parse(x), c = y && parse(y), kind = P => P.cats.length && !P.rest.length, name = P => !P.cats.length && !P.areas.length && !P.places.length && P.rest.length && P.rest.length < 3 && inNames(P.rest)?.sure; // "gators and flamingos"
    if (a && c && (kind(a) && name(c) || name(a) && kind(c))) asks.splice(0, 1, x, y); }
  const out = []; let way = null;
  for (const p of asks.slice(0, 3)) { const s = tidy(p); if (out.length && /^how many( (are|is) there)?$/.test(s)) continue; // the answer already says how many
    const P = parse(s); let r = null; const ask = mem.ask; P.trip = mem.trip; mem.last = P.trip?.to; P.from = mem.from; mem.trip = mem.from = null; for (const w in WAYS) if (r = await WAYS[w](P)) { way = w; break; }
    if (mem.ask === ask) mem.ask = null;
    out.push(r || noSuch(P.rest.join(" ") || p.trim())); }
  const YES = /^(is there|are there|any|does \S+( \S+)? have|do you have)\b/;
  if (out.length === 1 && YES.test(tidy(q)) && out[0].d?.refs?.length && !/^(No|There are no|Nothing|I |Nearest|The nearest)/.test(out[0].t) && !/\b(nearest|closest)\b/i.test(q)) out[0].t = "Yes: " + out[0].t;
  const ds = out.map(r => r.d).filter(Boolean), all = k => ds.flatMap(d => d[k] || []);
  return {t: out.map(r => firstUp(r.t)).join("\n"), way: out.length < 2 ? way : null, d: ds.length < 2 ? ds[0] || null : {title: ds.map(d => d.title).join(" + "), refs: all("refs"), highlight: all("highlight"), path: ds.find(d => d.path)?.path, trip: ds.find(d => d.trip)?.trip}};
}
