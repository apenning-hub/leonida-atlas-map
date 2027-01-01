import Foundation
import CoreGraphics
import CoreText

/// One 1024-px square of the map. At zoom z the world is 2^z squares across (z = 2...6).
struct TileKey: Hashable {
    let z: Int, x: Int, y: Int
    var rect: CGRect { let s = GameWorld.size / CGFloat(1 << z); return CGRect(x: CGFloat(x) * s, y: CGFloat(y) * s, width: s, height: s) }
}

enum MapTheme: Int, Sendable { case light, dark
    /// The folder of pictures this look uses.
    var folder: String { self == .dark ? "night" : "day" }
}

/// Which pictures the map is made of; `atlas` unless the player chooses. `game` is the in-game map (gtadb.org's tiles, `tiles/game`); `atlas` is our own
/// drawn map (`tiles/day` and `tiles/night`). The game map has one set of pictures, shown darker at night.
enum MapStyle: String, Sendable, CaseIterable, Identifiable { case atlas, game
    var id: String { rawValue }
    var title: String { self == .game ? "Game Map" : "Atlas Drawn" }
    /// The UserDefaults key (Settings writes it with @AppStorage).
    static let key = "mapStyle"
    static var saved: MapStyle { MapStyle(rawValue: UserDefaults.standard.string(forKey: key) ?? "") ?? .atlas }
}

/// Colours for what is drawn over the map pictures: district borders, names and road shields. The same ones as the web map (web/app.js, THEMES).
struct MapPalette: Sendable {
    let sea: CGColor
    let border: CGColor, text: CGColor, water: CGColor, halo: CGColor
    let shieldFill: CGColor, shieldEdge: CGColor, shieldText: CGColor

    private static func c(_ hex: UInt32, _ a: CGFloat = 1) -> CGColor {
        CGColor(srgbRed: CGFloat((hex >> 16) & 255) / 255, green: CGFloat((hex >> 8) & 255) / 255, blue: CGFloat(hex & 255) / 255, alpha: a)
    }
    private static func day(_ sea: UInt32) -> MapPalette {
        MapPalette(sea: c(sea), border: c(0x77716A, 0.55), text: c(0x2B2B2B), water: c(0x12455F), halo: c(0xFFFFFF, 0.9), shieldFill: c(0xFFFFFF), shieldEdge: c(0x6B6B6B), shieldText: c(0x222222))
    }
    private static func night(_ sea: UInt32) -> MapPalette {
        MapPalette(sea: c(sea), border: c(0x99A1AA, 0.55), text: c(0xF2F2F2), water: c(0x9CCDEC), halo: c(0x000000, 0.8), shieldFill: c(0x3B4048), shieldEdge: c(0x8B9097), shieldText: c(0xE6E8EA))
    }
    static let light = day(0x8CC2DC), dark = night(0x0A1C27), gameLight = day(0x2E8FB0), gameDark = night(0x174858)
    static func of(_ t: MapTheme, _ style: MapStyle = .atlas) -> MapPalette {
        style == .game ? (t == .dark ? gameDark : gameLight) : (t == .dark ? dark : light)
    }
}

/// District borders, drawn onto the map pictures on the device, and the names of the regions and road numbers for `MapLabels`.
final class MapOverlay: @unchecked Sendable {
    /// A stretch of border. `big`: between counties, or the city limits of Vice City and Vice Beach.
    struct Border: Sendable { let big: Bool; let line: [CGPoint]; let box: CGRect }

    /// Region names and road shields.
    let names: [MapLabel]
    private let lock = NSLock()
    private var borders: [Border] = []
    private var outlinesOn = MapOverlay.outlinesSaved
    /// The UserDefaults key for the "Area outlines" setting (on unless turned off).
    static let outlinesKey = "areaOutlines"
    static var outlinesSaved: Bool { UserDefaults.standard.object(forKey: outlinesKey) as? Bool ?? true }
    /// District borders on or off. Returns whether that changed anything.
    func setShowOutlines(_ on: Bool) -> Bool { lock.lock(); defer { lock.unlock() }; guard on != outlinesOn else { return false }; outlinesOn = on; return true }

    init(regions: [(name: String, u: Double, v: Double)], shields: [(ref: String, x: Double, y: Double)]) {
        names = regions.map { MapLabel(text: $0.name.uppercased(), at: CGPoint(x: $0.u * 32, y: $0.v * 32), kind: .region) }
            + shields.map { MapLabel(text: $0.ref, at: GameWorld.point(x: $0.x, y: $0.y), kind: .shield) }
    }

    /// The bundled data, parsed once. Call it off the main thread.
    static let shared: MapOverlay? = {
        guard let v = Bundle.main.url(forResource: "vector", withExtension: "json") else { return nil }
        return load(vector: v, roads: Bundle.main.url(forResource: "roads", withExtension: "json"))
    }()

    /// `vector.json` gives the region names; `roads.json` the road shields.
    static func load(vector: URL, roads: URL?) -> MapOverlay? {
        struct V: Decodable { struct R: Decodable { let name: String; let u: Double; let v: Double }; let regions: [R] }
        struct Rd: Decodable { struct S: Decodable { let ref: String; let x: Double; let y: Double }; let shields: [S] }
        guard let v = (try? Data(contentsOf: vector)).flatMap({ try? JSONDecoder().decode(V.self, from: $0) }) else { return nil }
        let s = roads.flatMap { try? Data(contentsOf: $0) }.flatMap { try? JSONDecoder().decode(Rd.self, from: $0) }
        return MapOverlay(regions: v.regions.map { ($0.name, $0.u, $0.v) }, shields: (s?.shields ?? []).map { ($0.ref, $0.x, $0.y) })
    }

    /// The districts. They arrive with the places, after the map itself.
    func setDistricts(_ s: [DistrictSection]) { let b = Self.borders(s); lock.lock(); borders = b; lock.unlock() }

    /// Each border once (neighbours share their edges), and none out at sea.
    static func borders(_ all: [DistrictSection]) -> [Border] {
        struct Edge: Hashable { let a: CGPoint, b: CGPoint; init(_ p: CGPoint, _ q: CGPoint) { (a, b) = (p.x, p.y) < (q.x, q.y) ? (p, q) : (q, p) } }
        let rings = all.map { s in s.points.compactMap { $0.count >= 2 ? GameWorld.point(x: $0[0], y: $0[1]) : nil } }
        func edges(_ r: [CGPoint]) -> [(CGPoint, CGPoint)] { r.count > 2 ? Array(zip(r, r.dropFirst() + r.prefix(1))) : [] }
        var sides: [Edge: [DistrictSection]] = [:]
        for (s, r) in zip(all, rings) { for (a, b) in edges(r) { sides[Edge(a, b), default: []].append(s) } }
        var runs: [(big: Bool, line: [CGPoint])] = []
        for r in rings {
            var going = false
            for (a, b) in edges(r) {
                guard let s = sides.removeValue(forKey: Edge(a, b)), s.count > 1, s.allSatisfy({ $0.county?.isEmpty == false }) else { going = false; continue }
                let big = s[0].county != s[1].county || s[0].municipality != s[1].municipality
                if going, runs[runs.count - 1].big == big { runs[runs.count - 1].line.append(b) } else { runs.append((big, [a, b])); going = true }
            }
        }
        return runs.map { r in
            let xs = r.line.map(\.x), ys = r.line.map(\.y)
            return Border(big: r.big, line: r.line, box: CGRect(x: xs.min()!, y: ys.min()!, width: xs.max()! - xs.min()!, height: ys.max()! - ys.min()!))
        }
    }

    /// The borders to draw in this part of the world: from far out only the big ones.
    private func borders(in r: CGRect, zoom: CGFloat) -> [Border] {
        lock.lock(); defer { lock.unlock() }
        return outlinesOn ? borders.filter { ($0.big || zoom >= 2.5) && $0.box.insetBy(dx: -1, dy: -1).intersects(r) } : []
    }
    /// Is there anything to draw? (Open sea with nothing on it can share one picture.)
    func hasContent(_ r: CGRect, zoom: Int) -> Bool { !borders(in: r, zoom: CGFloat(zoom)).isEmpty }

    /// Draws any part of the world into a `width` x `height` pixel context, on top of whatever is there.
    /// The borders are small faint dots: a line or a dash down a highway or across the bay reads as a road, a railway or a ferry.
    func render(rect: CGRect, theme: MapTheme, style: MapStyle = .atlas, into ctx: CGContext, width: Int, height: Int) {
        let k = CGFloat(width) / rect.width                      // pixels per game unit
        let zoom = log2(max(k, 1e-6) * 32)                      // the equivalent tile zoom
        let dot = (2.4 + min(zoom, 4) * 0.25) / k
        ctx.saveGState()
        ctx.translateBy(x: 0, y: CGFloat(height)); ctx.scaleBy(x: 1, y: -1)         // world points run down the page
        ctx.scaleBy(x: k, y: k); ctx.translateBy(x: -rect.minX, y: -rect.minY)
        ctx.setStrokeColor(MapPalette.of(theme, style).border); ctx.setLineWidth(dot); ctx.setLineCap(.round)
        ctx.setLineDash(phase: 0, lengths: [dot * 0.01, dot * 3.4])
        for b in borders(in: rect.insetBy(dx: -dot, dy: -dot), zoom: zoom) { ctx.addLines(between: b.line); ctx.strokePath() }
        ctx.restoreGState()
    }
}
