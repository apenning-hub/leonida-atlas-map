import SwiftUI

/// A pin for every kind of place: web/pins.json, drawn by tools/build_pins.py and used by the web app too. Kinds the game has an icon for wear that (`Fanart`).
struct PinArt: Decodable, Sendable {
    private let size: CGFloat, grid: CGFloat, colors: [String], paths: [String], pins: [String: [[Int]]]       // a pin: its layers, bottom to top (outline, fill, then the drawing), as path and colour

    static let shared: PinArt? = Outline.read(Bundle.main.url(forResource: "pins", withExtension: "json"))

    func has(_ slug: String) -> Bool { pins[slug] != nil }
    /// The drawing for a category: its own, or else its group's ("shop:…" uses "shop").
    func kind(_ slug: String) -> String { [slug, String(slug.prefix { $0 != ":" })].first(where: has) ?? "other" }

    /// The pin, or only the drawing on it, `side` pixels wide. One of the game's icons is always a whole pin, 144 pixels wide.
    func image(_ kind: String, side: CGFloat, bare: Bool = false, art: Fanart = .shared) -> CGImage? {
        guard let p = pins[kind] else { return nil }
        if let f = art.icon(kind), let icon = art.picture(f, px: 144) { return icon }
        return Outline.image(p.dropFirst(bare ? 2 : 0).map { (Outline.path(paths[$0[0]], grid: grid), Outline.color(colors[$0[1]])) }, box: CGRect(x: 0, y: 0, width: size, height: size), scale: side / size)
    }
    /// The colour it's filled with; nil for the plain cream ones.
    func fill(_ kind: String) -> CGColor? {
        guard let c = pins[kind]?.dropFirst().first?[1], c != Self.cream else { return nil }
        return Outline.color(colors[c])
    }
    private static let cream = 3        // in `colors`
}

extension Color {
    init(hex: UInt32) {
        self.init(.sRGB, red: Double((hex >> 16) & 0xFF) / 255, green: Double((hex >> 8) & 0xFF) / 255, blue: Double(hex & 0xFF) / 255)
    }
}

/// The pin of a category, in a list or on a card.
struct BlipView: View {
    var slug: String
    var size: CGFloat = 26
    var bare = false            // only the drawing
    @MainActor private static var made: [String: CGImage] = [:]
    var body: some View {
        Group { if let i = picture { Image(decorative: i, scale: 1).resizable().interpolation(.high) } else { Circle().padding(size * 0.05) } }
            .frame(width: size, height: size).accessibilityHidden(true)
    }
    @MainActor private var picture: CGImage? {
        guard let art = PinArt.shared else { return nil }
        let kind = art.kind(slug), side = size > 40 ? size * 3 : 102, key = "\(kind) \(side) \(bare)"
        if let i = Self.made[key] { return i }
        let i = art.image(kind, side: side, bare: bare); Self.made[key] = i
        return i
    }
}

struct ClusterBlipView: View {
    var count: Int
    var body: some View {
        ZStack {
            Circle().fill(Color(hex: 0x111111))
            Circle().fill(Color.white).padding(2)
            Text(count > 999 ? "\(count / 1000)k+" : "\(count)").font(.system(size: 12, weight: .heavy, design: .rounded)).foregroundStyle(.black)
        }
        .frame(width: 32, height: 32)
    }
}
