import Foundation

/// Things that can be lost for good, and the points of no return that lose them (data/missables.json).
struct Missables: Codable, Sendable {
    struct Entry: Codable, Identifiable, Sendable, Hashable {
        let id: String, name: String
        var kind: String?, character: String?, available: String?, deadline: String?
        var chapter: Int?
        var note: String?
        var refs: [String]?
        var district: String?
        var sources: [String]?
        var confidence: String?
        /// The ref used to tick it off, alongside the places.
        var tick: String { "m:" + id }
    }
    struct NoReturn: Codable, Identifiable, Sendable, Hashable {
        let mission: String
        var chapter: Int?
        var locks: [String]?
        var note: String?
        var id: String { mission }
        /// Without the note in brackets: "Sunset (Y Hotel front desk)" is Sunset.
        var short: String { mission.components(separatedBy: " (")[0] }
    }
    struct Pack: Codable, Identifiable, Sendable {
        let id: String, name: String
        var total: Int?, note: String?, reward: String?
        var refs: [String]?, sources: [String]?
    }
    struct Tip: Codable, Identifiable, Sendable { let id: String, text: String; var sources: [String]? }

    var credit: String?
    var missables: [Entry] = []
    var noReturn: [NoReturn] = []
    var sets: [Pack] = []
    var tips: [Tip] = []

    static func load() -> Missables? {
        guard let u = AtlasData.bundleURL("missables"), let d = try? Data(contentsOf: u) else { return nil }
        return try? JSONDecoder().decode(Missables.self, from: d)
    }

    func entry(_ id: String) -> Entry? { missables.first { $0.id == id } }
    var chapters: [Int] { Swift.Set(missables.compactMap(\.chapter)).sorted() }

    /// Matches a chapter, a character and some words, for the chat tool and quick answers.
    func search(chapter: Int? = nil, character: String? = nil, query: String? = nil) -> [Entry] {
        let words = TextUtil.contentTokens(query ?? "")
        return missables.filter { e in
            if let chapter, e.chapter != chapter { return false }
            if let character, !character.isEmpty, let c = e.character?.lowercased(), c != "either", !c.contains(character.lowercased()) { return false }
            if words.isEmpty { return true }
            let hay = TextUtil.normalise([e.name, e.note ?? "", e.deadline ?? "", e.district ?? "", e.kind ?? "", e.available ?? ""].joined(separator: " "))
            return words.allSatisfy { hay.contains($0) }
        }
    }

    /// One line per entry, for a language model to read.
    func lines(_ list: [Entry], limit: Int = 12) -> String {
        list.prefix(limit).map { e in
            "\(e.name) [\(e.kind ?? "?"), \(e.character ?? "either"), chapter \(e.chapter.map(String.init) ?? "?")]" + (e.deadline.map { " lost: \($0)." } ?? "") + (e.note.map { " " + TextUtil.clip($0, 160) } ?? "")
        }.joined(separator: "\n")
    }

    /// What a point of no return locks, by name.
    func locked(by n: NoReturn) -> [Entry] { (n.locks ?? []).compactMap(entry) }
}
