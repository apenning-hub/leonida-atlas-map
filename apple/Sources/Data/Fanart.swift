import Foundation
import CoreGraphics
import ImageIO

/// Rockstar Games' art, which isn't ours and has a folder of its own, `fanart/` (see its README): postcards and their lettering, Cal, the game's map icons, stickers of cars, weapons and animals.
/// Everything here can be missing. Then the areas have their plain names and the pins are all our own, and there is no Cal.
final class Fanart: @unchecked Sendable {
    static let shared = Fanart(root: Bundle.main.resourceURL?.appendingPathComponent("fanart", isDirectory: true))

    private let root: URL?
    private let files: Set<String>          // "art/cal", "icons/bank": the folder and the name, without the ending
    private let pics: [String: String]      // a place's ref, and the id of its picture
    private let cache: NSCache<NSString, CGImage> = { let c = NSCache<NSString, CGImage>(); c.totalCostLimit = 64 << 20; return c }()

    init(root: URL?) {
        self.root = root
        var f = Set<String>()
        for d in ["titles", "art", "icons", "pins"] {
            for n in root.flatMap({ try? FileManager.default.contentsOfDirectory(atPath: $0.appendingPathComponent(d).path) }) ?? [] where n.hasSuffix(".webp") { f.insert("\(d)/\(n.dropLast(5))") }
        }
        files = f
        pics = root.flatMap { try? Data(contentsOf: $0.appendingPathComponent("pics.json")) }.flatMap { try? JSONDecoder().decode([String: String].self, from: $0) } ?? [:]
    }

    func has(_ file: String) -> Bool { files.contains(file) }
    /// Cal, the postcards and the rest of the key art.
    var hasArt: Bool { has("art/cal") }
    var isEmpty: Bool { files.isEmpty }
    /// The sticker of what's at a place: this very car, weapon or animal.
    func sticker(_ ref: String) -> String? { pics[ref].map { "pins/" + $0 }.flatMap { has($0) ? $0 : nil } }
    /// A car to drive a route with, another one each time.
    var ride: String? { ["comet-s2", "vitello", "gauntlet-hellfire"].map { "pins/" + $0 }.filter(has).randomElement() }
    /// A whole pin with one of the game's icons on it, made by tools/build_game_icons.py. `kind`: as in pins.json.
    func icon(_ kind: String) -> String? { let f = "icons/" + kind.replacingOccurrences(of: ":", with: "_"); return has(f) ? f : nil }

    // MARK: pictures

    private func key(_ f: String, _ px: Int) -> NSString { "\(f) \(px)" as NSString }
    private func source(_ f: String) -> CGImageSource? { has(f) ? root.flatMap { CGImageSourceCreateWithURL($0.appendingPathComponent(f + ".webp") as CFURL, nil) } : nil }

    /// In pixels, without decoding it.
    func size(_ f: String) -> CGSize? {
        guard let s = source(f), let p = CGImageSourceCopyPropertiesAtIndex(s, 0, nil) as? [CFString: Any], let w = p[kCGImagePropertyPixelWidth] as? CGFloat, let h = p[kCGImagePropertyPixelHeight] as? CGFloat, h > 0 else { return nil }
        return CGSize(width: w, height: h)
    }
    func cached(_ f: String, px: Int) -> CGImage? { cache.object(forKey: key(f, px)) }
    /// Decoded and ready to draw, at most `px` on its longest side. Slow the first time, so only small ones belong on the main thread: `load` is for the rest.
    func picture(_ f: String, px: Int) -> CGImage? {
        if let i = cached(f, px: px) { return i }
        guard let s = source(f), let i = CGImageSourceCreateThumbnailAtIndex(s, 0, [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceThumbnailMaxPixelSize: px, kCGImageSourceShouldCacheImmediately: true] as CFDictionary) else { return nil }
        cache.setObject(i, forKey: key(f, px), cost: i.bytesPerRow * i.height)
        return i
    }
    /// A postcard's lettering cut out with a dark edge and a white rim, so that it stands out from any ground, day and night.
    /// `px`: the width of the letters. The edges add `rim` of that on every side.
    func lettering(_ f: String, px: Int) -> CGImage? {
        let name = f + " cut"
        if let i = cached(name, px: px) { return i }
        guard let i = picture(f, px: px) else { return nil }
        let w = CGFloat(i.width), pad = w * Self.rim, box = CGRect(x: 0, y: 0, width: w + 2 * pad, height: CGFloat(i.height) + 2 * pad), mid = CGRect(x: pad, y: pad, width: w, height: CGFloat(i.height))
        func canvas() -> CGContext? { CGContext(data: nil, width: Int(box.width.rounded()), height: Int(box.height.rounded()), bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue) }
        /// The letters' shape in one colour.
        func shape(_ c: CGColor) -> CGImage? {
            guard let g = canvas() else { return nil }
            g.draw(i, in: mid); g.setBlendMode(.sourceIn); g.setFillColor(c); g.fill(box)
            return g.makeImage()
        }
        guard let g = canvas(), let white = shape(CGColor(gray: 1, alpha: 1)), let dark = shape(CGColor(srgbRed: 0.106, green: 0.075, blue: 0.149, alpha: 1)) else { return nil }
        for (s, r) in [(white, pad * 0.94), (dark, pad * 0.56)] {
            for k in 0..<40 { let a = CGFloat(k) * .pi / 20; g.draw(s, in: box.offsetBy(dx: r * cos(a), dy: r * sin(a))) }
        }
        g.draw(i, in: mid)
        guard let out = g.makeImage() else { return nil }
        cache.setObject(out, forKey: key(name, px), cost: out.bytesPerRow * out.height)
        return out
    }
    static let rim: CGFloat = 0.03
    /// A picture, decoded off the main thread.
    func load(_ f: String, px: Int) async -> CGImage? {
        if let i = cached(f, px: px) { return i }
        return await Task.detached(priority: .userInitiated) { self.picture(f, px: px) }.value
    }
}

/// The six regions of Leonida that have a postcard.
struct Region: Identifiable, Hashable, Sendable {
    let id: String, name: String
    /// The districts its postcard takes you to, and outlines.
    let sections: [String]
    /// Its lettering on the map, as in web/app.js (`CARDS`): how wide with its rim at size 1 (`AreaTitles.size`), and how far its middle is from the area's own point.
    let width: CGFloat, off: CGPoint
    /// That point, in game coordinates, for the three that the map's own data has no name for.
    var at: CGPoint? = nil

    var title: String { "titles/title-" + id }
    var postcard: String { "art/post-" + id }

    static let all = [
        Region(id: "vicecity", name: "Vice City", sections: ["Vice City", "Vice Beach"], width: 163, off: CGPoint(x: -61.5, y: 0)),
        Region(id: "leonidakeys", name: "Leonida Keys", sections: ["Corsair Key", "Shoeless Keys", "Key Lento", "Abismo Key", "Maroon Key", "Permit Keys", "Southwind", "Goose Key", "Riquezas Keys", "Bobcat Key"], width: 140, off: .zero, at: CGPoint(x: -6450, y: -5300)),
        Region(id: "grassrivers", name: "Grassrivers", sections: ["Big Pine", "Breakwater Quarry"], width: 180, off: .zero, at: CGPoint(x: -4650, y: -1420)),
        Region(id: "portgellhorn", name: "Port Gellhorn", sections: ["Port Gellhorn", "North Gellhorn", "South Gellhorn", "Gellhorn International Raceway"], width: 140, off: CGPoint(x: -23, y: 0)),
        Region(id: "ambrosia", name: "Ambrosia", sections: ["Ambrosia"], width: 162, off: CGPoint(x: -5, y: 0)),
        Region(id: "mountkalaganationalpark", name: "Mount Kalaga", sections: ["Mount Kalaga", "West Kalaga", "East Kalaga"], width: 142, off: .zero, at: CGPoint(x: -3600, y: 6450)),
    ]
    /// The names to add to the map's own.
    static func areas() -> [MapLabel] {
        all.compactMap { r in
            guard let p = r.at else { return nil }
            return MapLabel(text: r.name.uppercased(), at: GameWorld.point(x: p.x, y: p.y), kind: .region, extra: true)
        }
    }
}
