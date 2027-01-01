import SwiftUI
import QuartzCore
import IOSurface
#if os(macOS)
import AppKit
typealias PlatformView = NSView
typealias PlatformRepresentable = NSViewRepresentable
#else
import UIKit
typealias PlatformView = UIView
typealias PlatformRepresentable = UIViewRepresentable
#endif

/// The map. Vector-drawn squares are GPU layers inside one container; panning and zooming only changes the container's
/// transform, so nothing is redrawn or reloaded while the map moves. Sharper squares fade in over blurrier ones.
final class GameMapView: PlatformView {
    var onSelect: (MapItem?) -> Void = { _ in }
    /// How much of each edge is covered: by the panel, a card, the tab bar and the safe area.
    private(set) var insets = EdgeInsets()

    var onMe: (CGPoint) -> Void = { _ in }          // the you pin was put down, in game coordinates
    var onCircle: ([CGPoint]) -> Void = { _ in }
    private(set) var camera = MapCamera(center: CGPoint(x: GameWorld.island.midX, y: GameWorld.island.midY), units: 20)
    private let store = TileStore(theme: .light)
    private var seenGeneration = 0
    private var camSet = false
    private var theme = MapTheme.light
    private var outlineColors: (stroke: CGColor, fill: CGColor, guide: CGColor) = (CGColor(srgbRed: 1, green: 0.31, blue: 0.72, alpha: 1), CGColor(srgbRed: 1, green: 0.31, blue: 0.72, alpha: 0.12), CGColor(gray: 0.2, alpha: 1))
    private let world = CALayer()          // game units; moved and scaled as one
    private let outline = CAShapeLayer()   // highlighted districts, inside `world`
    private let names = MapLabels()        // names and road shields, screen points
    private let pinHost = CALayer()        // screen points
    private var tiles: [TileKey: CALayer] = [:]

    // pins
    private var grouped: [Int: [MapPin]] = [:]          // groupings already worked out, by zoom step
    private var pinsVersion = 0
    private var leaving: [(layer: CALayer, at: CGPoint, until: Double)] = []   // fading out
    private var items: [MapItem] = []
    private var faded: Set<String> = []
    private var selected: String?
    private var pins: [MapPin] = []
    private var pinLevel: Int?
    private var pinLayers: [Int: CALayer] = [:]      // index into pins
    private var spare: [CALayer] = []
    private var blips: [String: CGImage] = [:]
    private var clusters: [Int: CGImage] = [:]

    // motion
    private var link: CADisplayLink?
    private var flight: (path: Flight, start: Double, time: Double)?
    private var velocity = CGPoint.zero
    /// Glide: what's left of a zoom (as a log) and of a nudge (screen points), eased out over the next frames.
    private var zoomLeft: CGFloat = 0, zoomAt = CGPoint.zero, panLeft = CGPoint.zero
    private var pinch: (speed: CGFloat, time: Double) = (0, 0)
    private var lastTick = 0.0
    private var aim: (() -> MapCamera)?        // last framing, repeated when the room for it changes until the map is moved by hand
    private var watched: CGPoint?              // what was just tapped or put down: kept in sight when a card comes up over it
    private var fitted = false
    private var fittedFor = CGSize.zero
    /// stress-test counters: frames drawn, and frames where the sharpest imagery hadn't arrived yet
    private(set) var drawTimes: [Double] = []
    private(set) var frames = 0, soft = 0, bare = 0

    override init(frame: CGRect) {
        super.init(frame: frame)
        #if os(macOS)
        wantsLayer = true
        layerContentsRedrawPolicy = .never
        let host = layer!
        #else
        let host = layer
        isMultipleTouchEnabled = true
        registerForTraitChanges([UITraitUserInterfaceStyle.self]) { (v: GameMapView, _: UITraitCollection) in v.applyTheme() }
        addGestures()
        #endif
        host.backgroundColor = TileImagery.bundled.sea(.light)
        host.masksToBounds = true
        world.anchorPoint = .zero
        outline.fillColor = outlineColors.fill
        outline.strokeColor = outlineColors.stroke
        outline.lineJoin = .round
        outline.zPosition = 100
        names.host.zPosition = 5
        pinHost.zPosition = 10
        names.top.zPosition = 2         // among the pins: over them, under a route's numbered stops, the chosen one, the car and you
        callHost.zPosition = 12; callHost.actions = Self.still
        halo.path = CGPath(ellipseIn: CGRect(x: 0, y: 0, width: 56, height: 56), transform: nil)
        halo.bounds = CGRect(x: 0, y: 0, width: 56, height: 56)
        halo.fillColor = nil; halo.strokeColor = CGColor(srgbRed: 1, green: 0.31, blue: 0.72, alpha: 1); halo.lineWidth = 3; halo.zPosition = -1; halo.isHidden = true
        pinHost.addSublayer(halo)
        for (l, w) in [(route, 4.0), (guide, 3.0), (circle, 4.0)] {
            l.fillColor = nil; l.lineCap = .round; l.lineJoin = .round; l.lineWidth = w; l.actions = Self.still
            l.strokeColor = CGColor(srgbRed: 1, green: 0.31, blue: 0.72, alpha: 1)
            l.zPosition = -2
            pinHost.addSublayer(l)
        }
        for (l, w, c) in [(tourCase, 7.0, CGColor(gray: 1, alpha: 0.95)), (tourLine, 4.0, CGColor(srgbRed: 0.1, green: 0.42, blue: 1, alpha: 1))] {
            l.fillColor = nil; l.lineCap = .round; l.lineJoin = .round; l.lineWidth = w; l.strokeColor = c; l.actions = Self.still; l.zPosition = w > 5 ? -2.2 : -2.1
            pinHost.addSublayer(l)
        }
        for (l, w, c) in [(casing, 10.0, CGColor(gray: 1, alpha: 1)), (road, 6.0, CGColor(srgbRed: 1, green: 0.31, blue: 0.72, alpha: 1))] {
            l.fillColor = nil; l.lineCap = .round; l.lineJoin = .round; l.lineWidth = w; l.strokeColor = c; l.actions = Self.still; l.zPosition = w > 8 ? -1.9 : -1.8
            pinHost.addSublayer(l)
        }
        carHost.actions = Self.still; carHost.anchorPoint = .zero; carHost.zPosition = 4; car.actions = Self.still; car.minificationFilter = .trilinear
        carHost.addSublayer(car); pinHost.addSublayer(carHost)
        guide.strokeColor = outlineColors.guide
        circle.zPosition = 50; circle.fillColor = CGColor(srgbRed: 1, green: 0.31, blue: 0.72, alpha: 0.18)
        for l in [route, guide] {
            l.lineDashPattern = [1, 10]
            let march = CABasicAnimation(keyPath: "lineDashPhase")
            march.fromValue = 0; march.toValue = -11; march.duration = 0.7; march.repeatCount = .infinity; march.isRemovedOnCompletion = false
            if !still { l.add(march, forKey: "march") }
        }
        meLayer.actions = Self.still; meLayer.isHidden = true; meLayer.zPosition = 6
        pinHost.addSublayer(meLayer)
        for l in [world, outline, pinHost, halo] { l.actions = Self.still }
        world.addSublayer(outline)
        host.addSublayer(world); host.addSublayer(names.host); host.addSublayer(pinHost); pinHost.addSublayer(names.top); host.addSublayer(callHost)
        store.onLoad = { [weak self] _ in self?.redraw() }
        applyTheme()
        // the map style is a setting (Settings writes it to UserDefaults)
        styleWatch = NotificationCenter.default.addObserver(forName: UserDefaults.didChangeNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.applyTheme() }
        }
        #if os(macOS)
        setAccessibilityElement(true); setAccessibilityRole(.group); setAccessibilityLabel("Map of Leonida")
        #endif
    }
    required init?(coder: NSCoder) { fatalError() }

    private var styleWatch: NSObjectProtocol?
    private func currentTheme() -> MapTheme {
        #if os(macOS)
        effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? .dark : .light
        #else
        traitCollection.userInterfaceStyle == .dark ? .dark : .light
        #endif
    }
    /// Light or dark: the squares are redrawn in the other palette, and the map's own overlays change to suit.
    private func applyTheme() {
        store.setShowOutlines(MapOverlay.outlinesSaved)
        let t = currentTheme(), style = MapStyle.saved
        guard t != theme || store.theme != t || TileImagery.bundled(style).style != store.style else { return }
        theme = t
        store.setTheme(t); store.setStyle(style)
        #if os(macOS)
        layer?.backgroundColor = TileImagery.bundled.sea(t)
        #else
        layer.backgroundColor = TileImagery.bundled.sea(t)
        #endif
        let pink = CGColor(srgbRed: 1, green: 0.31, blue: 0.72, alpha: 1)
        outlineColors = (pink, CGColor(srgbRed: 1, green: 0.31, blue: 0.72, alpha: 0.12), t == .dark ? CGColor(gray: 1, alpha: 0.9) : CGColor(gray: 0.2, alpha: 1))
        outline.strokeColor = outlineColors.stroke; outline.fillColor = outlineColors.fill; guide.strokeColor = outlineColors.guide
        redraw()
    }
    #if os(macOS)
    override func viewDidChangeEffectiveAppearance() { super.viewDidChangeEffectiveAppearance(); applyTheme() }
    #endif
    /// District borders and the names on the map, once the places are loaded.
    func setSections(_ s: [DistrictSection], landmarks: [RawLandmark]) {
        guard s.count != sectionCount else { return }
        sectionCount = s.count
        store.setDistricts(s)
        Task.detached(priority: .userInitiated) { [weak self] in
            let plan = LabelPlan(MapLabel.all((MapOverlay.shared?.names ?? []) + Region.areas(), s, landmarks))
            await self?.setNames(plan)
        }
    }
    private func setNames(_ p: LabelPlan) { p.lettered = lettered; names.plan = p; regroup() }
    /// The areas' lettering, where there is any, or only plain names while filters, an answer's places or a route are on the map.
    private var lettered = true
    func setLettered(_ on: Bool) {
        if on == lettered { return }
        lettered = on; names.plan?.lettered = on
        regroup(); redraw()
    }
    private var sectionCount = 0

    private static let still: [String: CAAction] = Dictionary(uniqueKeysWithValues: ["position", "bounds", "transform", "contents", "hidden", "sublayers", "path", "lineWidth", "opacity", "zPosition"].map { ($0, NSNull()) })

    // MARK: frame

    private func redraw() {
        #if os(macOS)
        needsLayout = true
        #else
        setNeedsLayout()
        #endif
    }

    #if os(macOS)
    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func layout() { super.layout(); render() }
    private var pixels: CGFloat { window?.backingScaleFactor ?? 2 }
    #else
    override func layoutSubviews() { super.layoutSubviews(); render() }
    private var pixels: CGFloat { traitCollection.displayScale }
    #endif

    private func render() {
        let t0 = CACurrentMediaTime()
        defer { if MapStats.on { drawTimes.append(CACurrentMediaTime() - t0) } }
        let s = bounds.size
        guard s.width > 50, s.height > 50 else { return }
        if s != fittedFor, let aim { fittedFor = s; flight = nil; camera = aim(); fitted = true }
        // testing: `-cam "x,y,unitsPerPoint"` starts the map there (game coordinates)
        if !camSet, let c = UserDefaults.standard.string(forKey: "cam")?.split(separator: ",").compactMap({ Double($0) }), c.count == 3 {
            camSet = true; flight = nil; fitted = true; aim = nil
            camera = MapCamera(center: GameWorld.point(x: c[0], y: c[1]), units: CGFloat(c[2]))
        }
        clamp()
        CATransaction.begin(); CATransaction.setDisableActions(true)
        let k = 1 / camera.units
        world.setAffineTransform(CGAffineTransform(a: k, b: 0, c: 0, d: k, tx: s.width / 2 - camera.center.x * k, ty: s.height / 2 - camera.center.y * k))
        outline.lineWidth = 2.5 * camera.units
        pinHost.frame = CGRect(origin: .zero, size: s)
        renderTiles(s)
        renderPins(s)
        names.avoid(pinsVersion, pinLevel ?? 0, you: me) { pins.map { LabelPlan.Pin(at: $0.at, radius: $0.radius) } }
        names.render(camera, in: s, theme: theme, style: store.style, pixels: pixels)
        renderOverlays(s)
        CATransaction.commit()
        frames += 1
    }

    private func clamp() {
        let r = GameWorld.island.insetBy(dx: -4000, dy: -3000)
        camera.center.x = min(r.maxX, max(r.minX, camera.center.x))
        camera.center.y = min(r.maxY, max(r.minY, camera.center.y))
    }

    // MARK: imagery

    private func renderTiles(_ s: CGSize) {
        if seenGeneration != store.generation {          // everything drawn so far is out of date
            seenGeneration = store.generation
            for (_, l) in tiles { l.removeFromSuperlayer() }
            tiles = [:]
        }
        let view = camera.visible(in: s)
        // the surroundings are fetched ahead of time, but not in the middle of a zoom, when this detail is about to be replaced
        let zooming = abs(camera.units / lastUnits - 1) > 0.004
        lastUnits = camera.units
        if zooming { settle() }
        let plan = TilePlan(camera, in: s, pixels: pixels, levels: TileStore.minZ...store.maxZ, warmZ: TileStore.warmZ, ahead: !zooming, room: store.room, available: store.isAvailable)
        let z = plan.z, wanted = plan.wanted
        store.want(wanted + plan.parents)

        let keep = Set(wanted)
        var ready = true
        for t in wanted {
            if tiles[t] == nil, let img = store.image(t) { add(t, img) }
            if tiles[t] == nil, t.rect.intersects(view) { ready = false }
        }
        // the backdrop: whole-island imagery that never leaves
        for t in store.backdrop {
            if tiles[t] == nil, let img = store.image(t) { add(t, img, fade: true) }
            if t.z == TileStore.minZ { if tiles[t] == nil { bare += 1 } } else { tiles[t]?.isHidden = t.z > z && !keep.contains(t) && ready && !fading }
        }
        if !ready { soft += 1 }
        // keep the old detail on screen until the new detail covers it
        for (t, l) in tiles where t.z > TileStore.warmZ && !keep.contains(t) {
            let visible = t.rect.intersects(view)
            if !visible || (ready && !fading) { l.removeFromSuperlayer(); tiles[t] = nil }
        }
    }

    private var lastUnits: CGFloat = 1
    private var settling: DispatchWorkItem?
    /// One more frame shortly after a zoom stops, to fetch the surroundings.
    private func settle() {
        settling?.cancel()
        let w = DispatchWorkItem { [weak self] in self?.redraw() }
        settling = w
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25, execute: w)
    }

    private var fadeEnds = 0.0
    private var fading: Bool { CACurrentMediaTime() < fadeEnds }

    private func add(_ t: TileKey, _ img: IOSurface, fade: Bool = true) {
        let l = CALayer()
        l.actions = Self.still
        l.contents = img
        l.contentsGravity = .resize
        l.isOpaque = true
        l.frame = t.rect
        l.zPosition = CGFloat(t.z)
        l.edgeAntialiasingMask = []          // no hairlines between squares
        l.minificationFilter = .linear
        l.magnificationFilter = .linear
        tiles[t] = l
        world.addSublayer(l)
        if fade {
            let a = CABasicAnimation(keyPath: "opacity")
            a.fromValue = 0; a.toValue = 1; a.duration = 0.18
            l.add(a, forKey: "in")
            fadeEnds = CACurrentMediaTime() + 0.2
            settle()
        }
    }

    // MARK: pins

    func setItems(_ new: [MapItem]) {
        items = new
        arriving = true
        stickers = Stickers.room(new); wearing = []
        predraw(Set(new.map(\.cat)).filter { blips[$0] == nil })
        regroup()
    }
    private func regroup() {
        pinLevel = nil
        grouped = [:]
        pinsVersion += 1
        let version = pinsVersion, items = items
        if items.count > 300 {     // work out every zoom step's groups ahead of time, off the main thread
            let boxes = (1...13).map { ($0, names.plan?.areaBoxes($0) ?? []) }
            Task.detached(priority: .userInitiated) { [weak self] in
                var all = Dictionary(uniqueKeysWithValues: boxes.map { ($0, MapPin.groups(items, $0, names: $1)) })
                all[-99] = MapPin.singles(items)
                await self?.keep(all, version)
            }
        }
        redraw()
    }
    /// The stops of a route, numbered as in the answer.
    private var stops: [String: Int] = [:]
    func setStops(_ refs: [String]) {
        let new = Dictionary(zip(refs, 1...)) { a, _ in a }
        if new == stops { return }
        stops = new; stopLevel = nil; stopAt = [:]
        for (i, l) in pinLayers { dress(l, pins[i]) }
        redraw()
    }
    func setFaded(_ f: Set<String>) {
        if f == faded { return }
        let changed = f.symmetricDifference(faded)
        faded = f
        for (i, l) in pinLayers { if let r = pins[i].item?.ref, changed.contains(r) { dress(l, pins[i]); if !still { Self.spring(l, from: 0.5) } } }
        redraw()
    }
    func setSelected(_ r: String?) {
        if r == selected { return }
        let old = selected
        selected = r
        for (i, l) in pinLayers { if let p = pins[i].item?.ref, p == old || p == r { dress(l, pins[i]); if !still { Self.spring(l, from: p == r ? 0.6 : 1.25) } } }
        // a ring keeps beating around the chosen one
        halo.removeAllAnimations()
        if r == nil { halo.isHidden = true } else if !still {
            let grow = CABasicAnimation(keyPath: "transform.scale"); grow.fromValue = 0.7; grow.toValue = 2.1
            let go = CABasicAnimation(keyPath: "opacity"); go.fromValue = 0.9; go.toValue = 0
            let both = CAAnimationGroup()
            both.animations = [grow, go]; both.duration = 1.5; both.repeatCount = .infinity; both.timingFunction = CAMediaTimingFunction(name: .easeOut); both.isRemovedOnCompletion = false
            halo.add(both, forKey: "beat")
        }
        redraw()
    }
    // MARK: you, routes and circles

    private let route = CAShapeLayer(), guide = CAShapeLayer(), circle = CAShapeLayer(), meLayer = CALayer()
    private var routeAt: [CGPoint] = [], guideAt: [CGPoint] = [], me: CGPoint?
    private var labels: [(layer: CALayer, at: CGPoint)] = []
    private var guideRefs: [String] = []
    private var stroke: [CGPoint] = []
    var circling = false { didSet { if !circling { stroke = []; circle.path = nil } } }
    private var holdingMe = false

    // the drive: a line along the roads, and a car that keeps driving it
    private let casing = CAShapeLayer(), road = CAShapeLayer(), carHost = CALayer(), car = CALayer()
    // a whole route round a set of things
    private let tourCase = CAShapeLayer(), tourLine = CAShapeLayer()
    private var tourID = "", tourAt: [CGPoint] = []
    func setTour(_ id: String, _ path: () -> [CGPoint]) {
        if id == tourID { return }
        let fresh = tourID.isEmpty
        tourID = id
        tourAt = Self.thin(path()).map { GameWorld.point(x: $0.x, y: $0.y) }
        if fresh, !still { for l in [tourCase, tourLine] { let a = CABasicAnimation(keyPath: "strokeEnd"); a.fromValue = 0; a.toValue = 1; a.duration = 2.4; a.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut); l.add(a, forKey: "draw") } }
        redraw()
    }
    /// Drops the points that don't change the line by more than a car's length or two.
    private static func thin(_ p: [CGPoint]) -> [CGPoint] {
        guard p.count > 2 else { return p }
        var keep = [Bool](repeating: false, count: p.count), todo = [(0, p.count - 1)]
        keep[0] = true; keep[p.count - 1] = true
        while let (a, b) = todo.popLast() {
            let dx = p[b].x - p[a].x, dy = p[b].y - p[a].y, l = max(hypot(dx, dy), 0.001)
            var far = 12.0, at = -1
            for i in (a + 1)..<max(a + 1, b) {
                let d = l < 1 ? hypot(p[i].x - p[a].x, p[i].y - p[a].y) : abs(dx * (p[a].y - p[i].y) - (p[a].x - p[i].x) * dy) / l
                if d > far { far = d; at = i }
            }
            if at > 0 { keep[at] = true; todo.append((a, at)); todo.append((at, b)) }
        }
        return zip(p, keep).filter(\.1).map(\.0)
    }
    private func renderTour(_ s: CGSize) {
        guard tourAt.count > 1 else { if tourLine.path != nil { tourLine.path = nil; tourCase.path = nil }; return }
        let p = CGMutablePath(), box = CGRect(origin: .zero, size: s).insetBy(dx: -20, dy: -20)
        var last = camera.screen(tourAt[0], in: s), down = false
        for w in tourAt.dropFirst() {                       // only what's on screen, and no bends too small to see
            let q = camera.screen(w, in: s)
            if abs(q.x - last.x) + abs(q.y - last.y) <= 3 { continue }
            if CGRect(x: min(q.x, last.x), y: min(q.y, last.y), width: abs(q.x - last.x) + 0.1, height: abs(q.y - last.y) + 0.1).intersects(box) {
                if !down { p.move(to: last); down = true }
                p.addLine(to: q)
            } else { down = false }
            last = q
        }
        tourLine.path = p; tourCase.path = p
    }
    private var tripID: UUID?, tripAt: [CGPoint] = [], tripBox = CGRect.null
    private var calls: [(layer: CALayer, at: CGPoint, bare: Bool)] = []
    private let callHost = CALayer()        // over the names, or a district's own name would hide its number
    func setTrip(_ t: Trip?) {
        if t?.id == tripID { return }
        tripID = t?.id
        tripAt = t?.path.map { GameWorld.point(x: $0.x, y: $0.y) } ?? []
        car.removeAllAnimations(); carHost.isHidden = tripAt.count < 2
        for l in calls { l.layer.removeFromSuperlayer() }
        calls = (t?.calls ?? []).enumerated().map { i, c in          // numbered as in the answer: on the road, or at the corner of a place's own pin
            let l = CALayer(); l.actions = Self.still; l.contents = image(StopNumber(n: i + 1)); l.minificationFilter = .trilinear
            l.bounds = CGRect(x: 0, y: 0, width: 22, height: 22); callHost.addSublayer(l)
            if !still { Self.spring(l, from: 0.01, delay: 0.3 + 0.12 * Double(i)) }
            return (l, GameWorld.point(x: c.at.x, y: c.at.y), c.spot.item == nil)
        }
        if let o = tripAt.first, tripAt.count > 1 {
            if !still {
                for l in [casing, road] { let a = CABasicAnimation(keyPath: "strokeEnd"); a.fromValue = 0; a.toValue = 1; a.duration = 1.1; a.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut); l.add(a, forKey: "draw") }
                let p = CGMutablePath(); p.addLines(between: tripAt.map { CGPoint(x: $0.x - o.x, y: $0.y - o.y) })
                let a = CAKeyframeAnimation(keyPath: "position"); a.path = p; a.calculationMode = .paced; a.duration = min(14, max(4, (t?.metres ?? 0) / 600)); a.repeatCount = 1; a.fillMode = .forwards; a.isRemovedOnCompletion = false
                car.add(a, forKey: "drive")
            }
            if car.contents == nil, let i = image(CarDot()) { car.contents = i; car.bounds = CGRect(x: 0, y: 0, width: 26, height: 26); car.anchorPoint = CGPoint(x: 0.5, y: 0.5) }
            if let f = Fanart.shared.ride { Task { @MainActor [weak self] in
                guard let i = await Fanart.shared.load(f, px: 200), let self, tripID == t?.id else { return }
                CATransaction.begin(); CATransaction.setDisableActions(true)
                car.contents = i; car.bounds = CGRect(origin: .zero, size: Stickers.size(i, 54)); car.anchorPoint = CGPoint(x: 0.5, y: 0.7)
                CATransaction.commit()
            } }
        }
        redraw()
    }
    private func renderTrip(_ s: CGSize) {
        guard tripAt.count > 1, let o = tripAt.first else { if road.path != nil { road.path = nil; casing.path = nil }; return }
        let p = CGMutablePath()
        var last = camera.screen(tripAt[0], in: s); p.move(to: last)
        for (i, w) in tripAt.enumerated().dropFirst() {          // no point drawing bends smaller than a couple of points
            let q = camera.screen(w, in: s)
            if i == tripAt.count - 1 || abs(q.x - last.x) + abs(q.y - last.y) > 3 { p.addLine(to: q); last = q }
        }
        road.path = p; casing.path = p
        let on = calls.map { camera.screen($0.at, in: s) }
        for ((c, q), o) in zip(zip(calls, on), StopNumbers.offsets(on, side: 22, pin: 26, bare: Set(calls.indices.filter { calls[$0].bare }))) {
            c.layer.isHidden = o == nil
            if let o { c.layer.position = CGPoint(x: q.x + o.width, y: q.y + o.height) }
        }
        let at = camera.screen(o, in: s)
        carHost.setAffineTransform(CGAffineTransform(a: 1 / camera.units, b: 0, c: 0, d: 1 / camera.units, tx: at.x, ty: at.y))
        car.setAffineTransform(CGAffineTransform(scaleX: camera.units, y: camera.units))
    }

    func setMe(_ p: CGPoint?) {
        let w = p.map { GameWorld.point(x: $0.x, y: $0.y) }
        if w == me || holdingMe { return }
        let new = me == nil
        me = w
        if meLayer.contents == nil, let i = image(YouPin()) { meLayer.contents = i; meLayer.bounds = CGRect(x: 0, y: 0, width: 44, height: 54); meLayer.anchorPoint = CGPoint(x: 0.5, y: 1) }
        if new, let w { watched = w; if !still { Self.spring(meLayer, from: 0.01) } }
        redraw()
    }
    func setRoute(_ stops: [MapItem]) {
        let p = stops.map { GameWorld.point(x: $0.x, y: $0.y) }
        if p != routeAt { routeAt = p; redraw() }
    }
    /// The chosen thing, then the landmarks to find it by.
    func setGuide(_ g: [MapItem]) {
        if g.map(\.ref) == guideRefs { return }
        guideRefs = g.map(\.ref)
        for l in labels { l.layer.removeFromSuperlayer() }
        labels = []
        guideAt = g.map { GameWorld.point(x: $0.x, y: $0.y) }
        for i in g.dropFirst() {
            guard let img = image(LandmarkTag(item: i)) else { continue }
            let l = CALayer()
            l.actions = Self.still; l.contents = img; l.zPosition = 5
            l.bounds = CGRect(x: 0, y: 0, width: CGFloat(img.width) / 3, height: CGFloat(img.height) / 3)
            l.minificationFilter = .trilinear
            l.anchorPoint = CGPoint(x: 0.5, y: 2)     // sits above its spot
            pinHost.addSublayer(l)
            if !still { Self.spring(l, from: 0.01, delay: 0.5) }
            labels.append((l, GameWorld.point(x: i.x, y: i.y)))
        }
        redraw()
    }
    private func renderOverlays(_ s: CGSize) {
        func at(_ p: CGPoint) -> CGPoint { camera.screen(p, in: s) }
        if routeAt.count > 1 || (routeAt.count == 1 && me != nil) {
            let p = CGMutablePath(); p.addLines(between: ((me.map { [$0] } ?? []) + routeAt).map(at)); route.path = p
        } else if route.path != nil { route.path = nil }
        renderTour(s); renderTrip(s)
        if guideAt.count > 1 {
            let p = CGMutablePath(); for q in guideAt.dropFirst() { p.move(to: at(q)); p.addLine(to: at(guideAt[0])) }; guide.path = p
        } else if guide.path != nil { guide.path = nil }
        var taken = guideAt.first.map { [CGRect(origin: at($0), size: .zero).insetBy(dx: -20, dy: -20)] } ?? []        // a name moves up or down where it would lie over the chosen pin or another name
        for l in labels {
            let q = at(l.at), b = l.layer.bounds, over = CGRect(x: q.x - b.width / 2, y: q.y - 2 * b.height, width: b.width, height: b.height)
            let r = [0, 3, -1.1, 4.1].lazy.map { over.offsetBy(dx: 0, dy: $0 * b.height) }.first { r in !taken.contains { $0.intersects(r) } } ?? over
            taken.append(r); l.layer.position = CGPoint(x: q.x, y: r.maxY + b.height)
        }
        meLayer.isHidden = me == nil
        if let me { meLayer.position = at(me) }
    }
    private func gamePoint(_ p: CGPoint) -> CGPoint { let w = camera.world(p, in: bounds.size); return CGPoint(x: w.x - GameWorld.half, y: GameWorld.half - w.y) }
    var centre: CGPoint { gamePoint(CGPoint(x: (insets.leading + bounds.width - insets.trailing) / 2, y: (insets.top + bounds.height - insets.bottom) / 2)) }
    private func overMe(_ p: CGPoint) -> Bool { guard let me else { return false }; let q = camera.screen(me, in: bounds.size); return abs(p.x - q.x) < 24 && p.y < q.y + 8 && p.y > q.y - 58 }
    private func dragMe(to p: CGPoint) { me = camera.world(CGPoint(x: p.x, y: p.y + 24), in: bounds.size); redraw() }
    private func dropMe(_ at: CGPoint? = nil) {
        holdingMe = false
        let w = at.map { camera.world($0, in: bounds.size) } ?? me
        if let w { aim = nil; watched = w; onMe(CGPoint(x: w.x - GameWorld.half, y: GameWorld.half - w.y)) }
        if !still { Self.spring(meLayer, from: 1.4) }
        Haptic.tap()
    }
    private func draw(_ p: CGPoint, start: Bool = false) {
        if start { stroke = [] }
        stroke.append(p)
        let path = CGMutablePath(); path.addLines(between: stroke)
        CATransaction.begin(); CATransaction.setDisableActions(true); circle.path = path; CATransaction.commit()
    }
    private func endDraw() {
        let ring = stroke.map(gamePoint)
        let fade = CABasicAnimation(keyPath: "opacity"); fade.fromValue = 1; fade.toValue = 0; fade.duration = 0.4
        circle.add(fade, forKey: "fade")
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.38) { [self] in circle.path = nil }
        stroke = []
        if ring.count > 5 { Haptic.tap(); onCircle(ring) }
    }

    private var arriving = false          // the next pins to appear pop in
    private let halo = CAShapeLayer()
    private var still: Bool {
        #if os(macOS)
        NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        #else
        UIAccessibility.isReduceMotionEnabled
        #endif
    }
    private static func spring(_ l: CALayer, from: CGFloat, delay: Double = 0) {
        let a = CASpringAnimation(perceptualDuration: 0.42, bounce: 0.42)
        a.keyPath = "transform.scale"
        a.fromValue = from; a.toValue = 1
        a.beginTime = CACurrentMediaTime() + delay; a.fillMode = .backwards; a.duration = a.settlingDuration
        l.add(a, forKey: "pop")
    }
    func setHighlight(_ rings: [[[Double]]]) {
        let p = CGMutablePath()
        for r in rings {
            let pts = r.compactMap { $0.count >= 2 ? GameWorld.point(x: $0[0], y: $0[1]) : nil }
            if pts.count > 2 { p.addLines(between: pts); p.closeSubpath() }
        }
        CATransaction.begin(); CATransaction.setDisableActions(true); outline.path = p; CATransaction.commit()
        redraw()
    }

    /// Draws pin pictures one at a time while nothing else is going on, so a zoom never has to wait for one.
    private func predraw(_ left: Set<String>) {
        guard let s = left.first else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.01) { [weak self] in
            guard let self else { return }
            _ = blip(s)
            predraw(left.subtracting([s]))
        }
    }

    private func dropPinLayers() {
        for l in pinLayers.values { l.isHidden = true; spare.append(l) }
        for e in leaving { e.layer.isHidden = true; e.layer.removeAllAnimations(); spare.append(e.layer) }
        pinLayers = [:]; leaving = []
    }

    /// Groups crowded pins into numbered ones. Only runs when the zoom crosses a step, never while panning.
    private func group(_ view: CGRect) {
        let level = items.count > 40 && camera.units > 1.6 ? MapPin.level(camera.units) : -99
        if level == pinLevel { return }
        pinLevel = level
        let old = pins
        if level == -99 {
            pins = grouped[level] ?? MapPin.singles(items)
        } else {
            pins = grouped[level] ?? MapPin.groups(items, level, names: names.plan?.areaBoxes(level) ?? [])
        }
        grouped[level] = pins
        if pinLayers.isEmpty { return }
        // whatever is unchanged stays put; the rest cross-fades
        var now: [String: Int] = [:]
        for (i, p) in pins.enumerated() where view.contains(p.at) { now[p.key] = i }
        var kept: [Int: CALayer] = [:]
        let until = CACurrentMediaTime() + Self.pinFade
        for (i, l) in pinLayers {
            if let j = now[old[i].key] { kept[j] = l } else {
                Self.fade(l, from: l.opacity, to: 0)
                leaving.append((l, old[i].at, until))
            }
        }
        pinLayers = kept
        fadePins = true
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.pinFade + 0.02) { [weak self] in self?.redraw() }
    }

    private func keep(_ all: [Int: [MapPin]], _ version: Int) { if version == pinsVersion { grouped.merge(all) { a, _ in a } } }

    private static let pinFade = 0.16
    private var fadePins = false
    private static func fade(_ l: CALayer, from: Float, to: Float) {
        let a = CABasicAnimation(keyPath: "opacity")
        a.fromValue = from; a.toValue = to; a.duration = pinFade
        a.fillMode = .forwards; a.isRemovedOnCompletion = to > 0
        l.add(a, forKey: "fade")
    }

    /// Found places are faint, and so is whatever lies under an area's name; the chosen pin and the stops of a route, which lie over it, never are.
    private func strength(_ p: MapPin, _ under: Bool) -> Float {
        if let r = p.item?.ref, r == selected || stops[r] != nil { return faded.contains(r) ? 0.35 : 1 }
        return (p.item.map { faded.contains($0.ref) } == true ? 0.35 : 1) * (under ? 0.3 : 1)
    }
    /// The cars to collect that have a sticker, and how far out (game units per point) each has room to wear it.
    private var stickers: [String: CGFloat] = [:]
    private var wearing: Set<String> = []
    /// Puts a car's sticker on once the map is close enough, and takes it off again. Returns whether that changed anything.
    private func wear(_ p: MapPin) -> Bool {
        guard let r = p.item?.ref, let room = stickers[r] else { return false }
        let has = wearing.contains(r), want = camera.units < room * (has ? 1.06 : 1)      // not on and off at the very edge
        if want == has { return false }
        if want { wearing.insert(r) } else { wearing.remove(r) }
        return true
    }
    /// What a pin looks like: a numbered group, a blip, or a sticker of the thing itself for the chosen place and, close up, the cars.
    private func dress(_ l: CALayer, _ p: MapPin) {
        let on = p.item != nil && p.item?.ref == selected, n = p.item.flatMap { stops[$0.ref] }
        if let r = p.item?.ref, on || wearing.contains(r), let f = Fanart.shared.sticker(r) {
            if let i = Fanart.shared.cached(f, px: Stickers.pixels) {
                l.minificationFilter = .trilinear; l.opacity = strength(p, false); l.contents = i
                l.bounds = CGRect(origin: .zero, size: Stickers.size(i, on ? 112 : Stickers.width))
                l.zPosition = on ? 3 : n != nil ? 2 : -0.5       // under the pins, so that none is hidden
                number(l, p, n)
                return
            }
            Task { @MainActor [weak self, weak l] in          // until it's decoded, the pin it always had
                guard await Fanart.shared.load(f, px: Stickers.pixels) != nil, let self, let l, let i = pinLayers.first(where: { $0.value === l })?.key, pins[i].item?.ref == r, r == selected || wearing.contains(r) else { return }
                CATransaction.begin(); CATransaction.setDisableActions(true); dress(l, pins[i]); CATransaction.commit()
                if !still { Self.spring(l, from: 0.5) }
                redraw()
            }
        }
        l.minificationFilter = .trilinear
        l.opacity = strength(p, false)
        l.zPosition = on ? 3 : n != nil ? 2 : p.item == nil ? 1 : 0
        let d: CGFloat = on ? 36 : p.radius * 2
        l.bounds = CGRect(x: 0, y: 0, width: d, height: d)
        l.contents = p.item.map { blip($0.cat) } ?? cluster(p.items.count, small: p.radius < 16)
        number(l, p, n)
    }
    /// A stop's number next to its pin.
    private func number(_ l: CALayer, _ p: MapPin, _ n: Int?) {
        if n == nil, l.sublayers == nil { return }
        l.sublayers = nil
        if let n {
            let b = CALayer(); b.actions = Self.still
            b.contents = stopNumber(n); b.bounds = CGRect(x: 0, y: 0, width: 19, height: 19)
            l.addSublayer(b); place(b, p, l.bounds.size); l.zPosition += 0.9 - 0.01 * CGFloat(min(n, 80))
        }
    }
    // where each stop's number sits next to its pin, worked out again when the zoom crosses a step; nil when it has to wait for a closer look
    private var stopLevel: Int?, stopAt: [String: CGSize?] = [:]
    private func place(_ b: CALayer, _ p: MapPin, _ d: CGSize) {
        guard let r = p.item?.ref, let o = stopAt[r, default: CGSize(width: 10.5, height: -10.5)] else { b.isHidden = true; return }
        b.isHidden = false; b.position = CGPoint(x: d.width / 2 + o.width, y: d.height / 2 + o.height)
    }
    private func placeStops(_ s: CGSize) {
        let level = Int((log2(camera.units) * 4).rounded())
        if stops.isEmpty || level == stopLevel { return }
        stopLevel = level
        let order = pins.filter { $0.item.map { stops[$0.ref] != nil } == true }.sorted { stops[$0.item!.ref]! < stops[$1.item!.ref]! }
        stopAt = Dictionary(zip(order.map { $0.item!.ref }, StopNumbers.offsets(order.map { camera.screen($0.at, in: s) }, side: 19, pin: 26))) { a, _ in a }
        for (i, l) in pinLayers { if let b = l.sublayers?.first { place(b, pins[i], l.bounds.size) } }
    }
    private func stopNumber(_ n: Int) -> CGImage? { cluster(n, side: 19, ring: CGColor(gray: 1, alpha: 1), fill: CGColor(srgbRed: 0, green: 0.44, blue: 0.94, alpha: 1), text: CGColor(gray: 1, alpha: 1)) }

    private func renderPins(_ s: CGSize) {
        let view = camera.visible(in: s).insetBy(dx: -24 * camera.units, dy: -24 * camera.units)
        group(view)
        let now = CACurrentMediaTime()
        leaving.removeAll { e in
            if now < e.until { e.layer.position = camera.screen(e.at, in: s); return false }
            e.layer.isHidden = true; e.layer.removeAllAnimations(); spare.append(e.layer)
            return true
        }
        var ringed = false
        let areas = names.areas(camera, in: s)
        for (i, p) in pins.enumerated() {
            guard view.contains(p.at) else {
                if let l = pinLayers.removeValue(forKey: i) { l.isHidden = true; spare.append(l) }
                continue
            }
            let at = camera.screen(p.at, in: s), seen = strength(p, areas.contains { $0.insetBy(dx: -4, dy: -3).contains(at) })
            if wear(p), let l = pinLayers[i] { dress(l, p); if !still { Self.spring(l, from: 0.5) } }
            let l = pinLayers[i] ?? {
                let n = spare.popLast() ?? { let c = CALayer(); c.actions = Self.still; pinHost.addSublayer(c); return c }()
                n.removeAllAnimations()
                dress(n, p); n.opacity = seen
                n.isHidden = false
                if arriving, !still {     // a ripple out from the middle
                    Self.spring(n, from: 0.01, delay: min(0.45, hypot(Double(at.x - s.width / 2), Double(at.y - s.height / 2)) / 1600))
                } else if fadePins { Self.fade(n, from: 0, to: n.opacity) }
                pinLayers[i] = n
                return n
            }()
            l.position = at
            if l.opacity != seen { l.opacity = seen }
            if let r = selected, p.item?.ref == r { halo.isHidden = still; halo.position = l.position; ringed = true }
        }
        placeStops(s)
        if !ringed { halo.isHidden = true }
        fadePins = false; arriving = false
    }

    private func image<V: View>(_ v: V) -> CGImage? { let r = ImageRenderer(content: v); r.scale = 3; return r.cgImage }
    private func blip(_ s: String) -> CGImage? { if let i = blips[s] { return i }; let i = PinArt.shared.flatMap { $0.image($0.kind(s), side: 78) }; blips[s] = i; return i }
    /// Drawn directly: there can be hundreds of different numbers, and a SwiftUI render of each would stall a zoom.
    private func cluster(_ n: Int, small: Bool) -> CGImage? {
        let key = small ? -n : n
        if let i = clusters[key] { return i }
        let i = cluster(n, side: small ? 24 : 32, font: small ? 9.5 : 12, ring: CGColor(gray: 0.067, alpha: 1), fill: CGColor(gray: 1, alpha: 1), text: CGColor(gray: 0, alpha: 1))
        clusters[key] = i
        return i
    }
    private func cluster(_ n: Int, side: CGFloat, font size: CGFloat = 12, ring: CGColor, fill: CGColor, text: CGColor) -> CGImage? {
        let k: CGFloat = 3, d = side * k, edge = side / 16 * k, font = side == 32 ? Self.clusterFont : CTFontCreateCopyWithAttributes(Self.clusterFont, size * k, nil, nil)
        guard let c = CGContext(data: nil, width: Int(d), height: Int(d), bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue) else { return nil }
        c.setFillColor(ring); c.fillEllipse(in: CGRect(x: 0, y: 0, width: d, height: d))
        c.setFillColor(fill); c.fillEllipse(in: CGRect(x: edge, y: edge, width: d - 2 * edge, height: d - 2 * edge))
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: n > 999 ? "\(n / 1000)k+" : "\(n)", attributes: [.font: font, .foregroundColor: text]))
        let w = CTLineGetTypographicBounds(line, nil, nil, nil)
        c.textPosition = CGPoint(x: (d - w) / 2, y: (d - CTFontGetCapHeight(font)) / 2)
        CTLineDraw(line, c)
        return c.makeImage()
    }
    private static let clusterFont: CTFont = {
        #if os(macOS)
        let f = NSFont.systemFont(ofSize: 36, weight: .heavy)
        return (f.fontDescriptor.withDesign(.rounded).flatMap { NSFont(descriptor: $0, size: 36) } ?? f) as CTFont
        #else
        let f = UIFont.systemFont(ofSize: 36, weight: .heavy)
        return (f.fontDescriptor.withDesign(.rounded).map { UIFont(descriptor: $0, size: 36) } ?? f) as CTFont
        #endif
    }()

    private func tapped(_ at: CGPoint) {
        // a sticker is bigger than a finger, so anywhere on it will do
        let hit = pinLayers.filter { k, l in let d = l.bounds.width; return hypot(l.position.x - at.x, l.position.y - at.y) < 24 || d > 48 && l.frame.contains(at) }
            .map { (pins[$0.key], hypot($0.value.position.x - at.x, $0.value.position.y - at.y)) }.min { $0.1 < $1.1 }
        guard let p = hit?.0 else { onSelect(nil); return }
        choose(p)
    }
    private func choose(_ p: MapPin) {
        if let i = p.item { aim = nil; watched = p.at; onSelect(i) } else {
            let pts = p.items.map { GameWorld.point(x: $0.x, y: $0.y) }
            fit(bounding(pts), pad: 0.25)
        }
    }

    // MARK: VoiceOver

    /// The pins on the uncovered part of the map, nearest the middle first, as things to read out and open.
    private var spokenPins: [(pin: MapPin, at: CGPoint)] {
        let clear = CGRect(x: insets.leading - 24, y: insets.top - 50, width: bounds.width - insets.leading - insets.trailing + 72, height: bounds.height - insets.top - insets.bottom + 74)
        let mid = CGPoint(x: clear.midX, y: clear.midY)
        return pinLayers.map { (pins[$0.key], $0.value.position) }.filter { clear.contains($0.1) }
            .sorted { hypot($0.1.x - mid.x, $0.1.y - mid.y) < hypot($1.1.x - mid.x, $1.1.y - mid.y) }.prefix(40).map { (pin: $0.0, at: $0.1) }
    }
    private func spoken(_ p: MapPin) -> String {
        guard let i = p.item else { return "\(p.items.count) places" }
        return [stops[i.ref].map { "Stop \($0)" } ?? "", i.name, i.catName, i.district].filter { !$0.isEmpty }.joined(separator: ", ") + (faded.contains(i.ref) ? ", found" : "")
    }
    private var spokenMap: String { items.isEmpty ? "No pins" : items.count == 1 ? "1 pin" : "\(items.count.formatted()) pins" }

    #if os(macOS)
    override func accessibilityValue() -> Any? { spokenMap }
    override func accessibilityChildren() -> [Any]? {
        spokenPins.map { p in
            let e = PinElement()
            e.setAccessibilityRole(.button); e.setAccessibilityLabel(spoken(p.pin)); e.setAccessibilityParent(self)
            e.setAccessibilityFrameInParentSpace(CGRect(x: p.at.x - 18, y: bounds.height - p.at.y - 18, width: 36, height: 36))
            e.open = { [weak self] in self?.choose(p.pin) }
            return e
        }
    }
    private final class PinElement: NSAccessibilityElement {
        var open: () -> Void = {}
        override func accessibilityPerformPress() -> Bool { open(); return true }
    }
    #else
    private var pinElements: [String: PinElement] = [:]       // kept, so VoiceOver doesn't lose its place when the map redraws
    private lazy var mapElement: UIAccessibilityElement = {
        let e = UIAccessibilityElement(accessibilityContainer: self)
        e.accessibilityLabel = "Map of Leonida"
        e.accessibilityHint = "Swipe up or down for zoom actions. Pins follow."
        e.accessibilityCustomActions = [
            UIAccessibilityCustomAction(name: "Zoom in") { [weak self] _ in self?.zoomStep(2); return true },
            UIAccessibilityCustomAction(name: "Zoom out") { [weak self] _ in self?.zoomStep(0.5); return true },
            UIAccessibilityCustomAction(name: "Show all of Leonida") { [weak self] _ in self?.home(); return true },
        ]
        return e
    }()
    override var accessibilityElements: [Any]? {
        get {
            mapElement.accessibilityFrameInContainerSpace = bounds; mapElement.accessibilityValue = spokenMap
            var kept: [String: PinElement] = [:]
            let list = spokenPins.map { p in
                let e = pinElements[p.pin.key] ?? PinElement(accessibilityContainer: self)
                e.accessibilityLabel = spoken(p.pin); e.accessibilityTraits = p.pin.item != nil && p.pin.item?.ref == selected ? [.button, .selected] : .button
                e.accessibilityHint = p.pin.item == nil ? "Zooms in on them" : nil
                e.accessibilityFrameInContainerSpace = CGRect(x: p.at.x - 22, y: p.at.y - 22, width: 44, height: 44)
                e.open = { [weak self] in self?.choose(p.pin) }
                kept[p.pin.key] = e
                return e
            }
            pinElements = kept
            return [mapElement] + list
        }
        set {}
    }
    private final class PinElement: UIAccessibilityElement {
        var open: () -> Void = {}
        override func accessibilityActivate() -> Bool { open(); return true }
    }
    #endif

    // MARK: camera

    private func bounding(_ pts: [CGPoint]) -> CGRect {
        guard let f = pts.first else { return GameWorld.island }
        return pts.reduce(CGRect(origin: f, size: .zero)) { $0.union(CGRect(origin: $1, size: .zero)) }
    }

    /// The opening shot: start high above Leonida and settle onto it.
    func arrive() {
        fit(GameWorld.island, animated: false, slack: slack)
        guard !MapStats.on, !still else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { [self] in
            let end = camera
            camera.units = min(MapCamera.farthest, end.units * 2.2)
            let f = Flight(camera, end, width: max(bounds.width, bounds.height))
            flight = (f, 0, 1.2)
            startLink()
        }
    }

    /// The room left for the map changed: frame the same thing again, or slide what was just tapped out from under the card.
    func setInsets(_ new: EdgeInsets) {
        if new == insets { return }
        let step = max(abs(new.top - insets.top), abs(new.leading - insets.leading), abs(new.bottom - insets.bottom), abs(new.trailing - insets.trailing))
        insets = new
        guard fitted, bounds.width > 50 else { return }
        if let aim {
            if step < 30, flight == nil { camera = aim(); redraw() } else { fly(aim()) }
        } else if let watched {
            let to = camera.showing(watched, in: bounds.size, clear: new, margin: 34)
            if to != camera { fly(to) }
        }
    }

    /// How much closer to the map's buttons the whole island may come: they fit in its corners.
    var slack = EdgeInsets()
    func home(animated: Bool = true) { fit(GameWorld.island, animated: animated, slack: slack) }

    func fit(items: [MapItem], rings: [[[Double]]]) {
        let pts = items.map { GameWorld.point(x: $0.x, y: $0.y) } + rings.joined().compactMap { $0.count >= 2 ? GameWorld.point(x: $0[0], y: $0[1]) : nil }
        fit(pts.isEmpty ? GameWorld.island : bounding(pts), pad: 0.06)
    }

    private func fit(_ r: CGRect, pad: CGFloat = 0, animated: Bool = true, floor least: CGFloat = 900, slack: EdgeInsets = EdgeInsets()) {
        var r = r.insetBy(dx: -r.width * pad, dy: -r.height * pad)
        r = r.insetBy(dx: -max(0, least - r.width) / 2, dy: -max(0, least - r.height) / 2)
        let framed = r
        let target = { [unowned self] in MapCamera.fitting(framed, in: bounds.size, top: max(0, insets.top - slack.top), left: max(0, insets.leading - slack.leading), bottom: max(0, insets.bottom - slack.bottom), right: max(0, insets.trailing - slack.trailing)) }
        aim = target; watched = nil
        if bounds.width > 50, bounds.height > 50 {
            fittedFor = bounds.size
            if animated && fitted { fly(target()) } else { camera = target(); fitted = true; redraw() }
        } else { redraw() }
    }

    func go(to item: MapItem) { go(x: item.x, y: item.y) }
    func go(both a: MapItem, _ b: MapItem) { fit(bounding([a, b].map { GameWorld.point(x: $0.x, y: $0.y) }), pad: 0.3, floor: 260) }
    func go(along p: [CGPoint]) { if !p.isEmpty { fit(bounding(p.map { GameWorld.point(x: $0.x, y: $0.y) }), pad: 0.18, floor: 700) } }
    func go(x: Double, y: Double) {
        let p = GameWorld.point(x: x, y: y), u = min(camera.units, 1.6)
        fit(CGRect(x: p.x, y: p.y, width: 0, height: 0), floor: max(u * 560, 1300))
    }

    func zoomStep(_ f: CGFloat) {
        glide(f, at: CGPoint(x: (insets.leading + bounds.width - insets.trailing) / 2, y: (insets.top + bounds.height - insets.bottom) / 2))
    }

    /// Zoom by `f` smoothly, holding the point under `p`. Repeated calls add up into one continuous move.
    private func glide(_ f: CGFloat, at p: CGPoint) {
        aim = nil; watched = nil; flight = nil; velocity = .zero
        let room = (log(camera.units / MapCamera.farthest), log(camera.units / MapCamera.closest))
        zoomLeft = min(room.1, max(room.0, zoomLeft + log(f)))
        zoomAt = p
        startLink()
    }
    private func nudge(_ x: CGFloat, _ y: CGFloat) {
        aim = nil; watched = nil; flight = nil; velocity = .zero
        panLeft.x += x; panLeft.y += y
        startLink()
    }
    private func halt() { velocity = .zero; flight = nil; zoomLeft = 0; panLeft = .zero }

    /// A pinch: follows the fingers exactly, then drifts to a stop.
    private func pinchMoved(by f: CGFloat, at p: CGPoint) {
        let now = CACurrentMediaTime(), dt = max(0.004, now - pinch.time)
        pinch = (dt > 0.1 ? 0 : pinch.speed * 0.6 + CGFloat(log(Double(f)) / dt * 0.4), now)
        zoomAt = p
        zoom(f, at: p)
    }
    private func pinchEnded() {
        if CACurrentMediaTime() - pinch.time < 0.06, abs(pinch.speed) > 0.4 { glide(exp(max(-0.5, min(0.5, pinch.speed * 0.1))), at: zoomAt) }
        pinch = (0, 0)
    }

    func jump(_ c: MapCamera) { aim = nil; camera = c; fitted = true; redraw() }

    private func fly(_ to: MapCamera) {
        halt()
        if still { camera = to; redraw(); return }
        let f = Flight(camera, to, width: max(bounds.width, bounds.height))
        flight = (f, 0, min(1.7, max(0.45, f.length * 0.42)))
        startLink()
    }

    private func pan(_ d: CGPoint) { flight = nil; zoomLeft = 0; panLeft = .zero; aim = nil; watched = nil; camera.center.x -= d.x * camera.units; camera.center.y -= d.y * camera.units; redraw() }
    private func zoom(_ f: CGFloat, at p: CGPoint) { flight = nil; zoomLeft = 0; panLeft = .zero; aim = nil; watched = nil; velocity = .zero; camera.zoom(f, at: p, in: bounds.size); redraw() }
    private func coast(_ v: CGPoint) { velocity = v; if hypot(v.x, v.y) > 60 { startLink() } else { velocity = .zero } }

    private func startLink() {
        if link != nil { return }
        lastTick = 0
        #if os(macOS)
        link = displayLink(target: self, selector: #selector(tick(_:)))
        link?.preferredFrameRateRange = .init(minimum: 60, maximum: 240, preferred: 120)
        #else
        link = CADisplayLink(target: self, selector: #selector(tick(_:)))
        link?.preferredFrameRateRange = .init(minimum: 60, maximum: 120, preferred: 120)
        #endif
        link?.add(to: .main, forMode: .common)
    }

    @objc private func tick(_ l: CADisplayLink) {
        // when this frame will be seen, so steps stay even however late this runs
        let now = l.targetTimestamp
        let dt = lastTick == 0 ? l.duration : min(0.05, now - lastTick)
        lastTick = now
        if var f = flight {
            if f.start == 0 { f.start = now - l.duration; flight = f }
            let t = min(1, (now - f.start) / f.time), e = t * t * t * (t * (t * 6 - 15) + 10)
            camera = f.path.at(e)
            if t >= 1 { flight = nil }
        } else if zoomLeft != 0 || panLeft != .zero {
            let k = 1 - exp(-dt * 14)
            let dz = abs(zoomLeft) < 0.002 ? zoomLeft : zoomLeft * k
            let dp = hypot(panLeft.x, panLeft.y) < 0.3 ? panLeft : CGPoint(x: panLeft.x * k, y: panLeft.y * k)
            zoomLeft -= dz; panLeft.x -= dp.x; panLeft.y -= dp.y
            camera.center.x -= dp.x * camera.units; camera.center.y -= dp.y * camera.units
            if dz != 0 { camera.zoom(exp(dz), at: zoomAt, in: bounds.size) }
        } else if velocity != .zero {
            let k = pow(0.06, dt), far = (k - 1) / log(0.06)
            camera.center.x -= velocity.x * far * camera.units; camera.center.y -= velocity.y * far * camera.units
            velocity = CGPoint(x: velocity.x * k, y: velocity.y * k)
            if hypot(velocity.x, velocity.y) < 6 { velocity = .zero }
        } else {
            l.invalidate(); link = nil; return
        }
        redraw()
    }

    // MARK: input

    #if os(macOS)
    private var drag: (last: CGPoint, time: Double, moved: CGFloat)?

    override func scrollWheel(with e: NSEvent) {
        if e.hasPreciseScrollingDeltas, !e.modifierFlags.contains(.command) {
            velocity = .zero
            pan(CGPoint(x: e.scrollingDeltaX, y: e.scrollingDeltaY))          // trackpad; the system supplies the glide
        } else {
            let p = convert(e.locationInWindow, from: nil)
            if e.hasPreciseScrollingDeltas { zoom(exp(max(-0.5, min(0.5, e.scrollingDeltaY * 0.01))), at: p) }
            else { glide(exp(max(-0.6, min(0.6, e.scrollingDeltaY * 0.12))), at: p) }       // mouse wheel
        }
    }
    override func magnify(with e: NSEvent) {
        if e.phase == .ended || e.phase == .cancelled { pinchEnded() } else if e.magnification != 0 { pinchMoved(by: max(0.2, 1 + e.magnification), at: convert(e.locationInWindow, from: nil)) }
    }
    override func smartMagnify(with e: NSEvent) { glide(2.5, at: convert(e.locationInWindow, from: nil)) }
    override func mouseDown(with e: NSEvent) {
        window?.makeFirstResponder(self)
        halt()
        let p = convert(e.locationInWindow, from: nil)
        if circling { draw(p, start: true); return }
        if overMe(p) { holdingMe = true; return }
        drag = (p, e.timestamp, 0)
    }
    override func mouseDragged(with e: NSEvent) {
        if circling { draw(convert(e.locationInWindow, from: nil)); return }
        if holdingMe { dragMe(to: convert(e.locationInWindow, from: nil)); return }
        guard let d = drag else { return }
        let p = convert(e.locationInWindow, from: nil), by = CGPoint(x: p.x - d.last.x, y: p.y - d.last.y)
        pan(by)
        let dt = max(0.004, e.timestamp - d.time)
        velocity = CGPoint(x: velocity.x * 0.5 + by.x / dt * 0.5, y: velocity.y * 0.5 + by.y / dt * 0.5)
        drag = (p, e.timestamp, d.moved + hypot(by.x, by.y))
    }
    override func rightMouseDown(with e: NSEvent) { dropMe(convert(e.locationInWindow, from: nil)) }
    override func mouseUp(with e: NSEvent) {
        if circling { endDraw(); return }
        if holdingMe { dropMe(); return }
        guard let d = drag else { return }
        drag = nil
        let p = convert(e.locationInWindow, from: nil)
        if d.moved < 4 {
            velocity = .zero
            if e.clickCount == 2 { glide(e.modifierFlags.contains(.option) ? 0.5 : 2, at: p) } else { tapped(p) }
        } else { coast(e.timestamp - d.time < 0.06 ? velocity : .zero) }
    }
    override func keyDown(with e: NSEvent) {
        switch e.keyCode {
        case 123: nudge(110, 0); case 124: nudge(-110, 0); case 125: nudge(0, -110); case 126: nudge(0, 110)
        case 24, 69: zoomStep(1.6); case 27, 78: zoomStep(1 / 1.6)
        default: super.keyDown(with: e)
        }
    }
    func demoDrag() {
        guard let w = window else { return }
        let c = CGPoint(x: bounds.width * 0.62, y: bounds.height * 0.45)
        func send(_ t: NSEvent.EventType, _ p: CGPoint) { if let e = NSEvent.mouseEvent(with: t, location: convert(p, to: nil), modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: w.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1) { w.sendEvent(e) } }
        let before = camera
        let ring = (0...40).map { let a = Double($0) / 40 * 2 * .pi; return CGPoint(x: c.x + cos(a) * 130, y: c.y + sin(a) * 130) }
        send(.leftMouseDown, ring[0]); ring.forEach { send(.leftMouseDragged, $0) }; send(.leftMouseUp, ring[40])
        print("DEMO lasso: map held still \(camera == before)")
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) { [self] in
            send(.rightMouseDown, c)
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [self] in
                let was = me, at = CGPoint(x: c.x, y: c.y - 25)
                send(.leftMouseDown, at); send(.leftMouseDragged, CGPoint(x: at.x + 60, y: at.y + 40)); send(.leftMouseUp, CGPoint(x: at.x + 60, y: at.y + 40))
                print("DEMO you pin: dropped \(was != nil), dragged \(was != me)"); fflush(stdout)
            }
        }
    }
    /// Stress mode only: does a trackpad scroll and a ⌘-scroll reach the map and move it?
    func inputCheck() {
        guard let w = window, let root = w.contentView else { return }
        let mid = CGPoint(x: bounds.width * 0.7, y: bounds.height * 0.4)
        let hit = root.superview?.hitTest(convert(mid, to: nil))
        func scroll(_ cmd: Bool) -> Bool {
            let before = camera
            let e = CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 2, wheel1: 20, wheel2: 30, wheel3: 0)!
            if cmd { e.flags = .maskCommand }
            e.location = CGPoint(x: w.frame.minX + mid.x, y: (NSScreen.screens[0].frame.maxY - w.frame.maxY) + mid.y)
            e.setIntegerValueField(.mouseEventWindowUnderMousePointer, value: Int64(w.windowNumber))
            e.setIntegerValueField(.mouseEventWindowUnderMousePointerThatCanHandleThisEvent, value: Int64(w.windowNumber))
            guard let n = NSEvent(cgEvent: e) else { return false }
            (hit ?? self).scrollWheel(with: n)
            return camera != before
        }
        print("STRESS input: hit \(hit.map { String(describing: type(of: $0)) } ?? "nil"), pan \(scroll(false)), zoom \(scroll(true))")
    }
    override func viewDidChangeBackingProperties() { super.viewDidChangeBackingProperties(); redraw() }
    #else
    private func addGestures() {
        let p = UIPanGestureRecognizer(target: self, action: #selector(panned)), z = UIPinchGestureRecognizer(target: self, action: #selector(pinched))
        let d = UITapGestureRecognizer(target: self, action: #selector(doubleTapped)), t = UITapGestureRecognizer(target: self, action: #selector(tapGesture))
        p.maximumNumberOfTouches = 2
        p.allowedScrollTypesMask = .all
        d.numberOfTapsRequired = 2
        t.require(toFail: d)
        let out = UITapGestureRecognizer(target: self, action: #selector(twoFingerTapped))
        out.numberOfTouchesRequired = 2
        out.delegate = self; addGestureRecognizer(out)
        let h = UILongPressGestureRecognizer(target: self, action: #selector(held))
        h.delegate = self; addGestureRecognizer(h)
        for g in [p, z, d, t] { g.delegate = self; addGestureRecognizer(g) }
    }
    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) { halt(); super.touchesBegan(touches, with: event) }
    @objc private func panned(_ g: UIPanGestureRecognizer) {
        let at = g.location(in: self)
        if circling {
            if g.state == .began { draw(at, start: true) } else if g.state == .changed { draw(at) } else { endDraw() }
            return
        }
        if g.state == .began { velocity = .zero; holdingMe = g.numberOfTouches == 1 && overMe(at) }
        if holdingMe { if g.state == .changed { dragMe(to: at) } else if g.state != .began { dropMe() }; return }
        pan(g.translation(in: self)); g.setTranslation(.zero, in: self)
        if g.state == .ended { coast(g.velocity(in: self)) }
    }
    @objc private func pinched(_ g: UIPinchGestureRecognizer) {
        if g.state == .changed { pinchMoved(by: g.scale, at: g.location(in: self)) } else if g.state == .ended { pinchEnded() }
        g.scale = 1
    }
    @objc private func held(_ g: UILongPressGestureRecognizer) { if g.state == .began, !circling, !holdingMe { dropMe(g.location(in: self)) } }
    @objc private func doubleTapped(_ g: UITapGestureRecognizer) { glide(2, at: g.location(in: self)) }
    @objc private func twoFingerTapped(_ g: UITapGestureRecognizer) { glide(0.5, at: g.location(in: self)) }
    @objc private func tapGesture(_ g: UITapGestureRecognizer) { tapped(g.location(in: self)) }
    #endif
}

#if os(iOS)
extension GameMapView: UIGestureRecognizerDelegate {
    func gestureRecognizer(_ a: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith b: UIGestureRecognizer) -> Bool {
        (a is UIPanGestureRecognizer && b is UIPinchGestureRecognizer) || (a is UIPinchGestureRecognizer && b is UIPanGestureRecognizer)
    }
}
#endif

/// A one-off instruction from a button to the map.
struct MapCommand: Equatable {
    enum Kind: Equatable { case home, zoomIn, zoomOut, item(MapItem), point(CGPoint), both(MapItem, MapItem), frame([CGPoint]) }
    var kind = Kind.home
    var id = UUID()
}

struct AtlasMapView: PlatformRepresentable {
    var layer: MapLayer
    var shown: [MapItem]        // result pins plus the switched-on filters
    var filtered: Bool          // a filter is on
    var shownID: UUID
    var faded: Set<String>      // refs already found
    var selected: String?
    var insets: EdgeInsets      // map area covered by the panel and tab bar
    var slack = EdgeInsets()
    var command: MapCommand
    var sections: [DistrictSection]
    var landmarks: [RawLandmark]
    var me: CGPoint?
    var route: [MapItem]
    var guide: [MapItem]
    var tour: (id: String, path: () -> [CGPoint])
    var trip: Trip?
    var circling: Bool
    var onSelect: (MapItem?) -> Void
    var onMe: (CGPoint) -> Void
    var onCircle: ([CGPoint]) -> Void
    var onReady: (@escaping () -> (CGPoint, Double)) -> Void

    final class Coordinator { var shownID: UUID?, fitID: UUID?, command: UUID?, highlight: [String] = [] }
    func makeCoordinator() -> Coordinator { Coordinator() }

    @MainActor private func make() -> GameMapView {
        let m = GameMapView(frame: .zero)
        onReady { [weak m] in (m?.centre ?? .zero, (m?.camera.units).map { Double($0) } ?? 99) }
        if MapStats.on {
            let s = MapStress(host: m) { [weak m] x, y, u in m?.jump(MapCamera(center: GameWorld.point(x: x, y: y), units: u)) }
            #if os(macOS)
            DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [weak m] in m?.inputCheck() }
            #endif
            s.extra = { [weak m] in m.map { "frames drawn \($0.frames), blank \($0.bare), still sharpening \($0.soft), draw p50/p99/max " + $0.drawTimes.sorted().percentiles } ?? "" }
        }
        #if os(macOS)
        if UserDefaults.standard.string(forKey: "demo") == "lasso" {      // stands in for a hand: drags a circle, or the you pin
            DispatchQueue.main.asyncAfter(deadline: .now() + 5) { [weak m] in m?.demoDrag() }
        }
        #endif
        return m
    }

    @MainActor private func update(_ m: GameMapView, _ c: Coordinator) {
        m.onSelect = onSelect
        m.slack = slack
        m.setInsets(insets)
        if c.shownID != shownID { c.shownID = shownID; m.setItems(shown); m.setStops(layer.numbered ? layer.items.map(\.ref) : []) }
        m.setLettered(!filtered && shown.count < 2 && trip == nil && route.isEmpty && tour.id.isEmpty)
        m.setSections(sections, landmarks: landmarks)
        m.setFaded(faded)
        m.setSelected(selected)
        m.onMe = onMe; m.onCircle = onCircle
        if m.circling != circling { m.circling = circling }
        m.setMe(me); m.setRoute(route); m.setGuide(guide); m.setTour(tour.id, tour.path); m.setTrip(trip)
        let rings = sections.filter { layer.highlight.contains($0.name) }.map(\.points)
        if c.highlight != layer.highlight { c.highlight = layer.highlight; m.setHighlight(rings) }
        if c.fitID != layer.fitID {
            let first = c.fitID == nil
            c.fitID = layer.fitID
            if first { m.arrive() } else if !layer.items.isEmpty || !rings.isEmpty { m.fit(items: layer.items, rings: rings) }
        }
        if c.command != command.id {
            if c.command != nil { switch command.kind { case .home: m.home(); case .zoomIn: m.zoomStep(2); case .zoomOut: m.zoomStep(0.5); case .item(let i): m.go(to: i); case .point(let p): m.go(x: p.x, y: p.y); case .both(let a, let b): m.go(both: a, b); case .frame(let p): m.go(along: p) } }
            c.command = command.id
        }
    }

    #if os(macOS)
    func makeNSView(context: Context) -> GameMapView { make() }
    func updateNSView(_ v: GameMapView, context: Context) { update(v, context.coordinator) }
    #else
    func makeUIView(context: Context) -> GameMapView { make() }
    func updateUIView(_ v: GameMapView, context: Context) { update(v, context.coordinator) }
    #endif
}

private extension [Double] {
    var percentiles: String { isEmpty ? "-" : [0.5, 0.99, 1].map { String(format: "%.2f", self[Swift.min(count - 1, Int(Double(count) * $0))] * 1000) }.joined(separator: "/") + " ms" }
}

/// The car that drives a trip.
private struct CarDot: View {
    var body: some View {
        ZStack {
            Circle().fill(.white).frame(width: 26, height: 26)
            Circle().fill(Tone.pink).frame(width: 20, height: 20)
            Image(systemName: "car.fill").font(.system(size: 11, weight: .bold)).foregroundStyle(.white)
        }
    }
}

/// A stop on a drive.
private struct StopNumber: View {
    let n: Int
    var body: some View {
        ZStack {
            Circle().fill(.white).frame(width: 22, height: 22)
            Circle().fill(Tone.pink).frame(width: 18, height: 18)
            Text("\(n)").font(.system(size: n < 10 ? 12 : 10, weight: .heavy)).foregroundStyle(.black)
        }
    }
}

/// The "you" marker.
private struct YouPin: View {
    var body: some View {
        ZStack(alignment: .top) {
            Image(systemName: "triangle.fill").resizable().frame(width: 18, height: 16).rotationEffect(.degrees(180)).foregroundStyle(.black).offset(y: 38)
            Circle().fill(.black).frame(width: 44, height: 44)
            Circle().fill(Tone.pink).frame(width: 38, height: 38).offset(y: 3)
            Image(systemName: "figure.wave").font(.system(size: 21, weight: .heavy)).foregroundStyle(.black).offset(y: 11)
        }
        .frame(width: 44, height: 54, alignment: .top)
    }
}

/// A landmark's name on the map.
private struct LandmarkTag: View {
    let item: MapItem
    var body: some View {
        HStack(spacing: 6) {
            BlipView(slug: item.cat, size: 20)
            Text(item.name).font(.system(size: 13, weight: .bold)).foregroundStyle(.black).lineLimit(1)
        }
        .padding(.leading, 4).padding(.trailing, 10).padding(.vertical, 4)
        .background(.white, in: Capsule())
    }
}
