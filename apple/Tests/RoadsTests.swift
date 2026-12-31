import XCTest

final class RoadsTests: XCTestCase {
    /// A square block, 100 m a side, with its bottom edge one-way from the left corner to the right.
    func testOneWayRoadsAreDrivenTheRightWay() throws {
        let p = [CGPoint(x: 0, y: 0), CGPoint(x: 100, y: 0), CGPoint(x: 100, y: 100), CGPoint(x: 0, y: 100)]
        let r = Roads(points: p, edges: [0, 1, 4 + 2, 1, 2, 2, 2, 3, 2, 3, 0, 2])
        let out = try XCTUnwrap(r.trip(from: Spot("a", p[0]), to: Spot("b", p[1]))), back = try XCTUnwrap(r.trip(from: Spot("b", p[1]), to: Spot("a", p[0])))
        XCTAssertEqual(out.metres, 100, accuracy: 1)
        XCTAssertEqual(back.metres, 300, accuracy: 1)
        XCTAssertEqual(out.kinds[2], 100, accuracy: 1)
    }
    func testWrongWayIsALastResort() throws {
        let p = [CGPoint(x: 0, y: 0), CGPoint(x: 100, y: 0)]
        XCTAssertNotNil(Roads(points: p, edges: [0, 1, 4]).trip(from: Spot("b", p[1]), to: Spot("a", p[0])))
    }
    func testTheNetworkReachesAcrossTheMap() throws {
        let r = try XCTUnwrap(Roads.load(Bundle(for: Self.self).url(forResource: "roads", withExtension: "json")))
        let t = try XCTUnwrap(r.trip(from: Spot("south", CGPoint(x: 1570, y: -349)), to: Spot("north", CGPoint(x: -2821, y: 8005))))
        XCTAssertLessThan(t.before, 200); XCTAssertLessThan(t.after, 200)
        XCTAssertGreaterThan(t.metres, 9000); XCTAssertLessThan(t.metres, 20000)
    }
}
