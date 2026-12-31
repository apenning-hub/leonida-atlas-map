import Foundation
import CoreLocation

struct Category: Codable, Hashable, Identifiable {
    var slug: String
    var name: String
    var group: String?
    var count: Int?
    var source: String?
    var id: String { slug }
}

struct RawLocation: Codable {
    var id: String
    var cat: String
    var name: String
    var district: String?
    var desc: String?
    var x: Double
    var y: Double
    var precision: String?
    var src: String?
    var community: Bool?
}

struct RawLandmark: Codable {
    var id: String
    var name: String
    var district: String?
    var area: String?
    var x: Double
    var y: Double
    var tags: [String]?
    var real: String?
}

struct DistrictSection: Codable, Hashable {
    var name: String
    var municipality: String?
    var county: String?
    var points: [[Double]]
}

struct OpenFile: Codable {
    var categories: [Category]
    var locations: [RawLocation]
    var landmarks: [RawLandmark]
    var sections: [DistrictSection]
    var credit: String?
}

/// A single thing that can be pinned on the map (a location or a landmark).
struct MapItem: Identifiable, Hashable {
    enum Kind { case location, landmark }
    let ref: String            // "g:<id>" or "l:<id>"
    let kind: Kind
    let name: String
    let cat: String            // category slug ("landmark" for landmarks)
    let catName: String
    let district: String
    let desc: String
    let x: Double
    let y: Double
    let community: Bool
    let approximate: Bool
    var id: String { ref }

    // lowercase search fields, precomputed
    let sName: String
    var sNameTokens: Set<String> { Set(TextUtil.contentTokens(name)) }
}


/// The 100% checklist, grouped as in the Open GTA 6 Map data's categories.
enum Checklist {
    static let groups = ["collectibles", "activities", "crime", "places", "other"]
    static let counted: Set<String> = ["collectibles", "activities", "crime"]
    /// The Collect tab, in order.
    static let collect = ["card", "flamingo", "underwater", "kenton", "doubloon", "waink", "magazine", "meteorite", "watch", "package", "streetart", "mural", "playlist", "bookswap", "bottle", "carpart", "noflusher", "treasure", "scoop", "loot", "clothing",
                          "hoop", "stunt", "bridge", "knife", "basejump", "drone", "meditation", "safe", "portal", "easteregg"]
    /// What people call them, for asking about several at once.
    private static let called: [String: String] = ["cards": "card", "card": "card", "flamingo": "flamingo", "flamingos": "flamingo", "flamingoes": "flamingo", "wreck": "underwater", "wrecks": "underwater", "shipwreck": "underwater", "shipwrecks": "underwater", "underwater": "underwater",
        "kenton": "kenton", "kentons": "kenton", "keyton": "kenton", "doubloon": "doubloon", "doubloons": "doubloon", "waink": "waink", "wainks": "waink", "magazine": "magazine", "magazines": "magazine", "comics": "magazine", "books": "magazine", "meteorite": "meteorite", "meteorites": "meteorite",
        "watch": "watch", "watches": "watch", "package": "package", "packages": "package", "graffiti": "streetart", "mural": "mural", "murals": "mural", "playlist": "playlist", "playlists": "playlist", "bottle": "bottle", "bottles": "bottle", "parts": "carpart", "treasure": "treasure", "treasures": "treasure", "loot": "loot", "clothes": "clothing", "clothing": "clothing",
        "hoop": "hoop", "hoops": "hoop", "stunt": "stunt", "stunts": "stunt", "jumps": "stunt", "bridge": "bridge", "bridges": "bridge", "knife": "knife", "drone": "drone", "drones": "drone", "meditation": "meditation", "safe": "safe", "safes": "safe", "portal": "portal", "portals": "portal"]
    static func named(in words: [String]) -> [String] {
        var out: [String] = []
        for w in words { if let s = called[w], !out.contains(s) { out.append(s) } }
        return out.contains("kenton") ? out.filter { $0 != "treasure" } : out      // "Kenton's treasures"
    }
    private static let kinds: [String: [String]] = [
        "collectibles": ["flamingo", "card", "scoop", "waink", "magazine", "underwater", "kenton", "playlist", "loot", "doubloon", "watch", "clothing", "package", "meteorite", "treasure", "bottle", "bookswap", "mural", "streetart", "vehicle", "carpart", "noflusher"],
        "activities": ["meditation", "hoop", "bret", "stunt", "race", "drone", "range", "arcade", "bridge", "knife", "basejump", "fishing", "hunting", "event", "portal", "carmeet"],
        "crime": ["gang", "bank", "smash", "store", "fence", "kittylab", "safe", "towatm", "payday", "weapon"],
        "places": ["safehouse", "shop", "food", "hotel", "transport", "civic", "leisure", "nature", "building", "landmark", "roadworks"],
    ]
    private static let byKind = Dictionary(uniqueKeysWithValues: kinds.flatMap { g, ks in ks.map { ($0, g) } })
    static func group(_ slug: String) -> String {
        byKind[String(slug.split(separator: ":").first ?? "")] ?? "other"
    }
    static func counts(_ slug: String) -> Bool { counted.contains(group(slug)) }
    static func title(_ g: String) -> String { g.capitalized }
}
