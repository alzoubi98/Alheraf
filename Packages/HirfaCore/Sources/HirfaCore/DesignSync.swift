import Foundation

/// ربط التصميم بقائمة القص والمواد والتكلفة.
public enum DesignSync {

    /// قطع القص المشتقة من التصميم.
    public static func cutParts(cabinets: [Cabinet]) -> [CutPart] {
        var out: [CutPart] = []
        for (n, c) in cabinets.enumerated() {
            let prefix = cabinets.count > 1 ? "و\(n + 1) " : ""
            for p in c.parts() where p.quantity > 0 {
                var part = CutPart(name: prefix + p.name, length: max(p.length, p.width), width: min(p.length, p.width),
                                   quantity: p.quantity, thickness: p.thickness)
                part.fromDesign = true
                out.append(part)
            }
        }
        return out
    }

    private static let designWords = ["جانب", "سقف", "قاعدة", "قاطع", "رف", "ظهر", "باب", "واجهة", "حشوة", "جنب", "أمام", "قاع"]

    private static func looksDesigned(_ name: String) -> Bool {
        var words = name.split(separator: " ").map(String.init)
        if let f = words.first, f.hasPrefix("و"), Int(f.dropFirst()) != nil { words.removeFirst() }
        guard let first = words.first else { return false }
        return designWords.contains { first.hasPrefix($0) }
    }

    /// هل قائمة القص مرتبطة بالتصميم (استوردت منه سابقاً)؟
    public static func isLinked(_ parts: [CutPart]) -> Bool {
        parts.contains { $0.fromDesign == true || looksDesigned($0.name) }
    }

    /// يستبدل قطع التصميم ويبقي القطع المضافة يدوياً، ويحافظ على إعدادات التدوير والعروق لكل قطعة.
    public static func merge(old: [CutPart], design: [CutPart]) -> [CutPart] {
        // النسخ القديمة لا تعلّم قطع التصميم، فنتعرف عليها من الاسم
        let legacy = !old.contains { $0.fromDesign == true }
        var previous = old.filter { $0.fromDesign == true || (legacy && looksDesigned($0.name)) }
        let manual = old.filter { p in !previous.contains { $0.id == p.id } }
        let fresh = design.map { part -> CutPart in
            guard let i = previous.firstIndex(where: { $0.name == part.name }) else { return part }
            let o = previous.remove(at: i)
            var p = part
            p.id = o.id; p.canRotate = o.canRotate; p.grain = o.grain
            return p
        }
        return fresh + manual
    }

    /// هل يختلف ما سيُقص؟ (يتجاهل المعرّفات)
    public static func differs(_ a: [CutPart], _ b: [CutPart]) -> Bool {
        func key(_ p: CutPart) -> String { "\(p.name)|\(p.length)|\(p.width)|\(p.quantity)|\(p.thickness ?? 0)" }
        return a.map(key).sorted() != b.map(key).sorted()
    }

    /// يحدّث البنود التلقائية ويحافظ على الأسعار المدخلة والقيم الفعلية. البنود اليدوية لا تتغير.
    public static func mergeCosts(old: [CostItem], auto: [CostItem]) -> [CostItem] {
        var pool = old.filter { $0.name.hasPrefix("[تلقائي]") }
        let manual = old.filter { !$0.name.hasPrefix("[تلقائي]") }
        let updated = auto.map { item -> CostItem in
            guard let i = pool.firstIndex(where: { $0.name == item.name }) else { return item }
            let o = pool.remove(at: i)
            var n = item
            n.id = o.id
            if n.unitPrice == 0 { n.unitPrice = o.unitPrice }
            n.actualQuantity = o.actualQuantity; n.actualUnitPrice = o.actualUnitPrice
            return n
        }
        return manual + updated
    }

    /// بنود الإكسسوارات من التصميم (السعر يدخله المستخدم).
    public static func hardwareItems(cabinets: [Cabinet]) -> [CostItem] {
        var out: [CostItem] = []
        func add(_ name: String, _ category: CostCategory, _ quantity: Int) {
            if quantity > 0 { out.append(CostItem(name: "[تلقائي] \(name)", category: category, quantity: Double(quantity), unitPrice: 0)) }
        }
        add("مفصلات", .hinges, cabinets.reduce(0) { $0 + $1.hingeCount })
        add("سكك أدراج (زوج)", .slides, cabinets.reduce(0) { $0 + $1.drawerCount })
        add("مقابض", .handles, cabinets.reduce(0) { $0 + $1.handleCount })
        return out
    }
}

/// عدد الألواح المطلوبة من كل مقاس.
public struct SheetSizeLine: Equatable, Sendable, Identifiable {
    public var label: String
    public var length: Double
    public var width: Double
    public var thickness: Double
    public var unitPrice: Double
    public var fromOffcut: Bool
    public var count: Int
    public var total: Double { Double(count) * unitPrice }
    public var id: String { "\(label)|\(length)|\(width)|\(thickness)|\(unitPrice)|\(fromOffcut)" }

    public static func summarize(_ layouts: [SheetLayout]) -> [SheetSizeLine] {
        var out: [SheetSizeLine] = []
        for l in layouts {
            let s = l.sheet
            let line = SheetSizeLine(label: s.label ?? "لوح", length: s.length, width: s.width, thickness: s.thickness,
                                     unitPrice: s.price, fromOffcut: s.offcutID != nil, count: 1)
            if let i = out.firstIndex(where: { $0.id == line.id }) { out[i].count += 1 } else { out.append(line) }
        }
        return out
    }
}
