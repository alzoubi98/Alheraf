import XCTest
@testable import HirfaCore

final class SheetsSplitAssistantTests: XCTestCase {

    func testBackSplitSumsExactly() {
        var c = Cabinet(height: 2400, width: 1800)
        c.setBackSplit(columns: 3, rows: 2)
        let panels = c.backPanels()
        XCTAssertEqual(panels.count, 6)
        XCTAssertEqual(c.backColumnWidths.reduce(0, +), 1798, accuracy: 0.001)
        XCTAssertEqual(c.backRowHeights.reduce(0, +), 2398, accuracy: 0.001)
        XCTAssertEqual(c.parts().filter { $0.isBack }.count, 6)
        XCTAssertEqual(Set(panels.map(\.name)).count, 6)
    }

    func testSinglePieceKeepsOldName() {
        let c = Cabinet()
        XCTAssertEqual(c.parts().filter(\.isBack).map(\.name), ["ظهر"])
    }

    func testManualBackSizeAndInvalidFallback() throws {
        var c = Cabinet(height: 2000, width: 1002)
        c.setBackSplit(columns: 2, rows: 1)
        let custom = try XCTUnwrap(BackSplit.setting(c.backColumnWidths, index: 0, to: 300))
        c.backSplit?.columnWidths = custom
        XCTAssertEqual(c.backColumnWidths, [300, 700])
        XCTAssertNil(BackSplit.setting(c.backColumnWidths, index: 0, to: 990))
        c.resize(width: 302)
        XCTAssertEqual(c.backColumnWidths, [150, 150])
    }

    func testBackJointsOnDividers() throws {
        var c = Cabinet(width: 1800)
        try c.setSections(count: 3, shelvesPerSection: 1)
        c.setBackSplit(columns: 3, rows: 1)
        let joint = 1 + c.backColumnWidths[0]
        XCTAssertEqual(joint, c.sectionX(0) + c.sections[0].width + c.thickness / 2, accuracy: 0.001)
    }

    func testSuggestedSplitFitsSheet() {
        var c = Cabinet(height: 2600, width: 3000)
        c.suggestBackSplit()
        for b in c.backPanels() {
            XCTAssertLessThanOrEqual(max(b.width, b.height), 2440)
            XCTAssertLessThanOrEqual(min(b.width, b.height), 1220)
        }
    }

    func testOldDesignsStillDecode() throws {
        var json = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(Cabinet())) as? [String: Any])
        json["backSplit"] = nil
        let c = try JSONDecoder().decode(Cabinet.self, from: JSONSerialization.data(withJSONObject: json))
        XCTAssertNil(c.backSplit)
    }

    func testMergeKeepsManualPartsAndSettings() {
        var c = Cabinet()
        var design = DesignSync.cutParts(cabinets: [c])
        design[0].canRotate = false
        let manual = CutPart(name: "قطعة 1", length: 100, width: 100)
        c.setBackSplit(columns: 2, rows: 1)
        let merged = DesignSync.merge(old: design + [manual], design: DesignSync.cutParts(cabinets: [c]))
        XCTAssertTrue(merged.contains { $0.id == manual.id })
        XCTAssertEqual(merged[0].id, design[0].id)
        XCTAssertFalse(merged[0].canRotate)
        XCTAssertFalse(merged.contains { $0.name == "ظهر" })
        XCTAssertTrue(DesignSync.differs(design, merged))
    }

    func testMergeReplacesLegacyImport() {
        let design = DesignSync.cutParts(cabinets: [Cabinet()])
        let legacy = design.map { p -> CutPart in var p = p; p.fromDesign = nil; return p }
        XCTAssertEqual(DesignSync.merge(old: legacy, design: design).count, design.count)
    }

    func testCostMergeKeepsPrices() {
        let old = [CostItem(name: "[تلقائي] مفصلات", category: .hinges, quantity: 4, unitPrice: 2),
                   CostItem(name: "أجور", category: .labor, quantity: 1, unitPrice: 50)]
        let out = DesignSync.mergeCosts(old: old, auto: [CostItem(name: "[تلقائي] مفصلات", category: .hinges, quantity: 6, unitPrice: 0)])
        XCTAssertEqual(out.map(\.total), [50, 12])
    }

    func testSheetSizeSummary() {
        let parts = DesignSync.cutParts(cabinets: [Cabinet()])
        let stocks = [StockSheet(length: 2440, width: 1220, thickness: 18, price: 30),
                      StockSheet(length: 2440, width: 1220, thickness: 6, price: 10)]
        let r = CuttingOptimizer.optimize(parts: parts, stocks: stocks, settings: CutSettings())
        let lines = SheetSizeLine.summarize(r.layouts)
        XCTAssertTrue(r.unplaced.isEmpty)
        XCTAssertEqual(lines.reduce(0) { $0 + $1.count }, r.layouts.count)
        XCTAssertEqual(lines.reduce(0) { $0 + $1.total }, r.totalCost, accuracy: 0.001)
    }

    func testAssistantRequest() throws {
        let history: [AssistantAPI.Message] = [
            .init(role: .assistant, text: "قديم"),
            .init(role: .user, text: "سؤال", image: Data([1, 2, 3])),
            .init(role: .assistant, text: "جواب")
        ]
        let spec = try AssistantAPI.request(history: history, system: "س", model: "a/../b", key: " k ")
        XCTAssertTrue(spec.url.contains(AssistantAPI.defaultModel))
        XCTAssertEqual(spec.headers["x-goog-api-key"], "k")
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: spec.body) as? [String: Any])
        let contents = try XCTUnwrap(json["contents"] as? [[String: Any]])
        XCTAssertEqual(contents.compactMap { $0["role"] as? String }, ["user", "model"])
        XCTAssertEqual((contents[0]["parts"] as? [[String: Any]])?.count, 2)
    }

    func testAssistantReply() throws {
        let data = Data(#"{"candidates":[{"content":{"parts":[{"text":"x","thought":true},{"text":"افتح القص [[open:cutting]]"}]}}]}"#.utf8)
        let reply = try AssistantAPI.parse(status: 200, data: data)
        XCTAssertEqual(reply, .init(text: "افتح القص", sections: ["cutting"]))
        XCTAssertThrowsError(try AssistantAPI.parse(status: 429, data: Data())) {
            XCTAssertEqual($0 as? AssistantAPI.Failure, .rateLimited)
        }
    }
}
