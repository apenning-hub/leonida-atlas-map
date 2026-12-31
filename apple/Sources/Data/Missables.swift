import Foundation

/// Reading data/missables.json (its types are in Models.swift), and looking things up in it.
extension Missables {
    static func load() -> Missables? {
        guard let u = AtlasData.bundleURL("missables"), let d = try? Data(contentsOf: u) else { return nil }
        return try? JSONDecoder().decode(Missables.self, from: d)
    }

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
}
