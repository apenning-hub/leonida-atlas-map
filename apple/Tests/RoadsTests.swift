import XCTest

final class RoadsTests: XCTestCase {
    /// A square block, 100 m a side, with its bottom edge one-way from the left corner to the right.
    func testOneWayRoadsAreDrivenTheRightWay() throws {
        let p = [CGPoint(x: 0, y: 0), CGPoint(x: 100, y: 0), CGPoint(x: 100, y: 100), CGPoint(x: 0, y: 100)]
        let r = Roads(points: p, edges: [0, 1, 16 + 6, 1, 2, 6, 2, 3, 6, 3, 0, 6])
        let out = try XCTUnwrap(r.trip(from: Spot("a", p[0]), to: Spot("b", p[1]))), back = try XCTUnwrap(r.trip(from: Spot("b", p[1]), to: Spot("a", p[0])))
        XCTAssertEqual(out.metres, 100, accuracy: 1)
        XCTAssertEqual(back.metres, 300, accuracy: 1)
        XCTAssertEqual(out.kinds[2], 100, accuracy: 1)
    }
    func testNeverTheWrongWay() {
        let p = [CGPoint(x: 0, y: 0), CGPoint(x: 100, y: 0)], r = Roads(points: p, edges: [0, 1, 16])
        XCTAssertNotNil(r.trip(from: Spot("a", p[0]), to: Spot("b", p[1]))); XCTAssertNil(r.trip(from: Spot("b", p[1]), to: Spot("a", p[0])))
    }
    /// A house beside a highway is reached from the street behind it: nobody climbs the barrier.
    func testNobodyGetsOffOnAHighway() throws {
        let p = [CGPoint(x: 0, y: 0), CGPoint(x: 300, y: 0), CGPoint(x: 0, y: 100), CGPoint(x: 300, y: 100), CGPoint(x: 0, y: 50)], r = Roads(points: p, edges: [0, 1, 0, 0, 2, 6, 2, 3, 6, 1, 3, 6])
        XCTAssertEqual(try XCTUnwrap(r.nearest(CGPoint(x: 150, y: 20))).at.y, 100, accuracy: 0.1)
        XCTAssertEqual(try XCTUnwrap(r.nearest(CGPoint(x: 150, y: 5))).at.y, 0, accuracy: 0.1, "but you can be on it")
    }
    /// Turning costs time: of two ways as long, the one with fewer corners.
    func testTurnsTakeTime() throws {
        let p = [CGPoint(x: 0, y: 0), CGPoint(x: 200, y: 0), CGPoint(x: 200, y: 200), CGPoint(x: 0, y: 100), CGPoint(x: 100, y: 100), CGPoint(x: 100, y: 200)]
        let r = Roads(points: p, edges: [0, 1, 6, 1, 2, 6, 0, 3, 6, 3, 4, 6, 4, 5, 6, 5, 2, 6])
        XCTAssertTrue(try XCTUnwrap(r.trip(from: Spot("a", p[0]), to: Spot("b", p[2]))).path.contains(p[1]))
    }
    /// The same drives as the web app, in the same time (tools/routes.json, from tools/check_routes.mjs).
    func testTheSameRoutesAsTheWeb() throws {
        struct Row: Decodable { let g: String, a: [Double], b: [Double], s: Double, m: Double, h: Double }
        let bundle = Bundle(for: Self.self), r = try XCTUnwrap(Roads.load(bundle.url(forResource: "roads", withExtension: "json")))
        let rows = try JSONDecoder().decode([Row].self, from: Data(contentsOf: try XCTUnwrap(bundle.url(forResource: "routes", withExtension: "json"))))
        XCTAssertGreaterThan(rows.count, 500)
        for o in rows {
            let t = try XCTUnwrap(r.trip(from: Spot("a", CGPoint(x: o.a[0], y: o.a[1])), to: Spot("b", CGPoint(x: o.b[0], y: o.b[1]))), "\(o)")
            XCTAssertEqual(t.seconds, o.s, accuracy: 0.2, "\(o)"); XCTAssertEqual(t.metres, o.m, accuracy: 2, "\(o)"); XCTAssertEqual(t.kinds[0], o.h, accuracy: 2, "\(o)")
        }
    }
    /// A drive with stops goes to each in turn; the line starts and ends at the edge of a district, not at its middle.
    func testADriveWithStops() throws {
        let p = (0...10).map { CGPoint(x: $0 * 100, y: 0) }, r = Roads(points: p, edges: (0..<10).flatMap { [$0, $0 + 1, 2 + $0 % 2] })
        var from = Spot("a", p[0]), to = Spot("c", p[10]); from.reach = 150; to.reach = 250
        let plain = try XCTUnwrap(r.trip(from: from, to: to))
        XCTAssertEqual(plain.path.first, p[1]); XCTAssertEqual(plain.path.last, p[8]); XCTAssertEqual(plain.metres, 1000, accuracy: 1, "still measured to the middle")
        XCTAssertEqual(plain.goal, "to c"); XCTAssertTrue(plain.calls.isEmpty)
        let t = try XCTUnwrap(r.trip(through: [from, Spot("b", p[4]), to]))
        XCTAssertEqual(t.calls.map(\.spot.name), ["b", "c"]); XCTAssertEqual(t.calls.map(\.metres), [400, 600]); XCTAssertEqual(t.calls.map(\.at), [p[4], p[8]])
        XCTAssertEqual(t.metres, 1000, accuracy: 1); XCTAssertEqual(t.seconds, plain.seconds, accuracy: 0.1); XCTAssertEqual(t.kinds.reduce(0, +), 1000, accuracy: 1)
        XCTAssertEqual(t.goal, "to c via b"); XCTAssertTrue(t.path.contains(p[4]))
        let loop = try XCTUnwrap(r.trip(through: [Spot("a", p[0]), Spot("b", p[4]), Spot("a", p[0])]))
        XCTAssertEqual(loop.goal, "to b and back"); XCTAssertEqual(loop.metres, 800, accuracy: 1); XCTAssertEqual(loop.direct, 800, accuracy: 1)
        let near = try XCTUnwrap(r.trip(through: [from, Spot("b", p[1]), Spot("d", p[9]), to]))
        XCTAssertEqual(near.path.first, p[0], "from the middle when the first stop is in the same area"); XCTAssertEqual(near.calls.map(\.at), [p[1], p[9], p[10]], "the last number is not under the one before")
        XCTAssertNil(r.trip(through: [from]))
    }
    func testTheNetworkReachesAcrossTheMap() throws {
        let r = try XCTUnwrap(Roads.load(Bundle(for: Self.self).url(forResource: "roads", withExtension: "json")))
        let t = try XCTUnwrap(r.trip(from: Spot("south", CGPoint(x: 1570, y: -349)), to: Spot("north", CGPoint(x: -2821, y: 8005))))
        XCTAssertLessThan(t.before, 200); XCTAssertLessThan(t.after, 200)
        XCTAssertGreaterThan(t.metres, 9000); XCTAssertLessThan(t.metres, 20000)
    }

    /// Stops close together: no number lies over another, and the first ones always have theirs.
    func testStopNumbersKeepOffEachOther() {
        let side: CGFloat = 19, pin: CGFloat = 26
        func middles(_ at: [CGPoint], _ bare: Set<Int> = []) -> [CGPoint?] { zip(at, StopNumbers.offsets(at, side: side, pin: pin, bare: bare)).map { p, o in o.map { CGPoint(x: p.x + $0.width, y: p.y + $0.height) } } }
        let apart = middles([CGPoint(x: 0, y: 0), CGPoint(x: 200, y: 0)]).compactMap { $0 }
        XCTAssertTrue(apart.count == 2 && apart[0].x > 0 && apart[0].y < 0, "top right, with nothing in the way")
        let row = (0..<5).map { CGPoint(x: Double($0) * 9, y: Double($0 % 2) * 7) }, heap = Array(repeating: CGPoint(x: 50, y: 50), count: 6), crowd = (0..<25).map { CGPoint(x: Double($0 % 5) * 6, y: Double($0 / 5) * 6) }
        for (at, all) in [(row, true), (heap, true), (crowd, false)] {
            let m = middles(at), seen = m.compactMap { $0 }
            if all { XCTAssertEqual(seen.count, at.count, "room for every number") }
            XCTAssertNotNil(m[0]); XCTAssertGreaterThan(seen.count, 4)
            for (i, a) in seen.enumerated() { for b in seen[(i + 1)...] { XCTAssertGreaterThanOrEqual(hypot(a.x - b.x, a.y - b.y), side - 0.01) } }
        }
        XCTAssertEqual(StopNumbers.offsets([.zero], side: side, pin: pin, bare: [0]), [.zero], "a district's number is right on the road")
        XCTAssertTrue(StopNumbers.offsets([], side: side, pin: pin).isEmpty)
    }
}
