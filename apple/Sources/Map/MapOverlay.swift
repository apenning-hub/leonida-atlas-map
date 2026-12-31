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

/// Which pictures the map is made of. `game` is the in-game map (gtadb.org's tiles, `tiles/game`); `atlas` is our own
/// drawn map (`tiles/day` and `tiles/night`). The game map has one set of pictures, shown darker at night.
enum MapStyle: String, Sendable, CaseIterable, Identifiable { case game, atlas
    var id: String { rawValue }
    var title: String { self == .game ? "Game Map" : "Atlas Drawn" }
    /// The UserDefaults key (Settings writes it with @AppStorage).
    static let key = "mapStyle"
    static var saved: MapStyle { MapStyle(rawValue: UserDefaults.standard.string(forKey: key) ?? "") ?? .game }
}

/// Colours for what is drawn over the map pictures: district lines, labels and road shields.
struct MapPalette: Sendable {
    let sea: CGColor
    let district: CGColor, districtText: CGColor, regionText: CGColor, halo: CGColor
    let shieldFill: CGColor, shieldText: CGColor

    private static func c(_ hex: UInt32, _ a: CGFloat = 1) -> CGColor {
        CGColor(srgbRed: CGFloat((hex >> 16) & 255) / 255, green: CGFloat((hex >> 8) & 255) / 255, blue: CGFloat(hex & 255) / 255, alpha: a)
    }
    static let light = MapPalette(
        sea: c(0x8CC2DC),
        district: c(0x8A8794, 0.55), districtText: c(0x6B6B76), regionText: c(0x8A8A95), halo: c(0xF3F0E8, 0.85),
        shieldFill: c(0xFFFFFF), shieldText: c(0x3A3A40))
    static let dark = MapPalette(
        sea: c(0x0A1C27),
        district: c(0x8A87A0, 0.5), districtText: c(0x9A9AA4), regionText: c(0x7E7E88), halo: c(0x23262A, 0.85),
        shieldFill: c(0x3A3D42), shieldText: c(0xE6E6EA))
    /// Over the game map by day: its ground is mid-toned and colourful, so names are darker with a white halo.
    static let gameLight = MapPalette(
        sea: c(0x2E8FB0),
        district: c(0xFFFFFF, 0.6), districtText: c(0x2B2B33), regionText: c(0x2B2B33), halo: c(0xFFFFFF, 0.85),
        shieldFill: c(0xFFFFFF), shieldText: c(0x3A3A40))
    static let gameDark = MapPalette(
        sea: c(0x174858),
        district: c(0xFFFFFF, 0.4), districtText: c(0xE6E8EA), regionText: c(0xF2F2F2), halo: c(0x000000, 0.7),
        shieldFill: c(0x3A3D42), shieldText: c(0xE6E6EA))
    static func of(_ t: MapTheme, _ style: MapStyle = .atlas) -> MapPalette {
        style == .game ? (t == .dark ? gameDark : gameLight) : (t == .dark ? dark : light)
    }
}

/// What goes on top of the map pictures: dashed district outlines, region and district names and road shields.
/// They are drawn on the device, in world space, so a name that crosses the edge of a square carries on into the next.
final class MapOverlay: @unchecked Sendable {
    struct Outline: Sendable { let name: String; let ring: [CGPoint]; let box: CGRect }
    struct Region: Sendable { let name: String; let at: CGPoint }
    struct Shield: Sendable { let ref: String; let at: CGPoint }

    private let regions: [Region]
    private let shields: [Shield]
    private let lock = NSLock()
    private var outlines: [Outline] = []
    private var outlinesOn = MapOverlay.outlinesSaved
    /// The UserDefaults key for the "Area outlines" setting (on unless turned off).
    static let outlinesKey = "areaOutlines"
    static var outlinesSaved: Bool { UserDefaults.standard.object(forKey: outlinesKey) as? Bool ?? true }
    /// Dashed district outlines on or off. Returns whether that changed anything.
    func setShowOutlines(_ on: Bool) -> Bool { lock.lock(); defer { lock.unlock() }; guard on != outlinesOn else { return false }; outlinesOn = on; return true }
    private var showOutlines: Bool { lock.lock(); defer { lock.unlock() }; return outlinesOn }

    init(regions: [(name: String, u: Double, v: Double)], shields: [(ref: String, x: Double, y: Double)]) {
        self.regions = regions.map { Region(name: $0.name, at: CGPoint(x: $0.u * 32, y: $0.v * 32)) }
        self.shields = shields.map { Shield(ref: $0.ref, at: GameWorld.point(x: $0.x, y: $0.y)) }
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

    /// District outlines, in game coordinates. They arrive with the places, after the map itself.
    func setOutlines(_ named: [(name: String, points: [[Double]])]) {
        let o = named.compactMap { n -> Outline? in
            let ring = n.points.compactMap { $0.count >= 2 ? GameWorld.point(x: $0[0], y: $0[1]) : nil }
            guard ring.count > 2 else { return nil }
            let xs = ring.map(\.x), ys = ring.map(\.y)
            return Outline(name: n.name, ring: ring, box: CGRect(x: xs.min()!, y: ys.min()!, width: xs.max()! - xs.min()!, height: ys.max()! - ys.min()!))
        }
        lock.lock(); outlines = o; lock.unlock()
    }
    private var currentOutlines: [Outline] { lock.lock(); defer { lock.unlock() }; return outlines }

    /// Is there anything to draw in this part of the world? (Open sea with nothing on it can share one picture.)
    func hasContent(_ r: CGRect, zoom: Int) -> Bool {
        let wide = r.insetBy(dx: -300, dy: -300)
        if zoom >= 1 && zoom < 5 && !regions.isEmpty && regions.contains(where: { wide.contains($0.at) }) { return true }
        if zoom >= 3 && shields.contains(where: { wide.contains($0.at) }) { return true }
        return zoom >= 2 && showOutlines && currentOutlines.contains { $0.box.intersects(wide) }
    }

    /// Draws any part of the world into a `width` x `height` pixel context, on top of whatever is there.
    func render(rect: CGRect, theme: MapTheme, style: MapStyle = .atlas, into ctx: CGContext, width: Int, height: Int) {
        let pal = MapPalette.of(theme, style)
        let k = CGFloat(width) / rect.width                      // pixels per game unit
        let zoom = log2(max(k, 1e-6) * 32)                      // the equivalent tile zoom
        ctx.saveGState()
        ctx.translateBy(x: 0, y: CGFloat(height)); ctx.scaleBy(x: 1, y: -1)         // world points run down the page
        ctx.scaleBy(x: k, y: k); ctx.translateBy(x: -rect.minX, y: -rect.minY)
        ctx.setLineJoin(.round); ctx.setLineCap(.round)
        let px = 1 / k                                           // one pixel, in game units
        let view = rect.insetBy(dx: -40 * px, dy: -40 * px)
        let outlines = currentOutlines
        if zoom >= 2.5 && showOutlines {
            ctx.setStrokeColor(pal.district); ctx.setLineWidth(max(1, 0.6 + zoom * 0.1) * px)
            ctx.setLineDash(phase: 0, lengths: [6 * px, 5 * px])
            for o in outlines where o.box.intersects(view) { ctx.addLines(between: o.ring); ctx.closePath(); ctx.strokePath() }
            ctx.setLineDash(phase: 0, lengths: [])
        }
        if zoom >= 1.2 && zoom < 4.4 { for r in regions { text(r.name.uppercased(), at: r.at, size: 11 + zoom * 1.5, color: pal.regionText, halo: pal.halo, spaced: 3, k: k, in: view, ctx) } }
        if zoom >= 4.2 {
            for o in outlines where o.box.intersects(view) && o.box.width * k > 50 {
                text(o.name, at: CGPoint(x: o.box.midX, y: o.box.midY), size: min(15, 9 + (zoom - 4) * 1.2), color: pal.districtText, halo: pal.halo, spaced: 0, k: k, in: view, ctx, fit: o.box.width * k * 0.95)
            }
        }
        if zoom >= 3.5 { for s in shields where view.contains(s.at) { shield(s, size: min(13, 8 + (zoom - 3) * 1.2), pal, k, ctx) } }
        ctx.restoreGState()
    }

    private func line(_ s: String, _ size: CGFloat, _ color: CGColor, _ spaced: CGFloat, bold: Bool = false) -> CTLine {
        let font = CTFontCreateUIFontForLanguage(bold ? .emphasizedSystem : .system, size, nil) ?? CTFontCreateWithName("Helvetica" as CFString, size, nil)
        var attrs: [CFString: Any] = [kCTFontAttributeName: font, kCTForegroundColorAttributeName: color]
        if spaced > 0 { attrs[kCTKernAttributeName] = spaced }
        return CTLineCreateWithAttributedString(NSAttributedString(string: s, attributes: attrs as [NSAttributedString.Key: Any]))
    }

    /// Text in world space, so a label that crosses the edge of a tile continues in the next one.
    private func text(_ s: String, at p: CGPoint, size: CGFloat, color: CGColor, halo: CGColor, spaced: CGFloat, k: CGFloat, in view: CGRect, _ ctx: CGContext, fit: CGFloat? = nil) {
        let reach = CGFloat(s.count) * (size + spaced) * 0.7 / k
        guard abs(p.x - view.midX) < view.width / 2 + reach, abs(p.y - view.midY) < view.height / 2 + size * 2 / k else { return }
        let l = line(s, size, color, spaced), w = CGFloat(CTLineGetTypographicBounds(l, nil, nil, nil))
        if let fit, w > fit { return }
        let hl = line(s, size, halo, spaced)
        ctx.saveGState()
        ctx.translateBy(x: p.x, y: p.y); ctx.scaleBy(x: 1 / k, y: -1 / k)                // back to pixels, upright
        ctx.setTextDrawingMode(.fill)
        for (dx, dy) in [(-1.2, 0.0), (1.2, 0), (0, -1.2), (0, 1.2), (-0.9, -0.9), (0.9, 0.9), (-0.9, 0.9), (0.9, -0.9)] {
            ctx.textPosition = CGPoint(x: -w / 2 + dx, y: -size * 0.3 + dy); CTLineDraw(hl, ctx)
        }
        ctx.textPosition = CGPoint(x: -w / 2, y: -size * 0.3); CTLineDraw(l, ctx)
        ctx.restoreGState()
    }

    private func shield(_ s: Shield, size: CGFloat, _ pal: MapPalette, _ k: CGFloat, _ ctx: CGContext) {
        let l = line(s.ref, size, pal.shieldText, 0, bold: true), w = CGFloat(CTLineGetTypographicBounds(l, nil, nil, nil))
        ctx.saveGState()
        ctx.translateBy(x: s.at.x, y: s.at.y); ctx.scaleBy(x: 1 / k, y: -1 / k)
        let box = CGRect(x: -w / 2 - 4, y: -size * 0.75, width: w + 8, height: size * 1.5)
        ctx.setFillColor(pal.shieldFill); ctx.setStrokeColor(pal.shieldText); ctx.setLineWidth(1)
        let rr = CGPath(roundedRect: box, cornerWidth: 4, cornerHeight: 4, transform: nil)
        ctx.addPath(rr); ctx.drawPath(using: .fillStroke)
        ctx.textPosition = CGPoint(x: -w / 2, y: -size * 0.3); CTLineDraw(l, ctx)
        ctx.restoreGState()
    }

}
