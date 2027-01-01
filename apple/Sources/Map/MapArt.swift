import Foundation
import CoreGraphics

/// Outlines as the drawing tools write them: "M x y l dx dy dx dy … z" in whole numbers, `grid` of them to a point.
enum Outline {
    static func path(_ s: String, grid: CGFloat) -> CGPath {
        let p = CGMutablePath()
        var n = 0, digits = false, minus = false, pair: CGFloat = 0, half = false, first = true, at = CGPoint.zero
        func end() {
            guard digits else { return }
            let v = CGFloat(minus ? -n : n) / grid
            n = 0; digits = false; minus = false
            guard half else { pair = v; half = true; return }
            half = false
            at = first ? CGPoint(x: pair, y: v) : CGPoint(x: at.x + pair, y: at.y + v)
            if first { p.move(to: at); first = false } else { p.addLine(to: at) }
        }
        for c in s.utf8 {
            switch c {
            case 48...57: n = n * 10 + Int(c) - 48; digits = true
            case UInt8(ascii: "-"): end(); minus = true
            case UInt8(ascii: "M"): first = true
            case UInt8(ascii: "z"): end(); p.closeSubpath()
            default: end()
            }
        }
        return p
    }

    /// Fills outlines into a picture, `scale` pixels to a point. `box`: the part of the drawing to show, y downwards.
    static func image(_ layers: [(path: CGPath, color: CGColor)], box: CGRect, scale: CGFloat) -> CGImage? {
        let w = Int((box.width * scale).rounded(.up)), h = Int((box.height * scale).rounded(.up))
        guard w > 0, h > 0, let c = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                              bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue) else { return nil }
        c.translateBy(x: 0, y: CGFloat(h)); c.scaleBy(x: scale, y: -scale); c.translateBy(x: -box.minX, y: -box.minY)
        for l in layers { c.setFillColor(l.color); c.addPath(l.path); c.fillPath() }
        return c.makeImage()
    }

    static func read<T: Decodable>(_ u: URL?) -> T? { u.flatMap { try? Data(contentsOf: $0) }.flatMap { try? JSONDecoder().decode(T.self, from: $0) } }

    /// "#RRGGBB"
    static func color(_ hex: String) -> CGColor {
        let v = UInt32(hex.dropFirst(), radix: 16) ?? 0
        return CGColor(srgbRed: CGFloat((v >> 16) & 255) / 255, green: CGFloat((v >> 8) & 255) / 255, blue: CGFloat(v & 255) / 255, alpha: 1)
    }
}

/// The areas' lettered titles, shown while the map is zoomed out: web/titles.json, drawn by tools/build_titles.py and used by the web app too.
struct AreaTitles: Decodable, Sendable {
    struct Title: Decodable, Sendable, Hashable {
        let name: String
        fileprivate let box: [CGFloat], layers: [[String]]       // bottom to top: outline, day colour, and night colour where that differs
        fileprivate(set) var postcard: String?                   // the game's own lettering in its place (`Fanart`), the same day and night
        static let sharp = 640        // pixels: as big as a title gets, on the sharpest screen
        /// Round the area's own point, in screen points at size 1.
        var bounds: CGRect { CGRect(x: box[0], y: box[1], width: box[2], height: box[3]) }
        func frame(_ size: CGFloat) -> CGRect { CGRect(x: box[0] * size, y: box[1] * size, width: box[2] * size, height: box[3] * size) }
        func image(_ theme: MapTheme, grid: CGFloat, scale: CGFloat, art: Fanart = .shared) -> CGImage? {
            if let postcard { return art.lettering(postcard, px: Self.sharp) }
            return Outline.image(layers.map { (Outline.path($0[0], grid: grid), Outline.color(theme == .dark ? $0.last! : $0[1])) }, box: bounds, scale: scale)
        }
    }
    let grid: CGFloat
    private(set) var titles: [Title]
    private let scale: [[CGFloat]], fade: [CGFloat]

    static let shared: AreaTitles? = (Outline.read(Bundle.main.url(forResource: "titles", withExtension: "json")) as AreaTitles?)?.with(.shared)

    /// The regions that have a postcard wear its lettering instead of the drawn one. Decodes them too, so call it off the main thread.
    func with(_ art: Fanart) -> AreaTitles {
        var t = self
        for r in Region.all {
            guard let i = art.lettering(r.title, px: Title.sharp) else { continue }
            let h = r.width * CGFloat(i.height) / CGFloat(i.width)
            let new = Title(name: r.name, box: [r.off.x - r.width / 2, r.off.y - h / 2, r.width, h], layers: [], postcard: r.title)
            if let i = t.titles.firstIndex(where: { $0.name == r.name }) { t.titles[i] = new } else if r.at != nil { t.titles.append(new) }
        }
        return t
    }

    func title(_ name: String) -> Title? { titles.first { $0.name.caseInsensitiveCompare(name) == .orderedSame } }
    func size(_ zoom: CGFloat) -> CGFloat {
        let i = max(1, scale.firstIndex { $0[0] >= zoom } ?? scale.count - 1), a = scale[i - 1], b = scale[i]
        return a[1] + (b[1] - a[1]) * min(1, max(0, (zoom - a[0]) / (b[0] - a[0])))
    }
    /// How strongly the titles show, and the plain names that take over from them.
    func strength(_ zoom: CGFloat) -> CGFloat { min(1, max(0, (fade[1] - zoom) / (fade[1] - fade[0]))) }
    func plain(_ zoom: CGFloat) -> CGFloat { min(1, max(0, (zoom - plainFrom) / (fade[1] - plainFrom))) }
    var plainFrom: CGFloat { fade[1] - 0.2 }
}
