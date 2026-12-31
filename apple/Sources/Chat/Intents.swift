import Foundation

/// Doing things in the app: ticking off, runs, races, zooming, and what to do next. Questions about the map are QuickAnswers' job.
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
        return help(s) ?? action(s) ?? next(s)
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

    // MARK: distance and time

    /// "The fastest route to all the flamingos", which isn't a trip to one place.
    private func wantsTour(_ s: String) -> Bool {
        match("(?:speed ?run|(?:fastest|quickest|shortest|best|optimal) (?:route|way|path|order|run)|\\broute\\b)", s) != nil && match("(?:\\ball\\b|every|speed ?run|collect)", s) != nil && (!data.detectCategory(in: s).isEmpty || !Checklist.named(in: s.split(separator: " ").map(String.init)).isEmpty)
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

    /// What's left, and what to do next: the closest things you haven't found.
    private func next(_ s: String) -> Reply? {
        if match("^(?:show )?(?:whats|what is) (?:left|remaining)(?: to (?:find|do|get|collect))?$|^show whats left$", s) != nil { atlas.showWhatsLeft(); return Reply(text: "\(atlas.layer.items.count.formatted()) things to go, all on the map.", chips: ["Which is closest?", "Start a run"]) }
        if match("^(?:what (?:should|can|do) i do(?: now| next)?|whats next|im bored|any ideas|give me something to do)$", s) != nil {
            let at = atlas.me ?? atlas.mapCentre(), near = atlas.nearest(to: at, 8)
            guard let f = near.first else { return Reply(text: "You’ve found everything.") }
            chat.options = near
            atlas.show(MapLayer(title: "Next Up", items: near, highlight: []))
            return here.map { var r = go($0, Spot(f)); r.text = "Try this: " + r.text; r.chips = ["Next one", "Start a run"]; return r }
                ?? Reply(text: "How about **\(f.name)** (\(f.catName.lowercased()))" + (f.district.isEmpty ? "." : " in \(f.district)."), chips: ["Start a run"])
        }
        return nil
    }

    private func help(_ s: String) -> Reply? {
        guard match("^(?:help|what can you do|what can i (?:ask|say)|how does this work)", s) != nil else { return nil }
        return Reply(text: "Tell me where you are and I’ll time any drive. Ask me what’s closest, what’s around you, or what you can still miss. Say “got it” and I’ll tick it off. Say “time it” to time a drive.", chips: ["I’m in Key Lento", "Nearest gas station", "What can I miss in Chapter 1?", "What should I do next?"])
    }
}
