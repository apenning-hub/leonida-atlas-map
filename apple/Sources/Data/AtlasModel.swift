import Foundation
import Observation
import SwiftUI

struct MapLayer: Equatable {
    var title: String
    var items: [MapItem]
    var highlight: [String]      // section names to outline
    var numbered = false         // the stops of a route, in order
    var keepsFound = false       // Hide Found leaves these alone: the one place you asked for, or the stops of a drive
    var fitID = UUID()
    static let empty = MapLayer(title: "", items: [], highlight: [])
}

/// The modes on the tab bar.
enum Mode: String, CaseIterable, Identifiable {
    case ask, filters, checklist, missables
    var id: String { rawValue }
    var title: String {
        switch self { case .ask: "Ask"; case .filters: "Filters"; case .checklist: "100%"; case .missables: "Missables" }
    }
    var symbol: String {
        switch self {
        case .ask: "sparkles"; case .filters: "line.3.horizontal.decrease"; case .checklist: "checkmark.circle"
        case .missables: "exclamationmark.triangle"
        }
    }
}

@MainActor @Observable
final class AtlasModel {
    var data: AtlasData?
    var missables = Missables()
    var hundred = Hundred(lines: [], lists: [])
    var loadError: String?
    var layer = MapLayer.empty { didSet { rebuild() } }
    var selected: MapItem?
    var chat: ChatModel!

    // what the panel shows
    var mode = Mode(rawValue: UserDefaults.standard.string(forKey: "mode") ?? "") ?? .ask
    /// A small iPad: less room up and down, so things sit side by side.
    var low = false
    /// A phone: a place's card, or a race, takes the panel's spot until it's closed.
    var phone = false
    var panelShown: Bool { panelOpen && !(phone && (selected != nil || race != nil)) }
    var panelOpen = UserDefaults.standard.object(forKey: "panel") as? String != "0"     // `-panel 0` starts with it tucked away
    var mapCommand = MapCommand()
    var openCategory: Category?           // pushed list in Filters or 100%

    // filters and 100%
    var cats: Set<String> = Set(UserDefaults.standard.stringArray(forKey: "filters") ?? []) {
        didSet { UserDefaults.standard.set(Array(cats), forKey: "filters"); rebuild() }
    }
    var area = "" { didSet { areaRefs = nil; recount(); rebuild(); if !area.isEmpty { fitArea() } } }
    var hideFound = UserDefaults.standard.bool(forKey: "hideFound") { didSet { UserDefaults.standard.set(hideFound, forKey: "hideFound"); rebuild() } }
    private(set) var found: Set<String> = Set(UserDefaults.standard.stringArray(forKey: "found") ?? [])
    /// Numbers typed in from the game's own 100% page.
    private(set) var typed: [String: Int] = UserDefaults.standard.dictionary(forKey: "lineCounts") as? [String: Int] ?? [:]
    var hard = UserDefaults.standard.bool(forKey: "hard100") { didSet { UserDefaults.standard.set(hard, forKey: "hard100") } }
    var openList: Hundred.List?
    /// The third page under 100%: everything there is to collect, as tiles.
    var collecting = UserDefaults.standard.bool(forKey: "collecting") { didSet { UserDefaults.standard.set(collecting, forKey: "collecting") } }
    private(set) var shown: [MapItem] = []
    private(set) var shownID = UUID()
    /// slug -> (found, total) inside the chosen area
    private(set) var counts: [String: (found: Int, total: Int)] = [:]

    // finding your way
    @ObservationIgnored private(set) var finder: Finder?
    /// Where you are in the game, in game coordinates.
    var me: CGPoint? = (UserDefaults.standard.array(forKey: "me") as? [Double]).flatMap { $0.count == 2 ? CGPoint(x: $0[0], y: $0[1]) : nil } {
        didSet { UserDefaults.standard.set(me.map { [Double($0.x), Double($0.y)] }, forKey: "me") }
    }
    var run: Run?
    @ObservationIgnored private(set) var roads: Roads?
    @ObservationIgnored private(set) var water: Roads?
    /// The route being worked out.
    private(set) var planning: String?
    @ObservationIgnored private var plan: Task<Void, Never>?
    /// The roads between the stops of a route that was asked for, and the layer it belongs to.
    private(set) var way: (layer: UUID, path: [CGPoint])?
    /// The drive on show, and the one being raced.
    var trip: Trip?
    private var quick: QuickAnswers? // watched, so results typed before it has loaded put themselves right
    @ObservationIgnored private(set) var quickReady = false
    var race: Race?
    /// How you drive next to the guess: races tune it.
    private(set) var pace = UserDefaults.standard.object(forKey: "pace") as? Double ?? 1 { didSet { UserDefaults.standard.set(pace, forKey: "pace") } }
    var circling = false          // drawing a circle on the map
    /// The middle of the map on screen, in game coordinates.
    @ObservationIgnored var mapView: () -> (CGPoint, Double) = { (.zero, 99) }      // and metres per point
    func mapCentre() -> CGPoint { mapView().0 }

    // flourishes
    let cal = Cal()
    /// The postcard on its way across the screen.
    private(set) var postcard: Region?
    var passed: Passed?
    var showSettings = false
    var showWelcome = UserDefaults.standard.object(forKey: "welcomed") == nil
    @ObservationIgnored private var areaRefs: Set<String>?

    init() { chat = ChatModel(atlas: self) }

    func load() async {
        if data != nil { return }
        do {
            let (d, h, m) = try await Task.detached(priority: .userInitiated) { (try AtlasData.load(), Hundred.load(), Missables.load()) }.value
            Task.detached(priority: .utility) { let r = Roads.load(); await MainActor.run { self.roads = r } }
            Task.detached(priority: .userInitiated) { let q = QuickAnswers.load(); await MainActor.run { self.quick = q; self.quickReady = true } }
            finder = Finder(d)
            data = d
            if let h { hundred = h }
            if let m { missables = m }
            if MapStats.allPins { layer = MapLayer(title: "", items: d.itemsByCat.values.flatMap { $0 }, highlight: []) }
            recount(); rebuild()
            // launch arguments for testing: `-demo tour -set flamingo`, `-ask "nearest gun shop"`, `-pick g:loot-001`
            let args = UserDefaults.standard
            switch args.string(forKey: "demo") {
            case "run": Task { try? await Task.sleep(for: .seconds(2)); startRun(shown) }
            case "tour": let c = args.string(forKey: "set") ?? "flamingo"; let cs = c.split(separator: ",").map(String.init); if cs.count > 1 { speedrun(kinds: cs) } else { speedrun(d.categoryBySlug[c]?.name ?? c, items(in: c), keep: args.string(forKey: "keep").flatMap { Int($0) }) }
            case "lasso": circling = true
            case "trip": Task { try? await Task.sleep(for: .seconds(2)); me = CGPoint(x: -2300, y: -6000); chat.send(args.string(forKey: "say") ?? "nearest ammu-nation") }
            case "passed": Task { try? await Task.sleep(for: .seconds(2)); pass("run passed", "7 of 7 found"); cal.say(.done, after: Self.banner) }
            case "visit": Task { try? await Task.sleep(for: .seconds(2)); if let r = Region.all.first(where: { $0.id == args.string(forKey: "set") }) { visit(r) } }
            case "settings": showSettings = true
            case "me": me = CGPoint(x: 0, y: 0)
            default: break
            }
            // `-script "a|b|c"` asks each in the chat, in order, and prints the answers
            if let q = args.string(forKey: "script") { Task {
                for x in q.split(separator: "|").map(String.init) {
                    let was = layer.fitID
                    chat.send(x); while chat.busy { try? await Task.sleep(for: .milliseconds(5)) }
                    print("> \(x)\n   \(chat.messages.last?.text ?? "")  {\(layer.fitID == was ? 0 : layer.items.count) pins}"); fflush(stdout)
                }
            } }
            if let q = args.string(forKey: "ask") { chat.send(q) }
            if let r = args.string(forKey: "pick"), let i = d.itemByRef[r] { select(i) }
            if let q = args.string(forKey: "find") { startTyping(); boxText = q; searching = true }
        } catch {
            loadError = error.localizedDescription
        }
    }

    func waitUntilLoaded() async -> AtlasData? {
        while data == nil && loadError == nil { try? await Task.sleep(for: .milliseconds(80)) }
        return data
    }

    func show(_ layer: MapLayer) {
        trip = nil
        var l = layer
        l.fitID = UUID()
        l.keepsFound = l.keepsFound || l.numbered || l.items.count == 1 || l.items.allSatisfy { found.contains($0.ref) }
        self.layer = l
        if let s = selected, !l.items.contains(where: { $0.ref == s.ref }) { selected = nil }
    }

    /// Fly to one of the pins already showing.
    func select(_ item: MapItem) {
        selected = item
        if !shown.contains(where: { $0.ref == item.ref }) { show(item) } else { mapCommand = MapCommand(kind: .item(item)) }
    }

    func show(_ item: MapItem) {
        show(MapLayer(title: item.name, items: [item], highlight: []))
        selected = phone && chat.busy ? nil : item       // on a phone its card would cover the answer being given
    }

    // MARK: search

    func search(_ typed: String) -> [AtlasData.Hit] { data.map { typed.isEmpty ? $0.common : $0.hits(typed, means: quick?.kind(of: typed)) } ?? [] }
    /// Shows what was picked in Search. The keyboard makes way, and on a phone the panel too, or they would still cover the map.
    func pick(_ h: AtlasData.Hit) {
        #if os(iOS)
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
        #endif
        endSearch()
        if phone { panelOpen = false }
        switch h {
        case .kind(let c): showOnMap(c.slug)
        case .area(let a): show(MapLayer(title: a, items: [], highlight: data?.sectionNames(matching: a) ?? []))
        case .place(let i): show(i)
        }
    }
    /// What's in the one box for searching and asking, and whether its results are up instead of the page.
    var boxText = ""
    var searching = false
    func endSearch() { boxText = ""; searching = false }
    /// Goes up when the box should be ready to type in.
    private(set) var typeNow = 0
    func startTyping() { if phone { selected = nil }; panelOpen = true; typeNow += 1 }
    /// Asks in the chat, from anywhere in the app.
    func ask(_ q: String) { endSearch(); openCategory = nil; openList = nil; mode = .ask; panelOpen = true; if phone { selected = nil }; chat.send(q) }

    /// What a question is about, when no place is called all of it: kinds of place and areas to go straight to.
    func about(_ q: String) -> [AtlasData.Hit] {
        let rest = TextUtil.subject(q)
        return rest.isEmpty ? [] : Array(search(rest).filter { if case .place = $0 { false } else { true } }.prefix(4))
    }

    // MARK: missables

    /// What Filters lists: what the chosen area has, and whatever is switched on or being looked for.
    func listed(_ slug: String, finding: Bool) -> Bool { area.isEmpty || finding || cats.contains(slug) || (counts[slug]?.total ?? 0) > 0 }
    var filtering: Bool { !cats.isEmpty || !area.isEmpty || !layer.title.isEmpty }

    /// Pins the places the missables name (or outlines their district when they have no pin).
    func showMissables(_ list: [Missables.Entry]) {
        guard let data else { return }
        let items = list.flatMap { $0.refs ?? [] }.compactMap { data.itemByRef[$0] }
        let districts = Array(Set(list.filter { ($0.refs ?? []).isEmpty }.compactMap(\.district)))
        show(MapLayer(title: "Missables", items: items, highlight: districts.flatMap { data.sectionNames(matching: $0) }))
    }
    func showMissable(_ e: Missables.Entry) {
        guard let data else { return }
        let items = (e.refs ?? []).compactMap { data.itemByRef[$0] }
        show(MapLayer(title: e.name, items: items, highlight: items.isEmpty ? e.district.map { data.sectionNames(matching: $0) } ?? [] : []))
    }
    func tick(_ e: Missables.Entry) { setFound([e.tick], !found.contains(e.tick)) }

    // MARK: flourishes

    /// Goes to a region, with its postcard tossed up on the way.
    func visit(_ r: Region) {
        guard data != nil else { Task { if await waitUntilLoaded() != nil { visit(r) } }; return }      // tapped as the app opened
        show(MapLayer(title: r.name, items: [], highlight: r.sections.flatMap { data?.sectionNames(matching: $0) ?? [] }))
        selected = nil
        postcard = r
        Task { try? await Task.sleep(for: .seconds(1.7)); if postcard == r { postcard = nil } }
    }

    private static let banner = 3.4        // seconds
    func pass(_ title: String, _ note: String) {
        let p = Passed(title: title, note: note)
        withAnimation { passed = p }
        Task { try? await Task.sleep(for: .seconds(Self.banner)); if passed == p { withAnimation(.easeOut(duration: 0.5)) { passed = nil } } }
    }

    // MARK: finding your way

    /// What there is to find: the pins showing, or everything that counts, minus what's found.
    private func targets(_ from: [MapItem]) -> [MapItem] {
        let pool = from.isEmpty ? (data?.itemsByCat ?? [:]).filter { data?.counts($0.key) == true }.values.flatMap { $0 } : from
        return pool.filter { !found.contains($0.ref) }
    }
    func nearest(to p: CGPoint, _ n: Int) -> [MapItem] {
        func d(_ i: MapItem) -> Double { hypot(i.x - p.x, i.y - p.y) }
        return Array(targets(shown).map { ($0, d($0)) }.sorted { $0.1 < $1.1 }.prefix(n).map(\.0))
    }

    func startRun(_ items: [MapItem]) {
        let from = me ?? mapCentre(), stops = Finder.route(targets(items), x: from.x, y: from.y)
        guard !stops.isEmpty else { return }
        show(MapLayer(title: "Run", items: stops, highlight: []))
        selected = nil
        run = Run(stops: stops)
        if low || phone { panelOpen = false }
        runFly()
    }
    // MARK: the whole lot

    /// How many of a kind 100% asks for, when that's fewer than there are.
    func enough(_ slug: String) -> Int? {
        guard let l = hundred.lines.first(where: { $0.map == [slug] && $0.auto != nil }), let all = data?.itemsByCat[slug], l.target < all.count else { return nil }
        let n = l.target - all.filter { found.contains($0.ref) }.count
        return n > 0 ? n : nil
    }
    /// Works out the quickest way round all of these (or the handiest `keep` of them), from your pin if there is one.
    func speedrun(_ name: String, _ items: [MapItem], by: Travel? = nil, keep: Int? = nil) {
        let pool = items.filter { !found.contains($0.ref) }
        guard pool.count > 1 else { return }
        plan?.cancel()
        withAnimation(.snappy) { run = nil; trip = nil; planning = name; if low || phone { panelOpen = false } }
        show(MapLayer(title: name, items: pool, highlight: []))
        selected = nil
        let start = me, pace = pace
        plan = Task {
            while roads == nil { try? await Task.sleep(for: .milliseconds(50)) }
            if water == nil { water = await Task.detached(priority: .userInitiated) { Roads.water() }.value }
            let roads = roads, water = water
            let wet = pool.filter { water?.wet(CGPoint(x: $0.x, y: $0.y)) ?? false }.count
            let by = by ?? (wet * 2 > pool.count ? .boat : .car)
            let began = Date.now
            let t = await Task.detached(priority: .userInitiated) { Tour.plan(name, pool, from: start, by: by, keep: keep, roads: roads, water: water, pace: pace) }.value
            if UserDefaults.standard.string(forKey: "demo") != nil { print("TOUR \(name) \(by) \(t.stops.count) stops, \(Int(t.metres)) m, \(Int(t.seconds)) s, worked out in \(Date.now.timeIntervalSince(began)) s"); fflush(stdout) }
            guard !Task.isCancelled else { return }
            if t.stops.count < pool.count { show(MapLayer(title: name, items: t.stops, highlight: [])) }
            withAnimation(.snappy) { planning = nil; run = Run(stops: t.stops, tour: t) }
            mapCommand = MapCommand(kind: .frame(t.path(from: 0)))
        }
    }
    /// One route round several kinds of thing at once.
    func speedrun(kinds: [String], by: Travel? = nil) {
        let cs = kinds.compactMap { data?.categoryBySlug[$0] }
        speedrun(cs.enumerated().map { $0 == 0 ? $1.name : $1.name.prefix(1).lowercased() + $1.name.dropFirst() }.joined(separator: " + "), cs.flatMap { items(in: $0.slug) }, by: by)
    }
    /// What can go in a route: everything on the Collect page that has places on the map.
    var chainable: [Category] { Checklist.collect.compactMap { data?.categoryBySlug[$0] }.filter { (data?.itemsByCat[$0.slug]?.count ?? 0) > 0 } }
    /// How many of these are still to get.
    func left(_ kinds: some Sequence<String>) -> Int { kinds.reduce(0) { $0 + items(in: $1).lazy.filter { !self.found.contains($0.ref) }.count } }
    func startClock() {
        guard run?.tour != nil else { return }
        withAnimation(.snappy) { run?.started = .now; run?.at = 0 }
        runFly()
    }
    func best(_ t: Tour) -> Double? { UserDefaults.standard.object(forKey: t.record) as? Double }

    // MARK: trips

    func go(_ t: Trip) {
        if trip != t { show(MapLayer(title: t.calls.isEmpty ? t.to.name : "\(t.from.name) to \(t.to.name)", items: t.calls.isEmpty ? t.to.item.map { [$0] } ?? layer.items : t.calls.compactMap(\.spot.item), highlight: [], keepsFound: true)) }
        selected = nil
        withAnimation(.snappy) { trip = t; if phone, mode != .ask { panelOpen = false } }
        mapCommand = MapCommand(kind: .frame(t.path))
    }
    /// The rules' answer to a question, from what the app knows right now.
    func quickAnswer(_ q: String) -> QuickAnswers.Answer {
        let o = official
        return quick?.answer(q, .init(me: me, selected: selected?.ref, found: found, percent: o.percent, done: o.done, values: Dictionary(uniqueKeysWithValues: hundred.lines.map { ($0.id, value($0)) }), roads: roads, pace: pace))
            ?? .init(text: "Quick answers didn’t load. Quit the app and open it again.")
    }
    /// Puts a quick answer on the map: its pins, its drive, or where you said you are.
    @discardableResult
    func show(_ a: QuickAnswers.Answer) -> Trip? {
        guard let data else { return nil }
        func spot(_ e: QuickAnswers.End) -> Spot { var s = e.ref.flatMap { data.itemByRef[$0] }.map { Spot($0) } ?? Spot(e.name, e.p); s.reach = e.reach; return s }
        if let m = a.me { me = m.p; mapCommand = MapCommand(kind: .point(m.p)) }
        if let d = a.drive, let t = roads?.trip(through: a.calls.count > 2 ? a.calls.map(spot) : [spot(d.from), spot(d.to)], pace: pace) { go(t); return t }
        if a.draws { show(MapLayer(title: a.title.prefix(1).uppercased() + a.title.dropFirst(), items: a.refs.compactMap { data.itemByRef[$0] }, highlight: a.highlight, numbered: a.stops))
            if a.line.count > 1 { way = (layer.fitID, a.line); mapCommand = MapCommand(kind: .frame(a.line)) }
            // measured from your pin, so both ends of it are in view
            if a.way == "near", let me, !layer.items.isEmpty { mapCommand = MapCommand(kind: .frame([me] + layer.items.map { CGPoint(x: $0.x, y: $0.y) })) }
        }
        return nil
    }
    /// Directions to a place from your pin.
    func drive(to i: MapItem) -> Trip? { me.flatMap { roads?.trip(from: Spot("your pin", $0), to: Spot(i), pace: pace) } }

    func startRace(_ t: Trip) {
        go(t)
        withAnimation(.spring(duration: 0.4, bounce: 0.3)) { race = Race(trip: t, start: .now) }
        cal.hush()
    }
    func endRace(there: Bool) {
        guard let r = race else { return }
        withAnimation(.snappy) { race = nil }
        guard there else { return }
        let took = Date.now.timeIntervalSince(r.start), by = Int(abs(took - r.trip.seconds))
        me = r.trip.to.p
        let won = took < r.trip.seconds
        // learn how you drive, unless you stopped for a beer
        let ratio = took / max(r.trip.seconds, 1)
        if ratio > 0.25, ratio < 4 { pace = min(3, max(0.35, pace * (0.6 + 0.4 * ratio))) }
        pass(won ? "faster" : "you made it", won ? "\(by) seconds quicker than expected" : "\(by) seconds slower than expected")
    }

    func runStep(_ by: Int) {
        guard var r = run else { return }
        r.at = max(0, min(r.stops.count, r.at + by))
        if r.done, by > 0, let s = r.started { r.took = Date.now.timeIntervalSince(s) }
        run = r
        if r.done, by > 0, let t = r.tour, let took = r.took {
            let all = r.stops.allSatisfy { found.contains($0.ref) }, was = best(t)
            if all, took < was ?? .infinity { UserDefaults.standard.set(took, forKey: t.record) }
            pass("run passed", !all ? "\(r.stops.filter { found.contains($0.ref) }.count) of \(r.stops.count) in \(Run.clock(took))" : was.map { took < $0 ? "\(Run.clock(took)), a new best" : "\(Run.clock(took)); your best is \(Run.clock($0))" } ?? Run.clock(took))
        } else if r.done, by > 0 {
            let got = r.stops.filter { found.contains($0.ref) }.count
            if got > 0 { pass("run passed", "\(got) of \(r.stops.count) found"); cal.say(.done, after: Self.banner) }
        }
        runFly()
    }
    private func runFly() { selected = nil; if let r = run, let t = r.tour, !r.done { trip = t.legs[r.at]; mapCommand = MapCommand(kind: trip.map { .frame($0.path) } ?? .item(r.stops[r.at])) } else if let r = run, let s = r.stop { let a = r.at > 0 ? Spot(r.stops[r.at - 1]) : Spot("your pin", me ?? mapCentre()); trip = roads?.trip(from: a, to: Spot(s), pace: pace); mapCommand = MapCommand(kind: trip.map { .frame($0.path) } ?? .item(s)) } else { mapCommand = MapCommand(kind: .home) } }
    func endRun() { clear() }

    /// Everything inside a shape drawn on the map: the pins showing, or anything that counts.
    func circled(_ ring: [CGPoint]) {
        circling = false
        let pool = targets(shown).filter { TextUtil.inside(CGPoint(x: $0.x, y: $0.y), ring) }
        if pool.isEmpty { return }
        show(MapLayer(title: "Circled", items: pool, highlight: []))
    }

    func showLandmark(_ b: Bearing) { if let s = selected { mapCommand = MapCommand(kind: .both(s, b.from)) } }

    func newChat() { chat.messages = []; chat.resetEngines() }
    /// Puts you in the middle of the map, or goes to where you are.
    func goToMe() { selected = nil; if let me { mapCommand = MapCommand(kind: .point(me)) } else { withAnimation(.snappy) { me = mapCentre() } } }
    /// Everything off the map, filters too.
    func clearAll() { cats = []; area = ""; clear() }

    func clear() { plan?.cancel(); planning = nil; run = nil; trip = nil; race = nil; layer = .empty; selected = nil }

    /// Tab bar tap: switch mode; tapping the current mode pops its list, then (`tucks`) puts the panel away, where the tabs stand apart from it.
    func select(_ m: Mode, tucks: Bool = true) {
        let was = searching
        endSearch()
        if panelOpen, !panelShown {       // a card is in the way: back to the panel
            selected = nil
            if m != mode { openCategory = nil; openList = nil; mode = m }
        } else if m == mode, panelOpen {
            if openCategory != nil || openList != nil { openCategory = nil; openList = nil } else if tucks, !was { panelOpen = false }
        } else {
            if m != mode { openCategory = nil; openList = nil }
            mode = m; panelOpen = true
        }
    }

    // MARK: filters

    private func rebuild() {
        guard let data else { return }
        var seen = Set<String>(), out: [MapItem] = []
        func add(_ i: MapItem, _ keep: Bool) {
            if hideFound, !keep, found.contains(i.ref) { return }
            if seen.insert(i.ref).inserted { out.append(i) }
        }
        layer.items.forEach { add($0, layer.keepsFound) }
        for c in cats { items(in: c, data).forEach { add($0, false) } }
        shown = out
        shownID = UUID()
    }

    /// How many of the pins that were asked for are on the map.
    var layerCount: Int { hideFound && !layer.keepsFound ? layer.items.filter { !found.contains($0.ref) }.count : layer.items.count }

    private func items(in slug: String, _ data: AtlasData) -> [MapItem] {
        let all = data.itemsByCat[slug] ?? []
        guard let refs = refsInArea(data) else { return all }
        return all.filter { refs.contains($0.ref) }
    }
    func items(in slug: String) -> [MapItem] { data.map { items(in: slug, $0) } ?? [] }

    private func refsInArea(_ data: AtlasData) -> Set<String>? {
        if area.isEmpty { return nil }
        if let r = areaRefs { return r }
        let r = data.refs(inArea: area)
        areaRefs = r
        return r
    }

    private func recount() {
        guard let data else { return }
        counts = data.tally(refsInArea(data), found: found)
    }

    var overall: (found: Int, total: Int) { data?.overall(counts) ?? (0, 0) }

    func toggle(_ slug: String) { if cats.contains(slug) { cats.remove(slug) } else { cats.insert(slug) } }

    func setFound(_ item: MapItem, _ on: Bool) { setFound([item.ref], on) }
    func setFound(_ refs: [String], _ on: Bool) {
        if on { found.formUnion(refs) } else { found.subtract(refs) }
        UserDefaults.standard.set(Array(found), forKey: "found")
        let was = counts
        recount()
        if hideFound { rebuild() }
        if on, refs.count == 1 {
            let whole = counts.first { c in c.value.total > 1 && c.value.found == c.value.total && (was[c.key]?.found ?? 0) < c.value.total && data?.canTick(c.key) == true }
            if let w = whole, let c = data?.categoryBySlug[w.key] { pass("all found", c.name); cal.say(.complete, after: Self.banner) }
        }
    }

    // MARK: 100%

    func setTyped(_ line: Hundred.Line, _ v: Int) {
        typed[line.id] = max(0, v)
        UserDefaults.standard.set(typed, forKey: "lineCounts")
    }

    private var progress: Hundred.Progress? { data.map { .init(data: $0, found: found, typed: typed) } }
    func value(_ l: Hundred.Line) -> Int { progress.map { hundred.value(l, $0) } ?? 0 }
    /// How far through the game's own list.
    var official: (percent: Double, done: Int) { progress.map(hundred.official) ?? (0, 0) }
    /// How far through everything.
    var hardTotals: (found: Int, total: Int) { progress.map { hundred.hardTotals($0, places: overall, everywhere: area.isEmpty) } ?? (0, 0) }

    func showOnMap(_ l: Hundred.Line) {
        let its = (l.map ?? []).flatMap { data?.itemsByCat[$0] ?? [] }.filter { !found.contains($0.ref) }
        show(MapLayer(title: l.name, items: its, highlight: []))
    }

    func showOnMap(_ slug: String) {
        guard let c = data?.categoryBySlug[slug] else { return }
        show(MapLayer(title: c.name, items: items(in: slug), highlight: data?.sectionNames(matching: area) ?? []))
    }

    func showWhatsLeft() {
        guard let data else { return }
        if hard {
            let left = data.itemsByCat.keys.filter(data.counts).flatMap { items(in: $0, data) }.filter { !found.contains($0.ref) }
            show(MapLayer(title: "What’s Left" + (area.isEmpty ? "" : " in \(area)"), items: left, highlight: data.sectionNames(matching: area)))
        } else {
            let cats = Set(hundred.lines.filter { value($0) < $0.target }.flatMap { $0.map ?? [] })
            show(MapLayer(title: "Left for 100%", items: cats.flatMap { data.itemsByCat[$0] ?? [] }.filter { !found.contains($0.ref) }, highlight: []))
        }
    }

    private func fitArea() {
        guard let data else { return }
        show(MapLayer(title: area, items: [], highlight: data.sectionNames(matching: area)))
    }
}
