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

/// The areas' lettering from their postcards (`Fanart`), shown while the map is zoomed out. An area without any has its plain name all the way out.
struct AreaTitles: Sendable {
    struct Title: Sendable, Hashable {
        let name: String
        /// Round the area's own point, in screen points at size 1.
        let bounds: CGRect
        fileprivate let file: String
        static let sharp = 640        // pixels: as big as a title gets, on the sharpest screen
        func frame(_ size: CGFloat) -> CGRect { CGRect(x: bounds.minX * size, y: bounds.minY * size, width: bounds.width * size, height: bounds.height * size) }
        func image(_ art: Fanart) -> CGImage? { art.lettering(file, px: Self.sharp) }
    }
    let titles: [Title], art: Fanart
    private static let scale: [(zoom: CGFloat, size: CGFloat)] = [(7, 0.17), (8, 0.365), (9, 0.74), (10, 1), (11, 1.2)], fade: (from: CGFloat, to: CGFloat) = (10.4, 10.7)       // as in web/app.js

    static let shared = AreaTitles(.shared)

    /// The lettering that is there; nil if there is none. Decodes it too, so call it off the main thread.
    init?(_ art: Fanart) {
        self.art = art
        titles = Region.all.compactMap { r in
            guard let i = art.lettering(r.title, px: Title.sharp) else { return nil }
            let h = r.width * CGFloat(i.height) / CGFloat(i.width)
            return Title(name: r.name, bounds: CGRect(x: r.off.x - r.width / 2, y: r.off.y - h / 2, width: r.width, height: h), file: r.title)
        }
        if titles.isEmpty { return nil }
    }

    func title(_ name: String) -> Title? { titles.first { $0.name.caseInsensitiveCompare(name) == .orderedSame } }
    func size(_ zoom: CGFloat) -> CGFloat {
        let s = Self.scale, i = max(1, s.firstIndex { $0.zoom >= zoom } ?? s.count - 1), a = s[i - 1], b = s[i]
        return a.size + (b.size - a.size) * min(1, max(0, (zoom - a.zoom) / (b.zoom - a.zoom)))
    }
    /// How strongly the titles show, and the plain names that take over from them.
    func strength(_ zoom: CGFloat) -> CGFloat { min(1, max(0, (Self.fade.to - zoom) / (Self.fade.to - Self.fade.from))) }
    func plain(_ zoom: CGFloat) -> CGFloat { min(1, max(0, (zoom - plainFrom) / (Self.fade.to - plainFrom))) }
    var plainFrom: CGFloat { Self.fade.to - 0.2 }
}
