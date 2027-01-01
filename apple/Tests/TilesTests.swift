import XCTest
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers

final class TilesTests: XCTestCase {
    private let repo = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    /// Our own drawn map by default; `.game` is the in-game map (tiles/game).
    private func imagery(_ style: MapStyle = .atlas) throws -> TileImagery {
        let i = TileImagery(root: repo.appendingPathComponent("tiles"), style: style)
        try XCTSkipIf(i.isEmpty, "tiles/ has not been rendered (tools/render_tiles.py)")
        return i
    }
    private func context(_ w: Int, _ h: Int) -> CGContext {
        CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                  bitmapInfo: CGImageAlphaInfo.noneSkipFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)!
    }
    private func rgb(_ c: CGColor) -> [Int] { let k = c.converted(to: CGColorSpace(name: CGColorSpace.sRGB)!, intent: .defaultIntent, options: nil)!.components!; return k.prefix(3).map { Int(($0 * 255).rounded()) } }
    /// BGRA bytes -> [r, g, b] of one pixel
    private func pixel(_ ctx: CGContext, _ x: Int, _ y: Int) -> [Int] {
        let p = ctx.data!.assumingMemoryBound(to: UInt8.self), i = y * ctx.bytesPerRow + x * 4
        return [Int(p[i + 2]), Int(p[i + 1]), Int(p[i])]
    }

    func testTileKeyRect() {
        let k = TileKey(z: 2, x: 1, y: 3)
        XCTAssertEqual(k.rect.width, GameWorld.size / 4)
        XCTAssertEqual(k.rect.minX, GameWorld.size / 4)
        XCTAssertEqual(k.rect.minY, GameWorld.size * 3 / 4)
    }

    func testIndexKnowsBlocksAndSea() throws {
        let t = try imagery()
        XCTAssertTrue(t.has(TileKey(z: 0, x: 0, y: 0), .light))
        XCTAssertFalse(t.has(TileKey(z: 6, x: 0, y: 0), .light), "open sea has no picture")
        XCTAssertEqual(t.style, .atlas); XCTAssertEqual(t.zmax, 6)
        XCTAssertEqual(rgb(t.sea(.light)), [0x8C, 0xC2, 0xDC])
        XCTAssertEqual(rgb(t.sea(.dark)), [0x0A, 0x1C, 0x27])
    }

    // MARK: the game map (tiles/game, gtadb.org)

    func testGameTilesAreIndexed() throws {
        let t = try imagery(.game)
        XCTAssertEqual(t.style, .game, "tiles/game is missing from tiles/index.json (tools/game_tiles.py)")
        XCTAssertEqual(t.zmax, 5)
        XCTAssertTrue(t.has(TileKey(z: 2, x: 1, y: 1), .light))
        XCTAssertTrue(t.has(TileKey(z: 2, x: 1, y: 1), .dark), "night uses the same pictures")
        XCTAssertFalse(t.has(TileKey(z: 5, x: 0, y: 0), .light), "open sea has no picture")
        XCTAssertFalse(t.has(TileKey(z: 6, x: 40, y: 40), .light), "the game map stops at 5")
        XCTAssertEqual(rgb(t.sea(.light)), [0x2E, 0x8F, 0xB0])
        XCTAssertEqual(rgb(t.sea(.dark)), [0x17, 0x48, 0x58])
    }

    /// Every block the index lists is a file that decodes to 1024 x 1024.
    func testGameTilesLoad() throws {
        let t = try imagery(.game)
        try XCTSkipIf(t.style != .game, "no game tiles")
        var n = 0
        for z in 2...5 { for y in 0..<(1 << z) { for x in 0..<(1 << z) {
            let k = TileKey(z: z, x: x, y: y); guard t.has(k, .light) else { continue }
            n += 1
            guard z < 5 || (x + y) % 7 == 0 else { continue }      // all of 2 to 4, a sample of 5
            let i = try XCTUnwrap(t.image(k, .light), "tiles/game/\(z)/\(x)_\(y).jpg")
            XCTAssertEqual(i.width, 1024); XCTAssertEqual(i.height, 1024)
        } } }
        XCTAssertEqual(n, 12 + 30 + 99 + 304)
    }

    /// The edge of the covered area is open sea in the index's sea colour, so the background carries on from it; the middle is land; night is darker.
    func testGameSeaMatchesAndNightIsDarker() throws {
        let t = try imagery(.game)
        try XCTSkipIf(t.style != .game, "no game tiles")
        let edge = context(1024, 1024); t.compose(TileKey(z: 2, x: 0, y: 0), .light, overlay: nil, into: edge, size: 1024)
        let sea = rgb(t.sea(.light))
        for (x, y) in [(2, 2), (500, 2), (2, 500)] { for (a, b) in zip(pixel(edge, x, y), sea) { XCTAssertLessThanOrEqual(abs(a - b), 3) } }
        let k = TileKey(z: 3, x: 3, y: 3)
        let day = context(256, 256), night = context(256, 256)
        t.compose(k, .light, overlay: nil, into: day, size: 256); t.compose(k, .dark, overlay: nil, into: night, size: 256)
        var distinct = Set<[Int]>(), sumDay = 0, sumNight = 0
        for y in stride(from: 0, to: 256, by: 8) { for x in stride(from: 0, to: 256, by: 8) {
            distinct.insert(pixel(day, x, y)); sumDay += pixel(day, x, y).reduce(0, +); sumNight += pixel(night, x, y).reduce(0, +)
        } }
        XCTAssertGreaterThan(distinct.count, 50, "a picture, not flat colour")
        XCTAssertEqual(Double(sumNight) / Double(sumDay), 0.5, accuracy: 0.03)
        let open = context(64, 64); t.compose(TileKey(z: 5, x: 0, y: 0), .dark, overlay: nil, into: open, size: 64)
        XCTAssertEqual(pixel(open, 10, 10), rgb(t.sea(.dark)))
    }

    /// The game map lines up with our coordinates: places stand on land in it too.
    func testPlacesLandOnLandInGameMap() throws {
        let t = try imagery(.game)
        try XCTSkipIf(t.style != .game, "no game tiles")
        struct L: Decodable { struct P: Decodable { let x: Double; let y: Double }; let locations: [P]; let landmarks: [P] }
        let l = try JSONDecoder().decode(L.self, from: Data(contentsOf: repo.appendingPathComponent("data/locations.json")))
        let sea = rgb(t.sea(.light)), s = GameWorld.size / 16
        var onLand = 0, n = 0, cache: [TileKey: CGContext] = [:]
        for p in l.landmarks + l.locations.enumerated().filter({ $0.offset % 40 == 0 }).map(\.element) {
            let w = GameWorld.point(x: p.x, y: p.y), k = TileKey(z: 4, x: Int(w.x / s), y: Int(w.y / s))
            n += 1
            guard t.has(k, .light) else { continue }
            let c: CGContext; if let h = cache[k] { c = h } else { c = context(1024, 1024); t.compose(k, .light, overlay: nil, into: c, size: 1024); cache[k] = c }
            let q = pixel(c, min(1023, Int((w.x - k.rect.minX) / s * 1024)), min(1023, Int((w.y - k.rect.minY) / s * 1024)))
            // the game's water is blue all the way in (shallows are lighter), land is not: blue well above red means water
            if !(q[2] - q[0] > 60 && abs(q[0] - sea[0]) < 60) { onLand += 1 }
        }
        XCTAssertGreaterThan(Double(onLand) / Double(max(n, 1)), 0.85, "\(onLand) of \(n) places are on land")
    }

    func testMissingBlockIsSeaAndPictureIsNot() throws {
        let t = try imagery()
        let sea = context(64, 64); t.compose(TileKey(z: 6, x: 0, y: 0), .light, overlay: nil, into: sea, size: 64)
        XCTAssertEqual(pixel(sea, 10, 10), rgb(t.sea(.light)))
        let k = try XCTUnwrap((0..<8).flatMap { y in (0..<8).map { TileKey(z: 3, x: $0, y: y) } }.first { t.has($0, .light) && $0.x > 2 })
        let c = context(256, 256); t.compose(k, .light, overlay: nil, into: c, size: 256)
        var distinct = Set<[Int]>(); for y in stride(from: 0, to: 256, by: 8) { for x in stride(from: 0, to: 256, by: 8) { distinct.insert(pixel(c, x, y)) } }
        XCTAssertGreaterThan(distinct.count, 3)
    }

    func testDarkDiffersFromLight() throws {
        let t = try imagery(), k = TileKey(z: 3, x: 3, y: 3)
        let a = context(64, 64), b = context(64, 64)
        t.compose(k, .light, overlay: nil, into: a, size: 64); t.compose(k, .dark, overlay: nil, into: b, size: 64)
        XCTAssertNotEqual(pixel(a, 32, 32), pixel(b, 32, 32))
    }

    /// Places should stand on land. A tile set that was drawn shifted or mirrored would put them in the sea.
    func testPlacesLandOnLand() throws {
        let t = try imagery()
        struct L: Decodable { struct P: Decodable { let x: Double; let y: Double }; let locations: [P]; let landmarks: [P] }
        let l = try JSONDecoder().decode(L.self, from: Data(contentsOf: repo.appendingPathComponent("data/locations.json")))
        let places = Array((l.landmarks + l.locations.enumerated().filter { $0.offset % 40 == 0 }.map(\.element)))
        var onLand = 0, n = 0
        var cache: [TileKey: CGContext] = [:]
        for p in places {
            let w = GameWorld.point(x: p.x, y: p.y), z = 5, s = GameWorld.size / 32
            let k = TileKey(z: z, x: Int(w.x / s), y: Int(w.y / s))
            guard t.has(k, .light) else { n += 1; continue }
            let c: CGContext; if let h = cache[k] { c = h } else { c = context(1024, 1024); t.compose(k, .light, overlay: nil, into: c, size: 1024); cache[k] = c }
            let px = Int((w.x - k.rect.minX) / s * 1024), py = Int((w.y - k.rect.minY) / s * 1024)
            n += 1
            if pixel(c, min(1023, px), min(1023, py)) != rgb(t.sea(.light)) { onLand += 1 }
        }
        XCTAssertGreaterThan(Double(onLand) / Double(max(n, 1)), 0.9, "\(onLand) of \(n) places are on land")
    }

    /// Writes comparison frames, built the way the map builds them, when TEST_RUNNER_ATLAS_SHOTS names a folder.
    func testWriteFrames() throws {
        guard let dir = ProcessInfo.processInfo.environment["ATLAS_SHOTS"] else { throw XCTSkip("set TEST_RUNNER_ATLAS_SHOTS to write frames") }
        let t = try imagery(MapStyle(rawValue: ProcessInfo.processInfo.environment["ATLAS_STYLE"] ?? "") ?? .game)
        let data = repo.appendingPathComponent("data")
        let l = try JSONDecoder().decode(OpenFile.self, from: Data(contentsOf: data.appendingPathComponent("locations.json")))
        let overlay = try XCTUnwrap(MapOverlay.load(vector: data.appendingPathComponent("vector.json"), roads: data.appendingPathComponent("roads.json")))
        overlay.setDistricts(l.sections)
        let plan = LabelPlan(MapLabel.all(overlay.names, l.sections, l.landmarks), titles: Outline.read(repo.appendingPathComponent("web/titles.json")))
        let shots: [(String, CGPoint, CGFloat)] = [("island", GameWorld.point(x: 0, y: 0), 26), ("bay", GameWorld.point(x: 500, y: 1000), 5), ("street", GameWorld.point(x: 1500, y: 1000), 1)]
        for theme in [MapTheme.light, .dark] { for (name, c, units) in shots {      // TEST_RUNNER_ATLAS_STYLE=atlas writes our drawn map instead
            let w = 2560, h = 1600, scale = CGFloat(2) / units          // a 1280 x 800 pt window on a 2x screen
            let r = CGRect(x: c.x - CGFloat(w) / 2 / scale, y: c.y - CGFloat(h) / 2 / scale, width: CGFloat(w) / scale, height: CGFloat(h) / scale)
            let t0 = Date()
            let z = min(t.zmax, max(2, Int((log2(32 * scale) - 0.35).rounded(.up))))
            let ctx = context(w, h); ctx.setFillColor(t.sea(theme)); ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
            var blocks = 0
            for k in (0..<(1 << z)).flatMap({ y in (0..<(1 << z)).map { TileKey(z: z, x: $0, y: y) } }) where k.rect.intersects(r) {
                let b = context(1024, 1024); t.compose(k, theme, overlay: overlay, into: b, size: 1024); blocks += 1
                let side = k.rect.width * scale
                ctx.draw(b.makeImage()!, in: CGRect(x: (k.rect.minX - r.minX) * scale, y: CGFloat(h) - (k.rect.maxY - r.minY) * scale, width: side, height: side))
            }
            let ms = Int(Date().timeIntervalSince(t0) * 1000)
            // known places on top, to see that they sit where the picture says
            for q in l.landmarks.map({ GameWorld.point(x: $0.x, y: $0.y) }) + l.locations.enumerated().filter({ $0.offset % 25 == 0 }).map({ GameWorld.point(x: $0.element.x, y: $0.element.y) }) {
                guard r.contains(q) else { continue }
                let at = CGPoint(x: (q.x - r.minX) * scale, y: CGFloat(h) - (q.y - r.minY) * scale)
                ctx.setFillColor(CGColor(srgbRed: 1, green: 0.1, blue: 0.5, alpha: 1)); ctx.setStrokeColor(CGColor(gray: 1, alpha: 1)); ctx.setLineWidth(2)
                ctx.addEllipse(in: CGRect(x: at.x - 7, y: at.y - 7, width: 14, height: 14)); ctx.drawPath(using: .fillStroke)
            }
            for p in plan.placed(LabelPlan.step(units)) {
                let q = p.box.offsetBy(dx: p.label.at.x / units, dy: p.label.at.y / units), at = CGPoint(x: (q.midX * units - r.minX) * scale, y: CGFloat(h) - (q.midY * units - r.minY) * scale)
                guard at.x > 0, at.y > 0, at.x < CGFloat(w), at.y < CGFloat(h), let i = p.title.map({ $0.image(theme, grid: plan.titles!.grid, scale: 2 * p.size) }) ?? LabelArt.image(p, .of(theme, t.style), scale: 2) else { continue }
                ctx.draw(i, in: CGRect(x: at.x - CGFloat(i.width) / 2, y: at.y - CGFloat(i.height) / 2, width: CGFloat(i.width), height: CGFloat(i.height)))
            }
            print("frame \(name) \(theme == .dark ? "dark" : "light"): z\(z), \(blocks) blocks composed in \(ms) ms")
            let url = URL(fileURLWithPath: dir).appendingPathComponent("apple-tiles-\(t.style.rawValue)-\(name)-\(theme == .dark ? "dark" : "light").png")
            let d = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil)!
            CGImageDestinationAddImage(d, ctx.makeImage()!, nil); CGImageDestinationFinalize(d)
        } }
    }
}
