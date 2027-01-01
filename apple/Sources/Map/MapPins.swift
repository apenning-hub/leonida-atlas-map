import Foundation
import CoreGraphics

/// A pin on the map: one place, or from far out a numbered group of them.
struct MapPin: Sendable {
    let at: CGPoint, items: [MapItem], item: MapItem?       // `at`: on the map
    var radius: CGFloat = 13                                // screen points
    /// The same pin or group keeps its layer when the grouping changes.
    var key: String { item?.ref ?? "\(items.count)/\(items.first?.ref ?? "")/\(Int(at.x)),\(Int(at.y))/\(radius)" }

    static func singles(_ items: [MapItem]) -> [MapPin] { items.map { MapPin(at: GameWorld.point(x: $0.x, y: $0.y), items: [$0], item: $0) } }

    /// Two steps per doubling of the zoom, higher is further out. A phone showing all of Leonida is at 11, and at 13 zoomed right out.
    static func level(_ units: CGFloat) -> Int { Int((log2(units) * 2).rounded()) }
    /// Game units per point at the far end of a step, where it's most crowded.
    static func far(_ level: Int) -> CGFloat { min(MapCamera.farthest, pow(2, (CGFloat(level) + 0.5) / 2)) }

    private struct Cell: Hashable { let x: Int, y: Int }
    private static let round: [CGPoint] = stride(from: 2, through: 56, by: 2).flatMap { d in stride(from: 0, to: 2 * CGFloat.pi, by: .pi / 15).map { CGPoint(x: d * cos($0), y: d * sin($0)) } }     // nearest first

    /// The places in numbered groups. A group stands in the middle of its places, or, where that is under an area's name or a bigger group, beside it: the number has to be readable.
    /// With no room near there it joins the next group. `names`: where the areas' titles and names are at the far end of the step, in screen points.
    static func groups(_ items: [MapItem], _ level: Int, names: [CGRect] = []) -> [MapPin] {
        let side = 52 * pow(2, CGFloat(level) / 2), units = far(level), r: CGFloat = level > 9 ? 12 : 16       // smaller on a phone showing all of Leonida, or there is no room for them and the names
        var cells: [Cell: [MapItem]] = [:]
        for i in items { let p = GameWorld.point(x: i.x, y: i.y); cells[Cell(x: Int(p.x / side), y: Int(p.y / side)), default: []].append(i) }
        let all = cells.values.map { g in
            let x = g.reduce(0) { $0 + $1.x } / Double(g.count), y = g.reduce(0) { $0 + $1.y } / Double(g.count)
            return MapPin(at: GameWorld.point(x: x, y: y), items: g, item: g.count == 1 ? g[0] : nil, radius: g.count == 1 ? 13 : r)
        }

        var out: [MapPin] = [], taken: [Cell: [(at: CGPoint, radius: CGFloat)]] = [:]
        func onScreen(_ p: MapPin) -> CGPoint { CGPoint(x: p.at.x / units, y: p.at.y / units) }
        func put(_ p: MapPin, _ c: CGPoint) { out.append(p); taken[Cell(x: Int(c.x / 32), y: Int(c.y / 32)), default: []].append((c, p.radius)) }
        func free(_ c: CGPoint, gap: CGFloat = 1) -> Bool {
            if names.contains(where: { hypot(max($0.minX - c.x, 0, c.x - $0.maxX), max($0.minY - c.y, 0, c.y - $0.maxY)) < r + gap }) { return false }
            let x = Int(c.x / 32), y = Int(c.y / 32)
            return !(x - 1...x + 1).contains { i in (y - 1...y + 1).contains { j in taken[Cell(x: i, y: j)]?.contains { hypot($0.at.x - c.x, $0.at.y - c.y) < r + $0.radius + gap } == true } }
        }
        func join(_ p: MapPin, within: CGFloat) -> Bool {
            let c = onScreen(p), near = out.indices.filter { out[$0].item == nil }.map { ($0, hypot(onScreen(out[$0]).x - c.x, onScreen(out[$0]).y - c.y)) }.min { $0.1 < $1.1 }
            guard let (i, d) = near, d < within else { return false }
            out[i] = MapPin(at: out[i].at, items: out[i].items + p.items, item: nil, radius: r)
            return true
        }
        // a single place is never moved off its spot, but under a name it is counted with a group
        var hidden: [MapPin] = []
        for p in all where p.item != nil { let c = onScreen(p); if names.contains(where: { $0.insetBy(dx: -4, dy: -3).contains(c) }) { hidden.append(p) } else { put(p, c) } }
        var left: [MapPin] = []
        for p in all.filter({ $0.item == nil }).sorted(by: { ($1.items.count, $0.at.x, $0.at.y) < ($0.items.count, $1.at.x, $1.at.y) }) { let c = onScreen(p); if free(c, gap: 0) { put(p, c) } else { left.append(p) } }
        var lost: [MapPin] = []
        for p in left {
            let c = onScreen(p)
            if let d = round.first(where: { free(CGPoint(x: c.x + $0.x, y: c.y + $0.y)) }) {
                let to = CGPoint(x: c.x + d.x, y: c.y + d.y)
                put(MapPin(at: CGPoint(x: to.x * units, y: to.y * units), items: p.items, item: nil, radius: r), to)
            } else { lost.append(p) }
        }
        for p in lost where !join(p, within: .infinity) { out.append(p) }       // once all the others have their place, so that it is the nearest one
        for p in hidden where !join(p, within: 60) { out.append(p) }
        return out
    }
}

/// The cars to collect as stickers: where there's room for one.
enum Stickers {
    static let width: CGFloat = 70, pixels = 336       // points on the map, and how sharp: enough for the chosen one
    private static let crowded = 0.7
    static func size(_ i: CGImage, _ width: CGFloat) -> CGSize {
        let k = width / CGFloat(max(i.width, i.height * 3 / 2))
        return CGSize(width: CGFloat(i.width) * k, height: CGFloat(i.height) * k)
    }
    /// How far out (game units per point) each car wears its sticker: close up, once it is clear of the cars before it in the list, and of the others' pins too unless it's very close (`crowded`).
    /// The one left over in a full car park keeps its pin.
    static func room(_ items: [MapItem], art: Fanart = .shared) -> [String: CGFloat] {
        let all = items.filter { $0.cat == "vehicle" }, cars = all.filter { art.sticker($0.ref) != nil }
        var out: [String: CGFloat] = [:]
        func apart(_ a: MapItem, _ b: MapItem, _ w: Double, _ h: Double) -> Double { max(abs(a.x - b.x) / w, abs(a.y - b.y) / h) }
        for (i, c) in cars.enumerated() {
            let stickers = cars[..<i].reduce(1.9) { min($0, apart($1, c, Double(width), Double(width * 2 / 3))) }
            let pins = all.reduce(1.9) { $1.ref == c.ref ? $0 : min($0, apart($1, c, Double(width / 2 + 8), Double(width / 3 + 8))) }
            out[c.ref] = min(stickers, max(pins, crowded))
        }
        return out.filter { $0.value > Double(MapCamera.closest) }
    }
}
