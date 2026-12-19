import XCTest
@testable import HIRFACore

final class EngineeringTests: XCTestCase {
    func testRequiredShelfExampleKeepsDecimalPrecision() throws {
        let result = try ShelfLayoutCalculator.calculate(
            interiorHeight: 2000, shelfCount: 5, shelfThickness: 18
        )
        XCTAssertEqual(result.totalClearance, 1910)
        XCTAssertEqual(result.gapHeights.count, 6)
        XCTAssertEqual(result.shelfBottoms.count, 5)
        XCTAssertEqual(result.gapHeights[0], Decimal(1910) / Decimal(6))
    }

    func testManualShelfPositionsRejectOverlapAndOutOfBounds() throws {
        XCTAssertThrowsError(try ShelfLayoutCalculator.calculate(
            interiorHeight: 1000, shelfCount: 2, shelfThickness: 18,
            mode: .manual, manualBottoms: [100, 110]
        )) { XCTAssertEqual($0 as? EngineeringError, .shelvesOverlap) }
        XCTAssertThrowsError(try ShelfLayoutCalculator.calculate(
            interiorHeight: 1000, shelfCount: 1, shelfThickness: 18,
            mode: .manual, manualBottoms: [1000]
        )) { XCTAssertEqual($0 as? EngineeringError, .shelfOutOfBounds) }
    }

    func testCabinetInteriorSubtractsPanelThickness() throws {
        let cabinet = try CabinetDimensions(
            outerHeight: 2100, outerWidth: 900, outerDepth: 600, panelThickness: 18, backPanelThickness: 6
        )
        XCTAssertEqual(cabinet.innerHeight, 2064)
        XCTAssertEqual(cabinet.innerWidth, 864)
        XCTAssertEqual(cabinet.innerDepth, 576)
    }

    func testArabicAndPersianNumeralsAreAccepted() {
        XCTAssertEqual(decimalValue("١٨٫٥"), Decimal(string: "18.5"))
        XCTAssertEqual(integerValue("۵"), 5)
    }

    func testPanelPlanReservesKerfAndStaysInsideBoard() throws {
        let part = try PanelPiece(name: "رف", length: 600, width: 400, quantity: 3, canRotate: false)
        let plan = try PanelCutOptimizer.optimize(boardLength: 1830, boardWidth: 610, pieces: [part], kerf: 4)
        XCTAssertEqual(plan.boardCount, 1)
        XCTAssertEqual(plan.placements.count, 3)
        for placement in plan.placements {
            XCTAssertGreaterThanOrEqual(placement.x, 0)
            XCTAssertGreaterThanOrEqual(placement.y, 0)
            XCTAssertLessThanOrEqual(placement.x + placement.length, 1830)
            XCTAssertLessThanOrEqual(placement.y + placement.width, 610)
        }
        XCTAssertEqual(plan.usedArea, 720000)
    }

    func testPanelLargerThanBoardIsRejected() throws {
        let part = try PanelPiece(name: "جانب", length: 1300, width: 400, quantity: 1, canRotate: false)
        XCTAssertThrowsError(try PanelCutOptimizer.optimize(boardLength: 1220, boardWidth: 610, pieces: [part], kerf: 3))
    }
}
