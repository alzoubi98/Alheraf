import SwiftUI
import SwiftData
import HirfaCore

struct CostView: View {
    @Environment(\.modelContext) private var ctx
    @Bindable var project: Project
    @Query(sort: \MaterialRecord.name) private var materials: [MaterialRecord]
    @State private var items: [CostItem] = []
    @State private var loaded = false
    @State private var tax = Prefs.taxPercent

    private var summary: CostSummary { CostCalculator.summarize(items: items, profitPercent: project.profitPercent, taxPercent: tax) }

    var body: some View {
        List {
            Section {
                Readout(title: "سعر البيع النهائي", value: money(summary.sellingPrice, project.currency),
                        stats: [("إجمالي التكلفة", money(summary.totalCost, project.currency)), ("صافي الربح المتوقع", money(summary.netProfit, project.currency))]) {
                    ProportionBar(parts: [("المواد", summary.materials), ("الإكسسوارات", summary.accessories), ("الأجور", summary.labor), ("أخرى", summary.other)])
                }
                .bareRow()
            }
            Section("البنود (الأسعار محفوظة داخل المشروع)") {
                ForEach($items) { $it in
                    VStack(alignment: .leading, spacing: 4) {
                        TextField("الاسم", text: $it.name).font(.headline)
                        Picker("الفئة", selection: $it.category) { ForEach(CostCategory.allCases, id: \.self) { Text($0.arabicName).tag($0) } }
                        NumberField(title: "الكمية", value: $it.quantity)
                        NumberField(title: "سعر الوحدة", value: $it.unitPrice, unit: project.currency)
                        Text("الإجمالي: \(money(it.total, project.currency))").font(.footnote).foregroundStyle(.secondary)
                        if it.hasActual {
                            NumberField(title: "الكمية الفعلية", value: Binding(
                                get: { it.actualQuantity ?? it.quantity }, set: { $it.wrappedValue.actualQuantity = $0 }))
                            NumberField(title: "السعر الفعلي", value: Binding(
                                get: { it.actualUnitPrice ?? it.unitPrice }, set: { $it.wrappedValue.actualUnitPrice = $0 }), unit: project.currency)
                            Button("حذف القيم الفعلية", role: .destructive) {
                                $it.wrappedValue.actualQuantity = nil; $it.wrappedValue.actualUnitPrice = nil
                            }.font(.footnote).buttonStyle(.borderless)
                        } else {
                            Button("تسجيل التكلفة الفعلية") {
                                $it.wrappedValue.actualQuantity = it.quantity; $it.wrappedValue.actualUnitPrice = it.unitPrice
                            }.font(.footnote).buttonStyle(.borderless)
                        }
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
            if actual.recorded > 0 {
                Section("الفعلي مقابل المتوقع") {
                    row("فرق التكلفة (+ زيادة)", actual.difference)
                    row("التكلفة حسب الفعلي", actual.cost, bold: true)
                    row("الربح حسب الفعلي", actual.profit, bold: true)
                    if actual.unrecorded > 0 {
                        Text("\(actual.unrecorded) بند دون قيم فعلية، حُسب بالمتوقع").font(.footnote).foregroundStyle(.secondary)
                    }
                }
            }
            Section("عملة ثانية (سعر صرف يدوي)") {
                Picker("العملة الثانية", selection: $project.secondCurrency) {
                    Text("بدون").tag("")
                    ForEach(["USD", "EUR", "SAR", "AED", "TRY", "SYP", "JOD", "EGP"].filter { $0 != project.currency }, id: \.self) { Text($0).tag($0) }
                }
                if !project.secondCurrency.isEmpty {
                    NumberField(title: "1 \(project.currency) =", value: $project.exchangeRate, unit: project.secondCurrency, maxFraction: 6)
                    if project.exchangeRate > 0 {
                        converted("إجمالي التكلفة", summary.totalCost)
                        converted("سعر البيع النهائي", summary.sellingPrice)
                    }
                }
            }
        }
        .hirfaScreen()
        .navigationTitle("حساب التكاليف")
        .disabled(!loaded)
        .overlay { if !loaded { ProgressView("جارٍ تحديث التكاليف…") } }
        .task {
            if !loaded {
                await ProjectSync.refresh(project, ctx)
                if Task.isCancelled { return }
                items = project.costItems; loaded = true
            }
        }
        .onChange(of: items) { _, v in if loaded { project.costItems = v } }
        .scrollDismissesKeyboard(.interactively)
    }

    private var actual: ActualSummary { CostCalculator.actuals(items: items, summary: summary) }

    private func converted(_ t: String, _ v: Double) -> some View {
        HStack { Text(t); Spacer(); Text(money(v * project.exchangeRate, project.secondCurrency)).monospacedDigit() }
    }

    private func row(_ t: String, _ v: Double, bold: Bool = false) -> some View {
        HStack { Text(t); Spacer(); Text(money(v, project.currency)).monospacedDigit() }.fontWeight(bold ? .bold : .regular)
    }

    /// يضيف ألواح التقطيع والمفصلات من التصميم؛ يحل محل البنود المستوردة سابقاً (بدون تكرار).
    private func importFromProject() {
        let previous = items
        defer { items = CostCalculator.keepingActuals(items, from: previous) }
        items.removeAll { $0.name.hasPrefix("[تلقائي]") }
        items.append(contentsOf: CostCalculator.sheetItems(project.cutLayouts))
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
