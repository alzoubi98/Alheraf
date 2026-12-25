import XCTest
@testable import HirfaCore

final class UnitsAndInputTests: XCTestCase {
    func testConversions() {
        XCTAssertEqual(LengthUnit.convert(1, from: .m, to: .mm), 1000, accuracy: 1e-9)
        XCTAssertEqual(LengthUnit.convert(1, from: .inch, to: .mm), 25.4, accuracy: 1e-9)
        XCTAssertEqual(LengthUnit.convert(1, from: .ft, to: .inch), 12, accuracy: 1e-9)
        XCTAssertEqual(LengthUnit.convert(250, from: .cm, to: .m), 2.5, accuracy: 1e-9)
    }

    func testParseDecimalsAndArabicDigits() {
        XCTAssertEqual(NumberParser.parse("12.5"), 12.5)
        XCTAssertEqual(NumberParser.parse("12,5"), 12.5)
        XCTAssertEqual(NumberParser.parse("١٢٫٥"), 12.5)
        XCTAssertEqual(NumberParser.parse("٣٠٠"), 300)
        XCTAssertEqual(NumberParser.parse("۷۵"), 75)
        XCTAssertNil(NumberParser.parse("1.2.3"))
        XCTAssertNil(NumberParser.parse("abc"))
        XCTAssertNil(NumberParser.parse(""))
    }

    func testExpressions() throws {
        XCTAssertEqual(try ExpressionEvaluator.evaluate("2+3*4"), 14, accuracy: 1e-9)
        XCTAssertEqual(try ExpressionEvaluator.evaluate("(2+3)*4"), 20, accuracy: 1e-9)
        XCTAssertEqual(try ExpressionEvaluator.evaluate("١٠٠٠ ÷ ٤"), 250, accuracy: 1e-9)
        XCTAssertEqual(try ExpressionEvaluator.evaluate("2,5*2"), 5, accuracy: 1e-9)
        XCTAssertEqual(try ExpressionEvaluator.evaluate("-3+5"), 2, accuracy: 1e-9)
        XCTAssertThrowsError(try ExpressionEvaluator.evaluate("1/0"))
        XCTAssertThrowsError(try ExpressionEvaluator.evaluate("2+"))
        XCTAssertThrowsError(try ExpressionEvaluator.evaluate("(2"))
    }

    func testWoodworkMath() {
        XCTAssertEqual(WoodworkMath.rectArea(2440, 1220), 2_976_800, accuracy: 1e-6)
        XCTAssertEqual(WoodworkMath.rectPerimeter(100, 50), 300)
        XCTAssertEqual(WoodworkMath.volume(1000, 100, 50), 5_000_000)
        // 3 أقسام في 1000 مع قاطعين 18: (1000-36)/3
        XCTAssertEqual(WoodworkMath.equalDivisions(total: 1000, count: 3, dividerThickness: 18)!, 321.3333333, accuracy: 1e-4)
        XCTAssertEqual(WoodworkMath.miterAngle(forCornerDegrees: 90), 45)
        XCTAssertEqual(WoodworkMath.wastePercent(usedArea: 75, totalArea: 100), 25, accuracy: 1e-9)
    }
}

final class CuttingTests: XCTestCase {
    let sheet = StockSheet(length: 2440, width: 1220, thickness: 18, quantity: 0, price: 50)

    func testNoOverlapAndWithinBounds() {
        let parts = [
            CutPart(name: "جانب", length: 2000, width: 550, quantity: 2),
            CutPart(name: "رف", length: 900, width: 500, quantity: 6),
            CutPart(name: "باب", length: 1000, width: 400, quantity: 4),
            CutPart(name: "صغير", length: 300, width: 200, quantity: 10)
        ]
        let s = CutSettings(kerf: 3, edgeMargin: 10)
        let r = CuttingOptimizer.optimize(parts: parts, sheet: sheet, settings: s)
        XCTAssertTrue(r.unplaced.isEmpty)
        let placed = r.layouts.reduce(0) { $0 + $1.placements.count }
        XCTAssertEqual(placed, 22)
        for l in r.layouts {
            XCTAssertFalse(CuttingOptimizer.hasOverlap(l, kerf: s.kerf), "تداخل في اللوح \(l.id)")
            XCTAssertTrue(CuttingOptimizer.isWithinBounds(l, margin: s.edgeMargin))
        }
    }

    func testKerfIsRespected() {
        // لوح 1000 × 100، قطعتان 498 × 100: تحتاجان 498+3+498 = 999 ≤ 1000
        let sh = StockSheet(length: 1000, width: 100)
        let two = [CutPart(name: "أ", length: 498, width: 100, quantity: 2)]
        XCTAssertEqual(CuttingOptimizer.optimize(parts: two, sheet: sh, settings: CutSettings(kerf: 3)).sheetsUsed, 1)
        // 499 × 2 + 3 = 1001 > 1000 → لوحان
        let tooBig = [CutPart(name: "أ", length: 499, width: 100, quantity: 2)]
        XCTAssertEqual(CuttingOptimizer.optimize(parts: tooBig, sheet: sh, settings: CutSettings(kerf: 3)).sheetsUsed, 2)
    }

    func testRotationAllowedAndForbidden() {
        let sh = StockSheet(length: 1000, width: 500)
        let rotatable = [CutPart(name: "طويلة", length: 450, width: 900, quantity: 1, canRotate: true)]
        XCTAssertTrue(CuttingOptimizer.optimize(parts: rotatable, sheet: sh, settings: CutSettings(kerf: 0)).unplaced.isEmpty)
        let fixed = [CutPart(name: "طويلة", length: 450, width: 900, quantity: 1, canRotate: false)]
        XCTAssertEqual(CuttingOptimizer.optimize(parts: fixed, sheet: sh, settings: CutSettings(kerf: 0)).unplaced.count, 1)
    }

    func testGrainBlocksRotation() {
        let sh = StockSheet(length: 1000, width: 500, grain: .alongLength)
        let p = [CutPart(name: "عروق", length: 450, width: 900, quantity: 1, canRotate: true, grain: .alongLength)]
        XCTAssertEqual(CuttingOptimizer.optimize(parts: p, sheet: sh, settings: CutSettings(kerf: 0)).unplaced.count, 1)
    }

    func testOversizedPartIsReportedNotDropped() {
        let p = [CutPart(name: "ضخمة", length: 3000, width: 2000, quantity: 1)]
        let r = CuttingOptimizer.optimize(parts: p, sheet: sheet, settings: CutSettings())
        XCTAssertEqual(r.unplaced.count, 1)
        XCTAssertEqual(r.sheetsUsed, 0)
    }

    func testPerfectFillHasLowWaste() {
        // 4 قطع تملأ اللوح بالضبط بدون kerf
        let p = [CutPart(name: "ربع", length: 1220, width: 610, quantity: 4)]
        let r = CuttingOptimizer.optimize(parts: p, sheet: sheet, settings: CutSettings(kerf: 0))
        XCTAssertEqual(r.sheetsUsed, 1)
        XCTAssertEqual(r.wastePercent, 0, accuracy: 1e-6)
    }

    func testSheetQuantityLimit() {
        let sh = StockSheet(length: 1000, width: 500, quantity: 1)
        let p = [CutPart(name: "كبيرة", length: 900, width: 450, quantity: 3)]
        let r = CuttingOptimizer.optimize(parts: p, sheet: sh, settings: CutSettings(kerf: 0))
        XCTAssertEqual(r.sheetsUsed, 1)
        XCTAssertEqual(r.unplaced.count, 2)
    }

    func testCostAndWasteConsistency() {
        let p = [CutPart(name: "أ", length: 800, width: 600, quantity: 5)]
        let r = CuttingOptimizer.optimize(parts: p, sheet: sheet, settings: CutSettings(kerf: 3))
        XCTAssertEqual(r.totalCost, Double(r.sheetsUsed) * 50, accuracy: 1e-9)
        XCTAssertEqual(r.usedArea, 5 * 800 * 600, accuracy: 1e-6)
    }

    func testManualPlacementValidation() {
        let sh = StockSheet(length: 1000, width: 500)
        let part = PlacedPart(id: UUID(), partID: UUID(), name: "أ", x: 0, y: 0, length: 400, width: 200, rotated: false, cutOrder: 1)
        let layout = SheetLayout(id: 1, sheet: sh, placements: [part])
        let s = CutSettings(kerf: 3, edgeMargin: 0)
        XCTAssertFalse(CuttingOptimizer.canPlace(x: 100, y: 100, length: 200, width: 200, in: layout, settings: s))
        XCTAssertTrue(CuttingOptimizer.canPlace(x: 403, y: 0, length: 200, width: 200, in: layout, settings: s))
        XCTAssertFalse(CuttingOptimizer.canPlace(x: 402, y: 0, length: 200, width: 200, in: layout, settings: s))
        XCTAssertFalse(CuttingOptimizer.canPlace(x: 900, y: 0, length: 200, width: 200, in: layout, settings: s))
        XCTAssertTrue(CuttingOptimizer.canPlace(x: 0, y: 0, length: 400, width: 200, in: layout, excluding: part.id, settings: s))
    }
}

final class CabinetTests: XCTestCase {
    func testSectionsAccountForThickness() throws {
        var c = Cabinet(width: 1000, thickness: 18)
        try c.setSections(count: 3, shelvesPerSection: 2)
        XCTAssertEqual(c.sections.count, 3)
        XCTAssertTrue(c.validate().isEmpty, "\(c.validate())")
        let net = c.sections.reduce(0) { $0 + $1.width } + 2 * 18
        XCTAssertEqual(net, c.innerWidth, accuracy: 1e-6)
    }

    func testEvenShelvesFit() {
        let shelves = Cabinet.evenShelves(count: 4, innerHeight: 1964, thickness: 18)
        XCTAssertEqual(shelves.count, 4)
        let gap = (1964 - 4.0 * 18) / 5
        XCTAssertEqual(shelves[0].y, gap, accuracy: 1e-9)
        XCTAssertEqual(shelves[1].y - shelves[0].y, gap + 18, accuracy: 1e-9)
    }

    func testMoveShelfClampsAndPreventsOverlap() throws {
        var c = Cabinet(height: 1000, thickness: 18)
        try c.setSections(count: 1, shelvesPerSection: 2)
        let a = c.sections[0].shelves[0], b = c.sections[0].shelves[1]
        // محاولة دفع الرف الأول فوق الثاني
        let y = c.moveShelf(section: 0, shelf: a.id, toY: b.y + 500)
        XCTAssertNotNil(y)
        XCTAssertLessThanOrEqual(y!, b.y - 18 + 1e-6)
        XCTAssertTrue(c.validate().isEmpty)
        // خارج حدود السقف
        let y2 = c.moveShelf(section: 0, shelf: b.id, toY: 99999)
        XCTAssertEqual(y2!, c.innerHeight - 18, accuracy: 1e-6)
        XCTAssertNil(c.moveShelf(section: 5, shelf: b.id, toY: 0))
    }

    func testMoveDividerKeepsTotalWidth() throws {
        var c = Cabinet(width: 1000)
        try c.setSections(count: 2, shelvesPerSection: 1)
        XCTAssertTrue(c.moveDivider(afterSection: 0, delta: 100))
        XCTAssertTrue(c.validate().isEmpty)
        XCTAssertFalse(c.moveDivider(afterSection: 0, delta: 5000))
        XCTAssertFalse(c.moveDivider(afterSection: 1, delta: 10))
    }

    func testResizeKeepsValidity() throws {
        var c = Cabinet(width: 1000)
        try c.setSections(count: 3, shelvesPerSection: 3)
        c.resize(width: 1500, height: 2200)
        XCTAssertTrue(c.validate().isEmpty, "\(c.validate())")
    }

    func testPartsList() throws {
        var c = Cabinet(height: 2000, width: 1000, depth: 550, thickness: 18)
        try c.setSections(count: 2, shelvesPerSection: 3)
        c.sections[0].doors = 1
        let parts = c.parts()
        XCTAssertEqual(parts.first { $0.name == "جانب" }?.quantity, 2)
        XCTAssertEqual(parts.first { $0.name == "قاطع رأسي" }?.quantity, 1)
        XCTAssertEqual(parts.filter { $0.name.hasPrefix("رف") }.reduce(0) { $0 + $1.quantity }, 6)
        // باب بارتفاع ~1996 مم يحتاج 4 مفصلات
        XCTAssertEqual(c.hingeCount, 4)
    }

    func testTooSmallCabinetThrows() {
        var c = Cabinet(width: 100, thickness: 18)
        XCTAssertThrowsError(try c.setSections(count: 10, shelvesPerSection: 1))
    }
}

final class KitchenTests: XCTestCase {
    func testGenerateStraightKitchenCoversWall() {
        let room = KitchenRoom(wall1Length: 3600)
        let k = KitchenGenerator.generate(shape: .straight, room: room)
        let base = k.units.filter { !$0.isUpper }.sorted { $0.offset < $1.offset }
        XCTAssertFalse(base.isEmpty)
        XCTAssertEqual(base.first!.offset, 0, accuracy: 1e-6)
        for i in 1..<base.count {
            XCTAssertEqual(base[i].offset, base[i - 1].offset + base[i - 1].width, accuracy: 1e-6, "فجوة أو تداخل")
        }
        XCTAssertLessThanOrEqual(base.last!.offset + base.last!.width, 3600 + 1e-6)
    }

    func testAppliancesPlacedOnce() {
        let k = KitchenGenerator.generate(shape: .straight, room: KitchenRoom(wall1Length: 4000))
        XCTAssertEqual(k.units.filter { $0.type == .sink }.count, 1)
        XCTAssertEqual(k.units.filter { $0.type == .fridge }.count, 1)
        XCTAssertEqual(k.units.filter { $0.type == .oven }.count, 1)
    }

    func testDoorOpeningIsAvoided() {
        let room = KitchenRoom(wall1Length: 4000, openings: [KitchenOpening(kind: .door, wall: 0, offset: 1500, width: 900)])
        let k = KitchenGenerator.generate(shape: .straight, room: room)
        for u in k.units where !u.isUpper {
            XCTAssertFalse(u.offset < 2400 && u.offset + u.width > 1500, "وحدة داخل الباب")
        }
    }

    func testLAndUShapesUseMultipleWalls() {
        let l = KitchenGenerator.generate(shape: .lShape, room: KitchenRoom(wall1Length: 3000, wall2Length: 2800))
        XCTAssertEqual(Set(l.units.map(\.wall)), [0, 1])
        let u = KitchenGenerator.generate(shape: .uShape, room: KitchenRoom(wall1Length: 3000, wall2Length: 2800))
        XCTAssertEqual(Set(u.units.map(\.wall)), [0, 1, 2])
    }

    func testMoveAndResizeRespectNeighbors() {
        var k = KitchenGenerator.generate(shape: .straight, room: KitchenRoom(wall1Length: 3600))
        let units = k.units.filter { !$0.isUpper }.sorted { $0.offset < $1.offset }
        let first = units[0], second = units[1]
        XCTAssertFalse(KitchenGenerator.move(unit: first.id, toOffset: second.offset, in: &k))
        XCTAssertFalse(KitchenGenerator.move(unit: first.id, toOffset: -10, in: &k))
        XCTAssertFalse(KitchenGenerator.resize(unit: first.id, width: first.width + 5000, in: &k))
        XCTAssertEqual(k.units.first { $0.id == first.id }?.width, first.width)
    }

    func testRemoveUnit() {
        var k = KitchenGenerator.generate(shape: .straight, room: KitchenRoom(wall1Length: 3000))
        let n = k.units.count
        KitchenGenerator.remove(unit: k.units[0].id, from: &k)
        XCTAssertEqual(k.units.count, n - 1)
    }

    func testCabinetsFromKitchenSkipFridge() {
        let k = KitchenGenerator.generate(shape: .straight, room: KitchenRoom(wall1Length: 3600))
        let cabs = KitchenGenerator.cabinets(k)
        XCTAssertEqual(cabs.count, k.units.filter { $0.type != .fridge }.count)
    }
}

final class CostAndInventoryTests: XCTestCase {
    func testCostSummary() {
        let items = [
            CostItem(name: "لوح", category: .sheets, quantity: 4, unitPrice: 50),
            CostItem(name: "مفصلة", category: .hinges, quantity: 10, unitPrice: 2),
            CostItem(name: "أجور", category: .labor, quantity: 1, unitPrice: 100),
            CostItem(name: "نقل", category: .transport, quantity: 1, unitPrice: 30)
        ]
        let s = CostCalculator.summarize(items: items, profitPercent: 20, taxPercent: 10)
        XCTAssertEqual(s.materials, 200)
        XCTAssertEqual(s.accessories, 20)
        XCTAssertEqual(s.labor, 100)
        XCTAssertEqual(s.other, 30)
        XCTAssertEqual(s.totalCost, 350)
        XCTAssertEqual(s.profit, 70, accuracy: 1e-9)
        XCTAssertEqual(s.tax, 42, accuracy: 1e-9)
        XCTAssertEqual(s.sellingPrice, 462, accuracy: 1e-9)
    }

    func testCostRecalculatesOnChange() {
        var items = [CostItem(name: "لوح", category: .sheets, quantity: 2, unitPrice: 50)]
        XCTAssertEqual(CostCalculator.summarize(items: items, profitPercent: 0).totalCost, 100)
        items[0].unitPrice = 60
        XCTAssertEqual(CostCalculator.summarize(items: items, profitPercent: 0).totalCost, 120)
    }

    func testInventoryNeverNegative() throws {
        var e = StockEntry(name: "MDF", quantity: 5, unitPrice: 40, lowThreshold: 2)
        XCTAssertThrowsError(try InventoryLogic.consume(&e, amount: 6))
        XCTAssertEqual(e.quantity, 5)
        try InventoryLogic.consume(&e, amount: 4)
        XCTAssertTrue(e.isLow)
        XCTAssertThrowsError(try InventoryLogic.consume(&e, amount: 0))
        XCTAssertEqual(InventoryLogic.totalValue([e]), 40)
    }

    func testCommitIsAtomicAndNeedsConfirmation() throws {
        var stock = [StockEntry(name: "MDF", quantity: 10, unitPrice: 1), StockEntry(name: "HDF", quantity: 1, unitPrice: 1)]
        let reqs = [MaterialRequirement(name: "MDF", needed: 5), MaterialRequirement(name: "HDF", needed: 3)]
        try InventoryLogic.commit(requirements: reqs, stock: &stock, confirmed: false)
        XCTAssertEqual(stock[0].quantity, 10)
        XCTAssertThrowsError(try InventoryLogic.commit(requirements: reqs, stock: &stock, confirmed: true))
        XCTAssertEqual(stock[0].quantity, 10, "لا يجب خصم شيء عند نقص صنف")
        try InventoryLogic.commit(requirements: [MaterialRequirement(name: "MDF", needed: 5)], stock: &stock, confirmed: true)
        XCTAssertEqual(stock[0].quantity, 5)
    }

    func testCompare() {
        let stock = [StockEntry(name: "MDF", quantity: 3, unitPrice: 1)]
        let c = InventoryLogic.compare(requirements: [MaterialRequirement(name: "MDF", needed: 5)], stock: stock)
        XCTAssertEqual(c[0].shortage, 2)
        XCTAssertFalse(c[0].isEnough)
    }
}

final class BackupTests: XCTestCase {
    func testRoundTrip() throws {
        var c = Cabinet(width: 1200)
        try c.setSections(count: 2, shelvesPerSection: 2)
        let data = try BackupCodec.encode(c)
        let back = try BackupCodec.decode(Cabinet.self, from: data)
        XCTAssertEqual(back, c)
    }

    func testCorruptionDetected() throws {
        let c = Cabinet()
        var data = try BackupCodec.encode(c)
        data[data.count / 2] ^= 0x20
        XCTAssertThrowsError(try BackupCodec.decode(Cabinet.self, from: data))
        XCTAssertThrowsError(try BackupCodec.decode(Cabinet.self, from: Data("garbage".utf8)))
    }

    func testChecksumStable() {
        XCTAssertEqual(BackupCodec.checksum(Data("hirfa".utf8)), BackupCodec.checksum(Data("hirfa".utf8)))
        XCTAssertNotEqual(BackupCodec.checksum(Data("a".utf8)), BackupCodec.checksum(Data("b".utf8)))
    }
}

final class DrawerDoorTests: XCTestCase {
    func testSideMountDrawer() {
        let d = DrawerCalculator.calculate(openingWidth: 500, openingHeight: 200, depth: 550, slide: .sideMount, boxThickness: 16, bottomThickness: 6)!
        XCTAssertEqual(d.boxWidth, 500 - 25.4, accuracy: 1e-9)
        XCTAssertEqual(d.slideLength, 500)
        XCTAssertEqual(d.frontBackLength, d.boxWidth - 32, accuracy: 1e-9)
        XCTAssertNil(DrawerCalculator.calculate(openingWidth: 80, openingHeight: 200, depth: 550, slide: .sideMount, boxThickness: 16, bottomThickness: 6))
        XCTAssertNil(DrawerCalculator.calculate(openingWidth: 500, openingHeight: 200, depth: 200, slide: .sideMount, boxThickness: 16, bottomThickness: 6))
    }

    func testDoorsAndHinges() {
        XCTAssertEqual(DoorCalculator.hingeCount(height: 700, width: 400), 2)
        XCTAssertEqual(DoorCalculator.hingeCount(height: 2000, width: 400), 4)
        let p = DoorCalculator.hingePositions(height: 2000, count: 4)
        XCTAssertEqual(p.first, 100)
        XCTAssertEqual(p.last, 1900)
        let d = DoorCalculator.calculate(openingWidth: 564, openingHeight: 684, thickness: 18, mount: .fullOverlay, doors: 2)!
        XCTAssertEqual(d.doorWidth * 2 + 3, 564 + 2 * 16.5, accuracy: 1e-9)
        let inset = DoorCalculator.calculate(openingWidth: 564, openingHeight: 684, thickness: 18, mount: .inset, doors: 1)!
        XCTAssertEqual(inset.doorWidth, 560, accuracy: 1e-9)
    }

    func testDrawersStayBelowShelvesAndDoors() throws {
        var c = Cabinet(height: 2000, width: 1000, depth: 550)
        try c.setSections(count: 1, shelvesPerSection: 3)
        c.setDrawers(section: 0, count: 3)
        c.sections[0].doors = 2
        c.sections[0].innerDrawers = false      // أدراج خارجية تحت الباب
        XCTAssertTrue(c.shelfConflicts(section: 0).isEmpty)
        XCTAssertTrue(c.validate().isEmpty, "\(c.validate())")
        let fronts = c.drawerFronts(section: 0)
        XCTAssertEqual(fronts.count, 3)
        for k in 1..<3 { XCTAssertGreaterThan(fronts[k].y, fronts[k - 1].y + fronts[k - 1].height) }
        let door = c.doorLayouts(section: 0)[0]
        XCTAssertGreaterThan(door.y, fronts[2].y + fronts[2].height)
        // لا يمكن إنزال رف داخل منطقة الأدراج
        let y = c.moveShelf(section: 0, shelf: c.sections[0].shelves[0].id, toY: 0)
        XCTAssertEqual(y!, c.drawerZoneHeight(section: 0), accuracy: 1e-9)
    }

    func testConflictDetected() throws {
        var c = Cabinet(height: 1000)
        try c.setSections(count: 1, shelvesPerSection: 3)
        c.sections[0].drawers = 3
        XCTAssertFalse(c.shelfConflicts(section: 0).isEmpty)
        c.resolveConflicts(section: 0)
        XCTAssertTrue(c.shelfConflicts(section: 0).isEmpty)
    }

    func testOldDesignStillDecodes() throws {
        let json = #"{"id":"6F1C1C1A-1111-2222-3333-444455556666","width":500,"shelves":[],"drawers":2,"doors":1}"#
        let s = try JSONDecoder().decode(CabinetSection.self, from: Data(json.utf8))
        XCTAssertNil(s.drawerHeight)
    }
}

final class ManufacturingTests: XCTestCase {
    func testPlanHolesInsidePanels() throws {
        var c = Cabinet(height: 2000, width: 1200, depth: 560)
        try c.setSections(count: 2, shelvesPerSection: 3)
        c.setDrawers(section: 0, count: 2)
        c.sections[0].doors = 1
        c.sections[1].doors = 2
        let plan = ManufacturingPlan.make(c)
        XCTAssertFalse(plan.panels.isEmpty)
        XCTAssertFalse(plan.assemblySteps.isEmpty)
        for p in plan.panels {
            for h in p.holes {
                XCTAssertTrue(h.x >= 0 && h.x <= p.width && h.y >= 0 && h.y <= p.height, "\(p.name): \(h)")
            }
        }
        XCTAssertEqual(plan.panels.filter { $0.name.hasPrefix("باب") }.count, 3)
        XCTAssertEqual(plan.hingeCount, c.hingeCount)
        // مساحة القطع في الخطة تطابق قائمة القطع
        let a = plan.panels.reduce(0.0) { $0 + $1.width * $1.height * Double($1.quantity) }
        let b = c.parts().reduce(0.0) { $0 + $1.length * $1.width * Double($1.quantity) }
        XCTAssertEqual(a, b, accuracy: 1)
    }
}

final class EditingTests: XCTestCase {
    func testUndoRedoAndCoalescing() {
        var h = History<Int>()
        let t = Date()
        h.record(1, at: t)
        h.record(2, at: t.addingTimeInterval(0.1))   // تُدمج
        h.record(3, at: t.addingTimeInterval(5))
        XCTAssertEqual(h.past, [1, 3])
        XCTAssertEqual(h.undo(current: 4), 3)
        XCTAssertEqual(h.redo(current: 3), 4)
        XCTAssertTrue(h.canUndo)
        XCTAssertFalse(h.canRedo)
    }

    func testAddShelfKeepsExistingAndRemoveDivider() throws {
        var c = Cabinet(width: 1000)
        try c.setSections(count: 2, shelvesPerSection: 1)
        let old = c.sections[0].shelves[0]
        XCTAssertNotNil(c.addShelf(section: 0))
        XCTAssertTrue(c.sections[0].shelves.contains(old))
        XCTAssertTrue(c.validate().isEmpty, "\(c.validate())")
        c.removeDivider(afterSection: 0)
        XCTAssertEqual(c.sections.count, 1)
        XCTAssertTrue(c.validate().isEmpty, "\(c.validate())")
    }
}

final class ConstructionTests: XCTestCase {
    func testTopSitsOnSides() {
        let c = Cabinet(height: 2000, width: 1000, depth: 556, thickness: 18)
        let parts = c.parts()
        XCTAssertEqual(parts.first { $0.name == "جانب" }?.length, 1964)
        XCTAssertEqual(parts.first { $0.name == "سقف" }?.length, 1000)
        XCTAssertEqual(parts.first { $0.name == "قاعدة" }?.length, 1000)
        let top = ManufacturingPlan.make(c).panels.first { $0.name == "سقف" }!
        XCTAssertEqual(top.width, 1000)
        XCTAssertTrue(top.holes.contains { $0.x == 9 })
        XCTAssertTrue(top.holes.contains { $0.x == 991 })
    }

    func testTemplatesAreValid() {
        for t in CabinetTemplate.allCases {
            var c = t.make()
            XCTAssertTrue(c.validate().isEmpty, "\(t): \(c.validate())")
            for h in HandleStyle.allCases {
                c.handle = h
                for p in ManufacturingPlan.make(c).panels {
                    for hole in p.holes {
                        XCTAssertTrue(hole.x >= 0 && hole.x <= p.width && hole.y >= 0 && hole.y <= p.height, "\(t) \(p.name): \(hole)")
                    }
                }
            }
        }
    }

    func testFixedShelfIsSeparatePart() throws {
        var c = Cabinet()
        c.sections[0].shelves[1].fixed = true
        XCTAssertEqual(c.parts().first { $0.name == "قاطع أفقي قسم 1" }?.quantity, 1)
        XCTAssertEqual(c.parts().first { $0.name == "رف قسم 1" }?.quantity, 2)
        XCTAssertEqual(ManufacturingPlan.make(c).shelfPins, 8)
    }

    func testKitchenUnitsAvoidOpenings() {
        var k = KitchenDesign(shape: .straight, room: KitchenRoom(wall1Length: 4000, openings: [
            KitchenOpening(kind: .window, wall: 0, offset: 2000, width: 1000)]))
        let upper = KitchenUnit(type: .wall, wall: 0, offset: 0, width: 600, height: 720, depth: 330, isUpper: true, name: "علوية")
        let lower = KitchenUnit(type: .base, wall: 0, offset: 0, width: 600, height: 870, depth: 600, isUpper: false, name: "سفلية")
        k.units = [upper, lower]
        XCTAssertFalse(KitchenGenerator.move(unit: upper.id, toOffset: 2200, in: &k))
        XCTAssertTrue(KitchenGenerator.move(unit: lower.id, toOffset: 2200, in: &k))
    }
}

final class MultiSheetTests: XCTestCase {
    func testThicknessGoesToMatchingSheet() {
        let stocks = [StockSheet(length: 2440, width: 1220, thickness: 18, price: 50),
                      StockSheet(length: 2440, width: 1220, thickness: 6, price: 20)]
        let parts = [CutPart(name: "جانب", length: 800, width: 500, quantity: 2, thickness: 18),
                     CutPart(name: "ظهر", length: 800, width: 800, thickness: 6),
                     CutPart(name: "غريب", length: 100, width: 100, thickness: 10)]
        let r = CuttingOptimizer.optimize(parts: parts, stocks: stocks, settings: CutSettings())
        XCTAssertEqual(r.sheetsUsed, 2)
        XCTAssertEqual(r.unplaced.map(\.name), ["غريب"])
        XCTAssertEqual(r.totalCost, 70)
        XCTAssertEqual(CostCalculator.sheetItems(r.layouts).count, 2)
    }

    func testOffcutUsedFirst() {
        let id = UUID()
        let stocks = [StockSheet(length: 2440, width: 1220, price: 50),
                      StockSheet(length: 600, width: 500, quantity: 1, offcutID: id)]
        let r = CuttingOptimizer.optimize(parts: [CutPart(name: "رف", length: 500, width: 400)], stocks: stocks, settings: CutSettings())
        XCTAssertEqual(r.layouts.first?.sheet.offcutID, id)
        XCTAssertEqual(r.totalCost, 0)
        XCTAssertEqual(r.newSheetsUsed, 0)
    }

    func testGrainForcesMatchingDirection() {
        let sheet = StockSheet(length: 2000, width: 1000, grain: .alongLength)
        let r = CuttingOptimizer.optimize(parts: [CutPart(name: "عروق", length: 300, width: 900, grain: .alongWidth)],
                                          sheet: sheet, settings: CutSettings())
        XCTAssertEqual(r.layouts.first?.placements.first?.rotated, true)
    }

    func testOffcutsDoNotOverlapPartsOrEachOther() {
        let s = CutSettings(kerf: 3, edgeMargin: 10)
        let r = CuttingOptimizer.optimize(parts: [CutPart(name: "أ", length: 900, width: 500, quantity: 3),
                                                  CutPart(name: "ب", length: 300, width: 200, quantity: 4)],
                                          sheet: StockSheet(length: 2440, width: 1220), settings: s)
        for l in r.layouts {
            var all = l
            for (i, o) in CuttingOptimizer.offcuts(of: l, settings: s).enumerated() {
                all.placements.append(PlacedPart(id: UUID(), partID: UUID(), name: "بقية \(i)", x: o.x, y: o.y,
                                                 length: o.length, width: o.width, rotated: false, cutOrder: 0))
            }
            XCTAssertFalse(CuttingOptimizer.hasOverlap(all, kerf: s.kerf))
            XCTAssertTrue(CuttingOptimizer.isWithinBounds(all, margin: s.edgeMargin))
        }
    }
}

final class ManualCutTests: XCTestCase {
    func testHingeSideAndSwap() throws {
        var c = Cabinet()
        try c.setSections(count: 2, shelvesPerSection: 1)
        c.sections[0].doors = 1
        XCTAssertTrue(c.doorLayouts(section: 0)[0].hingeLeft)
        c.sections[0].hingeRight = true
        XCTAssertFalse(c.doorLayouts(section: 0)[0].hingeLeft)
        c.swapSections(0, 1)
        XCTAssertEqual(c.sections[1].doors, 1)
        XCTAssertTrue(c.validate().isEmpty)
    }

    func testSnapAndMoveBetweenSheets() {
        let sheet = StockSheet(length: 1000, width: 500)
        let s = CutSettings(kerf: 3, edgeMargin: 0)
        let a = PlacedPart(id: UUID(), partID: UUID(), name: "أ", x: 0, y: 0, length: 400, width: 200, rotated: false, cutOrder: 1)
        let b = PlacedPart(id: UUID(), partID: UUID(), name: "ب", x: 0, y: 0, length: 300, width: 200, rotated: false, cutOrder: 1)
        let l1 = SheetLayout(id: 1, sheet: sheet, placements: [a])
        let l2 = SheetLayout(id: 2, sheet: sheet, placements: [b])
        // إفلات متداخل قليلاً يلتقط حافة القطعة المجاورة
        let spot = CuttingOptimizer.snapped(x: 390, y: 8, length: 200, width: 200, in: l1, excluding: nil, settings: s, tolerance: 40)
        XCTAssertEqual(spot?.x, 403)
        XCTAssertEqual(spot?.y, 0)
        let moved = CuttingOptimizer.move(placement: b.id, from: 1, to: 0, in: [l1, l2], part: nil, settings: s)
        XCTAssertEqual(moved?.count, 1)
        XCTAssertEqual(moved?.first?.placements.count, 2)
        XCTAssertFalse(CuttingOptimizer.hasOverlap(moved![0], kerf: 3))
    }

    func testMixedPartsFitOneSheet() {
        let parts = [CutPart(name: "أ", length: 1200, width: 800), CutPart(name: "ب", length: 1200, width: 400),
                     CutPart(name: "ج", length: 600, width: 600, quantity: 2), CutPart(name: "د", length: 1200, width: 600)]
        let r = CuttingOptimizer.optimize(parts: parts, sheet: StockSheet(length: 2400, width: 1200), settings: CutSettings(kerf: 0))
        XCTAssertEqual(r.sheetsUsed, 1)
        XCTAssertTrue(r.unplaced.isEmpty)
    }
}

final class CarcassTests: XCTestCase {
    func testSidesStandOnBottom() {
        let c = Cabinet()
        let b = c.carcass
        XCTAssertEqual(b.bottom.x, 0)
        XCTAssertEqual(b.bottom.width, c.width)
        XCTAssertEqual(b.left.y, b.bottom.y + b.bottom.height)
        XCTAssertEqual(b.right.y, b.bottom.y + b.bottom.height)
        XCTAssertEqual(b.left.y + b.left.height, b.top.y)
        XCTAssertEqual(b.top.width, c.width)
        XCTAssertEqual(b.top.y + b.top.height, c.height)
    }
}

final class BusinessTests: XCTestCase {
    func testActualsAndOldDataStillDecodes() throws {
        let old = #"[{"id":"00000000-0000-0000-0000-000000000001","name":"لوح","category":"sheets","quantity":2,"unitPrice":30}]"#
        var items = try JSONDecoder().decode([CostItem].self, from: Data(old.utf8))
        XCTAssertFalse(items[0].hasActual)
        items[0].actualUnitPrice = 35
        let sum = CostCalculator.summarize(items: items, profitPercent: 50)
        let a = CostCalculator.actuals(items: items, summary: sum)
        XCTAssertEqual(a.difference, 10, accuracy: 0.001)
        XCTAssertEqual(a.cost, 70, accuracy: 0.001)
        XCTAssertEqual(a.profit, 20, accuracy: 0.001)
        let again = CostCalculator.keepingActuals([CostItem(name: "لوح", category: .sheets, quantity: 3, unitPrice: 0)], from: items)
        XCTAssertEqual(again[0].actualUnitPrice, 35)
        XCTAssertEqual(again[0].unitPrice, 30)
    }

    func testAveragePriceAndDeadline() {
        XCTAssertEqual(CostCalculator.averagePrice(oldQuantity: 10, oldPrice: 20, added: 10, price: 30), 25, accuracy: 0.001)
        XCTAssertEqual(CostCalculator.averagePrice(oldQuantity: 0, oldPrice: 20, added: 5, price: 30), 30, accuracy: 0.001)
        let now = Date(timeIntervalSince1970: 1_000_000)
        XCTAssertEqual(ProjectStatus.inProgress.daysLeft(to: now.addingTimeInterval(3 * 86_400), from: now), 3)
        XCTAssertNil(ProjectStatus.delivered.daysLeft(to: now, from: now))
    }
}

final class ShopMathTests: XCTestCase {
    func testCalculators() {
        XCTAssertEqual(ShopMath.banding(length: 600, width: 400, quantity: 2, longEdges: 1, shortEdges: 2, allowance: 0), 2800)
        XCTAssertEqual(ShopMath.volumeM3(length: 1000, width: 500, thickness: 20, quantity: 2), 0.02, accuracy: 1e-9)
        XCTAssertEqual(ShopMath.polygon(sides: 4, outerDiameter: 100)?.miter, 45)
        XCTAssertEqual(ShopMath.miter(forCorner: 90), 45)
        XCTAssertEqual(ShopMath.slope(rise: 3, run: 4).diagonal, 5, accuracy: 1e-9)
        let j = ShopMath.joints(thickness: 18, width: 300)!
        XCTAssertEqual(j.dowelDiameter, 8)
        XCTAssertEqual(j.dowelPositions.first, 30)
        XCTAssertEqual(j.dowelPositions.last!, 270, accuracy: 1e-9)
        XCTAssertEqual(ShopMath.sheetsNeeded(partsArea: 100, sheetArea: 100, wastePercent: 0), 1)
        XCTAssertEqual(ShopMath.sheetsNeeded(partsArea: 100, sheetArea: 100, wastePercent: 10), 2)
        XCTAssertEqual(ShopMath.pieceCost(area: 50, sheetArea: 100, sheetPrice: 40, wastePercent: 0,
                                          bandingLength: 2000, bandingPricePerMeter: 1, hardware: 3, labor: 5), 30, accuracy: 1e-9)
    }

    func testCSVEscaping() {
        let s = CSV.make([["a,b", "x\"y", "=1+1", "-5"]])
        XCTAssertEqual(s, "\u{FEFF}\"a,b\",\"x\"\"y\",'=1+1,-5\r\n")
    }

    func testProjectionsStayInside() {
        let c = Cabinet()
        for v in ProjectionView.allCases {
            let p = c.projection(v)
            XCTAssertFalse(p.rects.isEmpty)
            for r in p.rects {
                XCTAssertGreaterThanOrEqual(r.x, -0.01); XCTAssertGreaterThanOrEqual(r.y, -0.01)
                XCTAssertLessThanOrEqual(r.x + r.width, p.width + 0.01)
                XCTAssertLessThanOrEqual(r.y + r.height, p.height + 0.01)
            }
        }
    }
}

/// اختبارات شاملة بمدخلات عشوائية ثابتة البذرة.
final class StressTests: XCTestCase {
    private struct Rng: RandomNumberGenerator {
        var state: UInt64
        mutating func next() -> UInt64 {
            state &+= 0x9E3779B97F4A7C15
            var z = state
            z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
            z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
            return z ^ (z >> 31)
        }
    }

    private func randomCabinet(_ r: inout Rng) -> Cabinet? {
        var c = Cabinet(name: "ت", kind: .custom, height: Double(Int.random(in: 300...2400, using: &r)),
                        width: Double(Int.random(in: 300...2400, using: &r)), depth: Double(Int.random(in: 250...700, using: &r)),
                        thickness: [16.0, 18, 25].randomElement(using: &r)!)
        do { try c.setSections(count: Int.random(in: 1...3, using: &r), shelvesPerSection: Int.random(in: 0...4, using: &r)) }
        catch { return nil }
        for i in c.sections.indices {
            guard c.sections[i].width >= 150 else { return nil }
            if Bool.random(using: &r) { c.setDrawers(section: i, count: Int.random(in: 1...3, using: &r)) }
            c.setDoors(section: i, count: Int.random(in: 0...2, using: &r))
            if Int.random(in: 0...3, using: &r) == 0 { c.setInnerDrawers(section: i, false) }
        }
        return c
    }

    /// أبعاد مرتبة + سماكة → العدد.
    private func tally(_ list: [(Double, Double, Double, Int)]) -> [String: Int] {
        var out: [String: Int] = [:]
        for (a, b, t, q) in list where q > 0 {
            out[String(format: "%.1f×%.1f×%.1f", min(a, b), max(a, b), t), default: 0] += q
        }
        return out
    }

    func testCutListMatchesManufacturingAndHolesStayInside() {
        var r = Rng(state: 7)
        var tested = 0
        for n in 0..<600 {
            guard let c = randomCabinet(&r) else { continue }
            tested += 1
            let parts = c.parts()
            let plan = ManufacturingPlan.make(c)
            for p in parts { XCTAssertTrue(p.length > 0 && p.width > 0, "#\(n) \(p.name) \(p.length)×\(p.width)") }
            XCTAssertEqual(tally(parts.map { ($0.length, $0.width, $0.thickness, $0.quantity) }),
                           tally(plan.panels.map { ($0.width, $0.height, $0.thickness, $0.quantity) }), "#\(n)")
            for panel in plan.panels {
                for h in panel.holes {
                    XCTAssertTrue(h.x >= 0 && h.x <= panel.width && h.y >= 0 && h.y <= panel.height,
                                  "#\(n) \(panel.name) \(h.kind) (\(h.x), \(h.y)) في \(panel.width)×\(panel.height)")
                }
            }
        }
        XCTAssertGreaterThan(tested, 300)
    }

    func testRandomCuttingIsAlwaysValid() {
        var r = Rng(state: 11)
        for n in 0..<25 {
            let settings = CutSettings(kerf: Double(Int.random(in: 0...5, using: &r)), edgeMargin: Double(Int.random(in: 0...15, using: &r)))
            let parts = (0..<Int.random(in: 1...8, using: &r)).map { i in
                CutPart(name: "ق\(i)", length: Double(Int.random(in: 50...1500, using: &r)),
                        width: Double(Int.random(in: 50...900, using: &r)), quantity: Int.random(in: 1...4, using: &r))
            }
            let result = CuttingOptimizer.optimize(parts: parts, sheet: StockSheet(length: 2440, width: 1220), settings: settings)
            let placed = result.layouts.reduce(0) { $0 + $1.placements.count }
            let left = result.unplaced.reduce(0) { $0 + $1.quantity }
            XCTAssertEqual(placed + left, parts.reduce(0) { $0 + $1.quantity }, "#\(n)")
            for l in result.layouts {
                XCTAssertFalse(CuttingOptimizer.hasOverlap(l, kerf: settings.kerf), "#\(n)")
                XCTAssertTrue(CuttingOptimizer.isWithinBounds(l, margin: settings.edgeMargin), "#\(n)")
            }
            XCTAssertTrue(result.wastePercent >= 0 && result.wastePercent <= 100, "#\(n)")
        }
    }

    func testGeneratedKitchensRespectWallsAndOpenings() {
        var r = Rng(state: 23)
        for n in 0..<300 {
            var room = KitchenRoom(wall1Length: Double(Int.random(in: 1500...6000, using: &r)),
                                   wall2Length: Double(Int.random(in: 1500...4000, using: &r)), width: 4000)
            for kind in [KitchenOpening.Kind.door, .window] {
                room.openings.append(KitchenOpening(kind: kind, wall: Int.random(in: 0...1, using: &r),
                                                    offset: Double(Int.random(in: 0...2500, using: &r)), width: 900))
            }
            let d = KitchenGenerator.generate(shape: [KitchenShape.straight, .lShape, .uShape, .parallel].randomElement(using: &r)!, room: room)
            let walls = KitchenGenerator.wallLengths(shape: d.shape, room: room, depth: d.baseDepth)
            for (i, u) in d.units.enumerated() {
                XCTAssertFalse(KitchenGenerator.isBlocked(u, in: d), "#\(n) \(u.name) على فتحة")
                if let w = walls.first(where: { $0.wall == u.wall }) {
                    XCTAssertLessThanOrEqual(u.offset + u.width, w.start + w.length + 0.5, "#\(n)")
                }
                for o in d.units[(i + 1)...] where o.wall == u.wall && o.isUpper == u.isUpper {
                    XCTAssertFalse(u.offset < o.offset + o.width - 0.5 && u.offset + u.width > o.offset + 0.5, "#\(n) تداخل")
                }
            }
        }
    }

    func testResizeCannotPassWallEnd() {
        let room = KitchenRoom(wall1Length: 1200)
        var d = KitchenDesign(shape: .straight, room: room)
        d.units = [KitchenUnit(type: .base, wall: 0, offset: 600, width: 600, height: 870, depth: 600, isUpper: false, name: "و")]
        XCTAssertFalse(KitchenGenerator.resize(unit: d.units[0].id, width: 700, in: &d))
        XCTAssertTrue(KitchenGenerator.resize(unit: d.units[0].id, width: 500, in: &d))
    }
}

final class InnerDrawerTests: XCTestCase {
    func testDoorCoversDrawersAndShelfSitsAbove() throws {
        var c = Cabinet(name: "د", kind: .custom, height: 2000, width: 600, depth: 560)
        try c.setSections(count: 1, shelvesPerSection: 2)
        c.setDoors(section: 0, count: 1)
        c.setDrawers(section: 0, count: 2)
        XCTAssertTrue(c.isInner(section: 0))
        // فتحتان بارتفاع 200 + خلوص 3
        XCTAssertEqual(c.coverShelfY(section: 0)!, 403, accuracy: 0.001)
        let door = c.doorLayouts(section: 0)[0]
        XCTAssertEqual(door.y, 2)
        XCTAssertEqual(door.height, 1996, accuracy: 0.001)
        // عرض الفتحة = الداخلي ناقص حشوة واحدة
        XCTAssertEqual(c.drawerOpening(section: 0).width, c.sections[0].width - 18, accuracy: 0.001)
        for f in c.drawerFronts(section: 0) {
            XCTAssertLessThanOrEqual(f.y + f.height, c.thickness + 400 + 0.001)
            XCTAssertLessThan(f.width, c.drawerOpening(section: 0).width)
        }
        XCTAssertTrue(c.validate().isEmpty)
        XCTAssertTrue(c.sections[0].shelves.allSatisfy { $0.y >= 421 })
        let parts = c.parts()
        XCTAssertEqual(parts.first { $0.name.hasPrefix("رف تغطية") }?.length, c.sections[0].width)
        XCTAssertEqual(parts.first { $0.name.hasPrefix("حشوة") }?.width, 403)
        // المفصلات لا تقع على رف التغطية
        for y in c.hingePositions(section: 0, door: door) {
            let onCabinet = door.y + y
            XCTAssertTrue(onCabinet < 18 + 403 - 30 || onCabinet > 18 + 403 + 18 + 30)
        }
    }

    func testExternalChoiceKeepsDoorAboveDrawers() throws {
        var c = Cabinet()
        try c.setSections(count: 1, shelvesPerSection: 0)
        c.setDoors(section: 0, count: 1)
        c.setDrawers(section: 0, count: 2)
        c.setInnerDrawers(section: 0, false)
        XCTAssertNil(c.coverShelfY(section: 0))
        XCTAssertGreaterThan(c.doorLayouts(section: 0)[0].y, 400)
    }
}
