import Foundation

/// Immutable, searchable in-memory copy of all bundled data.
final class AtlasData: @unchecked Sendable {
    let categories: [Category]
    let categoryBySlug: [String: Category]
    let items: [MapItem]
    let itemByRef: [String: MapItem]
    let itemsByCat: [String: [MapItem]]
    let sections: [DistrictSection]
    let landmarks: [RawLandmark]      // for the names on the map
    let sectionRings: [[(Double, Double)]]
    let credit: String
    private let index: PlaceIndex
    let districtNames: [String]     // lowercase-able list for matching

    static func bundleURL(_ name: String) -> URL? {
        Bundle.main.url(forResource: name, withExtension: "json")
    }

    static func load() throws -> AtlasData {
        try load(openURL: bundleURL("locations"), roadworksURL: bundleURL("roadworks"))
    }

    static func load(openURL: URL?, roadworksURL: URL?) throws -> AtlasData {
        guard let openURL else {
            throw NSError(domain: "atlas", code: 1, userInfo: [NSLocalizedDescriptionKey: "locations.json missing from bundle"])
        }
        var open = try JSONDecoder().decode(OpenFile.self, from: Data(contentsOf: openURL))
        if let roadworksURL, let d = try? Data(contentsOf: roadworksURL), let rw = try? JSONDecoder().decode(RoadworksFile.self, from: d) {
            mergeRoadworks(rw, into: &open)
        }
        return AtlasData(open: open)
    }

    struct RoadworksFile: Codable {
        struct Entry: Codable {
            let id, name, road, district, note, placed: String
            let x, y: Double
        }
        let roadworks: [Entry]
    }

    /// Adds the road-works sites as an ordinary "Places" category; not part of the 100% checklist.
    static func mergeRoadworks(_ rw: RoadworksFile, into open: inout OpenFile) {
        if !open.categories.contains(where: { $0.slug == "roadworks" }) {
            open.categories.append(Category(slug: "roadworks", name: "Road works", group: "Places", count: nil, source: nil))
        }
        let existing = Set(open.locations.map(\.id))
        for r in rw.roadworks where !existing.contains("roadworks-" + r.id) {
            open.locations.append(RawLocation(id: "roadworks-" + r.id, cat: "roadworks", name: r.name, district: r.district,
                                              desc: r.note + " " + r.placed + ".", x: r.x, y: r.y, precision: "exact", src: nil, community: false))
        }
    }

    init(open: OpenFile) {
        let cats = open.categories
        categories = cats
        let bySlug = Dictionary(cats.map { ($0.slug, $0) }, uniquingKeysWith: { a, _ in a })
        categoryBySlug = bySlug

        var out: [MapItem] = []
        func add(_ r: RawLocation) {
            let ref = "g:" + r.id
            out.append(MapItem(ref: ref, kind: .location, name: r.name, cat: r.cat, catName: bySlug[r.cat]?.name ?? r.cat, district: r.district ?? "",
                               desc: r.desc ?? "", x: r.x, y: r.y, community: r.community ?? false,
                               approximate: (r.precision ?? "exact") != "exact", sName: TextUtil.normalise(r.name)))
        }
        open.locations.forEach(add)
        for l in open.landmarks {
            let tags = l.tags ?? []
            out.append(MapItem(ref: "l:" + l.id, kind: .landmark, name: l.name, cat: "landmark", catName: MapItem.kind(tags), district: l.district ?? "",
                               desc: "", x: l.x, y: l.y, community: false, approximate: false, sName: TextUtil.normalise(l.name), area: l.area ?? "", real: l.real ?? "",
                               unsure: !Set(tags).isDisjoint(with: ["demolished", "cancelled", "unconfirmed", "construction"])))
        }
        var seenRefs = Set<String>()
        out = out.filter { seenRefs.insert($0.ref).inserted }
        items = out
        itemByRef = Dictionary(out.map { ($0.ref, $0) }, uniquingKeysWith: { a, _ in a })
        itemsByCat = Dictionary(grouping: out.filter { $0.kind == .location }, by: \.cat)
        sections = open.sections; landmarks = open.landmarks
        sectionRings = open.sections.map { $0.points.compactMap { $0.count >= 2 ? ($0[0], $0[1]) : nil } }
        credit = open.credit ?? ""
        index = PlaceIndex(out)
        var names = Set(open.sections.map(\.name))
        for l in open.locations where !(l.district ?? "").isEmpty { names.insert(l.district!) }
        for s in open.sections { if let m = s.municipality, !m.isEmpty { names.insert(m) } }
        districtNames = names.sorted()
    }

    // MARK: categories

    var effectiveCount: [String: Int] { itemsByCat.mapValues(\.count) }

    /// Resolve a free-text / slug category reference to matching categories.
    func resolveCategories(_ q: String) -> [Category] {
        let lq = q.lowercased().trimmingCharacters(in: .whitespaces)
        if lq.isEmpty { return [] }
        if let c = categoryBySlug[lq] { return [c] }
        let pref = categories.filter { $0.slug.hasPrefix(lq + ":") }
        if !pref.isEmpty { return pref }
        let qt = Set(TextUtil.contentTokens(q))
        if qt.isEmpty { return [] }
        var best = 0.0
        var res: [Category] = []
        for c in categories where itemsByCat[c.slug] != nil {
            let ct = Set(TextUtil.contentTokens(c.name + " " + c.slug.replacingOccurrences(of: ":", with: " ")))
            if ct.isEmpty { continue }
            let hit = Double(qt.intersection(ct).count)
            if hit == 0 { continue }
            let score = hit / Double(qt.count) * 2 + hit / Double(ct.count)
            if hit < Double(qt.count) * 0.99 { continue }   // every query word must appear
            if score > best + 1e-9 { best = score; res = [c] } else if abs(score - best) < 1e-9 { res.append(c) }
        }
        return res
    }

    /// Best category mentioned inside a longer message (for quick answers).
    /// What people call things, where the map calls them something else.
    private static let plainWords: [(Set<String>, String)] = [
        (["shipwreck", "shipwrecks", "wreck", "wrecks", "shipwrecked"], "underwater"), (["gun", "guns", "ammo", "ammunation", "ammunations", "gunshop"], "shop:ammu-nation"), (["beer", "beers", "pub", "pubs"], "food:bar"),
        (["haircut", "barber", "barbers", "hairdresser"], "shop:hair-salon"), (["petrol", "gas", "fuel", "servo"], "shop:gas-station"),
        (["cop", "cops", "police"], "civic:police-station"), (["tattoo", "tattoos"], "shop:tattoo-parlour"), (["shoes", "sneakers"], "shop:shoe-shop"),
        (["roadwork", "roadworks"], "roadworks"), (["respray", "spray", "fence"], "fence"), (["gym", "gyms"], "leisure:gym"), (["fishing"], "fishing"), (["safehouse", "safehouses"], "safehouse"), (["meteorite", "meteorites"], "meteorite"),
    ]

    func detectCategory(in message: String) -> [Category] {
        let mt = Set(TextUtil.contentTokens(message))
        let raw = Set(TextUtil.tokens(message))
        for (words, slug) in Self.plainWords where !raw.isDisjoint(with: words) { if let c = categoryBySlug[slug], itemsByCat[slug] != nil { return [c] } }
        var best = 0.0
        var res: [Category] = []
        for c in categories where itemsByCat[c.slug] != nil {
            if raw.contains(c.slug.lowercased()) { return [c] }
            let ct = Set(TextUtil.contentTokens(c.name))
            if ct.isEmpty { continue }
            let hit = Double(ct.intersection(mt).count)
            if hit == 0 { continue }
            let ratio = hit / Double(ct.count)
            if ratio < 0.6 { continue }
            let score = hit + ratio
            if score > best + 1e-9 { best = score; res = [c] } else if abs(score - best) < 1e-9 { res.append(c) }
        }
        // generic words ("clothes", "food") tie across several: keep them all
        return res
    }

    // MARK: districts

    func detectDistrict(in message: String) -> String? {
        let m = " " + TextUtil.normalise(message) + " "
        var best: String?
        for d in districtNames {
            let n = TextUtil.normalise(d).trimmingCharacters(in: .whitespaces)
            if n.count < 3 { continue }
            if m.contains(" " + n + " "), n.count > (best.map { TextUtil.normalise($0).count } ?? 0) { best = d }
        }
        return best
    }

    func matchesDistrict(_ item: MapItem, _ district: String) -> Bool {
        let d = TextUtil.normalise(district).trimmingCharacters(in: .whitespaces)
        if d.isEmpty { return true }
        if TextUtil.normalise(item.district).contains(d) { return true }
        for (i, s) in sections.enumerated() {
            let n = TextUtil.normalise(s.name)
            if n.contains(d) || [s.municipality, s.county].contains(where: { TextUtil.normalise($0 ?? "") == d }) {
                if Self.inside(item.x, item.y, sectionRings[i]) { return true }
            }
        }
        return false
    }

    /// Every ref inside an area (same rule as matchesDistrict, with the matching polygons worked out once).
    func refs(inArea area: String) -> Set<String> {
        let d = TextUtil.normalise(area).trimmingCharacters(in: .whitespaces)
        let rings = sections.indices.filter { TextUtil.normalise(sections[$0].name).contains(d) || [sections[$0].municipality, sections[$0].county].contains { TextUtil.normalise($0 ?? "") == d } }.map { sectionRings[$0] }
        let names = Set(Set(items.map(\.district)).filter { TextUtil.normalise($0).contains(d) })
        return Set(items.filter { i in names.contains(i.district) || rings.contains { Self.inside(i.x, i.y, $0) } }.map(\.ref))
    }

    func sectionNames(matching district: String) -> [String] {
        let d = TextUtil.normalise(district).trimmingCharacters(in: .whitespaces)
        guard !d.isEmpty else { return [] }
        return sections.filter { TextUtil.normalise($0.name).contains(d) || TextUtil.normalise($0.municipality ?? "") == d }.map(\.name)
    }

    static func inside(_ x: Double, _ y: Double, _ ring: [(Double, Double)]) -> Bool {
        guard ring.count > 2 else { return false }
        var c = false
        var j = ring.count - 1
        for i in 0..<ring.count {
            let (xi, yi) = ring[i], (xj, yj) = ring[j]
            if (yi > y) != (yj > y), x < (xj - xi) * (y - yi) / (yj - yi) + xi { c.toggle() }
            j = i
        }
        return c
    }

    // MARK: search

    func search(query: String, category: String? = nil, district: String? = nil, limit: Int = 15, typing: Bool = false) -> (total: Int, results: [MapItem]) {
        func sift(_ its: [MapItem], _ slugs: Set<String>) -> [MapItem] {
            var r = its
            if !slugs.isEmpty { r = r.filter { slugs.contains($0.cat) } }
            if let district, !district.isEmpty { r = r.filter { matchesDistrict($0, district) } }
            return r
        }
        let slugs = Set(category.map { resolveCategories($0).map(\.slug) } ?? [])
        let q = TextUtil.normalise(query).trimmingCharacters(in: .whitespaces)
        if TextUtil.contentTokens(query).isEmpty && !typing {
            let r = sift(slugs.isEmpty ? items : slugs.flatMap { itemsByCat[$0] ?? [] }, slugs)
            return (r.count, Array(r.sorted { $0.name < $1.name }.prefix(limit)))
        }
        let hits = index.places(q, limit: 400, typing: typing).compactMap { h in itemByRef[h.ref].map { ($0, h.score) } }
        let top = hits.map(\.1).max() ?? 0
        // the name itself comes first, then names that are mostly what was typed, before ones that only mention it: "Rockridge Hospital", then
        // "SCOOP Crate (hospital storage, by the drums)"; landmarks after places when it's a tie
        let asked = Double(TextUtil.contentTokens(query).count)
        func rank(_ h: (MapItem, Double)) -> Double {
            let n = h.0.sName.trimmingCharacters(in: .whitespaces)
            return h.1 / max(top, 1) + (n == q ? 2 : n.hasPrefix(q) ? 0.6 : 0) + 0.8 * min(1, asked / Double(max(1, n.split(separator: " ").count))) - (h.0.kind == .landmark ? 0.02 : 0)
        }
        var r = sift(hits.filter { $0.1 > top * 0.35 }.map { ($0.0, rank($0)) }.sorted { ($1.1, $0.0.name, $0.0.ref) < ($0.1, $1.0.name, $1.0.ref) }.map(\.0), slugs)
        if r.isEmpty, !slugs.isEmpty { r = sift(slugs.flatMap { itemsByCat[$0] ?? [] }, slugs) }
        return (r.count, Array(r.prefix(limit)))
    }
    /// What a search finds: a kind of place, an area, or one place.
    enum Hit: Identifiable, Equatable {
        case kind(Category), area(String), place(MapItem)
        var id: String { switch self { case .kind(let c): "k:" + c.slug; case .area(let a): "a:" + a; case .place(let i): i.ref } }
    }
    /// The kinds most people look for, shown before anything is typed. The same ones as on the web (COMMON in web/app.js).
    var common: [Hit] {
        ["shop:ammu-nation", "shop:clothes-shop", "shop:mod-shop", "safehouse", "loot", "flamingo", "card", "package", "stunt", "shop:gas-station", "civic:hospital", "shop:atm"].compactMap { categoryBySlug[$0].map(Hit.kind) }
    }
    /// Everything that fits what's been typed so far, kinds of place and areas before single places. An area goes before a kind that fits as well.
    /// `means` is the kind the words stand for, if any: "guns" are the gun shops, before anything with "gun" in its name.
    func hits(_ typed: String, means: String? = nil, limit: Int = 40) -> [Hit] {
        let words = TextUtil.tokens(typed), whole = words.joined(separator: " "), run = words.joined()
        guard !words.isEmpty else { return [] }
        /// 3: called just that; 2: begins like that; 1: has words that begin like all of those; 0: no.
        func fit(_ name: String, _ more: String = "") -> Int {
            let own = TextUtil.tokens(name), all = own + TextUtil.tokens(more)
            if own == words || own.map(TextUtil.stem) == words.map(TextUtil.stem) { return 3 }
            if own.joined(separator: " ").hasPrefix(whole) || run.count > 2 && own.joined().hasPrefix(run) { return 2 }
            return words.allSatisfy { w in let s = TextUtil.stem(w); return all.contains { $0.hasPrefix(w) || $0.hasPrefix(s) || TextUtil.stem($0) == s } } ? 1 : 0
        }
        let kinds = categories.filter { itemsByCat[$0.slug] != nil }.map { ($0.slug == means ? 4 : fit($0.name, $0.slug), 1, $0.name, Hit.kind($0)) }.filter { $0.0 > 0 }.sorted { ($1.0, $0.2.count, $0.2) < ($0.0, $1.2.count, $1.2) }.prefix(6)
        let areas = districtNames.map { (fit($0), 0, $0, Hit.area($0)) }.filter { $0.0 > 0 }.sorted { ($1.0, $0.2.count, $0.2) < ($0.0, $1.2.count, $1.2) }.prefix(6)
        let first = (kinds + areas).sorted { ($1.0, $0.1, $0.2.count, $0.2) < ($0.0, $1.1, $1.2.count, $1.2) }.map(\.3)
        return first + search(query: typed, limit: limit, typing: true).results.map(Hit.place)
    }
    /// Everything with all these words in its name.
    func named(_ words: [String]) -> [MapItem] {
        index.places(words.joined(separator: " "), limit: 400).compactMap { itemByRef[$0.ref] }.filter { i in let n = i.sNameTokens; return words.allSatisfy(n.contains) }
    }

    func items(inCategories slugs: Set<String>, district: String?) -> [MapItem] {
        var r = slugs.flatMap { itemsByCat[$0] ?? [] }
        if let district, !district.isEmpty { r = r.filter { matchesDistrict($0, district) } }
        return r
    }

    func districtCounts(for items: [MapItem]) -> [(String, Int)] {
        Dictionary(grouping: items, by: { $0.district.isEmpty ? "unspecified" : $0.district }).map { ($0.key, $0.value.count) }.sorted { $0.1 > $1.1 }
    }
}
