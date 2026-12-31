import XCTest
import CoreGraphics

/// The squares the map keeps in memory, on every size of screen and at every zoom.
final class TilePlanTests: XCTestCase {
    /// Screen in points, pixels per point, warm level, and how many squares the store has room for (as in TileStore).
    private let screens: [(name: String, size: CGSize, pixels: CGFloat, warmZ: Int, room: Int)] = [
        ("iPhone SE", CGSize(width: 375, height: 667), 2, 2, 28), ("iPhone 17", CGSize(width: 402, height: 874), 3, 2, 28), ("iPhone Pro Max", CGSize(width: 440, height: 956), 3, 2, 28),
        ("iPhone on its side", CGSize(width: 956, height: 440), 3, 2, 28), ("iPad mini", CGSize(width: 744, height: 1133), 2, 2, 52), ("iPad 13", CGSize(width: 1032, height: 1376), 2, 2, 52),
        ("iPad 13 on its side", CGSize(width: 1376, height: 1032), 2, 2, 52), ("Mac 5K", CGSize(width: 2560, height: 1440), 2, 3, 111),
    ]
    private func each(_ go: (String, CGSize, MapCamera, TilePlan, Int) -> Void) {
        for s in screens { for top in [5, 6] { for step in 0..<40 { for x in stride(from: -9000.0, through: 3000, by: 1500) {
            let c = MapCamera(center: GameWorld.point(x: x, y: x / 2 + 700), units: MapCamera.farthest * pow(MapCamera.closest / MapCamera.farthest, CGFloat(step) / 39))
            go(s.name, s.size, c, TilePlan(c, in: s.size, pixels: s.pixels, levels: 2...top, warmZ: s.warmZ, ahead: true, room: s.room) { _ in true }, s.room)
        } } } }
    }

    /// More than there is room for would be thrown away and asked for again, for ever.
    func testNeverAsksForMoreThanThereIsRoomFor() {
        each { name, _, c, p, room in XCTAssertLessThanOrEqual(p.wanted.count + p.parents.count, room, "\(name) at \(c.units) units a point") }
    }

    func testEverythingOnScreenIsAskedForFirst() {
        each { name, size, c, p, _ in
            let view = c.visible(in: size), n = 1 << p.z
            let first = Set(p.wanted.prefix { $0.rect.intersects(view) })
            let shown = (0..<n).flatMap { y in (0..<n).map { TileKey(z: p.z, x: $0, y: y) } }.filter { $0.rect.intersects(view) }
            XCTAssertTrue(shown.allSatisfy(first.contains), "\(name) at \(c.units) units a point")
        }
    }

    func testNothingAroundTheEdgesDuringAZoom() {
        let c = MapCamera(center: GameWorld.point(x: 0, y: 0), units: 3), size = CGSize(width: 402, height: 874)
        func plan(_ ahead: Bool) -> TilePlan { TilePlan(c, in: size, pixels: 3, levels: 2...5, warmZ: 2, ahead: ahead, room: 28) { _ in true } }
        XCTAssertLessThan(plan(false).wanted.count, plan(true).wanted.count)
        XCTAssertTrue(plan(false).wanted.allSatisfy { $0.rect.intersects(c.visible(in: size)) })
        XCTAssertEqual(plan(false).parents, plan(true).parents)
    }

    func testThrowsAwayOldestButNeverWhatIsWantedOrWarm() {
        let warm = TileKey(z: 2, x: 1, y: 1), here = TileKey(z: 5, x: 9, y: 9), old = (0..<6).map { TileKey(z: 5, x: $0, y: 0) }
        var used = Dictionary(uniqueKeysWithValues: old.enumerated().map { ($1, $0 + 10) }); used[warm] = 1; used[here] = 2
        XCTAssertEqual(TilePlan.evict(used, downTo: 5, warmZ: 2, wanted: [here]), Array(old.prefix(3)))
        XCTAssertEqual(Set(TilePlan.evict(used, downTo: 0, warmZ: 2, wanted: [here])), Set(old))
        XCTAssertEqual(TilePlan.evict(used, downTo: 8, warmZ: 2, wanted: []), [])
    }
}
