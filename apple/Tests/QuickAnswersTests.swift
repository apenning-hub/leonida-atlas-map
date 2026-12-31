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
    func testKnowsWhereYouAreAndWhatYouHaveFound() throws {
        let q = try XCTUnwrap(Self.quick)
        XCTAssertTrue(q.answer("nearest hospital", .init(roads: Self.roads)).asks)
        XCTAssertEqual(q.answer("i'm in rockridge", .init()).me?.name, "Rockridge")
        let near = q.answer("nearest hospital", .init(me: CGPoint(x: 1570, y: -349), roads: Self.roads))
        XCTAssertFalse(near.asks); XCTAssertEqual(near.refs.count, 3); XCTAssertTrue(near.text.contains("your pin"), near.text)
        let all = q.answer("where are the flamingos", .init()), left = q.answer("how many flamingos do i have left", .init(found: Set(all.refs.prefix(10)), values: ["flamingos": 10]))
        XCTAssertEqual(left.refs.count, all.refs.count - 10); XCTAssertTrue(left.text.contains("10 of the 100"), left.text)
    }
    /// The stops of a route come in order, with the ends of every stretch between them, so the map can number them and draw the road.
    func testARouteHasItsStopsAndTheWayBetweenThem() throws {
        let q = try XCTUnwrap(Self.quick), r = try XCTUnwrap(Self.roads), data = try AtlasData.load(openURL: XCTUnwrap(Self.bundle.url(forResource: "locations", withExtension: "json")), roadworksURL: nil)
        let me = CGPoint(x: 1570, y: -349), a = q.answer("plan a route for the 1010 murals", .init(me: me, roads: r))
        XCTAssertTrue(a.stops); XCTAssertEqual(a.refs.count, 5); XCTAssertEqual(a.legs.count, 10, "from your pin to the first, and on")
        XCTAssertEqual(a.legs.first, me)
        XCTAssertEqual(stride(from: 1, to: 10, by: 2).map { a.legs[$0] }, a.refs.compactMap { data.itemByRef[$0] }.map { CGPoint(x: $0.x, y: $0.y) })
        XCTAssertFalse(q.answer("where are the 1010 murals", .init(roads: r)).stops)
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
        if let f = ProcessInfo.processInfo.environment["ANSWERS"] { try JSONSerialization.data(withJSONObject: out).write(to: URL(fileURLWithPath: f)) }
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
            XCTAssertEqual(Set(rows.map(\.id)), Set(m.missables.filter { $0.chapter == nil || $0.chapter == c }.map(\.id)), "chapter \(c)"); XCTAssertEqual(rows.count, Set(rows.map(\.id)).count)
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
}
