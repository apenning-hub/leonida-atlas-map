import Foundation
import CoreGraphics
import SwiftUI      // EdgeInsets

/// The whole game world is a 32768-unit square centred on 0, x east and y north. "World" points below are the same
/// square measured from its top-left corner with y down, which is how the map imagery is laid out.
enum GameWorld {
    static let size: CGFloat = 32768
    static let half: CGFloat = 16384
    static func point(x: Double, y: Double) -> CGPoint { CGPoint(x: x + half, y: half - y) }
    /// Roughly the island: x -10600...4200, y -9200...9800.
    static let island = CGRect(x: half - 10600, y: half - 9800, width: 14800, height: 19000)
}

/// Where the map is looking: a centre in world points, and how many game units one screen point covers.
struct MapCamera: Equatable {
    static let closest: CGFloat = 0.4, farthest: CGFloat = 80
    var center: CGPoint
    var units: CGFloat

    func screen(_ p: CGPoint, in s: CGSize) -> CGPoint {
        CGPoint(x: (p.x - center.x) / units + s.width / 2, y: (p.y - center.y) / units + s.height / 2)
    }
    func world(_ p: CGPoint, in s: CGSize) -> CGPoint {
        CGPoint(x: center.x + (p.x - s.width / 2) * units, y: center.y + (p.y - s.height / 2) * units)
    }
    func visible(in s: CGSize) -> CGRect {
        CGRect(x: center.x - s.width * units / 2, y: center.y - s.height * units / 2, width: s.width * units, height: s.height * units)
    }

    /// Zoom by `factor` (> 1 is closer), keeping whatever is under `at` where it is.
    mutating func zoom(_ factor: CGFloat, at p: CGPoint, in s: CGSize) {
        let w = world(p, in: s)
        units = min(Self.farthest, max(Self.closest, units / factor))
        center = CGPoint(x: w.x - (p.x - s.width / 2) * units, y: w.y - (p.y - s.height / 2) * units)
    }

    /// Moved just enough, at the same zoom, for a world point to be `margin` clear of what covers the edges.
    func showing(_ p: CGPoint, in s: CGSize, clear e: EdgeInsets, margin: CGFloat) -> MapCamera {
        let q = screen(p, in: s)
        func off(_ v: CGFloat, _ lo: CGFloat, _ hi: CGFloat) -> CGFloat { lo > hi ? v - (lo + hi) / 2 : v < lo ? v - lo : v > hi ? v - hi : 0 }
        let dx = off(q.x, e.leading + margin, s.width - e.trailing - margin), dy = off(q.y, e.top + margin, s.height - e.bottom - margin)
        return MapCamera(center: CGPoint(x: center.x + dx * units, y: center.y + dy * units), units: units)
    }

    /// Frame `r` inside the part of the view not covered by the panel and tab bar.
    static func fitting(_ r: CGRect, in s: CGSize, top: CGFloat, left: CGFloat, bottom: CGFloat, right: CGFloat) -> MapCamera {
        let w = max(80, s.width - left - right), h = max(80, s.height - top - bottom)
        let u = min(farthest, max(closest, max(r.width / w, r.height / h)))
        return MapCamera(center: CGPoint(x: r.midX - (left - right) / 2 * u, y: r.midY - (top - bottom) / 2 * u), units: u)
    }
}

/// The smoothest way from one view to another: pulls back, travels, and comes in again (van Wijk & Nuij, 2003).
struct Flight {
    let from: MapCamera, to: MapCamera
    /// How far it feels, for choosing a duration.
    let length: CGFloat
    private let w0: CGFloat, d: CGFloat, r0: CGFloat, width: CGFloat
    private static let rho: CGFloat = 1.35

    init(_ a: MapCamera, _ b: MapCamera, width: CGFloat) {
        from = a; to = b; self.width = width
        let rho = Self.rho, w1 = b.units * width
        w0 = a.units * width
        let far = hypot(b.center.x - a.center.x, b.center.y - a.center.y)
        if far < w0 * 0.002 || far < w1 * 0.002 {
            d = 0; r0 = 0; length = abs(log(w1 / w0)) / rho
        } else {
            d = far
            let r2 = rho * rho, f = r2 * r2 * far * far
            let b0 = (w1 * w1 - w0 * w0 + f) / (2 * w0 * r2 * far), b1 = (w1 * w1 - w0 * w0 - f) / (2 * w1 * r2 * far)
            r0 = -asinh(b0)
            length = (-asinh(b1) - r0) / rho
        }
    }

    /// `t` runs 0...1.
    func at(_ t: CGFloat) -> MapCamera {
        if t >= 1 { return to }
        if t <= 0 { return from }
        let rho = Self.rho
        if d == 0 {
            let u = from.units * pow(to.units / from.units, t)
            return MapCamera(center: CGPoint(x: from.center.x + (to.center.x - from.center.x) * t, y: from.center.y + (to.center.y - from.center.y) * t), units: u)
        }
        let s = t * length
        let gone = w0 / (rho * rho) * (cosh(r0) * tanh(rho * s + r0) - sinh(r0)) / d
        let w = w0 * cosh(r0) / cosh(rho * s + r0)
        return MapCamera(center: CGPoint(x: from.center.x + (to.center.x - from.center.x) * gone, y: from.center.y + (to.center.y - from.center.y) * gone), units: min(MapCamera.farthest, w / width))
    }
}
