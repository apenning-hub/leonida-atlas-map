import Foundation

/// Directions you can follow on the in-game map: from a shop icon or a landmark, so far, that way.
struct Bearing: Equatable {
    let from: MapItem
    /// In game units, which are metres.
    let metres: Double
    /// Clockwise from north, from the landmark to the thing.
    let degrees: Double

    init(from: MapItem, x: Double, y: Double) {
        self.from = from
        let dx = x - from.x, dy = y - from.y
        metres = hypot(dx, dy)
        degrees = (atan2(dx, dy) * 180 / .pi + 360).truncatingRemainder(dividingBy: 360)
    }
    /// The way from (x, y) to `to`.
    init(x: Double, y: Double, to: CGPoint) {
        let blank = MapItem(ref: "", kind: .landmark, name: "", cat: "", catName: "", district: "", desc: "", x: x, y: y, community: false, approximate: false, sName: "")
        self.init(from: blank, x: to.x, y: to.y)
    }
    static let names = ["north", "north-east", "east", "south-east", "south", "south-west", "west", "north-west"]
    static let short = ["N", "NE", "E", "SE", "S", "SW", "W", "NW"]
    private var slice: Int { Int((degrees / 45).rounded()) % 8 }
    var direction: String { Self.names[slice] }
    var distance: String { Self.format(metres) }
    static func format(_ m: Double) -> String {
        m < 1000 ? "\(Int((m / 10).rounded()) * 10) m" : (m / 1000).formatted(.number.precision(.fractionLength(1))) + " km"
    }
    /// "240 m north-east of Iron & Oak"
    var text: String { metres < 25 ? "Right by \(from.name)" : "\(distance) \(direction) of \(from.name)" }
    var compact: String { metres < 25 ? "here" : "\(distance) \(Self.short[slice])" }
}

struct Finder {
    /// Places that have their own icon on the in-game map, so they're quick to spot there.
    private static let icons: Set<String> = ["shop:ammu-nation", "shop:clothes-shop", "shop:mod-shop", "shop:gas-station", "shop:car-wash", "shop:tattoo-parlour", "shop:hair-salon", "civic:hospital", "civic:police-station",
                                             "civic:fire-station", "transport:airport", "transport:station", "transport:marina", "transport:ferry", "store:convenience-store", "store:liquor-store", "safehouse", "fence", "leisure:golf", "leisure:gym", "food:nightclub"]
    private let iconic: [MapItem], landmarks: [MapItem]

    init(_ data: AtlasData) {
        iconic = data.items.filter { Self.icons.contains($0.cat) && !$0.approximate }
        let vague = ["demolished", "cancelled", "unconfirmed", "construction"]
        landmarks = data.items.filter { i in
            if i.cat == "building:landmark" { return true }
            return i.kind == .landmark && i.name.count > 3 && !i.name.contains("?") && i.name != "Bus Stop" && !vague.contains { i.desc.contains($0) }
        }
    }

    /// The nearest in-game icon and the nearest landmark.
    func near(_ item: MapItem) -> (icon: Bearing?, landmark: Bearing?) {
        func best(_ all: [MapItem], skip: String? = nil) -> Bearing? {
            var b: MapItem?, d = Double.infinity
            for i in all where i.ref != item.ref && i.name != item.name && i.name != skip {
                let m = hypot(i.x - item.x, i.y - item.y)
                if m < d { d = m; b = i }
            }
            return b.map { Bearing(from: $0, x: item.x, y: item.y) }
        }
        let i = best(iconic)
        return (i, best(landmarks, skip: i?.from.name))
    }

    /// A short trip through up to `limit` of `items`, starting near (x, y): nearest next, then straightened out.
    static func route(_ items: [MapItem], x: Double, y: Double, limit: Int = 25) -> [MapItem] {
        var left = items, out: [MapItem] = [], at = (x, y)
        while out.count < limit, !left.isEmpty {
            let k = left.indices.min { hypot(left[$0].x - at.0, left[$0].y - at.1) < hypot(left[$1].x - at.0, left[$1].y - at.1) }!
            let n = left.remove(at: k)
            out.append(n); at = (n.x, n.y)
        }
        // undo any crossings (2-opt, fixed start)
        func d(_ a: (Double, Double), _ b: (Double, Double)) -> Double { hypot(a.0 - b.0, a.1 - b.1) }
        func p(_ i: Int) -> (Double, Double) { i < 0 ? (x, y) : (out[i].x, out[i].y) }
        var better = out.count > 2, rounds = 0
        while better, rounds < 30 {
            better = false; rounds += 1
            for i in 0..<(out.count - 1) { for j in (i + 1)..<out.count {
                let was = d(p(i - 1), p(i)) + (j + 1 < out.count ? d(p(j), p(j + 1)) : 0)
                let now = d(p(i - 1), p(j)) + (j + 1 < out.count ? d(p(i), p(j + 1)) : 0)
                if now < was - 0.001 { out[i...j].reverse(); better = true }
            } }
        }
        return out
    }
}

/// A trip through several places, ticking them off on the way.
struct Run: Equatable {
    var stops: [MapItem]
    var at = 0
    /// Set when it’s the whole lot in the quickest order, against the clock.
    var tour: Tour?
    var started: Date?
    var took: Double?
    var stop: MapItem? { stops.indices.contains(at) ? stops[at] : nil }
    var done: Bool { at >= stops.count }
    static func clock(_ s: Double) -> String { Duration.seconds(Int(s)).formatted(.time(pattern: s < 3600 ? .minuteSecond : .hourMinuteSecond)) }
}
