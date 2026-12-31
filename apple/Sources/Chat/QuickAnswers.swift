import Foundation

/// Rule-based answers: no language model, so they're instant, offline, and the default.
enum QuickAnswers {
    /// "Where…" questions about a kind of place: looked up exactly, never left to the language model.
    static func sure(_ message: String, _ data: AtlasData) -> Bool {
        let t = Set(TextUtil.tokens(message))
        return (!t.isDisjoint(with: ["where", "wheres", "show", "find", "nearest", "any"]) || t.count < 5 || data.detectDistrict(in: message) != nil) && t.isDisjoint(with: ["how", "why", "best", "which", "cheapest", "fastest"]) && !data.detectCategory(in: message).isEmpty
    }

    /// Returns reply text and whether the message was understood as a place/category question
    /// (in which case the map has been updated).
    static func answer(_ message: String, engine: AtlasEngine) async -> (text: String, matched: Bool) {
        let data = engine.data
        let norm = TextUtil.normalise(message)
        let padded = " " + norm + " "

        if padded.contains(" categories ") || padded.contains(" category list ") || norm.trimmingCharacters(in: .whitespaces) == "help" {
            let top = data.categories.filter { data.itemsByCat[$0.slug] != nil }
                .sorted { (data.itemsByCat[$0.slug]?.count ?? 0) > (data.itemsByCat[$1.slug]?.count ?? 0) }
                .prefix(14).map { "\($0.name.lowercased()) (\(data.itemsByCat[$0.slug]!.count))" }
            return ("i know \(data.categories.count) kinds of place. the biggest: " + top.joined(separator: ", ") + ". ask for any of them, optionally \"in <district>\".", false)
        }

        let district = data.detectDistrict(in: message)
        let districtNorm = district.map { TextUtil.normalise($0).trimmingCharacters(in: .whitespaces) }
        var cats = data.detectCategory(in: message)
        if cats.count > 3 { cats = Array(cats.prefix(3)) }

        // exact place-name mention (excluding the district's own name)
        var named: [MapItem] = []
        if cats.isEmpty || padded.contains(" about ") {
            let cand = data.items.filter { $0.sName.count >= 5 && $0.sName != districtNorm && padded.contains(" " + $0.sName + " ") }
            if let longest = cand.map({ $0.sName.count }).max() {
                named = cand.filter { $0.sName.count == longest }
                if let district, named.count > 1 {
                    let f = named.filter { data.matchesDistrict($0, district) }
                    if !f.isEmpty { named = f }
                }
            }
        }

        if !named.isEmpty {
            let shown = Array(named.prefix(40))
            _ = await engine.showOnMap(title: named[0].name.lowercased(), refs: shown.map(\.ref), categories: nil, within: nil, highlight: nil)
            let p = named[0]
            var t = "\(p.name): \(p.catName.lowercased())" + (p.district.isEmpty ? "" : " in \(p.district)") + "."
            if !p.desc.isEmpty { t += " " + TextUtil.clip(p.desc, 220) }
            if p.community { t += " (community-reported)" }
            if named.count > 1 { t += " \(named.count) places share this name; all are pinned." }
            return (t, true)
        }

        if !cats.isEmpty {
            let slugs = Set(cats.map(\.slug))
            let items = data.items(inCategories: slugs, district: district)
            let label = cats.map { $0.name }.joined(separator: " + ")
            let title = label + (district.map { " · " + $0 } ?? "")
            if items.isEmpty {
                return ("no \(label) found" + (district.map { " in \($0)" } ?? "") + ". try without the district.", true)
            }
            _ = await engine.showOnMap(title: title, refs: nil, categories: cats.map(\.slug), within: district, highlight: nil)
            var t = "\(items.count) \(label)" + (district.map { " in \($0)" } ?? "") + ", pinned on the map."
            if items.count <= 5 {
                t += " " + items.map { $0.name }.joined(separator: ", ") + "."
            } else if district == nil {
                let dc = data.districtCounts(for: items).prefix(3).map { "\($0.0) (\($0.1))" }.joined(separator: ", ")
                t += " most in " + dc + "."
            }
            return (t, true)
        }

        if let district {
            let text = engine.describeDistrict(name: district)
            let slugs = Set(data.categories.map(\.slug))
            _ = await engine.showOnMap(title: district.lowercased(), refs: nil, categories: Array(slugs), within: district, highlight: [district])
            return (text, true)
        }

        let q = TextUtil.contentTokens(message).joined(separator: " ")
        let r = data.search(query: q, category: nil, district: nil, limit: 15)
        if let top = r.results.first, !q.isEmpty {
            let shown = r.results
            _ = await engine.showOnMap(title: q, refs: shown.map(\.ref), categories: nil, within: nil, highlight: nil)
            var t = "\(r.total) match\(r.total == 1 ? "" : "es") for \"\(q)\"."
            t += " best: \(top.name) (\(top.catName.lowercased())" + (top.district.isEmpty ? "" : ", \(top.district)") + ")."
            if r.total > 15 { t += " pinned the top 15." }
            return (t, true)
        }
        return ("i couldn't match that to a place or category. try \"where are all the ammu-nations?\" or ask for \"categories\".", false)
    }
}
