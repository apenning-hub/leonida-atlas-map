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
