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
}
