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
    /// اسم الخامة، ومعرّف البقية إن كان اللوح من البقايا المحفوظة.
    public var label: String?
    public var offcutID: UUID?

    public init(length: Double, width: Double, thickness: Double = 18, quantity: Int = 0, price: Double = 0,
                grain: GrainDirection = .none, label: String? = nil, offcutID: UUID? = nil) {
        self.length = length; self.width = width; self.thickness = thickness
        self.quantity = quantity; self.price = price; self.grain = grain
        self.label = label; self.offcutID = offcutID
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
    /// سماكة القطعة؛ nil = تقبل أي لوح.
    public var thickness: Double?
    /// true إن كانت القطعة مشتقة من التصميم فتتحدث معه تلقائياً.
    public var fromDesign: Bool?

    public init(id: UUID = UUID(), name: String, length: Double, width: Double, quantity: Int = 1, canRotate: Bool = true,
                grain: GrainDirection = .none, thickness: Double? = nil) {
        self.id = id; self.name = name; self.length = length; self.width = width
        self.quantity = quantity; self.canRotate = canRotate; self.grain = grain; self.thickness = thickness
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
    public var newSheetsUsed: Int { layouts.filter { $0.sheet.offcutID == nil }.count }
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
    private enum Split: CaseIterable { case shortAxis, longAxis, horizontal, vertical }

    /// مولد أرقام ثابت البذرة حتى تتكرر النتيجة نفسها لنفس المدخلات.
    private struct Seeded: RandomNumberGenerator {
        var state: UInt64 = 0x9E3779B97F4A7C15
        mutating func next() -> UInt64 {
            state &+= 0x9E3779B97F4A7C15
            var z = state
            z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
            z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
            return z ^ (z >> 31)
        }
    }

    /// يجرب عدة ترتيبات وطرق اختيار ويرجع أقل عدد ألواح ثم أقل هدر.
    public static func optimize(parts: [CutPart], sheet: StockSheet, settings: CutSettings) -> CutResult {
        optimize(parts: parts, stocks: [sheet], settings: settings)
    }

    /// توزيع على عدة ألواح أصلية (سماكات ومقاسات مختلفة). تُستهلك البقايا أولاً.
    /// الأفضلية: أقل قطع غير موضوعة، ثم أقل تكلفة، ثم أقل ألواح جديدة، ثم أقل هدر.
    public static func optimize(parts: [CutPart], stocks: [StockSheet], settings: CutSettings) -> CutResult {
        var items: [Item] = []
        for p in parts where p.quantity > 0 && p.length > 0 && p.width > 0 {
            for i in 0..<p.quantity { items.append(Item(part: p, copy: i)) }
        }
        var best: CutResult?
        let fills = stocks.count > 1 ? [true, false] : [true]
        func attempt(_ order: [Item], _ choice: Choice, _ split: Split, _ largeFirst: Bool) {
            let r = pack(items: order, stocks: stocks, settings: settings, choice: choice, split: split, largeFirst: largeFirst)
            if best == nil || isBetter(r, than: best!) { best = r }
        }
        // عند إلغاء المهمة نتوقف بعد أول محاولة؛ النتيجة الملغاة لا تُستخدم
        for key in SortKey.allCases {
            if best != nil && Task.isCancelled { break }
            let order = sorted(items, by: key)
            for choice in Choice.allCases {
                for split in Split.allCases {
                    for largeFirst in fills { attempt(order, choice, split, largeFirst) }
                }
            }
        }
        // محاولات عشوائية إضافية حول الترتيب حسب المساحة
        var rng = Seeded()
        let restarts = min(500, 16_000 / max(1, items.count))
        for _ in 0..<restarts {
            if Task.isCancelled { break }
            let order = items.map { ($0, $0.part.length * $0.part.width * Double.random(in: 0.5...1.5, using: &rng)) }
                .sorted { $0.1 > $1.1 }.map(\.0)
            attempt(order, Choice.allCases.randomElement(using: &rng)!, Split.allCases.randomElement(using: &rng)!,
                    fills.randomElement(using: &rng)!)
        }
        return best ?? CutResult(layouts: [], unplaced: [])
    }

    private static func isBetter(_ a: CutResult, than b: CutResult) -> Bool {
        if a.unplaced.count != b.unplaced.count { return a.unplaced.count < b.unplaced.count }
        if abs(a.totalCost - b.totalCost) > 1e-6 { return a.totalCost < b.totalCost }
        if a.newSheetsUsed != b.newSheetsUsed { return a.newSheetsUsed < b.newSheetsUsed }
        if abs(a.wastePercent - b.wastePercent) > 1e-9 { return a.wastePercent < b.wastePercent }
        // عند التساوي: نفضّل تجميع القطع لتبقى بقية كبيرة صالحة للاستعمال
        func packed(_ r: CutResult) -> Double { r.layouts.reduce(0) { $0 + $1.usedArea * $1.usedArea } }
        return packed(a) > packed(b) * (1 + 1e-9)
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

    private static func pack(items: [Item], stocks: [StockSheet], settings: CutSettings, choice: Choice, split: Split, largeFirst: Bool) -> CutResult {
        let k = settings.kerf, m = settings.edgeMargin
        var layouts: [SheetLayout] = []
        var free: [[Rect]] = []          // مستطيلات حرة لكل لوح
        var used = [Int](repeating: 0, count: stocks.count)
        var unplaced: [CutPart] = []

        func accepts(_ sheet: StockSheet, _ part: CutPart) -> Bool {
            guard let t = part.thickness else { return true }
            return abs(sheet.thickness - t) < 0.1
        }

        for item in items {
            var bestSheet = -1, bestRect = -1, bestScore = Double.infinity
            var bestO: (w: Double, h: Double, rot: Bool)?
            for s in 0..<layouts.count where accepts(layouts[s].sheet, item.part) {
                let orientations = orientationsFor(item.part, sheet: layouts[s].sheet)
                for (ri, r) in free[s].enumerated() {
                    for o in orientations where o.w <= r.w + 1e-9 && o.h <= r.h + 1e-9 {
                        let score = scoreFor(choice, r, o.w, o.h)
                        if score < bestScore { bestScore = score; bestSheet = s; bestRect = ri; bestO = o }
                    }
                }
            }
            if let o = bestO, bestSheet >= 0 {
                place(item, o, sheetIndex: bestSheet, rectIndex: bestRect, layouts: &layouts, free: &free, kerf: k, split: split)
                continue
            }
            // لوح جديد: البقايا الأصغر أولاً ثم الألواح الكاملة
            let candidates = stocks.indices.filter { i in
                let st = stocks[i]
                guard accepts(st, item.part), st.quantity == 0 || used[i] < st.quantity else { return false }
                return orientationsFor(item.part, sheet: st).contains {
                    $0.w <= st.length - 2 * m + 1e-9 && $0.h <= st.width - 2 * m + 1e-9
                }
            }.sorted { a, b in
                let x = stocks[a], y = stocks[b]
                if (x.offcutID != nil) != (y.offcutID != nil) { return x.offcutID != nil }
                let ax = x.length * x.width, ay = y.length * y.width
                if x.offcutID != nil || !largeFirst { return ax < ay }
                return ax > ay
            }
            guard let i = candidates.first else { unplaced.append(item.part); continue }
            let sheet = stocks[i]
            used[i] += 1
            layouts.append(SheetLayout(id: layouts.count + 1, sheet: sheet, placements: []))
            let start = Rect(x: m, y: m, w: sheet.length - 2 * m, h: sheet.width - 2 * m)
            free.append([start])
            var bo: (w: Double, h: Double, rot: Bool)?
            var bsc = Double.infinity
            for o in orientationsFor(item.part, sheet: sheet) where o.w <= start.w + 1e-9 && o.h <= start.h + 1e-9 {
                let sc = scoreFor(choice, start, o.w, o.h)
                if sc < bsc { bsc = sc; bo = o }
            }
            if let o = bo {
                place(item, o, sheetIndex: layouts.count - 1, rectIndex: 0, layouts: &layouts, free: &free, kerf: k, split: split)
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

    /// اتجاهات القطعة المسموحة على اللوح. عند وجود عروق للطرفين يتحدد اتجاه واحد يطابقها.
    public static func orientationsFor(_ p: CutPart, sheet: StockSheet) -> [(w: Double, h: Double, rot: Bool)] {
        if sheet.grain != .none && p.grain != .none {
            return sheet.grain == p.grain ? [(w: p.length, h: p.width, rot: false)] : [(w: p.width, h: p.length, rot: true)]
        }
        var out: [(w: Double, h: Double, rot: Bool)] = [(w: p.length, h: p.width, rot: false)]
        if p.canRotate && abs(p.length - p.width) > 1e-9 { out.append((w: p.width, h: p.length, rot: true)) }
        return out
    }

    // MARK: البقايا
    public struct Offcut: Equatable, Sendable {
        public var x, y, length, width: Double
    }

    /// المستطيلات المتبقية غير المتداخلة (الأكبر أولاً) بعد خصم القطع وسماكة الشفرة.
    public static func offcuts(of layout: SheetLayout, settings: CutSettings, minSide: Double = 150) -> [Offcut] {
        let k = settings.kerf, m = settings.edgeMargin
        var free = [Offcut(x: m, y: m, length: layout.sheet.length - 2 * m, width: layout.sheet.width - 2 * m)]

        /// يطرح مستطيلاً (موسعاً بالشفرة) من كل المساحات الحرة.
        func subtract(x: Double, y: Double, length: Double, width: Double) {
            let x0 = x - k, y0 = y - k, x1 = x + length + k, y1 = y + width + k
            var next: [Offcut] = []
            for f in free {
                let fx1 = f.x + f.length, fy1 = f.y + f.width
                if x0 >= fx1 || x1 <= f.x || y0 >= fy1 || y1 <= f.y { next.append(f); continue }
                if x0 > f.x { next.append(Offcut(x: f.x, y: f.y, length: x0 - f.x, width: f.width)) }
                if x1 < fx1 { next.append(Offcut(x: x1, y: f.y, length: fx1 - x1, width: f.width)) }
                if y0 > f.y { next.append(Offcut(x: f.x, y: f.y, length: f.length, width: y0 - f.y)) }
                if y1 < fy1 { next.append(Offcut(x: f.x, y: y1, length: f.length, width: fy1 - y1)) }
            }
            free = next.filter { $0.length >= minSide && $0.width >= minSide }
        }

        for p in layout.placements { subtract(x: p.x, y: p.y, length: p.length, width: p.width) }
        var out: [Offcut] = []
        while let biggest = free.max(by: { $0.length * $0.width < $1.length * $1.width }) {
            out.append(biggest)
            subtract(x: biggest.x, y: biggest.y, length: biggest.length, width: biggest.width)
        }
        return out
    }

    private static func scoreFor(_ c: Choice, _ r: Rect, _ w: Double, _ h: Double) -> Double {
        switch c {
        case .bestArea: return r.w * r.h - w * h
        case .bestShortSide: return min(r.w - w, r.h - h)
        case .bestLongSide: return max(r.w - w, r.h - h)
        }
    }

    private static func place(_ item: Item, _ o: (w: Double, h: Double, rot: Bool), sheetIndex s: Int, rectIndex ri: Int,
                              layouts: inout [SheetLayout], free: inout [[Rect]], kerf k: Double, split: Split) {
        let r = free[s][ri]
        layouts[s].placements.append(PlacedPart(id: UUID(), partID: item.part.id, name: item.part.name,
                                                x: r.x, y: r.y, length: o.w, width: o.h,
                                                rotated: o.rot, cutOrder: 0))
        free[s].remove(at: ri)
        // تقسيم Guillotine: نقص على المحور الأقصر للبقية (SAS)، مع إضافة سماكة الشفرة
        let rightW = r.w - o.w - k
        let bottomH = r.h - o.h - k
        let splitHorizontal: Bool
        switch split {
        case .shortAxis: splitHorizontal = (r.w - o.w) < (r.h - o.h)
        case .longAxis: splitHorizontal = (r.w - o.w) >= (r.h - o.h)
        case .horizontal: splitHorizontal = true
        case .vertical: splitHorizontal = false
        }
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

    // MARK: التعديل اليدوي
    private static func edges(length: Double, width: Double, in layout: SheetLayout, excluding id: UUID?,
                              settings: CutSettings) -> (xs: [Double], ys: [Double]) {
        let m = settings.edgeMargin, k = settings.kerf
        var xs = [m, layout.sheet.length - m - length], ys = [m, layout.sheet.width - m - width]
        for b in layout.placements where b.id != id {
            xs += [b.x + b.length + k, b.x - k - length, b.x, b.x + b.length - length]
            ys += [b.y + b.width + k, b.y - k - width, b.y, b.y + b.width - width]
        }
        return (xs, ys)
    }

    /// يلتقط أقرب موضع صالح لنقطة الإفلات، مع الانجذاب لحواف اللوح والقطع المجاورة.
    public static func snapped(x: Double, y: Double, length: Double, width: Double, in layout: SheetLayout,
                               excluding id: UUID?, settings: CutSettings, tolerance: Double) -> (x: Double, y: Double)? {
        let e = edges(length: length, width: width, in: layout, excluding: id, settings: settings)
        func search(_ limit: Double) -> (x: Double, y: Double)? {
            var best: (x: Double, y: Double)?
            var bestScore = Double.infinity
            for cx in e.xs + [x] where abs(cx - x) <= limit {
                for cy in e.ys + [y] where abs(cy - y) <= limit {
                    // الموضع الحر (دون التقاط) له كلفة حتى تنجذب القطعة للحواف
                    let score = (cx == x ? tolerance * 0.9 : abs(cx - x)) + (cy == y ? tolerance * 0.9 : abs(cy - y))
                    if score < bestScore && canPlace(x: cx, y: cy, length: length, width: width, in: layout, excluding: id, settings: settings) {
                        best = (cx, cy); bestScore = score
                    }
                }
            }
            return best
        }
        return search(tolerance) ?? search(tolerance * 4)
    }

    /// أول موضع فارغ (من الأعلى ثم اليسار).
    public static func freeSpot(length: Double, width: Double, in layout: SheetLayout, settings: CutSettings) -> (x: Double, y: Double)? {
        let e = edges(length: length, width: width, in: layout, excluding: nil, settings: settings)
        for y in e.ys.sorted() {
            for x in e.xs.sorted() where canPlace(x: x, y: y, length: length, width: width, in: layout, settings: settings) {
                return (x, y)
            }
        }
        return nil
    }

    /// ينقل قطعة بين لوحين. newSheet يُستخدم عندما يكون target == عدد الألواح. nil إن لم تتسع.
    public static func move(placement id: UUID, from source: Int, to target: Int, in layouts: [SheetLayout],
                            part: CutPart?, settings: CutSettings, newSheet: StockSheet? = nil) -> [SheetLayout]? {
        var out = layouts
        if target == out.count, let st = newSheet { out.append(SheetLayout(id: out.count + 1, sheet: st, placements: [])) }
        guard source != target, out.indices.contains(source), out.indices.contains(target),
              let i = out[source].placements.firstIndex(where: { $0.id == id }),
              abs(out[source].sheet.thickness - out[target].sheet.thickness) < 0.1 else { return nil }
        var placed = out[source].placements[i]
        var sizes: [(w: Double, h: Double, rot: Bool)] = [(w: placed.length, h: placed.width, rot: placed.rotated)]
        if let p = part {
            let allowed = orientationsFor(p, sheet: out[target].sheet)
            sizes = allowed.filter { $0.rot == placed.rotated } + allowed.filter { $0.rot != placed.rotated }
        }
        for o in sizes {
            guard let spot = freeSpot(length: o.w, width: o.h, in: out[target], settings: settings) else { continue }
            placed.x = spot.x; placed.y = spot.y; placed.length = o.w; placed.width = o.h; placed.rotated = o.rot
            out[source].placements.remove(at: i)
            out[target].placements.append(placed)
            out.removeAll { $0.placements.isEmpty }
            for n in out.indices {
                out[n].id = n + 1
                out[n].placements.sort { ($0.y, $0.x) < ($1.y, $1.x) }
                for j in out[n].placements.indices { out[n].placements[j].cutOrder = j + 1 }
            }
            return out
        }
        return nil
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
