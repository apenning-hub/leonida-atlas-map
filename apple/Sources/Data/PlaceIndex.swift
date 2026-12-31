import Foundation

/// A small in-memory word index over the places: names count most, then category, district and description.
/// A search is a few dictionary lookups and a sum.
struct PlaceIndex: Sendable {
    private struct Posting { let doc: Int32; let weight: UInt8 }
    private let refs: [String]
    private let words: [String: [Posting]]
    private let sorted: [String]          // for prefix lookups while typing

    init(_ items: [MapItem]) {
        var table: [String: [Posting]] = [:]
        for (n, i) in items.enumerated() {
            var best: [String: UInt8] = [:]
            func add(_ text: String, _ w: UInt8) {
                for t in TextUtil.contentTokens(text) where t.count > 1 { best[t] = max(best[t] ?? 0, w) }
            }
            add(i.desc, 1); add(i.real, 1); add(i.area, 2); add(i.district, 2); add(i.catName, 3); add(i.name, 8)
            for (t, w) in best { table[t, default: []].append(Posting(doc: Int32(n), weight: w)) }
        }
        words = table
        refs = items.map(\.ref)
        sorted = table.keys.sorted()
    }

    /// Refs of matching places, best first. `typing` lets the last word be unfinished.
    func places(_ q: String, limit: Int, typing: Bool = false) -> [(ref: String, score: Double)] {
        var ws: [String] = []
        for w in TextUtil.contentTokens(q) where !ws.contains(w) { ws.append(w) }
        guard !ws.isEmpty else { return [] }
        var score: [Int32: Double] = [:], hit: [Int32: Int] = [:]
        for (k, w) in ws.enumerated() {
            var terms = [w]
            if typing, k == ws.count - 1 { terms += prefixed(w) }
            var seen = Set<Int32>()
            for t in terms { for p in words[t] ?? [] {
                score[p.doc, default: 0] += Double(p.weight) * (t == w ? 1 : 0.6)
                if seen.insert(p.doc).inserted { hit[p.doc, default: 0] += 1 }
            } }
        }
        let need = ws.count
        let ranked = score.compactMap { d, s -> (Int32, Double)? in
            let m = Double(hit[d] ?? 0) / Double(need)
            return m < 0.99 && need > 1 ? nil : (d, s * m)
        }.sorted { ($1.1, $0.0) < ($0.1, $1.0) }.prefix(limit)
        return ranked.map { (refs[Int($0.0)], $0.1) }
    }

    private func prefixed(_ p: String) -> [String] {
        var lo = 0, hi = sorted.count
        while lo < hi { let m = (lo + hi) / 2; if sorted[m] < p { lo = m + 1 } else { hi = m } }
        var out: [String] = []
        while lo < sorted.count, sorted[lo].hasPrefix(p), out.count < 40 { if sorted[lo] != p { out.append(sorted[lo]) }; lo += 1 }
        return out
    }
}
