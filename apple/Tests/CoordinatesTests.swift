import XCTest
import SwiftUI

final class CoordinatesTests: XCTestCase {
    let size = CGSize(width: 1000, height: 600)

    func testWorldCorners() {
        XCTAssertEqual(GameWorld.point(x: -16384, y: 16384), .zero)
        XCTAssertEqual(GameWorld.point(x: 16384, y: -16384), CGPoint(x: 32768, y: 32768))
    }
    func testScreenRoundTrip() {
        let c = MapCamera(center: CGPoint(x: 12000, y: 9000), units: 3)
        let p = c.screen(c.world(CGPoint(x: 120, y: 450), in: size), in: size)
        XCTAssertEqual(p.x, 120, accuracy: 0.001); XCTAssertEqual(p.y, 450, accuracy: 0.001)
    }
    func testZoomKeepsPointUnderCursor() {
        var c = MapCamera(center: CGPoint(x: 12000, y: 9000), units: 8)
        let at = CGPoint(x: 800, y: 100), before = c.world(at, in: size)
        c.zoom(3.7, at: at, in: size)
        let after = c.world(at, in: size)
        XCTAssertEqual(before.x, after.x, accuracy: 0.001); XCTAssertEqual(before.y, after.y, accuracy: 0.001)
    }
    func testZoomLimits() {
        var c = MapCamera(center: .zero, units: 8)
        c.zoom(1e6, at: .zero, in: size); XCTAssertEqual(c.units, MapCamera.closest)
        c.zoom(1e-9, at: .zero, in: size); XCTAssertEqual(c.units, MapCamera.farthest)
    }
    func testFitStaysInsideInsets() {
        let r = CGRect(x: 10000, y: 10000, width: 4000, height: 2000)
        let c = MapCamera.fitting(r, in: size, top: 60, left: 400, bottom: 100, right: 70)
        let a = c.screen(r.origin, in: size), b = c.screen(CGPoint(x: r.maxX, y: r.maxY), in: size)
        XCTAssertGreaterThanOrEqual(a.x, 399.9); XCTAssertLessThanOrEqual(b.x, 930.1)
        XCTAssertGreaterThanOrEqual(a.y, 59.9); XCTAssertLessThanOrEqual(b.y, 500.1)
    }
    func testFlightStartsAndEndsWhereItShould() {
        let a = MapCamera(center: CGPoint(x: 8000, y: 8000), units: 2), w: CGFloat = 1000
        for b in [MapCamera(center: CGPoint(x: 20000, y: 18000), units: 1), MapCamera(center: CGPoint(x: 8000, y: 8000), units: 20), MapCamera(center: CGPoint(x: 8300, y: 8000), units: 2)] {
            let f = Flight(a, b, width: w)
            XCTAssertTrue(f.length.isFinite)
            let early = f.at(0.0001), late = f.at(0.9999)
            XCTAssertEqual(early.center.x, a.center.x, accuracy: 10); XCTAssertEqual(early.units, a.units, accuracy: 0.05)
            XCTAssertEqual(late.center.x, b.center.x, accuracy: 10); XCTAssertEqual(late.center.y, b.center.y, accuracy: 10); XCTAssertEqual(late.units, b.units, accuracy: 0.05)
        }
        // a long trip pulls back on the way
        XCTAssertGreaterThan(Flight(a, MapCamera(center: CGPoint(x: 20000, y: 18000), units: 2), width: w).at(0.5).units, 4)
    }
    /// A tapped pin slides out from under the card that comes up over it, and no further.
    func testShowingMovesOnlyAsFarAsNeeded() {
        let c = MapCamera(center: CGPoint(x: 10000, y: 10000), units: 2), clear = EdgeInsets(top: 60, leading: 24, bottom: 300, trailing: 24)
        XCTAssertEqual(c.showing(c.world(CGPoint(x: 500, y: 200), in: size), in: size, clear: clear, margin: 30), c, "already in sight")
        let p = c.world(CGPoint(x: 500, y: 550), in: size), moved = c.showing(p, in: size, clear: clear, margin: 30)
        XCTAssertEqual(moved.screen(p, in: size).y, size.height - 330, accuracy: 0.01); XCTAssertEqual(moved.screen(p, in: size).x, 500, accuracy: 0.01)
        XCTAssertEqual(moved.units, c.units)
        let tight = c.showing(p, in: size, clear: EdgeInsets(top: 400, leading: 0, bottom: 300, trailing: 0), margin: 30)       // no room at all: the middle of what's left
        XCTAssertTrue(tight.center.y.isFinite)
    }
}
