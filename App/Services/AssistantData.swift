import Foundation
import SwiftData
import HirfaCore

/// المشروع المفتوح حالياً ليفهم المساعد «هذا المشروع».
@MainActor
enum AssistantFocus {
    static var project: String?
}

/// ملخص نصي لكل أقسام التطبيق. لا تُرسل أسماء العملاء ولا أرقام الموردين.
@MainActor
enum AssistantData {
    static let maxDetailed = 8
    static let maxCharacters = 40_000

    static func snapshot(_ ctx: ModelContext, question: String) -> String {
        func all<T: PersistentModel>(_ d: FetchDescriptor<T>) -> [T] { (try? ctx.fetch(d)) ?? [] }
        let projects = all(FetchDescriptor<Project>(sortBy: [SortDescriptor(\.updatedAt, order: .reverse)]))
        var out: [String] = []
        out.append("الإعدادات: الوحدة \(Units.short(Units.current))، شفرة المنشار \(Units.text(Prefs.kerf))، هامش اللوح \(Units.text(Prefs.margin))، العملة \(Prefs.currency)")
        if let f = AssistantFocus.project { out.append("المشروع المفتوح حالياً: \(f)") }

        out.append("\n## المشاريع (\(projects.count))")
        for p in projects.prefix(60) {
            out.append("- \(p.name): \(p.kind.arabicName)، \(p.status.arabicName)\(p.isArchived ? "، مؤرشف" : "")، تكلفة \(money(p.summary.totalCost, p.currency))، سعر البيع \(money(p.summary.sellingPrice, p.currency))\(p.daysLeft.map { "، باقي \($0) يوم" } ?? "")")
        }

        // المشروع المذكور في السؤال أو المفتوح أولاً ثم الأحدث
        let wanted = projects.filter { $0.name == AssistantFocus.project || question.localizedCaseInsensitiveContains($0.name) }
        var detailed = wanted
        for p in projects where !p.isArchived && !detailed.contains(where: { $0 === p }) { detailed.append(p) }
        for p in detailed.prefix(maxDetailed) { out.append(detail(p)) }

        var head = out.joined(separator: "\n")
        var rest: [String] = []
        let items = all(FetchDescriptor<InventoryItem>())
        rest.append("\n## المخزون (\(items.count))")
        rest += items.prefix(80).map { "- \($0.name) \($0.type): \(NumberParser.format($0.quantity)) \($0.unitName)، سعر \(money($0.unitPrice, Prefs.currency))\($0.quantity <= $0.lowThreshold ? " (منخفض)" : "")" }
        rest.append("\n## الخامات")
        rest += all(FetchDescriptor<MaterialRecord>()).prefix(40).map { "- \($0.name): سماكة \(Units.text($0.thickness))، سعر \(money($0.price, Prefs.currency))" }
        let offcuts = all(FetchDescriptor<OffcutRecord>())
        rest.append("\n## البقايا المحفوظة (\(offcuts.count))")
        rest += offcuts.prefix(30).map { "- \($0.materialName) \(Units.num($0.length))×\(Units.num($0.width))×\(Units.num($0.thickness))" }
        let buys = all(FetchDescriptor<PurchaseRecord>(sortBy: [SortDescriptor(\.date, order: .reverse)]))
        rest.append("\n## آخر المشتريات")
        rest += buys.prefix(20).map { "- \($0.itemName) من \($0.supplierName): \(NumberParser.format($0.quantity)) × \(money($0.unitPrice, $0.currency))" }
        rest.append("\n## الموردون: " + all(FetchDescriptor<Supplier>()).map(\.name).joined(separator: "، "))
        rest.append("\n## آخر حركات المخزون")
        rest += all(FetchDescriptor<StockMovement>(sortBy: [SortDescriptor(\.date, order: .reverse)])).prefix(15)
            .map { "- \($0.itemName): \(NumberParser.format($0.delta)) (\($0.reason))" }

        // الأقسام العامة أقصر فنحجز لها مكانها
        let tail = String(rest.joined(separator: "\n").prefix(maxCharacters / 3))
        head = String(head.prefix(maxCharacters - tail.count))
        return head + "\n" + tail
    }

    private static func detail(_ p: Project) -> String {
        var out = ["\n### تفاصيل: \(p.name) (الأطوال بوحدة \(Units.short(Units.current)))"]
        if !p.details.isEmpty { out.append("الوصف: \(p.details)") }
        if !p.notes.isEmpty { out.append("ملاحظات: \(p.notes)") }
        if p.kind == .kitchen, let k = p.kitchen {
            out.append("مطبخ: جدار1 \(Units.num(k.room.wall1Length))، جدار2 \(Units.num(k.room.wall2Length))، الوحدات: " +
                       k.units.map { "\($0.name) \(Units.num($0.width))×\(Units.num($0.height))×\(Units.num($0.depth))" }.joined(separator: "؛ "))
        } else if let c = p.cabinet {
            out.append("خزانة: ارتفاع \(Units.num(c.height))، عرض \(Units.num(c.width))، عمق \(Units.num(c.depth))، سماكة \(Units.num(c.thickness))، خامة \(c.materialName)، أقسام \(c.sections.count)، أبواب \(c.doorCount)، أدراج \(c.drawerCount)، مفصلات \(c.hingeCount)")
            let warnings = c.validate()
            if !warnings.isEmpty { out.append("تحذيرات التصميم: " + warnings.joined(separator: "؛ ")) }
        }
        let parts = p.cutParts
        if !parts.isEmpty {
            out.append("قطع القص: " + parts.prefix(60).map { "\($0.quantity)× \($0.name) \(Units.num($0.length))×\(Units.num($0.width))×\(Units.num($0.thickness ?? 0))" }.joined(separator: "؛ "))
        }
        let layouts = p.cutLayouts
        if !layouts.isEmpty {
            let used = layouts.reduce(0) { $0 + $1.usedArea }, total = layouts.reduce(0) { $0 + $1.totalArea }
            out.append("الألواح: " + SheetSizeLine.summarize(layouts).map { "\($0.count)× \($0.label) \(Units.num($0.length))×\(Units.num($0.width))×\(Units.num($0.thickness)) بسعر \(money($0.unitPrice, p.currency))" }.joined(separator: "؛ ") +
                       "، الهدر \(NumberParser.format(WoodworkMath.wastePercent(usedArea: used, totalArea: total), maxFractionDigits: 1))%")
        }
        let costs = p.costItems
        if !costs.isEmpty {
            out.append("التكاليف: " + costs.map { "\($0.name) \(NumberParser.format($0.quantity))×\(NumberParser.format($0.unitPrice))" }.joined(separator: "؛ ") + "، الربح \(NumberParser.format(p.profitPercent))%")
        }
        if !p.requirements.isEmpty {
            out.append("المواد المطلوبة: " + p.requirements.map { "\($0.name): \(NumberParser.format($0.needed))" }.joined(separator: "؛ "))
        }
        if !p.drawing.isEmpty { out.append("الرسم الهندسي: \(p.drawing.count) عنصر") }
        for calc in p.savedCalcs.suffix(3) { out.append("حسابة محفوظة «\(calc.title)»: " + calc.lines.joined(separator: "؛ ")) }
        return out.joined(separator: "\n")
    }
}
