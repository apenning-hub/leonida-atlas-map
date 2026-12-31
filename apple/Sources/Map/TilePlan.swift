import Foundation
import CoreGraphics

/// Which squares of the map to have in memory for a view: always everything on screen, then the same area one step
/// blurrier, then as much of the surroundings as there is room for. It never asks for more than `room`, so what the
/// store throws away is never something the map is about to ask for again.
struct TilePlan: Equatable {
    /// The zoom level whose squares are shown.
    let z: Int
    /// Squares of level `z`, nearest the middle first: the ones on screen, then the surroundings.
    let wanted: [TileKey]
    /// The level above, under what's on screen, so zooming back out never shows a smear.
    let parents: [TileKey]

    /// - Parameters:
    ///   - pixels: screen pixels per point.
    ///   - levels: the levels there are pictures for.
    ///   - warmZ: levels up to this one are always loaded, and aren't counted here.
    ///   - ahead: fetch the surroundings too (not in the middle of a zoom, when this level is about to be replaced).
    init(_ camera: MapCamera, in size: CGSize, pixels: CGFloat, levels: ClosedRange<Int>, warmZ: Int, ahead: Bool, room: Int, available: (TileKey) -> Bool) {
        let sharp = log2(32 * pixels / camera.units)
        let z = min(levels.upperBound, max(levels.lowerBound, Int((sharp - 0.35).rounded(.up))))
        let side = GameWorld.size / CGFloat(1 << z), last = (1 << z) - 1
        let view = camera.visible(in: size)
        func squares(_ r: CGRect) -> [TileKey] {
            func range(_ a: CGFloat, _ b: CGFloat) -> ClosedRange<Int> {
                let lo = min(last, max(0, Int(floor(a / side)))), hi = min(last, max(0, Int(floor(b / side))))
                return lo...max(lo, hi)
            }
            func far(_ t: TileKey) -> CGFloat { hypot(t.rect.midX - view.midX, t.rect.midY - view.midY) }
            return range(r.minY, r.maxY).flatMap { y in range(r.minX, r.maxX).map { TileKey(z: z, x: $0, y: y) } }
                .filter(available).sorted { far($0) < far($1) }
        }
        let onScreen = squares(view)
        var above: [TileKey] = [], had = Set<TileKey>()
        if z - 1 > warmZ {
            for t in onScreen { let p = TileKey(z: z - 1, x: t.x / 2, y: t.y / 2); if had.insert(p).inserted, available(p) { above.append(p) } }
        }
        var all = onScreen
        if ahead {        // a margin of half a screen, at most one square
            let seen = Set(onScreen), left = max(0, room - onScreen.count - above.count)
            all += squares(view.insetBy(dx: -min(view.width * 0.5, side), dy: -min(view.height * 0.5, side))).filter { !seen.contains($0) }.prefix(left)
        }
        self.z = z; wanted = all; parents = above
    }

    /// What to throw away to get down to `n` squares: the longest unused first, but never the warm levels or anything
    /// the map wants right now, even if that leaves more than `n`.
    static func evict(_ lastUsed: [TileKey: Int], downTo n: Int, warmZ: Int, wanted: Set<TileKey>) -> [TileKey] {
        guard lastUsed.count > n else { return [] }
        return lastUsed.filter { $0.key.z > warmZ && !wanted.contains($0.key) }.sorted { $0.value < $1.value }.prefix(lastUsed.count - n).map(\.key)
    }
}
