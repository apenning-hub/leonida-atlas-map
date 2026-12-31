import XCTest
import CoreGraphics

/// The names on the map, their borders and the pins' icons, from the real data.
final class MapLabelsTests: XCTestCase {
    private static let data = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("data")
    private static let open = try! JSONDecoder().decode(OpenFile.self, from: Data(contentsOf: data.appendingPathComponent("locations.json")))
    private static let overlay = MapOverlay.load(vector: data.appendingPathComponent("vector.json"), roads: data.appendingPathComponent("roads.json"))!
    private static let plan = LabelPlan(overlay.names + MapLabel.districts(open.sections) + MapLabel.landmarks(open.landmarks))

    func testEveryRegionIsNamedWhenTheMapOpens() {
        for (device, size) in [("iPhone", CGSize(width: 393, height: 852)), ("iPad", CGSize(width: 820, height: 1180)), ("Mac", CGSize(width: 1280, height: 800))] {
            let c = MapCamera.fitting(GameWorld.island, in: size, top: 20, left: 0, bottom: 20, right: 0)
            let named = Self.plan.placed(LabelPlan.step(c.units)).filter { $0.label.kind == .region }
            XCTAssertEqual(named.count, 10, "\(device): \(named.map(\.label.text))")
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

    /// Every place at once, in numbered groups the way the map shows them: names move clear, and no road number is half hidden.
    func testNamesKeepClearOfPins() {
        let plan = LabelPlan(Self.overlay.names + MapLabel.districts(Self.open.sections) + MapLabel.landmarks(Self.open.landmarks))
        for units: CGFloat in [32, 20, 12, 6] {
            let step = LabelPlan.step(units), far = 64 / pow(2, CGFloat(step) / LabelPlan.steps - 8), side = 52 * pow(2, (log2(units) * 2).rounded() / 2)
            let groups = Dictionary(grouping: Self.open.locations.map { GameWorld.point(x: $0.x, y: $0.y) }) { [Int($0.x / side), Int($0.y / side)] }.values
            plan.pins = groups.map { (g: [CGPoint]) -> LabelPlan.Pin in
                let n = CGFloat(g.count), x: CGFloat = g.map(\.x).reduce(0, +) / n, y: CGFloat = g.map(\.y).reduce(0, +) / n
                return LabelPlan.Pin(at: CGPoint(x: x, y: y), radius: g.count == 1 ? 13 : 16)
            }
            let began = Date.now, names = plan.placed(step), took = Date.now.timeIntervalSince(began)
            func covered(_ p: LabelPlan.Placed, by margin: CGFloat = 0) -> Bool {      // `margin`: a pin's edge may be touched by this much
                let r = p.box.offsetBy(dx: p.label.at.x / far, dy: p.label.at.y / far)
                return plan.pins.contains { q in let d = q.radius - margin; return r.intersects(CGRect(x: q.at.x / far - d, y: q.at.y / far - d, width: d * 2, height: d * 2)) }
            }
            let regions = names.filter { $0.label.kind == .region }
            print("PINS \(units): \(plan.pins.count) pins, \(regions.count) regions, over a number \(regions.filter { covered($0, by: 10) }.map(\.label.text)), \(names.filter { $0.label.kind == .shield }.count) shields, others covered \(names.filter { $0.label.kind != .region && covered($0) }.count) of \(names.count), \(Int(took * 1e6)) us")
            XCTAssertEqual(regions.count, 10)
            XCTAssertFalse(names.contains { $0.label.kind == .shield && covered($0) })
        }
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

    func testEveryCategoryHasAnIcon() {
        let plain = Blip.style(for: "nothing like this")
        for c in Self.open.categories { XCTAssertNotEqual(Blip.style(for: c.slug), plain, "\(c.slug) shows as a plain grey dot") }
    }
}
