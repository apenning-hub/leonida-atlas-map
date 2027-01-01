// The fun: Cal Hampton, the six postcards, the palms at the start and the banner for a finished list. app.js loads this only when fanart/ is there (Rockstar's art: see its README).
// Everything Cal says is written here and shown in a box of its own with his name on it, so a joke never gets into an answer and nobody takes one for a fact.
const LINES = {
  hello: ["Scanner’s on, beer’s cold. What are we looking for?", "Cal’s Charts and Navigation. Cash only, no names.", "I marked up the whole island, man. Took me three weeks and a lot of snacks.", "Coast Guard’s quiet today. Too quiet. Anyway, where to?", "Ask me anything. Except where I was Tuesday."],
  poke: ["I’ve been on the scanner since four. They’ve said “copy” eleven times. Eleven, man.", "If this map’s so accurate, who drew it? And from how high up?", "I called a psychic hotline and they put me on hold. How’d they not know?", "My phone said it’d rain, and then it rained. That’s surveillance.", "I’d come with you, but I’ve got a fish on and a beer open. Priorities.", "Nobody’s ever seen a baby pigeon. Draw your own conclusions.", "You ever been followed by the same cloud?", "Every flamingo on this island’s standing on one leg. Who told them to?", "I’m not paranoid. I’m early."],
  complete: ["That’s all of them. ALL of them! I’m telling everybody. I’m telling nobody.", "You cleaned it out, man. There’s none left. I checked under the couch.", "That’s a full cooler, my friend. Get back here, I’m grilling.", "Every last one! They’re gonna write songs. Short ones."],
  any: ["You didn’t hear it from me.", "That’s straight off the scanner, man.", "Anyway, that’s what they’ll admit to.", "I’d go early, before the helicopters.", "Trust me. Or don’t. That’s actually smarter.", "Tell nobody. Tell Brian. No, tell nobody.", "I’ve got a whole folder on that, if you want it."],
};
const ASIDES = [ // after an answer, something to suit what was asked
  [/\b(guns?|ammu|weapons?|rifles?|pistols?|shotguns?)\b/, ["Pay cash. They’ve got a list, man.", "And wear a hat. Two hats.", "I only bring a fishing knife, and look how relaxed I am."]],
  [/\b(boats?|jet skis?|marinas?|docks?|fish|fishing|sharks?|dive|underwater)\b/, ["Now you’re talking my language. Take sunscreen.", "Watch for the Coast Guard. I’ll be listening to them listening to you.", "Bring back something we can grill."]],
  [/\b(cars?|vehicles?|bikes?|trucks?|fast)\b/, ["If it’s got a tracker, we never spoke.", "Boats are better. But sure, wheels, fine.", "Just don’t park it at my sister’s."]],
  [/\b(police|cops?|sheriff|wanted|stars?)\b/, ["I’ve got the scanner on. Keep your head down.", "They can’t arrest you in a canoe. Look it up."]],
  [/\b(food|bars?|beer|eat|restaurants?|drinks?|liquor)\b/, ["Get me a six-pack while you’re there. I’ll owe you. I already owe you.", "Don’t drink the tap water there. I’ve seen the paperwork."]],
  [/\b(clothes|clothing|shops?|buy|stores?)\b/, ["You want a shirt with flowers on it. Trust me.", "Keep the receipt. Then burn the receipt."]],
  [/\b(animals?|gators?|alligators?|birds?|wildlife|hunt|hunting)\b/, ["Don’t look it in the eye. Or do. I forget which.", "It’s more scared of you than… no, it isn’t."]],
  [/\b(jason|lucia|safehouses?|house|home)\b/, ["Door’s open. The door’s always open. I should fix that door.", "I moved the coffee table again. You’ll hate it."]],
  [/\b(gellhorn|keys|key lento|vice|hamlet|ambrosia)\b/, ["Nice spot. Weird lights at night, but nice spot.", "Take the back road. The front road has cameras."]],
];
const TILT = [-4, 3, -2, 3.5, -3, 2.5];

export function start({art, store, cards, mapReady, pictures, palms, go, room}) {
  if (!document.querySelector("#calset")) return null; // an update landed while an older page was opening: its next load has Cal
  const $ = s => document.querySelector(s), still = () => matchMedia("(prefers-reduced-motion: reduce)").matches;
  const el = html => { const t = document.createElement("template"); t.innerHTML = html.trim(); return t.content.firstChild; };
  const decks = new Map(); // shuffled, and nothing said twice until all of it has been said
  const next = (key, all = LINES[key]) => { if (!decks.get(key)?.length) decks.set(key, [...all].sort(() => Math.random() - .5)); return decks.get(key).pop(); };
  let on = store.get("cal") !== "off", asked = 0;
  const brief = (node, ms) => { // something over the map that never takes a tap: gone when it's over, or at the next tap or key
    const end = () => { node.remove(); clearTimeout(t); for (const k of ["pointerdown", "keydown", "wheel"]) removeEventListener(k, end, true); }, t = setTimeout(end, ms);
    for (const k of ["pointerdown", "keydown", "wheel"]) addEventListener(k, end, {capture: true, passive: true}); return end; };
  const ready = url => { const i = new Image(); i.src = url; return i.decode(); }, load = (...names) => Promise.all(names.map(n => ready(`${art}art/${n}.webp`)));

  /* Cal at the top of the empty chat; a tap gets another theory out of him */
  const card = el(`<button type="button" class="calcard"><span class="calsay"><b>Cal Hampton</b><span class="calline" aria-live="polite"></span><small>Only joking. Tap for more.</small></span><img data-src="${art}art/cal.webp" alt="" width="1000" height="915"></button>`), line = card.querySelector(".calline");
  line.textContent = next("hello"); card.onclick = () => { line.textContent = next("poke"); card.classList.remove("poked"); void card.offsetWidth; card.classList.add("poked"); };
  /* six postcards, tossed on the table below the suggestions, which stay within reach on a phone */
  const post = el(`<div class="postcards" role="group" aria-label="Postcards: go to an area">${cards.map((c, i) => `<button type="button" aria-label="Go to ${c.name}" style="--tilt:${TILT[i % 6]}deg;--n:${i}"><img data-src="${art}art/post-${c.id}.webp" alt="" width="1000" height="666"></button>`).join("")}</div>`);
  [...post.children].forEach((b, i) => b.onclick = () => { go(cards[i]); toss(cards[i]); });
  const clear = () => { const P = $("#panel").getBoundingClientRect(); return P.top < innerHeight / 2 && P.height > innerHeight * .8 && P.left < 20 && P.width < innerWidth * .6 ? P.right + "px" : 0; }; // where the map begins when the panel stands beside it
  function toss(c) { // the one you picked flips up over the map, which is already on its way
    if (still()) return; const t = el(`<div class="toss" aria-hidden="true"><img src="${art}art/post-${c.id}.webp" alt=""></div>`); t.style.left = clear(); $(".app").append(t); setTimeout(() => brief(t, 1500)); }
  $("#chips")?.previousElementSibling.before(card); $("#chips")?.after(post); // no suggestions: a question was asked before this was here
  pictures.then(() => { for (const n of [card, post]) for (const i of n.querySelectorAll("img")) ready(i.dataset.src).then(() => i.src = i.dataset.src, () => {}); }); // hidden until they are here (style.css)

  /* after an answer, now and then: the first one, then every third */
  function aside(q, log) {
    if (!on || asked++ % 3) return; const hit = ASIDES.find(([re]) => re.test(q.toLowerCase()));
    const d = el(`<div class="msg cal" role="note" aria-label="Cal, joking"><img src="${art}art/calhead.webp" alt="" width="40" height="40"><p><small>Cal, joking</small><span></span></p></div>`);
    d.querySelector("span").textContent = hit ? next(String(hit[0]), hit[1]) : next("any"); log.append(d);
  }

  /* big moments: Cal puts in on his boat from the edge of the screen, says it and backs out again */
  let boat = null;
  function sail(text) {
    boat?.remove(); const up = room(), b = boat = el(`<button type="button" class="calboat${up === null ? " over" : ""}" aria-label="Send Cal away" style="bottom:${up === null ? 0 : Math.max(0, up - 16)}px"><span class="calbubble" role="status"></span><img src="${art}art/cal.webp" alt="" width="1000" height="915"></button>`);
    b.firstChild.textContent = text; const away = () => { b.classList.add("off"); setTimeout(() => b.remove(), still() ? 0 : 900); }; b.onclick = away;
    $(".app").append(b); setTimeout(away, 3800 + text.length * 55);
  }
  function passed(title, what, kind) {
    if (!on) return; const say = () => on && sail(next("complete")); if (still()) return say();
    const who = kind === "vehicle" ? "wheels" : "couple";
    load(who).catch(() => {}).then(() => { if (!on) return; const b = el(`<div class="passed" role="status"><img src="${art}art/${who}.webp" alt=""><p><b></b><span></span></p></div>`);
      b.querySelector("b").textContent = title; b.querySelector("span").textContent = what; const up = room(); b.style.bottom = (up || 0) + "px"; b.style.left = clear(); $(".app").append(b); setTimeout(() => brief(b, 3200), 400); setTimeout(say, 2600); }); // the tap that ticked the last one doesn't end it
  }

  /* palms that part as the map opens: once a visit, only if their pictures are on this device already, and the map works under them all the while */
  async function part() {
    try { if (!on || !palms || still() || document.hidden || sessionStorage.palms) return; sessionStorage.palms = 1; } catch { return; }
    const pics = load("palms1", "palms2").then(() => true, () => false); await mapReady;
    if (!await Promise.race([pics, new Promise(r => setTimeout(r, 500, false))])) return;
    const p = el(`<div class="palms" aria-hidden="true"><img src="${art}art/palms1.webp" alt=""><img src="${art}art/palms2.webp" alt=""></div>`); $("#map").after(p); brief(p, 1700);
  }

  const box = $("#calToggle"), show = () => { card.hidden = !on; if (!on) { boat?.remove(); document.querySelectorAll(".msg.cal,.palms,.passed").forEach(n => n.remove()); } };
  $("#calset").hidden = $("#artcredit").hidden = false; box.checked = on; show(); part();
  box.onchange = () => { on = box.checked; store.set("cal", on ? null : "off"); show(); };
  return {aside, passed, sail};
}
