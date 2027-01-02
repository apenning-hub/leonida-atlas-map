import XCTest

/// Made once, before any test runs.
@objc(TestStart) final class TestStart: NSObject {
    #if targetEnvironment(simulator)
    override init() { super.init(); LowMemory.keep() }       // as the app does when it starts
    #endif
}

/// The quick answers' rules (web/answers.js) running on this side. What each answer should be is checked by tools/check_answers.mjs, against data/.
final class QuickAnswersTests: XCTestCase {
    private static let bundle = Bundle(for: QuickAnswersTests.self)
    private static let quick = QuickAnswers.load(bundle)
    private static let roads = Roads.load(bundle.url(forResource: "roads", withExtension: "json"))

    func testDrivesUseTheRoadsHere() throws {
        let q = try XCTUnwrap(Self.quick), r = try XCTUnwrap(Self.roads)
        let a = q.answer("how far is port gellhorn from hamlet", .init(roads: r)), d = try XCTUnwrap(a.drive)
        XCTAssertEqual(d.from.name, "Hamlet"); XCTAssertEqual(d.to.name, "Port Gellhorn")
        let t = try XCTUnwrap(r.trip(from: Spot("", d.from.p), to: Spot("", d.to.p)))
        XCTAssertTrue(a.text.contains(String(format: "%.1f km", t.metres / 1000)), a.text)
        XCTAssertTrue(q.answer("how far is port gellhorn from hamlet", .init()).text.contains("straight line"))
    }
    /// "A to B to C" is one drive with a stop, and what the answer says is what the map draws.
    func testADriveWithStopsKeepsEveryPlace() throws {
        let q = try XCTUnwrap(Self.quick), r = try XCTUnwrap(Self.roads)
        let a = q.answer("route from vice beach to hamlet to port gellhorn", .init(roads: r))
        XCTAssertEqual(a.calls.map(\.name), ["Vice Beach", "Hamlet", "Port Gellhorn"]); XCTAssertTrue(a.calls.allSatisfy { ($0.reach ?? 0) > 0 })
        let t = try XCTUnwrap(r.trip(through: a.calls.map { var s = Spot($0.name, $0.p); s.reach = $0.reach; return s }))
        XCTAssertTrue(a.text.contains(String(format: "%.1f km", t.metres / 1000)), a.text)
        for c in t.calls { XCTAssertTrue(a.text.contains(String(format: "**%@**: %.1f km", c.spot.name, c.metres / 1000)), a.text) }
        XCTAssertTrue(q.answer("how far is port gellhorn from hamlet", .init(roads: r)).calls.isEmpty)
        XCTAssertTrue(a.sure, "a language model has nothing to add"); XCTAssertFalse(q.answer("can i join the army", .init(roads: r)).sure)
        // these need the road itself and its signs, not just how long it is
        XCTAssertTrue(q.answer("what's halfway between vice beach and port gellhorn", .init(roads: r)).text.contains("by road"))
        XCTAssertTrue(q.answer("where does i-404 go", .init(roads: r)).text.contains("signs"))
    }
    func testKnowsWhereYouAreAndWhatYouHaveFound() throws {
        let q = try XCTUnwrap(Self.quick)
        XCTAssertTrue(q.answer("nearest hospital", .init(roads: Self.roads)).asks)
        XCTAssertEqual(q.answer("i'm in rockridge", .init()).me?.name, "Rockridge")
        let near = q.answer("nearest hospital", .init(me: CGPoint(x: 1570, y: -349), roads: Self.roads))
        XCTAssertFalse(near.asks); XCTAssertEqual(near.refs.count, 3); XCTAssertTrue(near.text.contains("your pin"), near.text)
        let all = q.answer("where are the flamingos", .init()), left = q.answer("how many flamingos do i have left", .init(found: Set(all.refs.prefix(10)), values: ["flamingos": 10]))
        XCTAssertEqual(left.refs.count, all.refs.count - 10); XCTAssertTrue(left.text.contains("10 of the 100"), left.text)
    }
    /// The stops of a route come in order, with the road between them, so the map can number them and draw the way.
    func testARouteHasItsStopsAndTheWayBetweenThem() throws {
        let q = try XCTUnwrap(Self.quick), r = try XCTUnwrap(Self.roads), data = try AtlasData.load(openURL: XCTUnwrap(Self.bundle.url(forResource: "locations", withExtension: "json")), roadworksURL: nil)
        let me = CGPoint(x: 1570, y: -349), a = q.answer("plan a route for the 1010 murals", .init(me: me, roads: r))
        XCTAssertTrue(a.stops); XCTAssertEqual(a.refs.count, 5); XCTAssertEqual(a.line.first, me)
        let at = a.refs.compactMap { data.itemByRef[$0] }.compactMap { s in a.line.firstIndex { hypot($0.x - s.x, $0.y - s.y) < 1 } }
        XCTAssertEqual(at.count, 5, "the line goes to every stop"); XCTAssertEqual(at, at.sorted(), "in that order"); XCTAssertEqual(at.last, a.line.count - 1)
        XCTAssertGreaterThan(a.line.count, 50, "along the roads, not straight across")
        XCTAssertFalse(q.answer("where are the 1010 murals", .init(roads: r)).stops)
    }
    /// The rules lose only the keyword `export` on their way in, not the word where people say it: “export car” once became “car”, and every car a car buyer.
    func testTheRulesReadAsTheyDoOnTheWeb() throws {
        let q = try XCTUnwrap(Self.quick)
        XCTAssertTrue(q.answer("where are the cars", .init()).text.contains("standout vehicles"), q.answer("where are the cars", .init()).text)
        XCTAssertTrue(q.answer("export car", .init()).text.contains("buy cars"), q.answer("export car", .init()).text)
    }
    /// Asks everything in tools/questions.json. `TEST_RUNNER_ANSWERS=/tmp/answers.json xcodebuild test …` saves the answers for `node tools/check_answers.mjs -a /tmp/answers.json`.
    func testAnswersEveryQuestion() throws {
        struct Q: Decodable { let q: String }
        let q = try XCTUnwrap(Self.quick), qs = try JSONDecoder().decode([Q].self, from: Data(contentsOf: XCTUnwrap(Self.bundle.url(forResource: "questions", withExtension: "json")))).map(\.q)
        let flamingos = q.answer("where are the flamingos", .init()).refs.prefix(10)
        var now = QuickAnswers.Now(found: Set(flamingos + ["m:macizo-cigars"]), percent: 1.4, values: ["flamingos": 10, "animals": 40], roads: Self.roads), out: [[String: Any]] = []
        for x in qs {
            let a = q.answer(x, now)
            XCTAssertFalse(a.text.isEmpty || a.text.hasPrefix("Something went wrong") || a.text.contains("undefined") || a.text.contains("NaN"), "\(x): \(a.text)")
            if let m = a.me { now.me = m.p }
            out.append(["q": x, "a": a.text, "refs": a.refs])
        }
        XCTAssertGreaterThan(out.count, 300)
        out.append(["counts": try counts(now.found, typed: ["animals": 40])])
        if let f = ProcessInfo.processInfo.environment["ANSWERS"] { try JSONSerialization.data(withJSONObject: out).write(to: URL(fileURLWithPath: f)) }
    }

    /// Every number the panel shows, as "Key Lento · flamingo": "2/9", for the check to compare with the web app's: each kind in each area, both sorts of 100%, and what's missable when.
    private func counts(_ found: Set<String>, typed: [String: Int]) throws -> [String: String] {
        func file(_ n: String) throws -> URL { try XCTUnwrap(Self.bundle.url(forResource: n, withExtension: "json")) }
        let data = try AtlasData.load(openURL: file("locations"), roadworksURL: file("roadworks")), h = try JSONDecoder().decode(Hundred.self, from: Data(contentsOf: file("checklist")))
        let m = try JSONDecoder().decode(Missables.self, from: Data(contentsOf: file("missables"))), p = Hundred.Progress(data: data, found: found, typed: typed), o = h.official(p)
        var out = ["100%": String(format: "%.1f%%, %d of %d", o.percent, o.done, h.lines.count)]
        for area in [""] + data.districtNames {
            let t = data.tally(area.isEmpty ? nil : data.refs(inArea: area), found: found), all = h.hardTotals(p, places: data.overall(t), everywhere: area.isEmpty), at = area.isEmpty ? "Everywhere" : area
            for (c, n) in t where n.total > 0 && c != "landmark" { out["\(at) · \(c)"] = data.canTick(c) ? "\(n.found)/\(n.total)" : "\(n.total)" }
            out["\(at) · Hard 100%"] = "\(all.found) of \(all.total)"
        }
        for c in [0] + m.chapters {
            for who in ["", "Jason", "Lucia"] { out["Chapter \(c) · \(who.isEmpty ? "Both" : who)"] = m.groups(chapter: c, who: who.isEmpty ? "All" : who).flatMap(\.rows).map(\.id).sorted().joined(separator: " ") }
            out["Chapter \(c) · tips"] = "\(m.tips(chapter: c).count)"
        }
        out["Collections"] = "\(m.sets.count)"
        return out
    }

    /// Everything on the Collect page can be ticked off. Easter eggs are no part of any 100%, so ticking them moves their own count alone.
    func testEverythingToCollectCanBeTicked() throws {
        func file(_ n: String) throws -> URL { try XCTUnwrap(Self.bundle.url(forResource: n, withExtension: "json")) }
        let data = try AtlasData.load(openURL: file("locations"), roadworksURL: file("roadworks")), h = try JSONDecoder().decode(Hundred.self, from: Data(contentsOf: file("checklist")))
        for c in data.itemsByCat.keys where data.counts(c) || Checklist.collect.contains(c) { XCTAssertTrue(data.canTick(c), "\(c) shows a count with nothing to tick") }
        XCTAssertFalse(data.canTick("transport:bus-stop")); XCTAssertFalse(data.counts("easteregg"))
        let eggs = Set(try XCTUnwrap(data.itemsByCat["easteregg"]).map(\.ref)), some = Set(try XCTUnwrap(data.itemsByCat["flamingo"]).prefix(3).map(\.ref))
        func sums(_ found: Set<String>) -> [Double] {
            let p = Hundred.Progress(data: data, found: found), o = h.official(p), all = h.hardTotals(p, places: data.overall(data.tally(nil, found: found)), everywhere: true)
            return [o.percent, Double(o.done), Double(all.found), Double(all.total)]
        }
        XCTAssertEqual(sums(some), sums(some.union(eggs)))
        let n = try XCTUnwrap(data.tally(nil, found: some.union(eggs))["easteregg"])
        XCTAssertEqual(n.found, eggs.count); XCTAssertEqual(n.total, eggs.count)
    }

    // MARK: the answer as it's shown

    private func links(_ s: AttributedString) -> [(String, AnswerText.Tap?)] { s.runs.compactMap { r in r.link.map { (String(s[r.range].characters), AnswerText.tap($0)) } } }

    /// A place's name in an answer shows it on the map; what's bold for another reason doesn't.
    func testPlacesInAnswersCanBeTapped() {
        let names = ["g:1": "Rockridge Hospital", "g:2": "Yellow Loot Box", "g:3": "Yellow Loot Box", "g:4": "\"El Jefe\" Mural & Co"]
        let s = AnswerText.linked("**3 places**: **Rockridge Hospital**, **Yellow Loot Box** and **Yellow Loot Box**, then **Yellow Loot Box**.", refs: ["g:1", "g:2", "g:3"]) { names[$0] }
        XCTAssertEqual(String(s.characters), "3 places: Rockridge Hospital, Yellow Loot Box and Yellow Loot Box, then Yellow Loot Box.")
        XCTAssertEqual(links(s).map(\.0), ["Rockridge Hospital", "Yellow Loot Box", "Yellow Loot Box", "Yellow Loot Box"])
        XCTAssertEqual(links(s).map(\.1), [.place("g:1"), .place("g:2"), .place("g:3"), .place("g:3")], "the same name again is the next place called that")
        XCTAssertEqual(links(AnswerText.linked("See **\"El Jefe\" Mural & Co**", refs: ["g:4"]) { names[$0] }).map(\.1), [.place("g:4")])
        XCTAssertEqual(links(AnswerText.linked("**No Bird Noises**", refs: ["g:5"]) { _ in "\"No Bird Noises\"" }).map(\.1), [.place("g:5")], "answers leave out quotes round a whole name")
        XCTAssertTrue(links(AnswerText.linked("**Nowhere**", refs: ["g:9"]) { names[$0] }).isEmpty)
    }
    func testExampleQuestionsCanBeTapped() {
        let s = AnswerText.linked("Try to ask “how far is Hamlet & back?” or “time it”. He said “hi” and a “mystery box”.", refs: []) { _ in nil }
        XCTAssertEqual(links(s).map(\.0), ["“how far is Hamlet & back?”", "“time it”"])
        XCTAssertEqual(links(s).map(\.1), [.ask("how far is Hamlet & back?"), .ask("time it")])
        XCTAssertNil(AnswerText.tap(URL(string: "https://example.com/?v=x")!)); XCTAssertNil(AnswerText.tap(URL(string: "atlas://else?v=x")!))
    }
    /// The real answers: every place a "nearest" answer pins is a link to that place.
    func testNearestAnswersLinkTheirPlaces() throws {
        let q = try XCTUnwrap(Self.quick), data = try AtlasData.load(openURL: XCTUnwrap(Self.bundle.url(forResource: "locations", withExtension: "json")), roadworksURL: nil)
        let a = q.answer("nearest hospital", .init(me: CGPoint(x: 1570, y: -349), roads: Self.roads))
        let found = links(AnswerText.linked(a.text, refs: a.refs) { data.itemByRef[$0]?.name }).compactMap { t -> String? in if case .place(let r)? = t.1 { r } else { nil } }
        XCTAssertEqual(Set(found), Set(a.refs), a.text)
    }

    // MARK: missables by chapter

    func testMissablesByChapter() throws {
        let m = try JSONDecoder().decode(Missables.self, from: Data(contentsOf: XCTUnwrap(Self.bundle.url(forResource: "missables", withExtension: "json"))))
        XCTAssertGreaterThan(m.chapters.count, 3)
        let all = m.groups().flatMap(\.rows).map(\.id)
        XCTAssertEqual(all.count, m.missables.count); XCTAssertEqual(Set(all).count, all.count, "each one once")
        XCTAssertEqual(Set(m.groups().map(\.id)).count, m.groups().count)
        var seen = Set<String>()
        for c in m.chapters {
            let rows = m.groups(chapter: c).flatMap(\.rows)
            XCTAssertEqual(Set(rows.map(\.id)), Set(m.missables.filter { ($0.chapter ?? c) == c && ($0.from ?? 1) <= c }.map(\.id)), "chapter \(c)"); XCTAssertEqual(rows.count, Set(rows.map(\.id)).count)
            XCTAssertTrue(m.groups(chapter: c).allSatisfy { $0.id == "any" || $0.title.hasPrefix("Chapter \(c) ") })
            seen.formUnion(rows.map(\.id))
        }
        XCTAssertEqual(seen.count, m.missables.count, "nothing is lost between the chapters")
        for who in ["Jason", "Lucia"] {
            XCTAssertTrue(m.groups(who: who).flatMap(\.rows).allSatisfy { [who.lowercased(), "either"].contains(($0.character ?? "either").lowercased()) })
            XCTAssertLessThan(m.groups(who: who).flatMap(\.rows).count, all.count)
        }
    }

    // MARK: search

    /// What's called that comes first, and the order is the same every time.
    func testSearchOrder() throws {
        let url = try XCTUnwrap(Self.bundle.url(forResource: "locations", withExtension: "json"))
        let data = try AtlasData.load(openURL: url, roadworksURL: nil), again = try AtlasData.load(openURL: url, roadworksURL: nil)
        let r = data.search(query: "hosp", limit: 40, typing: true).results
        XCTAssertTrue(r.prefix(4).allSatisfy { $0.name.contains("Hospital") && $0.name.split(separator: " ").count < 4 }, "\(r.prefix(6).map(\.name))")
        for t in ["hosp", "loot", "mural", "gas", "key lento", "crate", "a"] { XCTAssertEqual(data.search(query: t, limit: 40, typing: true).results.map(\.ref), again.search(query: t, limit: 40, typing: true).results.map(\.ref), t) }
        for name in ["Rockridge Hospital", "Eden Hospice"] { XCTAssertEqual(data.search(query: name, limit: 5, typing: true).results.first?.name, name) }
    }

    private func name(_ h: AtlasData.Hit?) -> String { switch h { case .kind(let c): "kind " + c.slug; case .area(let a): "area " + a; case .place(let i): "place " + i.name; case nil: "nothing" } }

    /// Kinds of place and areas come before single places, also when they're called something else.
    func testSearchPutsKindsAndAreasFirst() throws {
        let data = try AtlasData.load(openURL: XCTUnwrap(Self.bundle.url(forResource: "locations", withExtension: "json")), roadworksURL: nil), quick = try XCTUnwrap(Self.quick)
        func hits(_ q: String) -> [AtlasData.Hit] { data.hits(q, means: quick.kind(of: q)) }
        for (q, first) in [("ammu", "kind shop:ammu-nation"), ("ammunation", "kind shop:ammu-nation"), ("guns", "kind shop:ammu-nation"), ("petrol", "kind shop:gas-station"), ("hospitals", "kind civic:hospital"), ("flamingos", "kind flamingo"),
                           ("atm", "kind shop:atm"), ("vice beach", "area Vice Beach"), ("port g", "area Port Gellhorn"), ("hamlet", "area Hamlet"), ("vice", "area Vice City")] { XCTAssertEqual(name(hits(q).first), first, q) }
        XCTAssertTrue(hits("beach").prefix(3).allSatisfy { name($0).hasPrefix("area ") }, "\(hits("beach").prefix(5).map(name))")
        for q in ["ammu", "beach", "port", "gas", "h", "vice"] {
            let h = hits(q), places = h.firstIndex { name($0).hasPrefix("place ") } ?? h.count
            XCTAssertTrue(h[places...].allSatisfy { name($0).hasPrefix("place ") }, "\(q): \(h.map(name))"); XCTAssertEqual(Set(h.map(\.id)).count, h.count, q)
        }
        XCTAssertEqual(name(hits("rockridge hospital").first), "place Rockridge Hospital")
        for q in ["", "  ", "zzkraken"] { XCTAssertTrue(hits(q).isEmpty, q) }
        XCTAssertGreaterThan(data.common.count, 9); XCTAssertTrue(data.common.allSatisfy { name($0).hasPrefix("kind ") }, "suggestions, before anything is typed")
    }

    /// A named place says what it is and where, not how the map's makers tagged the real building.
    func testNamedPlacesInPlainWords() throws {
        let data = try AtlasData.load(openURL: XCTUnwrap(Self.bundle.url(forResource: "locations", withExtension: "json")), roadworksURL: nil)
        XCTAssertEqual(MapItem.kind(["enterable", "retail", "reused"]), "Shop you can enter"); XCTAssertEqual(MapItem.kind(["demolished", "hotel"]), "Hotel"); XCTAssertEqual(MapItem.kind(["l4", "closed"]), "Landmark")
        let h = try XCTUnwrap(data.itemByRef["l:L1"])
        XCTAssertEqual([h.name, h.catName, h.whereabouts], ["Vice Regal Hotel", "Hotel", "Washington Beach, Vice Beach"]); XCTAssertTrue(h.real.contains("Ritz-Carlton")); XCTAssertTrue(h.desc.isEmpty)
        XCTAssertEqual(data.search(query: "ritz-carlton bal harbour", limit: 5).results.first?.ref, h.ref, "still found by the real place's name")
        let marks = data.items.filter { $0.kind == .landmark }
        XCTAssertGreaterThan(marks.count, 1000)
        for i in marks { for w in ["demolished", "enterable", "unconfirmed", "reused"] { XCTAssertFalse("\(i.catName) \(i.desc)".lowercased().contains(w), i.name) } }
    }

    /// One chapter's page keeps quiet about what only turns up later.
    func testAChapterGivesNothingAwayAboutLaterOnes() throws {
        let m = try JSONDecoder().decode(Missables.self, from: Data(contentsOf: XCTUnwrap(Self.bundle.url(forResource: "missables", withExtension: "json"))))
        for c in m.chapters {
            let rows = m.groups(chapter: c).flatMap(\.rows)
            XCTAssertTrue(rows.allSatisfy { ($0.from ?? 0) <= c }, "chapter \(c): \(rows.filter { ($0.from ?? 0) > c }.map(\.name))")
            XCTAssertEqual(rows.filter { $0.chapter == c }.count, m.missables.filter { $0.chapter == c }.count, "all of its own")
            // what the texts themselves say is checked by tools/build_missables.py
            for t in m.tips(chapter: c) { for later in (c + 1)...9 { XCTAssertFalse(t.text.contains("Chapter \(later)"), t.text) }; if c < 5 { XCTAssertFalse(t.text.contains("credits"), t.text) } }
        }
        XCTAssertFalse(m.groups(chapter: 1).flatMap(\.rows).contains { $0.name.contains("Kyle") }, "he's from Chapter 3"); XCTAssertTrue(m.groups(chapter: 3).flatMap(\.rows).contains { $0.name.contains("Kyle") })
        XCTAssertFalse(m.tips(chapter: 1).isEmpty); XCTAssertEqual(m.tips(chapter: 0).count, m.tips.count)
    }
}
