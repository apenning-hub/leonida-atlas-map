import Foundation

/// The actual tool logic. Every chat engine and the quick answers use it, so places are looked up and pinned the same way.
final class AtlasEngine: @unchecked Sendable {
    let data: AtlasData
    private let atlas: AtlasModel
    var question = ""       // what was just asked

    init(data: AtlasData, atlas: AtlasModel) { self.data = data; self.atlas = atlas }

    func line(_ i: MapItem) -> String {
        var s = "\(i.ref) | \(TextUtil.clip(i.name, 48)) | \(i.catName) | \(i.district.isEmpty ? "-" : i.district)"
        if !i.desc.isEmpty, i.kind == .location { s += " | " + TextUtil.clip(i.desc, 70) }
        return s
    }

    func findPlaces(query: String, category: String?, district: String?) -> String {
        let r = data.search(query: query, category: category, district: district, limit: 15)
        if r.results.isEmpty { return "no matches. try list_categories or a different word." }
        var out = "\(r.total) match\(r.total == 1 ? "" : "es")" + (r.total > 15 ? ", showing 15" : "") + ":\n"
        out += r.results.map(line).joined(separator: "\n")
        return out
    }

    func listCategories() -> String {
        let counts = data.effectiveCount
        let rows = data.categories.compactMap { c -> String? in
            guard let n = counts[c.slug] else { return nil }
            return "\(c.slug)=\(c.name) (\(n))"
        }
        return rows.joined(separator: "; ")
    }

    func categorySummary(slug: String) -> String {
        let cats = data.resolveCategories(slug)
        guard !cats.isEmpty else { return "unknown category. call list_categories." }
        var out = ""
        for c in cats.prefix(3) {
            let its = data.itemsByCat[c.slug] ?? []
            out += "\(c.slug) = \(c.name): \(its.count) places. "
            let dc = data.districtCounts(for: its).prefix(8).map { "\($0.0) \($0.1)" }.joined(separator: ", ")
            out += "by district: \(dc). "
            out += "\n"
        }
        return out
    }

    func describeDistrict(name: String) -> String {
        let n = TextUtil.normalise(name).trimmingCharacters(in: .whitespaces)
        let secs = data.sections.filter { TextUtil.normalise($0.name).contains(n) || TextUtil.normalise($0.municipality ?? "") == n }
        let inD = data.items.filter { $0.kind == .location && data.matchesDistrict($0, name) }
        if secs.isEmpty && inD.isEmpty { return "unknown district. known: " + data.districtNames.joined(separator: ", ") }
        var out = ""
        if let s = secs.first {
            out += "\(s.name)" + (secs.count == 1 ? "" : " (+\(secs.count - 1) matching sections: \(secs.dropFirst().prefix(6).map(\.name).joined(separator: ", ")))")
            out += ", municipality \(s.municipality ?? "-"), county \(s.county ?? "-"). "
        }
        out += "\(inD.count) places. top categories: "
        let g = Dictionary(grouping: inD, by: \.catName).map { ($0.key, $0.value.count) }.sorted { $0.1 > $1.1 }.prefix(10)
        out += g.map { "\($0.0) \($0.1)" }.joined(separator: ", ")
        let lm = data.items.filter { $0.kind == .landmark && data.matchesDistrict($0, name) }.prefix(6).map(\.name)
        if !lm.isEmpty { out += ". landmarks: " + lm.joined(separator: ", ") }
        return out
    }

    /// Returns the text result and updates the map.
    @discardableResult
    func showOnMap(title: String, refs: [String]?, categories: [String]?, within: String?, highlight: [String]?) async -> String {
        // the model sometimes forgets the place that was asked about
        let within = within ?? (refs?.isEmpty == false ? nil : data.detectDistrict(in: question))
        let title = { (t: String) in t.prefix(1).uppercased() + t.dropFirst() }(title.replacingOccurrences(of: "_", with: " "))
        var items: [MapItem] = []
        var seen = Set<String>()
        func add(_ i: MapItem) { if seen.insert(i.ref).inserted { items.append(i) } }
        for r in refs ?? [] {
            let key = r.trimmingCharacters(in: .whitespaces)
            if let i = data.itemByRef[key] { add(i) }
        }
        if let d = data.detectDistrict(in: question), items.contains(where: { data.matchesDistrict($0, d) }) { items.removeAll { !data.matchesDistrict($0, d) } }
        var unknownCats: [String] = []
        for c in categories ?? [] {
            let cs = data.resolveCategories(c)
            if cs.isEmpty { unknownCats.append(c); continue }
            data.items(inCategories: Set(cs.map(\.slug)), district: within).forEach(add)
        }
        var hl: [String] = []
        for h in (highlight ?? []) + (within.map { [$0] } ?? []) {
            for n in data.sectionNames(matching: h) where !hl.contains(n) { hl.append(n) }
        }
        if items.count > 4000 { items = Array(items.prefix(4000)) }
        let layer = MapLayer(title: title, items: items, highlight: hl)
        await MainActor.run { atlas.show(layer) }
        var out = "map now shows \(items.count) places"
        if !hl.isEmpty { out += ", outlined: " + hl.prefix(5).joined(separator: ", ") }
        if !unknownCats.isEmpty { out += ". unknown categories ignored: " + unknownCats.joined(separator: ", ") }
        if items.isEmpty { out += ". nothing to show; check refs/categories." }
        return out
    }

    /// What can be lost for good, from the bundled missables list.
    func missables(chapter: Int?, character: String?, query: String?) async -> String {
        let m = await MainActor.run { atlas.missables }
        guard !m.missables.isEmpty else { return "no missables list in this build." }
        let list = m.search(chapter: chapter, character: character, query: query)
        var out = list.isEmpty ? "nothing matches." : "\(list.count) match:\n" + m.lines(list)
        let q = TextUtil.normalise(query ?? "")
        let stops = m.noReturn.filter { n in (chapter == nil || n.chapter == chapter) && (q.isEmpty || q.contains(TextUtil.normalise(n.mission)) || TextUtil.normalise(n.mission).contains(q)) }
        if !stops.isEmpty { out += "\npoints of no return: " + stops.map { "\($0.mission) (chapter \($0.chapter.map(String.init) ?? "?")): \($0.note ?? "")" }.joined(separator: " | ") }
        if !list.isEmpty { await MainActor.run { atlas.showMissables(list) } }
        return out
    }
}
