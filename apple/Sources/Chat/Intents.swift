import Foundation

/// What the app can do without any language model: distances, drive times, what's closest, missables, your progress, and doing things in the app.
@MainActor
struct Intents {
    struct Reply {
        var text: String
        var trip: Trip?
        var chips: [String] = []
    }
    let atlas: AtlasModel, data: AtlasData
    unowned let chat: ChatModel

    private func match(_ pattern: String, _ s: String) -> [String]? {
        guard let r = try? NSRegularExpression(pattern: pattern), let m = r.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)) else { return nil }
        return (0..<m.numberOfRanges).map { Range(m.range(at: $0), in: s).map { String(s[$0]).trimmingCharacters(in: .whitespaces) } ?? "" }
    }

    func reply(to message: String) -> Reply? {
        var s = TextUtil.tokens(message).joined(separator: " ")
        for p in ["hey ", "yo ", "can you ", "could you ", "please ", "so ", "and then "] where s.hasPrefix(p) && s.count > p.count + 2 { s = String(s.dropFirst(p.count)) }
        for p in [" please", " man", " bro", " mate", " thanks"] where s.hasSuffix(p) { s = String(s.dropLast(p.count)) }
        for p in ["place to get a ", "place to get an ", "place to get ", "place to buy a ", "place to buy ", "somewhere to get ", "place to find "] { s = s.replacingOccurrences(of: p, with: "") }
        // the first that understands it answers (one long ?? chain takes the compiler too long)
        let ways: [(String) -> Reply?] = [small, action, place, missable, travel, closest, around, progress, follow]
        for way in ways { if let r = way(s) { return r } }
        return nil
    }

    // MARK: places

    private var here: Spot? { atlas.me.map { Spot("your pin", $0) } }

    /// Whatever someone means by a few words: a place, a district, "it", "the nearest gas station".
    func spot(_ phrase: String, near: CGPoint? = nil) -> Spot? {
        var n = phrase
        for _ in 0..<2 { for p in ["the ", "a ", "an ", "my ", "this ", "nearest ", "closest "] where n.hasPrefix(p) && n != "my pin" { n = String(n.dropFirst(p.count)) } }
        for e in [" from here", " from me", " by car", " away", " right now", " on the map", " from my pin"] where n.hasSuffix(e) { n = String(n.dropLast(e.count)) }
        if n.isEmpty { return nil }
        if ["me", "here", "pin", "my pin", "where i am", "location", "position"].contains(n) { return here }
        if ["it", "that", "there", "that one", "one", "that place", "place"].contains(n) { return atlas.selected.map { Spot($0) } ?? chat.focus }
        let nth = ["first one": 0, "second one": 1, "third one": 2, "fourth one": 3, "last one": max(0, chat.options.count - 1)]
        if let k = nth[n], chat.options.indices.contains(k) { return Spot(chat.options[k]) }
        let o = near ?? atlas.me ?? atlas.mapCentre()
        func close(_ all: [MapItem]) -> Spot? { all.min { hypot($0.x - o.x, $0.y - o.y) < hypot($1.x - o.x, $1.y - o.y) }.map { Spot($0) } }
        func trim(_ t: String) -> String { TextUtil.tokens(t).joined(separator: " ") }
        if let d = data.districtNames.first(where: { trim($0) == n }) {
            let rings = data.sections.filter { $0.name == d || $0.municipality == d }.map { $0.points.compactMap { $0.count > 1 ? CGPoint(x: $0[0], y: $0[1]) : nil } }
            let all = rings.flatMap { $0 }
            if !all.isEmpty { return Spot(d, CGPoint(x: all.reduce(0) { $0 + $1.x } / Double(all.count), y: all.reduce(0) { $0 + $1.y } / Double(all.count))) }
        }
        if n == "airport", let d = data.districtNames.first(where: { $0.contains("International Airport") }) { return spot(trim(d), near: near) }
        if n == "jasons safehouse" || n == "jasons place", let h = data.items.first(where: { $0.name == "Jason's House" }) { return Spot(h) }
        let found = data.detectCategory(in: n), cats = Set(found.map(\.slug))
        // only if that's all they said: "Jason's safehouse" isn't just any safehouse
        let known = Set(found.flatMap { TextUtil.contentTokens($0.name + " " + $0.slug.replacingOccurrences(of: ":", with: " ")) } + TextUtil.contentTokens(data.detectDistrict(in: n) ?? "") + ["gun", "ammo", "cop", "shop", "store", "good", "some", "closest", "nearest"])
        if !cats.isEmpty, Set(TextUtil.contentTokens(n)).isSubset(of: known) { return close(data.items(inCategories: cats, district: data.detectDistrict(in: n))) }
        let exact = data.items.filter { trim($0.name) == n }
        if let s = close(exact) { return s }
        if !TextUtil.contentTokens(n).isEmpty, n.count > 3 {
            let within = data.items.filter { (" " + trim($0.name) + " ").contains(" " + n + " ") }
            if let short = within.map(\.name.count).min(), within.count < 80 { return close(within.filter { $0.name.count <= short + 8 }) }
        }
        let words = TextUtil.contentTokens(n)
        guard !words.isEmpty else { return nil }
        return close(Array(data.named(words).prefix(200)))
    }

    private func place(_ s: String) -> Reply? {
        guard let m = match("^(?:im|i am|we are|were|put me|start me|drop me) (?:at|in|by|near|on|outside) (.+)$", s) else { return nil }
        if m[1].contains("middle of") { atlas.me = atlas.mapCentre() }
        else if let p = spot(m[1]) { atlas.me = p.p; atlas.mapCommand = MapCommand(kind: .point(p.p)); if atlas.layer.items.isEmpty { atlas.selected = nil } }
        else { return Reply(text: "I can’t find “\(m[1])” on here. Try a district or a shop nearby.") }
        if let q = chat.pending { chat.pending = nil; if let r = reply(to: q) { return r } }
        return Reply(text: "I’ve dropped your pin there.", chips: ["What’s around here?", "Nearest gas station", "Start a run"])
    }

    // MARK: distance and time

    /// "The fastest route to all the flamingos", which isn't a trip to one place.
    private func wantsTour(_ s: String) -> Bool {
        match("(?:speed ?run|(?:fastest|quickest|shortest|best|optimal) (?:route|way|path|order|run)|\\broute\\b)", s) != nil && match("(?:\\ball\\b|every|speed ?run|collect)", s) != nil && (!data.detectCategory(in: s).isEmpty || !Checklist.named(in: s.split(separator: " ").map(String.init)).isEmpty)
    }

    private func travel(_ s: String) -> Reply? {
        if wantsTour(s) { return nil }
        let end = "(?: from here| by car| in a car| from me| away)*$"
        var a = "", b = ""
        if let m = match("(?:from|between) (.+?) (?:to|and) (.+?)" + end, s), s.contains("how") || s.contains("distance") || s.contains("time") || s.contains("drive") || s.contains("route") || s.contains("directions") || s.hasPrefix("from") { a = m[1]; b = m[2] }
        else if let m = match("^how (?:far|long|many minutes|many km|much time)(?: away| off| of a drive| of drive| drive)* (?:is|are|does it take|would it take|will it take|to|till|until|for me)(?: it)?(?: take)?(?: me)?(?: to)?(?: (?:get|drive|go|reach|fly|run|walk))?(?: to)? (.+?)(?: (?:from|to get to from) (.+?))?" + end, s) { b = m[1]; a = m[2] }
        else if let m = match("^(?:take me|drive me|drive|navigate|directions|bring me|get me to|lets go to|go to|route to|get to|whats the (?:best|quickest|fastest) (?:way|route)|(?:best|quickest|fastest) (?:way|route)|how do i get to|how to get to|distance|drive time|time)(?: to)? (.+?)(?: from (.+?))?" + end, s) { b = m[1]; a = m[2] }
        else if match("^(?:how far|how long|is it far|how far away|whats the drive|how long to drive|drive time|distance|directions)(?: is (?:it|that))?" + end, s) != nil { b = "it" }
        if b.isEmpty { return nil }
        if ["the", "story", "game", "finish", "100"].contains(b) || b.hasPrefix("finish") || b.hasPrefix("beat") || b.hasPrefix("complete") { return nil }
        let from = a.isEmpty ? here : spot(a)
        guard let to = spot(b, near: from?.p) else { return b == "it" ? Reply(text: "How far is what? Tap something on the map, or name a place.") : nil }
        guard let from else {
            chat.pending = "how far is " + to.name; chat.focus = to
            if let i = to.item { atlas.show(i) }
            return Reply(text: "Sure, from where? Tell me where you’re parked, or right-click the map to drop your pin.", chips: ["I’m in Key Lento", "I’m in Downtown", "I’m in Port Gellhorn", "I’m in the middle of the map"])
        }
        return go(from, to)
    }

    func go(_ from: Spot, _ to: Spot) -> Reply {
        chat.focus = to
        if hypot(from.p.x - to.p.x, from.p.y - to.p.y) < 30 { return Reply(text: "You’re already there.") }
        guard let t = atlas.roads?.trip(from: from, to: to, pace: atlas.pace) else { return Reply(text: "\(to.name) is \(Bearing.format(hypot(from.p.x - to.p.x, from.p.y - to.p.y))) away in a straight line. There’s no road route.") }
        atlas.go(t)
        var out = "**\(to.name)** is \(t.short)" + (from.name == "your pin" ? "." : " from \(from.name).")
        if !t.via.isEmpty { out += " Head \(t.heading), then take \(t.via.prefix(3).joined(separator: ", then "))." } else { out += " Head \(t.heading)." }
        if t.after > 400 { out += " Road stops \(Bearing.format(t.after)) short, so take a boat or a helicopter." } else if t.after > 60 { out += " Last \(Bearing.format(t.after)) is off-road." }
        return Reply(text: out, trip: t, chips: ["What’s near it?", "Got it"])
    }

    func time(from a: String?, to b: String) -> String {
        func plain(_ s: String) -> String { TextUtil.tokens(s).joined(separator: " ") }
        guard let f = a.flatMap({ spot(plain($0)) }) ?? (a == nil ? here : nil) else { return a == nil ? "the player hasn't dropped a pin: ask where they are (they can right-click or long-press the map, or say 'I'm in <place>')" : "can't find '\(a!)'" }
        guard let t = spot(plain(b), near: f.p) else { return "can't find '\(b)'" }
        guard let trip = atlas.roads?.trip(from: f, to: t, pace: atlas.pace) else { return "no road route" }
        atlas.go(trip); chat.offer = trip; chat.focus = t
        return "\(f.name) to \(t.name): \(trip.short) (an estimate), heading \(trip.heading)" + (trip.via.isEmpty ? "" : ", via " + trip.via.joined(separator: ", ")) + (trip.after > 60 ? "; the last \(Bearing.format(trip.after)) is off-road" : "") + ". by helicopter about \(Trip.clock(trip.flying)). now shown on the map."
    }

    /// Nearest first, by the time it takes to drive.
    private func closest(_ s: String) -> Reply? {
        var what = "", to = ""
        if let m = match("(?:nearest|closest) (.+?)(?: (?:to|from) (.+))?$", s) { what = m[1]; to = m[2] }
        else if let m = match("^(?:which|whats|what is|which one is|which ones)(?: is| ones| one)*(?: the)? (?:nearest|closest)", s) { _ = m; what = "one" }
        else if let m = match("^(?:where(?:s| is| are| can i (?:buy|get|find))?|find|show me|is there|any)(?: the| a| an| any| some)? (.+?) (?:near|nearby|close to|around)(?: (.+))?$", s) { what = m[1]; to = m[2] }
        // a kind of place, with your pin down: the nearest is what you're after
        else if here != nil, data.detectDistrict(in: s) == nil, let m = match("^(?:where (?:can|could|do|should) i (?:get|buy|find|go for)|i need|i want|what about|how about|wheres)(?: to (?:get|buy|find))?(?: the| a| an| some| my)? (.+)$", s), !data.detectCategory(in: m[1]).isEmpty { what = m[1] }
        else { return nil }
        if what.hasPrefix("to ") { to = String(what.dropFirst(3)); what = "thing" }
        let base = to.isEmpty || to == "by" ? here : spot(to)
        guard let base else {
            chat.pending = s
            return Reply(text: "Closest to where? Tell me where you are, or right-click the map to drop your pin.", chips: ["I’m in Key Lento", "I’m in Downtown", "I’m in the middle of the map"])
        }
        var pool: [MapItem]
        if ["one", "ones", "thing", "things", "thing to grab", "to me", "collectible"].contains(what) { pool = atlas.shown.isEmpty ? atlas.nearest(to: base.p, 12) : atlas.shown }
        else {
            let cats = Set(data.detectCategory(in: what).map(\.slug)), words = TextUtil.contentTokens(what)
            pool = cats.isEmpty ? (words.isEmpty ? [] : data.named(words)) : data.items(inCategories: cats, district: nil)
        }
        let left = pool.filter { !atlas.found.contains($0.ref) && $0.ref != base.item?.ref }
        let few = left.sorted { hypot($0.x - base.p.x, $0.y - base.p.y) < hypot($1.x - base.p.x, $1.y - base.p.y) }.prefix(14)
        guard !few.isEmpty else { return nil }
        let time = atlas.roads?.times(from: base.p, to: few.map { CGPoint(x: $0.x, y: $0.y) }, pace: atlas.pace) ?? few.map { hypot($0.x - base.p.x, $0.y - base.p.y) / 20 }
        let ranked = zip(few, time).sorted { $0.1 < $1.1 }.prefix(5)
        atlas.show(MapLayer(title: "Closest", items: ranked.map(\.0), highlight: []))
        chat.options = ranked.map(\.0)
        var r = go(base, Spot(ranked[0].0))
        let rest = ranked.dropFirst().prefix(2).filter { $0.0.name != ranked[0].0.name }.map { "\($0.0.name), \(Trip.clock($0.1))" }
        if !rest.isEmpty { r.text += " After that: " + rest.joined(separator: "; ") + "." }
        r.chips = (ranked.count > 1 ? ["Next one"] : []) + ["Start a run"]
        return r
    }

    private func around(_ s: String) -> Reply? {
        guard let m = match("^(?:whats|what is|what|anything|is there anything|show me whats|whats there to do)(?: is)?(?: fun| good| cool| interesting)? (?:near|nearby|around|close to|close by|by)(?: (.+))?$", s) else { return nil }
        guard let c = m[1].isEmpty ? here : spot(m[1]) else { chat.pending = s; return Reply(text: "Around where? Drop your pin, or tell me where you are.", chips: ["I’m in Key Lento", "I’m in Downtown", "I’m in the middle of the map"]) }
        let all = data.items.filter { $0.kind == .location && $0.ref != c.item?.ref && hypot($0.x - c.p.x, $0.y - c.p.y) < 700 && !atlas.found.contains($0.ref) }
        if all.isEmpty { return Reply(text: "Nothing left within 700 m.") }
        let kinds = Dictionary(grouping: all, by: \.catName).map { ($0.key, $0.value.count) }.sorted { $0.1 > $1.1 }.prefix(5)
        atlas.show(MapLayer(title: "Near \(c.name)", items: all, highlight: []))
        chat.focus = c; chat.options = all.sorted { hypot($0.x - c.p.x, $0.y - c.p.y) < hypot($1.x - c.p.x, $1.y - c.p.y) }
        let marks = data.items.filter { $0.kind == .landmark && $0.name.count > 3 && !$0.name.contains("?") }.map { ($0, hypot($0.x - c.p.x, $0.y - c.p.y)) }.filter { $0.1 < 900 && $0.0.name != c.name }.min { $0.1 < $1.1 }
        return Reply(text: "\(all.count) things within 700 m of \(c.name): " + kinds.map { "\($0.1) × \($0.0)" }.joined(separator: ", ") + "." + (marks.map { " Look for **\($0.0.name)**." } ?? ""), chips: ["Start a run", "Which is closest?"])
    }

    // MARK: missables

    private func missable(_ s: String) -> Reply? {
        let asks = match("missable|miss out|miss in|can i miss|can i lose|lose forever|lock(?:ed)? out|point of no return|points of no return|no return|before (?:i )?(?:start|do|begin|play)|permanently|last chance", s) != nil
        guard asks else { return nil }
        let m = atlas.missables
        guard !m.missables.isEmpty else { return Reply(text: "I don’t have the missables list in this build.") }
        // "before starting Tourist Trap"
        let norm = " " + TextUtil.normalise(s) + " "
        if let n = m.noReturn.first(where: { norm.contains(" " + TextUtil.normalise($0.mission) + " ") }) {
            let list = m.locked(by: n)
            atlas.showMissables(list)
            chat.options = atlas.layer.items
            return Reply(text: "Before **\(n.mission)** (chapter \(n.chapter.map(String.init) ?? "?")), \(list.count) things close for good: " + list.prefix(6).map(\.name).joined(separator: ", ") + (list.count > 6 ? ", and more." : ".") + (n.note.map { " " + $0 } ?? ""), chips: ["Show missables", "What can I miss in Chapter 2?"])
        }
        var chapter: Int?
        if let c = match("chapter (\\d)", s), let n = Int(c[1]) { chapter = n }
        let who = match("\\blucia\\b", s) != nil ? "Lucia" : match("\\bjason\\b", s) != nil ? "Jason" : nil
        if match("point(?:s)? of no return|no return", s) != nil, chapter == nil {
            return Reply(text: m.noReturn.map { "Chapter \($0.chapter.map(String.init) ?? "?"): **\($0.mission)**" }.joined(separator: "\n") + "\nSave before each one.", chips: m.noReturn.prefix(2).map { "What’s lost before \($0.mission)?" })
        }
        let list = m.search(chapter: chapter, character: who)
        guard !list.isEmpty else { return Reply(text: "Nothing on my list for that.") }
        atlas.showMissables(list)
        chat.options = atlas.layer.items
        let head = "\(list.count) things you can lose" + (chapter.map { " in chapter \($0)" } ?? "") + (who.map { " as \($0)" } ?? "") + ": "
        return Reply(text: head + list.prefix(5).map { "**\($0.name)**" + ($0.deadline.map { " (\($0))" } ?? "") }.joined(separator: "; ") + (list.count > 5 ? "; and more. Open Missables to tick them off." : "."), chips: ["Show missables", "Points of no return"])
    }

    // MARK: follow-ups

    private func follow(_ s: String) -> Reply? {
        if ["next", "next one", "another", "another one", "the next one", "what else"].contains(s), let f = chat.options.firstIndex(where: { $0.ref == chat.focus?.item?.ref }), chat.options.indices.contains(f + 1), let h = here {
            var r = go(h, Spot(chat.options[f + 1])); r.chips = ["Next one", "Got it"]; return r
        }
        if let m = match("^(?:and|what about|how about|and in|what about in|how about in|same in|now) (?:in )?(.+)$", s) {
            if let d = data.detectDistrict(in: m[1]), !chat.lastCats.isEmpty {
                let its = data.items(inCategories: chat.lastCats, district: d), name = chat.lastCats.compactMap { data.categoryBySlug[$0]?.name }.joined(separator: " + ")
                if its.isEmpty { return Reply(text: "None in \(d).") }
                atlas.show(MapLayer(title: "\(name) · \(d)", items: its, highlight: data.sectionNames(matching: d)))
                chat.options = its
                return Reply(text: "\(its.count) in \(d)." + (its.count < 6 ? " " + its.map(\.name).joined(separator: ", ") + "." : ""), chips: ["Which is closest?", "Start a run"])
            }
            if let h = here, chat.lastTravel, let p = spot(m[1], near: h.p) { return go(h, p) }
        }
        return nil
    }

    // MARK: doing things

    private func action(_ s: String) -> Reply? {
        func ok(_ t: String, _ chips: [String] = []) -> Reply { Reply(text: t, chips: chips) }
        if match("^(?:got it|found it|i found it|mark it(?: as)?(?: found| done)?|done|ive got it|i got it|tick it off)$", s) != nil {
            guard let i = atlas.selected ?? atlas.run?.stop ?? chat.focus?.item else { return ok("Got what? Tap it on the map first.") }
            atlas.setFound(i, true)
            if atlas.run?.stop?.ref == i.ref { atlas.runStep(1) }
            return ok("**\(i.name)** is off the list.", ["Which is closest?", "Next one"])
        }
        if match("^(?:start|do|plan|begin|lets do|give me)(?: a| the| me a)? (?:run|route through (?:these|them)|crawl|loop)(?: through (?:these|them)| from here)?$", s) != nil {
            let pool = chat.options.isEmpty ? (atlas.layer.items.isEmpty ? atlas.shown : atlas.layer.items) : chat.options
            atlas.startRun(pool.count > 1 ? pool : atlas.shown)
            guard let r = atlas.run else { return ok("Nothing to run to. Ask me for something first, like “doubloons in Key Lento”.") }
            return ok("\(r.stops.count) stops, quickest order. First up: **\(r.stops[0].name)**.")
        }
        if wantsTour(s) {
            var q = s
            for (p, by) in [("by boat", ""), ("by helicopter", ""), ("by car", ""), ("driving", "")] { q = q.replacingOccurrences(of: p, with: by) }
            let named = Checklist.named(in: q.split(separator: " ").map(String.init)).filter { data.itemsByCat[$0] != nil }
            let cats = !named.isEmpty ? named : data.detectCategory(in: q.replacingOccurrences(of: "speedrun", with: "")).map(\.slug), d = data.detectDistrict(in: q)
            let its = data.items(inCategories: Set(cats), district: d)
            if its.filter({ !atlas.found.contains($0.ref) }).count > 1, let c = cats.first.flatMap({ data.categoryBySlug[$0] }) {
                let by: Travel? = s.contains("boat") ? .boat : s.contains("helicopter") || s.contains("heli") || s.contains("flying") ? .air : s.contains("by car") || s.contains("driv") ? .car : nil
                let keep = s.contains("100") && cats.count == 1 && d == nil ? atlas.enough(c.slug) : nil
                if named.count > 1, d == nil {
                    atlas.speedrun(kinds: named, by: by)
                    return ok("Here’s one route round all \(atlas.left(named)), \(named.compactMap { data.categoryBySlug[$0]?.name.lowercased() }.formatted(.list(type: .and))). Start the clock when you’re ready.")
                }
                atlas.speedrun(c.name + (d.map { " in \($0)" } ?? ""), its, by: by, keep: keep)
                return ok("Here’s the quickest way round \(keep.map { "\($0) of the" } ?? "all") \(its.filter { !atlas.found.contains($0.ref) }.count) \(c.name.lowercased().hasPrefix("kenton") ? c.name : c.name.lowercased())" + (d.map { " in \($0)" } ?? "") + ". Start the clock when you’re ready.")
            }
        }
        if match("^(?:race(?: me| you)?|ill race you|lets race|time me|time it|time this|time the drive|start the timer)$", s) != nil {
            guard let t = atlas.trip else { return ok("Time which drive? Ask me how far something is first.") }
            atlas.startRace(t)
            return ok("Timing it. I reckon \(Trip.clock(t.seconds)). Press **I’m There** when you arrive.")
        }
        if match("^(?:clear|clear(?: the)? (?:map|pins)|reset|start over|clear it)$", s) != nil { atlas.clear(); chat.options = []; return ok("Cleared.") }
        if match("^where (?:am i|are we)$", s) != nil {
            guard let h = here else { return ok("I don’t know yet. Tell me, or right-click the map to drop your pin.") }
            let near = data.items.filter { $0.kind == .landmark && $0.name.count > 3 && !$0.name.contains("?") }.min { hypot($0.x - h.p.x, $0.y - h.p.y) < hypot($1.x - h.p.x, $1.y - h.p.y) }
            atlas.mapCommand = MapCommand(kind: .point(h.p))
            return ok(near.map { "You’re " + Bearing(from: $0, x: h.p.x, y: h.p.y).text.replacingOccurrences(of: "Right by", with: "right by") + ($0.district.isEmpty ? "." : ", in \($0.district).") } ?? "On the map.")
        }
        if match("^zoom in", s) != nil { atlas.mapCommand = MapCommand(kind: .zoomIn); return ok("Zoomed in.") }
        if match("^zoom out", s) != nil { atlas.mapCommand = MapCommand(kind: .zoomOut); return ok("Zoomed out.") }
        if match("^(?:show|see)(?: me)? (?:everything|the whole map|the whole island|all of leonida|the island)$", s) != nil { atlas.mapCommand = MapCommand(kind: .home); return ok("There’s the whole island.") }
        if match("^(?:hide|dont show)(?: the)?(?: things| ones| stuff)?(?: ive| i have| i)? found", s) != nil { atlas.hideFound = true; return ok("Found things are hidden.", ["Show found things"]) }
        if match("^show(?: the)? found", s) != nil { atlas.hideFound = false; return ok("They’re back.") }
        return nil
    }

    // MARK: you

    private func progress(_ s: String) -> Reply? {
        if match("^(?:how am i (?:going|doing|tracking)|whats my progress|my progress|progress|how far (?:am i|through am i)|how close am i|how much (?:is|have i got) left)", s) != nil {
            let o = atlas.official, h = atlas.hardTotals
            return Reply(text: "You’re at about **\(Int(o.percent.rounded()))%** on the game’s list, \(o.done) of \(atlas.hundred.lines.count) lines done. Going for everything? \(h.found.formatted()) of \(h.total.formatted()).", chips: ["What should I do next?", "Show what’s left"])
        }
        if match("^(?:show )?(?:whats|what is) (?:left|remaining)(?: to (?:find|do|get|collect))?$|^show whats left$", s) != nil { atlas.showWhatsLeft(); return Reply(text: "\(atlas.layer.items.count.formatted()) things to go, all on the map.", chips: ["Which is closest?", "Start a run"]) }
        if match("^(?:what (?:should|can|do) i do(?: now| next)?|whats next|im bored|any ideas|give me something to do)", s) != nil {
            let at = atlas.me ?? atlas.mapCentre(), near = atlas.nearest(to: at, 8)
            guard let f = near.first else { return Reply(text: "You’ve found everything.") }
            chat.options = near
            atlas.show(MapLayer(title: "Next Up", items: near, highlight: []))
            return here.map { var r = go($0, Spot(f)); r.text = "Try this: " + r.text; r.chips = ["Next one", "Start a run"]; return r }
                ?? Reply(text: "How about **\(f.name)** (\(f.catName.lowercased()))" + (f.district.isEmpty ? "." : " in \(f.district)."), chips: ["Start a run"])
        }
        return nil
    }

    // MARK: small talk

    private func small(_ s: String) -> Reply? {
        if ["hi", "hello", "hey", "yo", "sup", "whats up", "gday"].contains(s) { return Reply(text: "Hi. Ask me where something is, how far it is, or what you can still miss.", chips: ["What can you do?", "What can I miss in Chapter 1?"]) }
        if ["thanks", "thank you", "cheers", "ta", "nice", "cool", "great"].contains(s) { return Reply(text: "Anytime.") }
        if match("^(?:help|what can you do|what can i (?:ask|say)|how does this work)", s) != nil {
            return Reply(text: "Tell me where you are and I’ll time any drive. Ask me what’s closest, what’s around you, or what you can still miss. Say “got it” and I’ll tick it off. Say “time it” to time a drive.", chips: ["I’m in Key Lento", "Nearest gas station", "What can I miss in Chapter 1?", "What should I do next?"])
        }
        return nil
    }
}
