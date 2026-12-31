import Foundation

/// The game's own 100% list, plus the extra lists that make up Hard 100% (data/checklist.json).
struct Hundred: Codable, Sendable {
    struct Line: Codable, Identifiable, Sendable {
        let id: String, group: String, name: String
        let target: Int
        var note: String?, unit: String?
        var total: Int?, hard: Int?
        var map: [String]?, auto: [String]?, skip: [String]?
        var full: Int { total ?? target }
        func label(_ n: Int) -> String { (unit == "$" ? "$" : "") + n.formatted() }
    }
    struct Item: Codable, Identifiable, Sendable { let ref: String, name: String; var id: String { ref } }
    struct Group: Codable, Identifiable, Sendable { let name: String, items: [Item]; var id: String { name } }
    struct List: Codable, Identifiable, Sendable { let id: String, name: String; var spoiler: Bool?; let groups: [Group] }
    let lines: [Line]
    let lists: [List]

    static func load() -> Hundred? {
        guard let u = AtlasData.bundleURL("checklist"), let d = try? Data(contentsOf: u) else { return nil }
        return try? JSONDecoder().decode(Hundred.self, from: d)
    }
}

/// How far along it a player is. The same sums as on the web (official and hardTotals in web/app.js); tools/check_answers.mjs compares them.
extension Hundred {
    struct Progress { let data: AtlasData; var found: Set<String>, typed: [String: Int] = [:] }       // `typed`: numbers copied from the game's own 100% page

    private func pins(_ l: Line, _ p: Progress) -> [MapItem] {
        (l.auto ?? []).flatMap { p.data.itemsByCat[$0] ?? [] }.filter { i in !(l.skip ?? []).contains { i.name.contains($0) } }
    }
    private func ticked(_ l: Line, _ p: Progress) -> Int {
        func all(_ id: String) -> [Group] { lists.first { $0.id == id }?.groups ?? [] }
        switch l.id {
        case "challenges": return all("challenges").flatMap(\.items).filter { p.found.contains($0.ref) }.count
        case "story": return all("story").filter { $0.items.allSatisfy { p.found.contains($0.ref) } }.count
        default: return l.auto == nil ? 0 : pins(l, p).reduce(0) { $0 + (p.found.contains($1.ref) ? 1 : 0) }
        }
    }
    func value(_ l: Line, _ p: Progress) -> Int { max(p.typed[l.id] ?? 0, ticked(l, p)) }

    /// The game's own list, as an estimate: the mean of each line's progress (capped at its target), counting every line equally.
    /// The game weights its lines differently, so this is close but not exact.
    func official(_ p: Progress) -> (percent: Double, done: Int) {
        guard !lines.isEmpty else { return (0, 0) }
        var sum = 0.0, done = 0
        for l in lines {
            let v = value(l, p)
            sum += min(1, Double(v) / Double(max(l.target, 1)))
            if v >= l.target { done += 1 }
        }
        return (sum / Double(lines.count) * 100, done)
    }

    /// Everything: every place on the map (`places`), mission, challenge and trophy, and every counter at its maximum.
    func hardTotals(_ p: Progress, places: (found: Int, total: Int), everywhere: Bool) -> (found: Int, total: Int) {
        var (got, tot) = (places.found, places.total)
        for i in lists.flatMap({ $0.groups.flatMap(\.items) }) { tot += 1; if p.found.contains(i.ref) { got += 1 } }
        for l in lines {
            if l.auto != nil, everywhere { got += max(0, min(value(l, p), pins(l, p).count) - ticked(l, p)) }       // typed beyond what's ticked
            else if l.id == "challenges" { got += max(0, min(value(l, p), l.full) - ticked(l, p)) }
            if let h = l.hard { tot += h; got += Int(Double(h) * min(1, Double(value(l, p)) / Double(l.full))) }
        }
        return (got, tot)
    }
}
