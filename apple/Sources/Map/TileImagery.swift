import Foundation
import CoreGraphics
import ImageIO

/// The map pictures, 1024-px blocks bundled in `tiles/`. Two styles (`MapStyle`):
/// the game map, `tiles/game/{z}/{X}_{Y}.jpg` (gtadb.org's tiles of the in-game map, zoom 0 to 5, one look, shown darker at night), and
/// our own drawn map, `tiles/{day,night}/{z}/{X}_{Y}.webp` (tools/render_tiles.py, zoom 0 to 6).
/// Blocks that are open sea only don't exist; `index.json` lists the ones that do and the colour of the rest.
final class TileImagery: @unchecked Sendable {
    private static let folder = Bundle.main.resourceURL?.appendingPathComponent("tiles", isDirectory: true)
    private static let game = TileImagery(root: folder, style: .game), atlas = TileImagery(root: folder, style: .atlas)
    static func bundled(_ style: MapStyle) -> TileImagery { style == .game ? game : atlas }
    /// The style chosen in Settings.
    static var bundled: TileImagery { bundled(MapStyle.saved) }

    let root: URL?
    /// The style in use: the one asked for, or `atlas` if the game pictures aren't there.
    let style: MapStyle
    /// The deepest level of pictures; closer than that the map enlarges them.
    let zmax: Int
    private let ext: String
    private let nightDim: CGFloat                // game map: brightness at night
    private let have: [String: Set<String>]      // by folder, "z/X_Y"
    private let seas: [String: CGColor]

    init(root: URL?, style: MapStyle = .game) {
        self.root = root
        struct Index: Decodable {
            struct Info: Decodable { let ext: String?; let zmax: Int?; let night: Double? }
            let zmax: Int?; let sea: [String: String]; let blocks: [String: [String: [String]]]; let sets: [String: Info]?
        }
        let idx = root.flatMap { try? Data(contentsOf: $0.appendingPathComponent("index.json")) }.flatMap { try? JSONDecoder().decode(Index.self, from: $0) }
        var h: [String: Set<String>] = [:]
        for (theme, byZ) in idx?.blocks ?? [:] { h[theme] = Set(byZ.flatMap { z, names in names.map { "\(z)/\($0)" } }) }
        have = h
        var s: [String: CGColor] = [:]
        for (theme, hex) in idx?.sea ?? [:] {
            guard let v = UInt32(hex.dropFirst(), radix: 16) else { continue }
            s[theme] = CGColor(srgbRed: CGFloat((v >> 16) & 255) / 255, green: CGFloat((v >> 8) & 255) / 255, blue: CGFloat(v & 255) / 255, alpha: 1)
        }
        let game = style == .game && !(h["game"] ?? []).isEmpty, info = game ? idx?.sets?["game"] : nil
        self.style = game ? .game : .atlas
        ext = info?.ext ?? (game ? "jpg" : "webp")
        zmax = info?.zmax ?? (game ? 5 : idx?.zmax ?? 6)
        nightDim = CGFloat(info?.night ?? 0.5)
        if game, let c = s["game"]?.components, c.count >= 3 {      // the night sea is the day sea, as dark as the pictures are shown
            s["game-night"] = CGColor(srgbRed: (c[0] * 255 * nightDim).rounded() / 255, green: (c[1] * 255 * nightDim).rounded() / 255, blue: (c[2] * 255 * nightDim).rounded() / 255, alpha: 1)
        }
        seas = s
    }

    var isEmpty: Bool { have.isEmpty }
    private func folder(_ theme: MapTheme) -> String { style == .game ? "game" : theme.folder }
    private func dim(_ theme: MapTheme) -> CGFloat { style == .game && theme == .dark ? nightDim : 1 }
    func has(_ k: TileKey, _ theme: MapTheme) -> Bool { have[folder(theme)]?.contains("\(k.z)/\(k.x)_\(k.y)") ?? false }
    func sea(_ theme: MapTheme) -> CGColor { seas[style == .game ? (theme == .dark ? "game-night" : "game") : theme.folder] ?? MapPalette.of(theme, style).sea }

    /// The decoded picture for a block, if it exists.
    func image(_ k: TileKey, _ theme: MapTheme) -> CGImage? {
        guard has(k, theme), let url = root?.appendingPathComponent("\(folder(theme))/\(k.z)/\(k.x)_\(k.y).\(ext)"),
              let src = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        return CGImageSourceCreateImageAtIndex(src, 0, [kCGImageSourceShouldCache: false] as CFDictionary)
    }

    /// A block as it appears on the map: sea, then the picture, then the district lines and names. `size` is the context's side in pixels.
    func compose(_ k: TileKey, _ theme: MapTheme, overlay: MapOverlay?, into ctx: CGContext, size: Int) {
        ctx.setFillColor(sea(theme)); ctx.fill(CGRect(x: 0, y: 0, width: size, height: size))
        if let i = image(k, theme) { ctx.draw(i, in: CGRect(x: 0, y: 0, width: size, height: size)); darken(ctx, theme, CGRect(x: 0, y: 0, width: size, height: size)) }
        overlay?.render(rect: k.rect, theme: theme, style: style, into: ctx, width: size, height: size)
    }

    /// The game map at night: the picture just drawn in `r` is taken down to `nightDim` of its brightness.
    private func darken(_ ctx: CGContext, _ theme: MapTheme, _ r: CGRect) {
        let d = dim(theme); guard d < 1 else { return }
        ctx.setFillColor(CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 1 - d)); ctx.fill(r)
    }

    /// Any part of the world as one picture (the little locator map uses this), put together from `z`-level blocks.
    func overview(of rect: CGRect, width: Int, theme: MapTheme, z: Int = 3) -> CGImage? {
        let h = Int((CGFloat(width) * rect.height / rect.width).rounded())
        guard let ctx = CGContext(data: nil, width: width, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.noneSkipFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue) else { return nil }
        ctx.setFillColor(sea(theme)); ctx.fill(CGRect(x: 0, y: 0, width: width, height: h))
        ctx.interpolationQuality = .high
        let k = CGFloat(width) / rect.width, n = 1 << z, side = GameWorld.size / CGFloat(n)
        for y in 0..<n { for x in 0..<n {
            let key = TileKey(z: z, x: x, y: y)
            guard key.rect.intersects(rect), let i = image(key, theme) else { continue }
            let r = key.rect       // world y runs down the page; the context's runs up
            let at = CGRect(x: (r.minX - rect.minX) * k, y: CGFloat(h) - (r.maxY - rect.minY) * k, width: side * k, height: side * k)
            ctx.draw(i, in: at); darken(ctx, theme, at)
        } }
        return ctx.makeImage()
    }
}
