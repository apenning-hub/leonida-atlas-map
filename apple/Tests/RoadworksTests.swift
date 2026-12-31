import XCTest

final class RoadworksTests: XCTestCase {
    func testRoadworksLoadAndStayOutOfChecklist() throws {
        let bundle = Bundle(for: Self.self)
        let rwURL = try XCTUnwrap(bundle.url(forResource: "roadworks", withExtension: "json"))
        let open = OpenFile(categories: [], locations: [], landmarks: [], sections: [], credit: nil)
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("locations-empty-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: tmp) }
        try JSONEncoder().encode(open).write(to: tmp)

        let data = try AtlasData.load(openURL: tmp, roadworksURL: rwURL)
        XCTAssertEqual(data.categoryBySlug["roadworks"]?.name, "Road works")
        let sites = data.itemsByCat["roadworks"] ?? []
        XCTAssertEqual(sites.count, 6)
        XCTAssertTrue(sites.allSatisfy { $0.cat == "roadworks" && $0.ref.hasPrefix("g:roadworks-") && !$0.approximate })
        XCTAssertEqual(Checklist.group("roadworks"), "places")
        XCTAssertFalse(Checklist.counts("roadworks"))
        let counted = data.items.filter { Checklist.counts($0.cat) }
        XCTAssertTrue(counted.isEmpty)

        // the app still loads without roadworks.json
        let noRW = try AtlasData.load(openURL: tmp, roadworksURL: nil)
        XCTAssertNil(noRW.categoryBySlug["roadworks"])
    }
}
