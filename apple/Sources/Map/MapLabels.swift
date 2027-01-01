import Foundation
import CoreGraphics
import CoreText
import QuartzCore

/// A name or a road number on the map. The kinds are in the order they get their place in: where two would collide, the bigger place keeps its name.
struct MapLabel: Hashable, Sendable {
    enum Kind: Int, Sendable { case region, district, sea, sight, water, hill, shield, place, minor }      // hill: a canyon, a park or a key too, any land with a name
    let text: String, at: CGPoint, kind: Kind
    var again = false      // a district called like its region: it waits until the region's name is gone
    var extra = false      // a region the map's own data has no name for (`Region`): its plain name is there only where it finds room next to the others

    /// The zooms it is shown at, the same as on the web map: 8 is all of Leonida, 15 a few streets.
    var zooms: Range<CGFloat> {
        switch kind {
        case .region: 0..<12.1
        case .district: (again ? 12.1 : 11.2)..<15.5
        case .sea: 8.8..<99
        case .sight: 12.2..<99
        case .water, .hill: 11.4..<99
        case .shield: 8.4..<14
        case .place: 14.2..<99
        case .minor: 15..<99
        }
    }
    /// Text size in points, whole so that few pictures are needed.
    func size(_ zoom: CGFloat) -> CGFloat {
        func grow(_ a: (CGFloat, CGFloat), _ b: (CGFloat, CGFloat)) -> CGFloat { (a.1 + (b.1 - a.1) * min(1, max(0, (zoom - a.0) / (b.0 - a.0)))).rounded() }
        switch kind {
        case .region: return grow((8, 11), (11, 17))
        case .district, .water, .hill: return grow((11, 11), (14, 13))
        case .sea: return grow((8, 11), (12, 15))
        case .sight: return grow((12, 11), (14, 13))
        case .shield: return 10
        case .place, .minor: return 11
        }
    }
    var bold: Bool { kind != .place && kind != .minor }
    /// Extra space between letters, as a share of the text size.
    var spacing: CGFloat { switch kind { case .region, .sea: 0.12; case .district, .water, .hill: 0.05; default: 0 } }
    /// Longer names than this (in text sizes) go onto two or more lines.
    var widest: CGFloat { switch kind { case .region: 11; case .shield: 99; default: 9 } }
    /// Zoomed out on a phone this one goes first, out over the sea, or Hamlet's name would take its place (as on the web, AT_SEA in web/app.js).
    var atSea: Bool { kind == .region && text.caseInsensitiveCompare("Watson Bay") == .orderedSame }

    private static let sea = #"\b(ocean|gulf|straits?)\b"#
    private static let wet = #"\b(ocean|gulf|straits?|bay|river|creek|lake|canal|inlet|cove|waterfall)\b"#
    private static let sight = #"\b(airport|stadium|arena|mall|speedway|raceway|raceway park|courthouse|city hall|state prison|golf club|country club|observatory|lighthouse|hospital|medical center|casino|opera house|concert hall|theme park|marina|refinery|power plant|train station|state park)$"#
    private static let vague = #"[?"(]|^(lake|river|canal|cove|park|peninsula|sandbars|waterfall)$"#
    /// Every name on the map, none of them there twice at once: a district called like its region comes after it, and a landmark called like its district leaves it the name.
    static func all(_ areas: [MapLabel], _ sections: [DistrictSection], _ marks: [RawLandmark]) -> [MapLabel] {
        let regions = Set(areas.filter { $0.kind == .region }.map { $0.text.lowercased() }), d = districts(sections), named = Set(d.map { $0.text.lowercased() })
        return areas + d.map { var l = $0; l.again = regions.contains(l.text.lowercased()); return l } + landmarks(marks).filter { !named.contains($0.text.lowercased()) }
    }
    /// The landmarks' names, sorted by how far out they show. `minor`: names used over and over ("Parking Lot") or in doubt.
    static func landmarks(_ l: [RawLandmark]) -> [MapLabel] {
        func fits(_ s: String, _ p: String) -> Bool { s.range(of: p, options: [.regularExpression, .caseInsensitive]) != nil }
        let uses = Dictionary(l.map { ($0.name, 1) }, uniquingKeysWith: +)
        return l.map { m in
            let n = uses[m.name] ?? 1, natural = m.tags?.contains("natural") == true
            let kind: Kind = n > 2 || fits(m.name, vague) ? .minor : natural ? (fits(m.name, sea) ? .sea : fits(m.name, wet) ? .water : .hill) : n == 1 && fits(m.name, sight) ? .sight : .place
            return MapLabel(text: m.name, at: GameWorld.point(x: m.x, y: m.y), kind: kind)
        }
    }
    static func districts(_ s: [DistrictSection]) -> [MapLabel] {
        s.compactMap { d in
            let p = d.points.filter { $0.count >= 2 }, n = Double(p.count)
            guard n > 2, d.county?.isEmpty == false else { return nil }      // the open sea is named by its landmarks
            return MapLabel(text: d.name, at: GameWorld.point(x: p.reduce(0) { $0 + $1[0] } / n, y: p.reduce(0) { $0 + $1[1] } / n), kind: .district)
        }
    }
}

/// Which names fit where. Worked out for the whole map one zoom step at a time, so names never jump about while the map is panned.
final class LabelPlan: @unchecked Sendable {
    struct Pin { let at: CGPoint, radius: CGFloat, lift: CGFloat      // on the map; radius, and how far its middle is over its spot, in screen points
        init(at: CGPoint, radius: CGFloat, lift: CGFloat = 0) { self.at = at; self.radius = radius; self.lift = lift }
    }
    struct Placed { let id: Int, label: MapLabel, lines: [String], size: CGFloat, box: CGRect      // box: screen points, from the label's spot
        var title: AreaTitles.Title? = nil                       // an area's lettering in place of its plain name
    }
    /// Steps per doubling of the zoom.
    static let steps: CGFloat = 4
    static func zoom(_ units: CGFloat) -> CGFloat { 8 + log2(64 / units) }
    static func step(_ units: CGFloat) -> Int { Int((zoom(units) * steps).rounded(.down)) }

    private struct Shape { let lines: [String], em: CGFloat }       // width of the longest line, in text sizes
    private let labels: [MapLabel]
    private let shapes: [Shape], tight: [Shape]                     // `tight`: areas' names folded shorter, for the whole of Leonida on a phone
    private let order: [Int]                                        // whose turn it is to find a place
    /// Off while an answer's places or a route are on the map: then the areas have their plain names all the way out, which hide less.
    var lettered = true { didSet { if lettered != oldValue { plans = [:] } } }
    private let art: AreaTitles?
    var titles: AreaTitles? { lettered ? art : nil }
    private var plans: [Int: [Placed]] = [:], rounds: [Int: [(CGFloat, CGFloat)]] = [:]
    /// What the names keep clear of.
    var pins: [Pin] = [] { didSet { plans = [:] } }
    var isEmpty: Bool { labels.isEmpty }
    /// The areas, by the id their names are placed under.
    var areas: [(Int, MapLabel)] { Array(labels.enumerated().prefix { $0.element.kind == .region }.map { ($0.offset, $0.element) }) }

    /// Where the lettered areas' titles and plain names are at the far end of a zoom step of the pins' (`MapPin.level`), in screen points. The numbered groups keep clear of them.
    /// The other areas' names move clear of the groups instead.
    func areaBoxes(_ level: Int) -> [CGRect] {
        guard let titles else { return [] }
        let units = MapPin.far(level), zoom = Self.zoom(units), end = zoom + 0.5
        return areas.flatMap { i, l -> [CGRect] in
            guard let t = titles.title(l.text) else { return [] }
            var boxes: [CGRect] = []
            if titles.strength(zoom) > 0 { boxes.append(t.frame(titles.size(zoom))) }
            if end > titles.plainFrom, l.zooms.contains(zoom) {
                let w = shapes[i].em * l.size(end), h = 1.2 * CGFloat(shapes[i].lines.count) * l.size(end)
                boxes.append(CGRect(x: -w / 2, y: -h / 2, width: w, height: h))
            }
            return boxes.map { $0.offsetBy(dx: l.at.x / units, dy: l.at.y / units) }
        }
    }

    /// Measures every name, so make it off the main thread.
    init(_ all: [MapLabel], titles: AreaTitles? = .shared) {
        art = titles
        labels = all.enumerated().sorted { ($0.element.kind.rawValue, $0.offset) < ($1.element.kind.rawValue, $1.offset) }.map(\.element)
        struct Word: Hashable { let text: String, bold: Bool }
        var known: [Word: CGFloat] = [:]          // the same words come up again and again, and measuring is slow
        func em(_ l: MapLabel, _ s: String) -> CGFloat {
            let words = s.split(separator: " ").map { Word(text: String($0), bold: l.bold) }
            return words.reduce(CGFloat(words.count - 1) * 0.28) { sum, w in
                if let k = known[w] { return sum + k }
                let k = LabelArt.width(w.text, 11, bold: w.bold, spacing: 0) / 11       // the system font is widest, for its size, when small
                known[w] = k
                return sum + k
            } + CGFloat(s.count - 1) * l.spacing
        }
        let mine = labels, normal = mine.map { l in Self.fold(l, l.widest) { em(l, $0) } }
        shapes = normal
        tight = mine.enumerated().map { i, l in l.kind == .region ? Self.fold(l, 6) { em(l, $0) } : normal[i] }
        order = mine.indices.filter { mine[$0].atSea } + mine.indices.filter { !mine[$0].atSea }
    }

    private static func fold(_ l: MapLabel, _ widest: CGFloat, _ em: (String) -> CGFloat) -> Shape {
        let whole = em(l.text)
        guard whole > widest else { return Shape(lines: [l.text], em: whole) }
        let room = max(whole / (whole / widest).rounded(.up) * 1.2, 1)       // about as long as each other
        var lines: [String] = []
        for w in l.text.split(separator: " ").map(String.init) {
            if let last = lines.last, em(last + " " + w) <= room { lines[lines.count - 1] = last + " " + w } else { lines.append(w) }
        }
        return Shape(lines: lines, em: lines.map(em).max() ?? whole)
    }

    /// Places round a spot for a name `w` wide, nearest first.
    private func round(_ w: CGFloat) -> [(CGFloat, CGFloat)] {
        let key = Int(w)
        if let r = rounds[key] { return r }
        let r = stride(from: -60, through: 60, by: 4).flatMap { y in stride(from: -1, through: 1, by: 0.125).map { (w * $0, CGFloat(y)) } }.map { (hypot($0.0, $0.1), $0) }.sorted { $0.0 < $1.0 }.map(\.1)
        rounds[key] = r
        return r
    }

    /// The names that fit at a zoom step, none touching another. An area's title stays where it is, and its plain name on its area: the numbered groups keep clear of them (`areaBoxes`), and single pins under one are faint.
    /// An area without one may have its name beside its spot too, so that all of them find room on a phone.
    /// Otherwise a name moves aside for the pins, as far as there is room; a small one with no room, or a road number under a pin, is left out.
    func placed(_ step: Int) -> [Placed] {
        if let p = plans[step] { return p }
        let zoom = CGFloat(step) / Self.steps, units = 64 / pow(2, zoom - 8)       // the far end of the step, where it's most crowded
        struct Cell: Hashable { let x: Int, y: Int }
        let side: CGFloat = 96
        var taken: [Cell: [CGRect]] = [:], pinned: [Cell: [CGRect]] = [:], out: [Placed] = []
        func cells(_ r: CGRect) -> [Cell] { (Int(r.minX / side)...Int(r.maxX / side)).flatMap { x in (Int(r.minY / side)...Int(r.maxY / side)).map { Cell(x: x, y: $0) } } }
        let mid = units / pow(2, 0.5 / Self.steps)       // pins drift from the names within a step, so go by the middle of it
        var widest: CGFloat = 0
        for p in pins {
            let r = CGRect(x: p.at.x / mid - p.radius, y: p.at.y / mid - p.lift - p.radius, width: p.radius * 2, height: p.radius * 2)
            pinned[Cell(x: Int(r.midX / side), y: Int(r.midY / side)), default: []].append(r)
            widest = max(widest, p.radius)
        }
        let signs = titles.map { t in Dictionary(uniqueKeysWithValues: areas.compactMap { i, l in t.title(l.text).map { (i, $0) } }) } ?? [:]        // they don't move, so they come first
        for i in order.filter({ signs[$0] != nil }) + order.filter({ signs[$0] == nil }) where labels[i].zooms.contains(zoom) {
            let l = labels[i], sign = signs[i]
            if let titles, let t = sign, zoom < titles.plainFrom {
                let k = titles.size(zoom), r = t.frame(titles.size(zoom + 1 / Self.steps)).offsetBy(dx: l.at.x / units, dy: l.at.y / units)       // room for it to grow into
                for c in cells(r) { taken[c, default: []].append(r) }
                out.append(Placed(id: i, label: l, lines: [], size: k, box: t.frame(k), title: t))
                continue
            }
            let s = sign == nil && zoom < 8.8 ? tight[i] : shapes[i], size = l.size(zoom), w = s.em * size + (l.kind == .shield ? 8 : 0), h = size * (l.kind == .shield ? 1.5 : 1.2 * CGFloat(s.lines.count))
            let roams = l.kind == .region || l.kind == .sea, pad: CGFloat = l.kind == .region ? 2 : 4
            func box(_ d: (CGFloat, CGFloat)) -> CGRect { CGRect(x: d.0 - w / 2, y: d.1 - h / 2, width: w, height: h) }
            func onMap(_ d: (CGFloat, CGFloat), _ u: CGFloat) -> CGRect { box(d).offsetBy(dx: l.at.x / u, dy: l.at.y / u) }
            func free(_ d: (CGFloat, CGFloat)) -> Bool { let r = onMap(d, units).insetBy(dx: -pad, dy: -pad); return !cells(r).contains { taken[$0]?.contains { $0.intersects(r) } == true } }
            func hidden(_ d: (CGFloat, CGFloat)) -> CGFloat {       // how much of the pins it lies over, in square points; the number in the middle counts far more than the edge
                let r = onMap(d, mid)
                func area(_ o: CGRect) -> CGFloat { let c = o.intersection(r); return c.isNull ? 0 : c.width * c.height }
                var sum: CGFloat = 0
                for c in cells(r.insetBy(dx: -widest, dy: -widest)) {
                    for p in pinned[c] ?? [] where p.intersects(r) { sum += area(p) + 12 * area(p.insetBy(dx: p.width * 0.12, dy: p.height * 0.28)) }
                }
                return sum
            }
            func near(_ d: (CGFloat, CGFloat)) -> Bool { l.kind != .region || sign == nil || abs(d.0) < w / 2 && abs(d.1) < h / 2 }      // under its title's place an area's name stays on its area
            var spots: [(CGFloat, CGFloat)] = [(0, 0)]
            if l.kind == .region, sign == nil { spots += [(w / 2, 0), (-w / 2, 0), (0, h / 2), (0, -h / 2), (w / 2 + size * 1.5, 0)]; if l.atSea, zoom < 9 { spots.insert((-w / 2, 0), at: 0) } }
            guard var spot = spots.first(where: free) ?? (roams && !l.extra ? round(w).first { near($0) && free($0) } : nil) else { continue }
            if !pinned.isEmpty, case var least = hidden(spot), least > 0 {
                if l.kind == .shield { continue }
                let x = w / 2, y = h / 2
                let beside: [(CGFloat, CGFloat)] = [(0, y + 15), (0, -y - 15), (x + 17, 0), (-x - 17, 0), (x + 12, y + 11), (-x - 12, y + 11), (x + 12, -y - 11), (-x - 12, -y - 11)]
                for d in roams ? round(w) : beside where near(d) {
                    let away = (l.kind == .sea ? 1.5 : 3) * hypot(d.0, d.1)       // better to touch the edge of a pin than to end up far away; a sea is wide, so its name may go further
                    if away >= least { break }
                    guard free(d) else { continue }
                    let n = hidden(d) + away
                    if n < least { least = n; spot = d }
                }
                if !roams, hidden(spot) > w * h / 4 { continue }       // no room anywhere round it: better no name than half of one
            }
            let r = onMap(spot, units).insetBy(dx: -pad, dy: -pad)
            for c in cells(r) { taken[c, default: []].append(r) }
            out.append(Placed(id: i, label: l, lines: s.lines, size: size, box: box(spot)))
        }
        plans[step] = out
        return out
    }
}

/// Draws a name with its halo, or a road shield.
enum LabelArt {
    static let edge: CGFloat = 3        // room round the text for the halo

    private static func line(_ s: String, _ size: CGFloat, bold: Bool, spacing: CGFloat, _ color: CGColor?) -> CTLine {
        let font = CTFontCreateUIFontForLanguage(bold ? .emphasizedSystem : .system, size, nil) ?? CTFontCreateWithName("Helvetica" as CFString, size, nil)
        var a: [CFString: Any] = [kCTFontAttributeName: font, kCTKernAttributeName: spacing * size]
        if let color { a[kCTForegroundColorAttributeName] = color }
        return CTLineCreateWithAttributedString(NSAttributedString(string: s, attributes: a as [NSAttributedString.Key: Any]))
    }
    static func width(_ s: String, _ size: CGFloat, bold: Bool, spacing: CGFloat) -> CGFloat {
        CGFloat(CTLineGetTypographicBounds(line(s, size, bold: bold, spacing: spacing, nil), nil, nil, nil)) - spacing * size
    }

    static func image(_ p: LabelPlan.Placed, _ pal: MapPalette, scale: CGFloat) -> CGImage? {
        let w = p.box.width + edge * 2, h = p.box.height + edge * 2, l = p.label
        guard let ctx = CGContext(data: nil, width: Int((w * scale).rounded(.up)), height: Int((h * scale).rounded(.up)), bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue) else { return nil }
        ctx.scaleBy(x: scale, y: scale)
        ctx.setLineJoin(.round)
        let shield = l.kind == .shield
        if shield {
            ctx.setFillColor(pal.shieldFill); ctx.setStrokeColor(pal.shieldEdge); ctx.setLineWidth(1)
            ctx.addPath(CGPath(roundedRect: CGRect(x: edge, y: edge, width: p.box.width, height: p.box.height), cornerWidth: 4, cornerHeight: 4, transform: nil)); ctx.drawPath(using: .fillStroke)
        }
        let color = shield ? pal.shieldText : l.kind == .sea || l.kind == .water ? pal.water : pal.text
        func draw(_ mode: CGTextDrawingMode, _ color: CGColor) {
            ctx.setTextDrawingMode(mode)
            for (i, s) in p.lines.enumerated() {
                ctx.textPosition = CGPoint(x: (w - width(s, p.size, bold: l.bold, spacing: l.spacing)) / 2, y: h / 2 + (CGFloat(p.lines.count - 1) / 2 - CGFloat(i)) * p.size * 1.2 - p.size * 0.35)
                CTLineDraw(line(s, p.size, bold: l.bold, spacing: l.spacing, color), ctx)
            }
        }
        if !shield { ctx.setStrokeColor(pal.halo); ctx.setLineWidth(l.kind == .region ? 4 : 3); draw(.stroke, pal.halo) }
        draw(.fill, color)
        return ctx.makeImage()
    }
}

/// The names over the map: one layer each, the same size on screen at every zoom. They sit over the squares and under the pins,
/// but the areas' names and titles (in `top`) over the pins too: with every place on there is no clear spot left for a long name.
@MainActor
final class MapLabels {
    let host = CALayer(), top = CALayer()
    var plan: LabelPlan? { didSet { crowd = (0, 0, nil); clear() } }
    private var crowd = (version: 0, level: 0, you: CGPoint?.none)
    private var layers: [Int: (layer: CALayer, size: CGFloat, box: CGRect)] = [:]
    private var art: [String: CGImage] = [:], signs: [Int: CALayer] = [:]       // `signs`: the titles
    private var look = "", palette = MapPalette.light, scale: CGFloat = 2, step = Int.min
    private static let still: [String: CAAction] = ["position": NSNull(), "bounds": NSNull(), "contents": NSNull(), "sublayers": NSNull(), "opacity": NSNull(), "hidden": NSNull()]

    init() { host.actions = Self.still; top.actions = Self.still }

    private func clear() { for l in layers.values { l.layer.removeFromSuperlayer() }; for l in signs.values { l.removeFromSuperlayer() }; layers = [:]; signs = [:] }

    /// Keeps the names clear of the pins, which change only with `version` and `level`, and of your own.
    func avoid(_ version: Int, _ level: Int, you: CGPoint?, _ pins: () -> [LabelPlan.Pin]) {
        guard let plan, crowd != (version, level, you) else { return }
        crowd = (version, level, you)
        plan.pins = pins() + (you.map { [LabelPlan.Pin(at: $0, radius: 20, lift: 32), LabelPlan.Pin(at: $0, radius: 6, lift: 6)] } ?? [])
    }

    /// Where the lettered areas' titles and names are on the screen. Pins under one sit back, so that it can be read.
    func areas(_ camera: MapCamera, in s: CGSize) -> [CGRect] {
        guard let plan, let titles = plan.titles else { return [] }        // what was asked for stays bright
        let zoom = LabelPlan.zoom(camera.units)
        return plan.placed(LabelPlan.step(camera.units)).filter { $0.label.kind == .region && titles.title($0.label.text) != nil }.map { p in
            let c = camera.screen(p.label.at, in: s)
            return (p.title.map { $0.frame(titles.size(zoom)) } ?? p.box).offsetBy(dx: c.x, dy: c.y)
        }
    }

    /// The titles grow smoothly with the zoom and fade out as the plain names come in.
    private func renderTitles(_ plan: LabelPlan, _ camera: MapCamera, in s: CGSize) {
        let zoom = LabelPlan.zoom(camera.units), strength = plan.titles?.strength(zoom) ?? 0
        guard let t = plan.titles, strength > 0 else { for l in signs.values { l.isHidden = true }; return }
        let k = t.size(zoom)
        for (i, l) in plan.areas {
            guard let title = t.title(l.text) else { continue }
            let sign = signs[i] ?? {
                let n = CALayer(); n.actions = Self.still; n.minificationFilter = .trilinear
                n.contents = title.image(t.art); top.addSublayer(n); signs[i] = n
                return n
            }()
            sign.isHidden = false; sign.opacity = Float(strength)
            let c = camera.screen(l.at, in: s)
            sign.frame = title.frame(k).offsetBy(dx: c.x, dy: c.y)
        }
    }

    func render(_ camera: MapCamera, in s: CGSize, theme: MapTheme, style: MapStyle, pixels: CGFloat) {
        let now = "\(theme) \(style) \(pixels)"
        if now != look { look = now; palette = .of(theme, style); scale = pixels; art = [:]; clear() }
        guard let plan else { return }
        renderTitles(plan, camera, in: s)
        let titles = plan.titles, plain = Float(titles?.plain(LabelPlan.zoom(camera.units)) ?? 1)
        let next = LabelPlan.step(camera.units), view = CGRect(origin: .zero, size: s).insetBy(dx: -20, dy: -20)
        var gone = Set(layers.keys)
        for p in plan.placed(next) where p.title == nil {
            let c = camera.screen(p.label.at, in: s)
            guard p.box.offsetBy(dx: c.x, dy: c.y).intersects(view) else { continue }
            gone.remove(p.id)
            var l = layers[p.id]
            if l == nil || l!.size != p.size || l!.box != p.box {
                let new = l?.layer ?? CALayer(), key = "\(p.size) \(p.lines)\(p.label.kind)"
                let i = art[key] ?? LabelArt.image(p, palette, scale: scale)
                art[key] = i
                new.actions = Self.still; new.contents = i; new.opacity = p.label.kind == .district || p.label.kind == .place || p.label.kind == .minor ? 0.88 : 1
                new.bounds = CGRect(x: 0, y: 0, width: CGFloat(i?.width ?? 0) / scale, height: CGFloat(i?.height ?? 0) / scale)
                if l == nil {
                    (p.label.kind == .region ? top : host).addSublayer(new)
                    if next != step { let a = CABasicAnimation(keyPath: "opacity"); a.fromValue = 0; a.toValue = new.opacity; a.duration = 0.15; new.add(a, forKey: "in") }
                }
                if let was = l?.box, was.midX != p.box.midX || was.midY != p.box.midY {        // slides aside for a pin
                    let a = CABasicAnimation(keyPath: "position"); a.isAdditive = true; a.duration = 0.2; a.timingFunction = CAMediaTimingFunction(name: .easeOut)
                    a.fromValue = [was.midX - p.box.midX, was.midY - p.box.midY]; a.toValue = [0, 0]; new.add(a, forKey: "aside")
                }
                l = (new, p.size, p.box); layers[p.id] = l
            }
            if p.label.kind == .region { l!.layer.opacity = titles?.title(p.label.text) == nil ? 1 : plain }
            // on whole pixels, so the text stays sharp
            l!.layer.position = CGPoint(x: ((c.x + p.box.midX - l!.layer.bounds.width / 2) * scale).rounded() / scale + l!.layer.bounds.width / 2, y: ((c.y + p.box.midY - l!.layer.bounds.height / 2) * scale).rounded() / scale + l!.layer.bounds.height / 2)
        }
        for i in gone { layers.removeValue(forKey: i)?.layer.removeFromSuperlayer() }
        step = next
    }
}
