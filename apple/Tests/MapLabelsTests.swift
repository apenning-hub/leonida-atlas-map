import XCTest
import CoreGraphics

/// The names on the map, their borders and the pins' icons, from the real data.
final class MapLabelsTests: XCTestCase {
    private static let data = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("data")
    private static let open = try! JSONDecoder().decode(OpenFile.self, from: Data(contentsOf: data.appendingPathComponent("locations.json")))
    private static let overlay = MapOverlay.load(vector: data.appendingPathComponent("vector.json"), roads: data.appendingPathComponent("roads.json"))!
    private static let titles = (Outline.read(data.deletingLastPathComponent().appendingPathComponent("web/titles.json")) as AreaTitles?)!
    private static let plan = makePlan()
    private static let places = AtlasData(open: open).items.filter { $0.kind == .location }
    private static func makePlan() -> LabelPlan { LabelPlan(MapLabel.all(overlay.names, open.sections, open.landmarks), titles: titles) }

    func testEveryRegionIsNamedWhenTheMapOpens() {
        for (device, size) in [("iPhone", CGSize(width: 393, height: 852)), ("iPad", CGSize(width: 820, height: 1180)), ("Mac", CGSize(width: 1280, height: 800))] {
            let c = MapCamera.fitting(GameWorld.island, in: size, top: 20, left: 0, bottom: 20, right: 0)
            let named = Self.plan.placed(LabelPlan.step(c.units)).filter { $0.label.kind == .region }
            XCTAssertEqual(named.count, 10, "\(device): \(named.map(\.label.text))")
            XCTAssertTrue(named.allSatisfy { $0.title != nil }, "\(device): with its lettered title")
        }
    }

    /// The same on an iPhone, where the panel takes half the screen and the map opens smaller.
    func testEveryRegionIsNamedOverThePanel() {
        for size in [CGSize(width: 375, height: 647), CGSize(width: 390, height: 763), CGSize(width: 402, height: 778), CGSize(width: 440, height: 860)] {
            let p = ScreenPlan(size: size), e = p.covered(side: 0, sheet: p.sheet(tall: false), card: 0)
            let c = MapCamera.fitting(GameWorld.island, in: size, top: e.top, left: e.leading, bottom: e.bottom, right: e.trailing)
            let named = Self.plan.placed(LabelPlan.step(c.units)).filter { $0.label.kind == .region }.map(\.label.text)
            XCTAssertEqual(named.count, 10, "\(size): \(named)")
        }
    }

    func testNamesNeverTouch() {
        for step in LabelPlan.step(MapCamera.farthest)...LabelPlan.step(MapCamera.closest) {
            let units = 64 / pow(2, CGFloat(step) / LabelPlan.steps - 8)
            let boxes = Self.plan.placed(step).map { ($0.label.text, $0.box.offsetBy(dx: $0.label.at.x / units, dy: $0.label.at.y / units)) }.sorted { $0.1.minX < $1.1.minX }
            for (i, a) in boxes.enumerated() {
                for b in boxes[(i + 1)...] { if b.1.minX > a.1.maxX { break }; XCTAssertFalse(a.1.intersects(b.1), "\(a.0) and \(b.0) at step \(step)") }
            }
        }
    }

    /// Every place at once, in numbered groups the way the map shows them: areas' names stay on their area, the others move clear, and no road number is half hidden.
    func testNamesKeepClearOfPins() {
        let plan = Self.makePlan()
        for units: CGFloat in [76, 64, 48, 42, 36, 32, 26, 20, 16, 12, 9, 6] {
            let step = LabelPlan.step(units), now = 64 / pow(2, (CGFloat(step) + 0.5) / LabelPlan.steps - 8), level = MapPin.level(units)
            plan.pins = MapPin.groups(Self.places, level, names: plan.areaBoxes(level)).map { LabelPlan.Pin(at: $0.at, radius: $0.radius) }
            let began = Date.now, names = plan.placed(step), took = Date.now.timeIntervalSince(began)
            func covered(_ p: LabelPlan.Placed, by margin: CGFloat = 0) -> Bool {      // `margin`: a pin's edge may be touched by this much
                let r = p.box.offsetBy(dx: p.label.at.x / now, dy: p.label.at.y / now)
                return plan.pins.contains { q in let d = q.radius - margin; return r.intersects(CGRect(x: q.at.x / now - d, y: q.at.y / now - d, width: d * 2, height: d * 2)) }
            }
            let regions = names.filter { $0.label.kind == .region }
            print("PINS \(units): \(plan.pins.count) pins, \(regions.count) regions, over a number \(regions.filter { covered($0, by: 10) }.map(\.label.text)), \(names.filter { $0.label.kind == .shield }.count) shields, others covered \(names.filter { $0.label.kind != .region && covered($0) }.count) of \(names.count), \(Int(took * 1e6)) us")
            XCTAssertEqual(regions.count, 10)
            XCTAssertLessThanOrEqual(regions.filter { covered($0, by: 10) }.count, 1, "names over a pin's number")
            for r in regions { XCTAssertTrue(r.box.contains(CGPoint.zero), "\(r.label.text) has left its area at \(units)") }
            XCTAssertFalse(names.contains { $0.label.kind == .shield && covered($0) })
            XCTAssertEqual(names.filter { $0.label.kind == .sea && covered($0, by: 6) }.map(\.label.text), [], "seas' names under a pin at \(units)")
            // a small name keeps clear, or shows at least about half of itself
            for n in names where n.label.kind != .region && n.label.kind != .sea {
                let r = n.box.offsetBy(dx: n.label.at.x / now, dy: n.label.at.y / now)
                var under: CGFloat = 0
                for q in plan.pins {
                    let o = r.intersection(CGRect(x: q.at.x / now - q.radius, y: q.at.y / now - q.radius, width: q.radius * 2, height: q.radius * 2))
                    if !o.isNull { under += o.width * o.height }
                }
                XCTAssertLessThan(under, r.width * r.height * 0.5, "\(n.label.text) at \(units)")
            }
        }
    }

    /// With every place on, all the way out: no number lies under a title or another number, every place is near its number, and every place is counted once.
    func testGroupsKeepClearOfTitles() {
        let plan = Self.makePlan(), all = Set(Self.places.map(\.ref))
        for level in 7...13 {
            let far = MapPin.far(level), began = Date.now, pins = MapPin.groups(Self.places, level, names: plan.areaBoxes(level)), took = Date.now.timeIntervalSince(began)
            XCTAssertEqual(pins.reduce(0) { $0 + $1.items.count }, all.count); XCTAssertEqual(Set(pins.flatMap { $0.items.map(\.ref) }), all)
            let groups = pins.filter { $0.item == nil }
            for u in [far, far / 1.2, far / 1.4] {       // the whole of the step
                let titles = Self.overlay.names.filter { $0.kind == .region }.map { Self.titles.title($0.text)!.frame(Self.titles.size(LabelPlan.zoom(u))).offsetBy(dx: $0.at.x / u, dy: $0.at.y / u) }, at = groups.map { CGPoint(x: $0.at.x / u, y: $0.at.y / u) }
                for (g, c) in zip(groups, at) {
                    XCTAssertFalse(titles.contains { hypot(max($0.minX - c.x, 0, c.x - $0.maxX), max($0.minY - c.y, 0, c.y - $0.maxY)) < g.radius }, "\(g.items.count) under a title at level \(level), \(u)")
                }
                for i in at.indices { for j in 0..<i { XCTAssertGreaterThanOrEqual(hypot(at[i].x - at[j].x, at[i].y - at[j].y), groups[i].radius * 2 - 0.01, "\(groups[i].items.count) and \(groups[j].items.count) at level \(level)") } }
            }
            func away(_ p: [MapPin]) -> [CGFloat] { p.flatMap { g in g.items.map { let q = GameWorld.point(x: $0.x, y: $0.y); return hypot(q.x - g.at.x, q.y - g.at.y) / far } } }
            let off = away(pins), was = away(MapPin.groups(Self.places, level)), n = CGFloat(all.count)
            print("GROUPS \(level): \(groups.count) groups, \(pins.count - groups.count) alone; from a place to its number \(Int(off.reduce(0, +) / n)) pt, at most \(Int(off.max()!)) (without names \(Int(was.reduce(0, +) / n)), \(Int(was.max()!))), \(Int(took * 1e6)) us")
            XCTAssertLessThan(off.max()!, 110, "a place is counted too far away at level \(level)"); XCTAssertLessThan(off.reduce(0, +) / n, 45)
        }
        XCTAssertEqual(MapPin.groups(Self.places, 4).reduce(0) { $0 + $1.items.count }, all.count)
    }

    /// The seas are named when the map opens on an iPad or a Mac, beside the titles.
    func testSeasAreNamedWhenTheMapOpens() {
        let plan = Self.makePlan()
        for size in [CGSize(width: 820, height: 1180), CGSize(width: 1180, height: 820), CGSize(width: 1280, height: 800), CGSize(width: 1440, height: 900)] {
            let c = MapCamera.fitting(GameWorld.island, in: size, top: 20, left: 0, bottom: 20, right: 0), level = MapPin.level(c.units)
            for on in [false, true] {
                plan.pins = on ? MapPin.groups(Self.places, level, names: plan.areaBoxes(level)).map { LabelPlan.Pin(at: $0.at, radius: $0.radius) } : []
                XCTAssertEqual(Set(plan.placed(LabelPlan.step(c.units)).filter { $0.label.kind == .sea }.map(\.label.text)), ["Atlantic Ocean", "Gulf of Leonida", "Leonida Straits"], "\(size), pins \(on)")
            }
        }
    }

    /// Your own pin stands on its spot, so its head is what a name has to keep clear of. (It is drawn over the areas' names and titles, which don't move.)
    func testNamesKeepClearOfYou() {
        let plan = Self.makePlan()
        for units: CGFloat in [36, 24, 12] {
            let step = LabelPlan.step(units), far = 64 / pow(2, CGFloat(step) / LabelPlan.steps - 8)
            for r in plan.placed(step).filter({ $0.label.kind == .sea }) {
                let you = CGPoint(x: r.label.at.x, y: r.label.at.y + 32 * far)        // right under the name
                plan.pins = [LabelPlan.Pin(at: you, radius: 20, lift: 32)]
                let head = CGRect(x: you.x / far - 8, y: you.y / far - 40, width: 16, height: 16)
                XCTAssertFalse(plan.placed(step).contains { $0.label.kind != .region && $0.box.offsetBy(dx: $0.label.at.x / far, dy: $0.label.at.y / far).intersects(head) }, "\(r.label.text) at \(units)")
            }
        }
    }

    /// The titles never touch at any zoom, not just at the steps the names are placed at, and hand over to the plain names without a gap.
    func testTitles() {
        XCTAssertEqual(Set(Self.titles.titles.map { $0.name.uppercased() }), Set(Self.overlay.names.filter { $0.kind == .region }.map(\.text)))
        let at = Self.overlay.names.filter { $0.kind == .region }
        for z in stride(from: LabelPlan.zoom(MapCamera.farthest), through: 10.7, by: 0.05) {
            let u = 64 / pow(2, z - 8), k = Self.titles.size(z), r = at.map { l in Self.titles.title(l.text)!.frame(k).offsetBy(dx: l.at.x / u, dy: l.at.y / u) }
            for i in r.indices { for j in 0..<i { XCTAssertFalse(r[i].intersects(r[j]), "\(at[i].text) and \(at[j].text) at \(z)") } }
            XCTAssertGreaterThan(Self.titles.strength(z) + Self.titles.plain(z), 0.5, "no name to read at \(z)")
        }
        XCTAssertEqual(Self.titles.strength(8), 1); XCTAssertEqual(Self.titles.plain(11), 1); XCTAssertEqual(Self.titles.strength(11), 0)
    }

    /// An answer's places or a route on the map: every area has its plain name instead of its title, also as the map opens, and back.
    func testPlainNamesWhileAnAnswerIsShown() {
        let plan = Self.makePlan(), units = MapCamera.fitting(GameWorld.island, in: CGSize(width: 402, height: 874), top: 60, left: 0, bottom: 420, right: 0).units, step = LabelPlan.step(units)
        func areas() -> [LabelPlan.Placed] { plan.placed(step).filter { $0.label.kind == .region } }
        XCTAssertTrue(areas().allSatisfy { $0.title != nil })
        func covered() -> CGFloat { areas().reduce(0) { $0 + $1.box.width * $1.box.height } }
        let titled = covered(); plan.lettered = false
        XCTAssertEqual(areas().count, 10); XCTAssertTrue(areas().allSatisfy { $0.title == nil && !$0.lines.isEmpty })
        XCTAssertLessThan(covered(), titled * 0.8, "they hide less of the map")
        plan.lettered = true
        XCTAssertTrue(areas().allSatisfy { $0.title != nil })
    }

    func testTitlesAreDrawn() throws {
        for t in Self.titles.titles { for theme in [MapTheme.light, .dark] {
            let i = try XCTUnwrap(t.image(theme, grid: Self.titles.grid, scale: 2)), w = i.width, h = i.height
            XCTAssertEqual(CGFloat(w), t.bounds.width * 2, accuracy: 2)
            let c = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
            c.draw(i, in: CGRect(x: 0, y: 0, width: w, height: h))
            let p = c.data!.assumingMemoryBound(to: UInt8.self); var solid = 0, bright = 0
            for q in 0..<(w * h) where p[q * 4 + 3] > 200 { solid += 1; if max(p[q * 4], p[q * 4 + 1], p[q * 4 + 2]) > 180 { bright += 1 } }
            XCTAssertGreaterThan(Double(solid) / Double(w * h), 0.45, t.name); XCTAssertGreaterThan(Double(bright) / Double(solid), 0.25, "\(t.name): letters stand out from the outline")
        } }
    }

    /// The width a name is given has to be the width it is drawn at, or it is cut off.
    func testNamesFitTheirBox() {
        let cut = [34, 40, 50, 58, 61].flatMap { Self.plan.placed($0) }.filter { p in
            p.lines.contains { LabelArt.width($0, p.size, bold: p.label.bold, spacing: p.label.spacing) > p.box.width + 1 }
        }
        XCTAssertEqual(cut.count, 0, "\(cut.prefix(5).map { "\($0.lines) at \($0.size)" })")
    }

    func testBordersAreDrawnOnce() {
        let b = MapOverlay.borders(Self.open.sections)
        XCTAssertTrue(b.contains { $0.big } && b.contains { !$0.big })
        var seen = Set<[CGFloat]>()
        for l in b { for (p, q) in zip(l.line, l.line.dropFirst()) {
            let e = (p.x, p.y) < (q.x, q.y) ? [p.x, p.y, q.x, q.y] : [q.x, q.y, p.x, p.y]
            XCTAssertTrue(seen.insert(e).inserted, "drawn twice: \(e)")
        } }
    }

    func testEveryCategoryHasItsOwnPin() throws {
        let art = try XCTUnwrap(Outline.read(Self.data.deletingLastPathComponent().appendingPathComponent("web/pins.json")) as PinArt?)
        var seen: [Data: String] = [:]
        for slug in Self.open.categories.map(\.slug) + ["landmark", "roadworks", "other"] where seen.values.contains(slug) == false {
            XCTAssertTrue(art.has(slug), "\(slug) has no drawing of its own")
            let i = try XCTUnwrap(art.image(art.kind(slug), side: 78)), dots = try XCTUnwrap(i.dataProvider?.data) as Data
            XCTAssertNil(seen[dots], "\(slug) looks just like \(seen[dots] ?? "")")
            seen[dots] = slug
        }
        XCTAssertEqual(art.kind("shop:something new"), "shop")
        XCTAssertEqual(art.kind("nothing like this"), "other")
        XCTAssertNil(art.fill("landmark")); XCTAssertNotNil(art.fill("loot"))
    }

    /// No name is on the map twice at the same zoom, and only water has the colour of water.
    func testNamesOnce() {
        let all = MapLabel.all(Self.overlay.names, Self.open.sections, Self.open.landmarks)
        for zoom in stride(from: CGFloat(8), through: 17, by: 0.25) {
            let on = all.filter { [.region, .district, .sea, .sight, .water, .hill].contains($0.kind) && $0.zooms.contains(zoom) }.map { $0.text.lowercased() }
            let areas = Set(all.filter { ($0.kind == .region || $0.kind == .district) && $0.zooms.contains(zoom) }.map { $0.text.lowercased() })
            XCTAssertTrue(areas.allSatisfy { a in on.filter { $0 == a }.count == 1 }, "twice at \(zoom)")
        }
        XCTAssertEqual(all.first { $0.text == "Domed Hills" }?.kind, .hill)
        XCTAssertEqual(all.first { $0.text == "Pike River" }?.kind, .water)
    }
}
