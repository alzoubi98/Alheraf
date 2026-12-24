import Foundation

public enum CostCategory: String, Codable, CaseIterable, Sendable {
    case sheets, lumber, hinges, handles, slides, accessories, glass, paint, glue, labor, transport, extra

    public var arabicName: String {
        switch self {
        case .sheets: return "ألواح خشبية"
        case .lumber: return "أخشاب"
        case .hinges: return "مفصلات"
        case .handles: return "مقابض"
        case .slides: return "سحابات"
        case .accessories: return "إكسسوارات"
        case .glass: return "زجاج"
        case .paint: return "دهانات"
        case .glue: return "مواد لصق"
        case .labor: return "أجور عمال"
        case .transport: return "نقل"
        case .extra: return "مصاريف إضافية"
        }
    }

    public var isMaterial: Bool { [.sheets, .lumber, .glass, .paint, .glue].contains(self) }
    public var isAccessory: Bool { [.hinges, .handles, .slides, .accessories].contains(self) }
    public var isLabor: Bool { self == .labor }
}

/// بند تكلفة. السعر يُحفظ نسخة داخل البند وقت الإنشاء فلا يتأثر بتغيّر أسعار المكتبة لاحقاً.
public struct CostItem: Codable, Equatable, Sendable, Identifiable {
    public var id: UUID
    public var name: String
    public var category: CostCategory
    public var quantity: Double
    public var unitPrice: Double
    public init(id: UUID = UUID(), name: String, category: CostCategory, quantity: Double, unitPrice: Double) {
        self.id = id; self.name = name; self.category = category; self.quantity = quantity; self.unitPrice = unitPrice
    }
    public var total: Double { quantity * unitPrice }
}

public struct CostSummary: Equatable, Sendable {
    public var materials: Double
    public var accessories: Double
    public var labor: Double
    public var other: Double      // نقل + مصاريف إضافية
    public var subtotal: Double
    public var tax: Double
    public var totalCost: Double
    public var profit: Double
    public var sellingPrice: Double
    /// صافي الربح المتوقع = سعر البيع - إجمالي التكلفة (بما فيها الضريبة إن كانت على المشتريات).
    public var netProfit: Double
}

public enum CostCalculator {
    /// - profitPercent: نسبة الربح على التكلفة.
    /// - taxPercent: ضريبة اختيارية تُضاف على سعر البيع.
    public static func summarize(items: [CostItem], profitPercent: Double, taxPercent: Double = 0) -> CostSummary {
        func sum(_ pred: (CostCategory) -> Bool) -> Double { items.filter { pred($0.category) }.reduce(0) { $0 + $1.total } }
        let materials = sum { $0.isMaterial }
        let accessories = sum { $0.isAccessory }
        let labor = sum { $0.isLabor }
        let other = sum { $0 == .transport || $0 == .extra }
        let total = materials + accessories + labor + other
        let profit = total * profitPercent / 100
        let preTax = total + profit
        let tax = preTax * taxPercent / 100
        let selling = preTax + tax
        return CostSummary(materials: materials, accessories: accessories, labor: labor, other: other,
                           subtotal: total, tax: tax, totalCost: total, profit: profit,
                           sellingPrice: selling, netProfit: profit)
    }
}

extension CostCalculator {
    /// بنود تكلفة الألواح الجديدة (البقايا لا تكلفة لها) مجمعة حسب الخامة والسماكة والسعر.
    public static func sheetItems(_ layouts: [SheetLayout]) -> [CostItem] {
        var order: [String] = []
        var groups: [String: CostItem] = [:]
        for l in layouts where l.sheet.offcutID == nil {
            let name = "[تلقائي] ألواح \(l.sheet.label ?? "") \(NumberParser.format(l.sheet.thickness)) مم"
            let key = "\(name)|\(l.sheet.price)"
            if groups[key] == nil {
                order.append(key)
                groups[key] = CostItem(name: name, category: .sheets, quantity: 0, unitPrice: l.sheet.price)
            }
            groups[key]?.quantity += 1
        }
        return order.compactMap { groups[$0] }
    }
}
