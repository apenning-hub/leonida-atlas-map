import Foundation
#if canImport(FoundationModels)
import FoundationModels

struct FindPlacesTool: Tool {
    let engine: AtlasEngine
    let name = "find_places"
    let description = "Search places and landmarks by name, keyword, category or district. Returns up to 15 compact rows 'ref | name | category | district | desc'."
    @Generable struct Arguments {
        @Guide(description: "keywords or a place name; may be empty if category is given")
        var query: String
        @Guide(description: "optional category slug or name, e.g. 'loot' or 'ammu-nation'")
        var category: String?
        @Guide(description: "optional district name, e.g. 'Hamlet'")
        var district: String?
    }
    func call(arguments a: Arguments) async throws -> String {
        engine.findPlaces(query: a.query, category: a.category, district: a.district)
    }
}

struct ListCategoriesTool: Tool {
    let engine: AtlasEngine
    let name = "list_categories"
    let description = "List every category as slug=Name (count). Use to find the right category slug."
    @Generable struct Arguments {}
    func call(arguments: Arguments) async throws -> String { engine.listCategories() }
}

struct CategorySummaryTool: Tool {
    let engine: AtlasEngine
    let name = "category_summary"
    let description = "Count and per-district counts for a category."
    @Generable struct Arguments {
        @Guide(description: "category slug or name")
        var slug: String
    }
    func call(arguments a: Arguments) async throws -> String { engine.categorySummary(slug: a.slug) }
}

struct DescribeDistrictTool: Tool {
    let engine: AtlasEngine
    let name = "describe_district"
    let description = "Describe a district: municipality, county, number of places, top categories, landmarks."
    @Generable struct Arguments {
        @Guide(description: "district name")
        var name: String
    }
    func call(arguments a: Arguments) async throws -> String { engine.describeDistrict(name: a.name) }
}

struct ShowOnMapTool: Tool {
    let engine: AtlasEngine
    let name = "show_on_map"
    let description = "Pin results on the map and zoom to them. Call this for every answer about places. Give refs (from find_places) and/or categories (slugs), optionally restricted to a district."
    @Generable struct Arguments {
        @Guide(description: "short title for the map layer")
        var title: String
        @Guide(description: "refs like 'g:loot-001' or 'l:L12'")
        var refs: [String]?
        @Guide(description: "category slugs to show in full")
        var categories: [String]?
        @Guide(description: "only show category places inside this district")
        var within: String?
        @Guide(description: "district names to outline")
        var highlight: [String]?
    }
    func call(arguments a: Arguments) async throws -> String {
        await engine.showOnMap(title: a.title, refs: a.refs, categories: a.categories, within: a.within, highlight: a.highlight)
    }
}

struct MissablesTool: Tool {
    let engine: AtlasEngine
    let name = "missables"
    let description = "Things that can be lost for good in the story, with the point of no return that loses them. Filter by chapter, character or words."
    @Generable struct Arguments {
        @Guide(description: "chapter number 1 to 5")
        var chapter: Int?
        @Guide(description: "Jason or Lucia")
        var character: String?
        @Guide(description: "optional keywords, or a mission name")
        var query: String?
    }
    func call(arguments a: Arguments) async throws -> String { await engine.missables(chapter: a.chapter, character: a.character, query: a.query) }
}

struct DriveTimeTool: Tool {
    let talk: Intents
    let name = "drive_time"
    let description = "Distance and estimated time to drive between two places."
    @Generable struct Arguments {
        @Guide(description: "where to")
        var to: String
        @Guide(description: "where from; leave out for the player's pin")
        var from: String?
    }
    func call(arguments a: Arguments) async throws -> String { await talk.time(from: a.from, to: a.to) }
}

enum AtlasModelTools {
    static func make(engine: AtlasEngine) -> [any Tool] {
        let t: [any Tool] = [FindPlacesTool(engine: engine), ListCategoriesTool(engine: engine), CategorySummaryTool(engine: engine),
                             DescribeDistrictTool(engine: engine), ShowOnMapTool(engine: engine), MissablesTool(engine: engine)]
        return t
    }
}
#endif
