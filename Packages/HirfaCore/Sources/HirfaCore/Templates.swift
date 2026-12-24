import Foundation

/// قوالب جاهزة قابلة للتعديل بالكامل.
public enum CabinetTemplate: String, CaseIterable, Identifiable, Sendable {
    case wardrobe, kitchenBase, shoes, tv, storage, custom
    public var id: String { rawValue }

    public var arabicName: String {
        switch self {
        case .wardrobe: return "خزانة ملابس"
        case .kitchenBase: return "خزانة مطبخ"
        case .shoes: return "خزانة أحذية"
        case .tv: return "خزانة تلفاز"
        case .storage: return "خزانة تخزين"
        case .custom: return "حسب الطلب"
        }
    }

    public func make(name: String? = nil) -> Cabinet {
        /// لكل قسم: (رفوف، أدراج، أبواب)
        func build(_ h: Double, _ w: Double, _ d: Double, _ kind: CabinetKind, _ sections: [(Int, Int, Int)]) -> Cabinet {
            var c = Cabinet(name: name ?? arabicName, kind: kind, height: h, width: w, depth: d)
            try? c.setSections(count: sections.count, shelvesPerSection: 0)
            for (i, s) in sections.enumerated() where i < c.sections.count {
                c.setDrawers(section: i, count: s.1)
                c.sections[i].doors = s.2
                c.redistributeShelves(inSection: i, count: s.0)
            }
            return c
        }
        switch self {
        case .wardrobe: return build(2200, 1200, 600, .wardrobe, [(4, 0, 1), (2, 3, 1)])
        case .kitchenBase: return build(870, 800, 600, .kitchenBase, [(1, 0, 2)])
        case .shoes: return build(1200, 800, 350, .storage, [(5, 0, 2)])
        case .tv: return build(500, 1800, 400, .custom, [(0, 2, 0), (1, 0, 0), (0, 2, 0)])
        case .storage: return build(1800, 900, 450, .storage, [(4, 0, 2)])
        case .custom: return build(2000, 1000, 550, .custom, [(3, 0, 0)])
        }
    }
}
