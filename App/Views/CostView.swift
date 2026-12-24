import SwiftUI
import SwiftData
import HirfaCore

struct CostView: View {
    @Bindable var project: Project
    @Query(sort: \MaterialRecord.name) private var materials: [MaterialRecord]
    @State private var items: [CostItem] = []
    @State private var loaded = false
    @State private var tax = Prefs.taxPercent

    private var summary: CostSummary { CostCalculator.summarize(items: items, profitPercent: project.profitPercent, taxPercent: tax) }

    var body: some View {
        List {
            Section("البنود (الأسعار محفوظة داخل المشروع)") {
                ForEach($items) { $it in
                    VStack(alignment: .leading, spacing: 4) {
                        TextField("الاسم", text: $it.name).font(.headline)
                        Picker("الفئة", selection: $it.category) { ForEach(CostCategory.allCases, id: \.self) { Text($0.arabicName).tag($0) } }
                        NumberField(title: "الكمية", value: $it.quantity)
                        NumberField(title: "سعر الوحدة", value: $it.unitPrice, unit: project.currency)
                        Text("الإجمالي: \(money(it.total, project.currency))").font(.footnote).foregroundStyle(.secondary)
                    }
                }.onDelete { items.remove(atOffsets: $0) }
                Menu {
                    ForEach(CostCategory.allCases, id: \.self) { c in
                        Button(c.arabicName) { items.append(CostItem(name: c.arabicName, category: c, quantity: 1, unitPrice: 0)) }
                    }
                } label: { Label("إضافة بند", systemImage: "plus") }
                Button { importFromProject() } label: { Label("استيراد من التصميم والتقطيع", systemImage: "square.and.arrow.down") }
            }
            Section("الربح والضريبة") {
                NumberField(title: "نسبة الربح", value: $project.profitPercent, unit: "%")
                NumberField(title: "الضريبة (اختيارية)", value: $tax, unit: "%")
            }
            Section("الملخص") {
                row("تكلفة المواد", summary.materials)
                row("تكلفة الإكسسوارات", summary.accessories)
                row("تكلفة التصنيع (الأجور)", summary.labor)
                row("نقل ومصاريف إضافية", summary.other)
                row("إجمالي التكلفة", summary.totalCost, bold: true)
                row("الربح", summary.profit)
                if tax > 0 { row("الضريبة", summary.tax) }
                row("سعر البيع النهائي", summary.sellingPrice, bold: true)
                row("صافي الربح المتوقع", summary.netProfit)
            }
        }
        .navigationTitle("حساب التكاليف")
        .onAppear { if !loaded { items = project.costItems; loaded = true } }
        .onChange(of: items) { _, v in if loaded { project.costItems = v } }
        .scrollDismissesKeyboard(.interactively)
    }

    private func row(_ t: String, _ v: Double, bold: Bool = false) -> some View {
        HStack { Text(t); Spacer(); Text(money(v, project.currency)).monospacedDigit() }.fontWeight(bold ? .bold : .regular)
    }

    /// يضيف ألواح التقطيع والمفصلات من التصميم؛ يحل محل البنود المستوردة سابقاً (بدون تكرار).
    private func importFromProject() {
        items.removeAll { $0.name.hasPrefix("[تلقائي]") }
        let layouts = project.cutLayouts
        if let first = layouts.first {
            items.append(CostItem(name: "[تلقائي] ألواح \(NumberParser.format(first.sheet.thickness)) مم", category: .sheets,
                                  quantity: Double(layouts.count), unitPrice: first.sheet.price))
        }
        if let c = project.cabinet, c.hingeCount > 0 {
            items.append(CostItem(name: "[تلقائي] مفصلات", category: .hinges, quantity: Double(c.hingeCount), unitPrice: 0))
        }
        if let c = project.cabinet, c.drawerCount > 0 {
            items.append(CostItem(name: "[تلقائي] سكك أدراج (زوج)", category: .slides, quantity: Double(c.drawerCount), unitPrice: 0))
        }
        if let c = project.cabinet, c.handleCount > 0 {
            items.append(CostItem(name: "[تلقائي] مقابض", category: .handles, quantity: Double(c.handleCount), unitPrice: 0))
        }
        if let k = project.kitchen {
            let handles = KitchenGenerator.cabinets(k).reduce(0) { $0 + $1.handleCount }
            if handles > 0 { items.append(CostItem(name: "[تلقائي] مقابض المطبخ", category: .handles, quantity: Double(handles), unitPrice: 0)) }
            let slides = KitchenGenerator.cabinets(k).reduce(0) { $0 + $1.drawerCount }
            if slides > 0 { items.append(CostItem(name: "[تلقائي] سكك المطبخ (زوج)", category: .slides, quantity: Double(slides), unitPrice: 0)) }
            let hinges = KitchenGenerator.cabinets(k).reduce(0) { $0 + $1.hingeCount }
            if hinges > 0 { items.append(CostItem(name: "[تلقائي] مفصلات المطبخ", category: .hinges, quantity: Double(hinges), unitPrice: 0)) }
        }
    }
}
