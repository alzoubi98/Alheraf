import Foundation

/// اتجاه العروق: لا يهم، أو موازٍ للطول، أو موازٍ للعرض.
public enum GrainDirection: String, Codable, Sendable, CaseIterable {
    case none, alongLength, alongWidth
}

public struct StockSheet: Codable, Equatable, Sendable {
    public var length: Double      // مم (البعد الأفقي X)
    public var width: Double       // مم (البعد الرأسي Y)
    public var thickness: Double
    public var quantity: Int       // عدد الألواح المتاحة (0 = غير محدود)
    public var price: Double
    public var grain: GrainDirection

    public init(length: Double, width: Double, thickness: Double = 18, quantity: Int = 0, price: Double = 0, grain: GrainDirection = .none) {
        self.length = length; self.width = width; self.thickness = thickness
        self.quantity = quantity; self.price = price; self.grain = grain
    }
}

public struct CutPart: Codable, Equatable, Sendable, Identifiable {
    public var id: UUID
    public var name: String
    public var length: Double      // مم
    public var width: Double       // مم
    public var quantity: Int
    public var canRotate: Bool
    public var grain: GrainDirection

    public init(id: UUID = UUID(), name: String, length: Double, width: Double, quantity: Int = 1, canRotate: Bool = true, grain: GrainDirection = .none) {
        self.id = id; self.name = name; self.length = length; self.width = width
        self.quantity = quantity; self.canRotate = canRotate; self.grain = grain
    }
}

public struct CutSettings: Codable, Equatable, Sendable {
    public var kerf: Double        // سماكة شفرة المنشار
    public var edgeMargin: Double  // هامش الحواف على كل جانب
    public init(kerf: Double = 3, edgeMargin: Double = 0) { self.kerf = kerf; self.edgeMargin = edgeMargin }
}

public struct PlacedPart: Codable, Equatable, Sendable, Identifiable {
    public var id: UUID            // معرّف الوحدة المكرّرة
    public var partID: UUID
    public var name: String
    public var x: Double
    public var y: Double
    public var length: Double      // الأبعاد النهائية بعد التدوير
    public var width: Double
    public var rotated: Bool
    public var cutOrder: Int
}

public struct SheetLayout: Codable, Equatable, Sendable, Identifiable {
    public var id: Int
    public var sheet: StockSheet
    public var placements: [PlacedPart]

    public var usedArea: Double { placements.reduce(0) { $0 + $1.length * $1.width } }
    public var totalArea: Double { sheet.length * sheet.width }
    public var wastePercent: Double { WoodworkMath.wastePercent(usedArea: usedArea, totalArea: totalArea) }
    public var remainingArea: Double { totalArea - usedArea }
}

public struct CutResult: Codable, Equatable, Sendable {
    public var layouts: [SheetLayout]
    public var unplaced: [CutPart]        // قطع لا تتسع في أي لوح
    public init(layouts: [SheetLayout], unplaced: [CutPart]) { self.layouts = layouts; self.unplaced = unplaced }
    public var sheetsUsed: Int { layouts.count }
    public var usedArea: Double { layouts.reduce(0) { $0 + $1.usedArea } }
    public var totalArea: Double { layouts.reduce(0) { $0 + $1.totalArea } }
    public var wastePercent: Double { WoodworkMath.wastePercent(usedArea: usedArea, totalArea: totalArea) }
    public var totalCost: Double { layouts.reduce(0) { $0 + $1.sheet.price } }
}

// MARK: - المحرك

public enum CuttingOptimizer {

    private struct Rect { var x, y, w, h: Double }
    private struct Item { let part: CutPart; let copy: Int }

    private enum SortKey: CaseIterable { case area, longSide, width, height, perimeter }
    private enum Choice: CaseIterable { case bestArea, bestShortSide, bestLongSide }

    /// يجرب عدة ترتيبات وطرق اختيار ويرجع أقل عدد ألواح ثم أقل هدر.
    public static func optimize(parts: [CutPart], sheet: StockSheet, settings: CutSettings) -> CutResult {
        var items: [Item] = []
        for p in parts where p.quantity > 0 && p.length > 0 && p.width > 0 {
            for i in 0..<p.quantity { items.append(Item(part: p, copy: i)) }
        }
        var best: CutResult?
        for key in SortKey.allCases {
            for choice in Choice.allCases {
                let r = pack(items: sorted(items, by: key), sheet: sheet, settings: settings, choice: choice)
                if best == nil || isBetter(r, than: best!) { best = r }
            }
        }
        return best ?? CutResult(layouts: [], unplaced: [])
    }

    private static func isBetter(_ a: CutResult, than b: CutResult) -> Bool {
        if a.unplaced.count != b.unplaced.count { return a.unplaced.count < b.unplaced.count }
        if a.sheetsUsed != b.sheetsUsed { return a.sheetsUsed < b.sheetsUsed }
        return a.wastePercent < b.wastePercent - 1e-9
    }

    private static func sorted(_ items: [Item], by key: SortKey) -> [Item] {
        func v(_ i: Item) -> Double {
            let l = i.part.length, w = i.part.width
            switch key {
            case .area: return l * w
            case .longSide: return max(l, w)
            case .width: return w
            case .height: return l
            case .perimeter: return l + w
            }
        }
        return items.sorted { v($0) > v($1) }
    }

    private static func pack(items: [Item], sheet: StockSheet, settings: CutSettings, choice: Choice) -> CutResult {
        let k = settings.kerf, m = settings.edgeMargin
        // المساحة القابلة للاستخدام؛ نضيف kerf لأن آخر قطعة لا تحتاج شقاً بعدها.
        let usableW = sheet.length - 2 * m
        let usableH = sheet.width - 2 * m
        var layouts: [SheetLayout] = []
        var free: [[Rect]] = []          // مستطيلات حرة لكل لوح
        var unplaced: [CutPart] = []

        for item in items {
            let orientations = orientationsFor(item.part, sheet: sheet)
            // هل تتسع على لوح فارغ؟
            let fitsEmpty = orientations.contains { $0.w <= usableW + 1e-9 && $0.h <= usableH + 1e-9 }
            if !fitsEmpty { unplaced.append(item.part); continue }

            var placed = false
            var bestSheet = -1, bestRect = -1, bestScore = Double.infinity
            var bestO: (w: Double, h: Double, rot: Bool)?
            for s in 0..<layouts.count {
                for (ri, r) in free[s].enumerated() {
                    for o in orientations where o.w <= r.w + 1e-9 && o.h <= r.h + 1e-9 {
                        let score = scoreFor(choice, r, o.w, o.h)
                        if score < bestScore { bestScore = score; bestSheet = s; bestRect = ri; bestO = o }
                    }
                }
            }
            if let o = bestO, bestSheet >= 0 {
                place(item, o, sheetIndex: bestSheet, rectIndex: bestRect, layouts: &layouts, free: &free, kerf: k)
                placed = true
            }
            if !placed {
                // لوح جديد، إن كان مسموحاً بالكمية
                if sheet.quantity > 0 && layouts.count >= sheet.quantity { unplaced.append(item.part); continue }
                layouts.append(SheetLayout(id: layouts.count + 1, sheet: sheet, placements: []))
                free.append([Rect(x: m, y: m, w: usableW, h: usableH)])
                let s = layouts.count - 1
                var bo: (w: Double, h: Double, rot: Bool)?
                var bsc = Double.infinity
                for o in orientations where o.w <= usableW + 1e-9 && o.h <= usableH + 1e-9 {
                    let sc = scoreFor(choice, free[s][0], o.w, o.h)
                    if sc < bsc { bsc = sc; bo = o }
                }
                if let o = bo {
                    place(item, o, sheetIndex: s, rectIndex: 0, layouts: &layouts, free: &free, kerf: k)
                }
            }
        }
        // ترتيب القص: صفوف (Y) ثم X
        for i in 0..<layouts.count {
            var ps = layouts[i].placements
            ps.sort { ($0.y, $0.x) < ($1.y, $1.x) }
            for j in 0..<ps.count { ps[j].cutOrder = j + 1 }
            layouts[i].placements = ps
        }
        return CutResult(layouts: layouts, unplaced: unplaced)
    }

    private static func orientationsFor(_ p: CutPart, sheet: StockSheet) -> [(w: Double, h: Double, rot: Bool)] {
        var out: [(Double, Double, Bool)] = [(p.length, p.width, false)]
        var mayRotate = p.canRotate
        // العروق: إذا كان للوح اتجاه عروق والقطعة محددة الاتجاه، يمنع التدوير الذي يغيّره.
        if sheet.grain != .none && p.grain != .none { mayRotate = false }
        if mayRotate && abs(p.length - p.width) > 1e-9 { out.append((p.width, p.length, true)) }
        return out.map { (w: $0.0, h: $0.1, rot: $0.2) }
    }

    private static func scoreFor(_ c: Choice, _ r: Rect, _ w: Double, _ h: Double) -> Double {
        switch c {
        case .bestArea: return r.w * r.h - w * h
        case .bestShortSide: return min(r.w - w, r.h - h)
        case .bestLongSide: return max(r.w - w, r.h - h)
        }
    }

    private static func place(_ item: Item, _ o: (w: Double, h: Double, rot: Bool), sheetIndex s: Int, rectIndex ri: Int,
                              layouts: inout [SheetLayout], free: inout [[Rect]], kerf k: Double) {
        let r = free[s][ri]
        layouts[s].placements.append(PlacedPart(id: UUID(), partID: item.part.id, name: item.part.name,
                                                x: r.x, y: r.y, length: o.w, width: o.h,
                                                rotated: o.rot, cutOrder: 0))
        free[s].remove(at: ri)
        // تقسيم Guillotine: نقص على المحور الأقصر للبقية (SAS)، مع إضافة سماكة الشفرة
        let rightW = r.w - o.w - k
        let bottomH = r.h - o.h - k
        let splitHorizontal = (r.w - o.w) < (r.h - o.h) // تقسيم أفقي إذا كان الفائض العرضي أصغر
        var newRects: [Rect] = []
        if splitHorizontal {
            // الأسفل بعرض كامل، واليمين بارتفاع القطعة
            if rightW > 0 { newRects.append(Rect(x: r.x + o.w + k, y: r.y, w: rightW, h: o.h)) }
            if bottomH > 0 { newRects.append(Rect(x: r.x, y: r.y + o.h + k, w: r.w, h: bottomH)) }
        } else {
            if bottomH > 0 { newRects.append(Rect(x: r.x, y: r.y + o.h + k, w: o.w, h: bottomH)) }
            if rightW > 0 { newRects.append(Rect(x: r.x + o.w + k, y: r.y, w: rightW, h: r.h)) }
        }
        free[s].append(contentsOf: newRects)
    }

    /// فحص عدم التداخل مع مراعاة kerf (يستخدم في الاختبارات والتحقق اليدوي).
    public static func hasOverlap(_ layout: SheetLayout, kerf: Double = 0) -> Bool {
        let p = layout.placements
        for i in 0..<p.count {
            for j in (i + 1)..<p.count {
                let a = p[i], b = p[j]
                let sepX = a.x + a.length + kerf <= b.x + 1e-6 || b.x + b.length + kerf <= a.x + 1e-6
                let sepY = a.y + a.width + kerf <= b.y + 1e-6 || b.y + b.width + kerf <= a.y + 1e-6
                if !(sepX || sepY) { return true }
            }
        }
        return false
    }

    /// فحص أن القطعة داخل حدود اللوح وهوامشه.
    public static func isWithinBounds(_ layout: SheetLayout, margin: Double) -> Bool {
        layout.placements.allSatisfy {
            $0.x >= margin - 1e-6 && $0.y >= margin - 1e-6 &&
            $0.x + $0.length <= layout.sheet.length - margin + 1e-6 &&
            $0.y + $0.width <= layout.sheet.width - margin + 1e-6
        }
    }

    /// يتحقق من وضع يدوي: هل تتداخل قطعة مرشحة مع الموجود أو تخرج عن اللوح؟
    public static func canPlace(x: Double, y: Double, length: Double, width: Double,
                                in layout: SheetLayout, excluding id: UUID? = nil, settings: CutSettings) -> Bool {
        let m = settings.edgeMargin
        if x < m - 1e-6 || y < m - 1e-6 { return false }
        if x + length > layout.sheet.length - m + 1e-6 { return false }
        if y + width > layout.sheet.width - m + 1e-6 { return false }
        for b in layout.placements where b.id != id {
            let sepX = x + length + settings.kerf <= b.x + 1e-6 || b.x + b.length + settings.kerf <= x + 1e-6
            let sepY = y + width + settings.kerf <= b.y + 1e-6 || b.y + b.width + settings.kerf <= y + 1e-6
            if !(sepX || sepY) { return false }
        }
        return true
    }
}
