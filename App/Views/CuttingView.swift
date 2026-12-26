import SwiftUI
import SwiftData
import HirfaCore

struct CuttingView: View {
    @Environment(\.modelContext) private var ctx
    @Bindable var project: Project
    @Query(sort: \MaterialRecord.name) private var materials: [MaterialRecord]
    @Query(sort: \OffcutRecord.createdAt) private var offcuts: [OffcutRecord]

    @State private var stocks: [StockSheet] = []
    @State private var settings = CutSettings(kerf: Prefs.kerf, edgeMargin: Prefs.margin)
    @State private var parts: [CutPart] = []
    @State private var layouts: [SheetLayout] = []
    @State private var unplaced: [CutPart] = []
    @State private var showEditor = false
    @State private var edited = false
    @State private var stale = false
    @State private var useOffcuts = true
    @State private var loaded = false
    @State private var note: String?
    @State private var confirmCommit = false
    @State private var confirmRedo = false
    @State private var computing = false
    @State private var computeTask: Task<Void, Never>?

    private var result: CutResult { CutResult(layouts: layouts, unplaced: unplaced) }
    private var mainMaterial: String { project.cabinet?.materialName ?? "MDF" }

    var body: some View {
        List {
            UnreadableDataWarning(project: project)
            stocksSection
            Section("إعدادات القص") {
                NumberField(title: "سماكة الشفرة (Kerf)", value: $settings.kerf, unit: "mm")
                NumberField(title: "هامش الحواف", value: $settings.edgeMargin, unit: "mm")
                Toggle("استخدام البقايا المحفوظة (\(offcuts.count))", isOn: $useOffcuts)
            }
            partsSection
            actionsSection
            if !layouts.isEmpty || !unplaced.isEmpty { resultsSection }
        }
        .navigationTitle("تقطيع الألواح")
        .onAppear(perform: load)
        .onChange(of: parts) { old, new in if loaded && old != new { project.cutParts = new; inputsChanged() } }
        .onChange(of: stocks) { old, new in if loaded && old != new { project.cutStocks = new; inputsChanged() } }
        .onChange(of: settings) { _, _ in inputsChanged() }
        .onChange(of: useOffcuts) { _, _ in inputsChanged() }
        .scrollDismissesKeyboard(.interactively)
        .confirmationDialog("سيتم حذف البقايا المستعملة وحفظ البقايا الجديدة. نفّذ بعد القص الفعلي.", isPresented: $confirmCommit, titleVisibility: .visible) {
            Button("تأكيد القص") { commit() }
            Button("إلغاء", role: .cancel) {}
        }
        .confirmationDialog("هذا القص معتمد وبقاياه محفوظة. إعادة التوزيع تعني قصاً جديداً، واعتماده يضيف بقايا جديدة.", isPresented: $confirmRedo, titleVisibility: .visible) {
            Button("توزيع لقص جديد") { runAuto() }
            Button("إلغاء", role: .cancel) {}
        }
        .fullScreenCover(isPresented: $showEditor) {
            SheetEditorView(layouts: $layouts, settings: settings, parts: parts) {
                edited = true
                let old = project.cutLayouts
                persist(); updateRequirements(replacing: old, with: layouts, stocks: stocks)
            }
        }
    }

    // MARK: الأقسام
    private var stocksSection: some View {
        Section("الألواح الأصلية") {
            ForEach(stocks.indices, id: \.self) { i in
                StockRow(stock: Binding(get: { stocks[safe: i] ?? StockSheet(length: 2440, width: 1220) },
                                        set: { if stocks.indices.contains(i) { stocks[i] = $0 } }),
                         currency: project.currency)
            }
            .onDelete { stocks.remove(atOffsets: $0) }
            Menu {
                ForEach(materials) { m in
                    Button("\(m.name) — \(Units.text(m.thickness))") {
                        stocks.append(StockSheet(length: 2440, width: 1220, thickness: m.thickness, price: m.price, grain: m.grain, label: m.name))
                    }
                }
            } label: { Label("إضافة لوح", systemImage: "plus") }
        }
    }

    private var partsSection: some View {
        Section {
            ForEach($parts) { $p in PartRow(part: $p) }
                .onDelete { parts.remove(atOffsets: $0) }
            Button { parts.append(CutPart(name: "قطعة \(parts.count + 1)", length: 600, width: 400, thickness: stocks.first?.thickness)) } label: { Label("إضافة قطعة", systemImage: "plus") }
            if project.cabinet != nil || project.kitchen != nil {
                Button { importFromDesign() } label: { Label("استيراد قطع التصميم", systemImage: "square.and.arrow.down") }
            }
        } header: { Text("القطع المطلوبة") }
    }

    private var actionsSection: some View {
        Section {
            Button { if project.cutCommitted { confirmRedo = true } else { runAuto() } } label: { Label("توزيع تلقائي", systemImage: "wand.and.stars") }.disabled(parts.isEmpty || stocks.isEmpty || computing)
            Button { showEditor = true } label: { Label("تعديل يدوي: تحريك ونقل بين الألواح", systemImage: "hand.draw") }
                .disabled(layouts.isEmpty || project.cutCommitted || computing)
            if computing { HStack { ProgressView(); Text("جارٍ حساب التوزيع…").font(.footnote) } }
            if stale {
                Label("تغيرت المدخلات بعد تعديلك اليدوي، أعد التوزيع التلقائي.", systemImage: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange).font(.footnote)
            }
            if let note { Text(note).font(.footnote).foregroundStyle(.secondary) }
        }
    }

    private var resultsSection: some View {
        Group {
            Section("النتائج") {
                stat("الألواح الجديدة", "\(result.newSheetsUsed)")
                stat("من البقايا", "\(result.sheetsUsed - result.newSheetsUsed)")
                stat("المساحة المستغلة", areaText(result.usedArea))
                stat("المساحة المتبقية", areaText(result.totalArea - result.usedArea))
                stat("نسبة الهدر", "\(NumberParser.format(result.wastePercent, maxFractionDigits: 1))%")
                stat("تكلفة الألواح", money(result.totalCost, project.currency))
                if !unplaced.isEmpty {
                    Text("قطع لا تتسع أو لا يوجد لوح بسماكتها: " + unplaced.map(\.name).joined(separator: "، ")).foregroundStyle(.red).font(.footnote)
                }
                Button("إرسال تكلفة الألواح إلى التكاليف") { sendCost() }.disabled(computing)
                if project.cutCommitted {
                    Label("اعتُمد القص وحُفظت البقايا", systemImage: "checkmark.seal.fill").foregroundStyle(.green)
                } else {
                    Button("اعتماد القص وحفظ البقايا") { confirmCommit = true }.disabled(layouts.isEmpty || stale || computing)
                }
            }
            ForEach(layouts) { layout in
                Section("اللوح \(layout.id)\(layout.sheet.offcutID == nil ? "" : " (بقية)") — \(layout.sheet.label ?? "") \(Units.text(layout.sheet.thickness)) — استغلال \(NumberParser.format(100 - layout.wastePercent, maxFractionDigits: 1))%") {
                    SheetPreview(layout: layout)
                        .frame(height: 220)
                    ForEach(layout.placements) { pl in
                        HStack {
                            Text("\(pl.cutOrder)").font(.caption.bold()).frame(width: 24)
                            Text(pl.name)
                            Spacer()
                            Text("\(Units.num(pl.length)) × \(Units.num(pl.width))\(pl.rotated ? " ↻" : "")").monospacedDigit().font(.footnote)
                        }
                    }
                }
            }
        }
    }

    private func stat(_ a: String, _ b: String) -> some View { HStack { Text(a); Spacer(); Text(b).monospacedDigit().bold() } }

    // MARK: المنطق
    private func load() {
        guard !loaded else { return }
        parts = project.cutParts
        layouts = project.cutLayouts
        stocks = project.cutStocks
        if stocks.isEmpty {
            if let first = layouts.first?.sheet, first.offcutID == nil { stocks = [first] }
            else {
                let m = materials.first { $0.name == mainMaterial }
                stocks = [StockSheet(length: 2440, width: 1220, thickness: m?.thickness ?? 18, price: m?.price ?? 0, grain: m?.grain ?? .none, label: m?.name ?? "MDF")]
            }
        }
        // يُفعَّل بعد دورة التحديث حتى لا يُعاد الحساب بمجرد فتح الشاشة
        DispatchQueue.main.async { loaded = true }
    }

    private func persist() {
        project.cutLayouts = layouts
    }

    /// إعادة الحساب تلقائياً بعد كل تعديل، ما لم يكن المستخدم قد رتّب القطع يدوياً أو اعتمد القص.
    private func inputsChanged() {
        guard loaded, computing || !layouts.isEmpty || !unplaced.isEmpty else { return }
        if computing { compute(newCut: true, delay: true) }
        else if edited || project.cutCommitted { stale = true }
        else { compute(newCut: false, delay: true) }
    }

    private func runAuto() {
        edited = false; stale = false
        compute(newCut: true, delay: false)
    }

    /// يحسب التوزيع في الخلفية. أي طلب جديد يلغي السابق.
    private func compute(newCut: Bool, delay: Bool) {
        var available = stocks
        if useOffcuts {
            let names = Set(stocks.compactMap(\.label))
            available += offcuts.filter { names.contains($0.materialName) }.map(\.stock)
        }
        let parts = self.parts, stocks = self.stocks, settings = self.settings, input = available
        // تُحفظ المدخلات أولاً لنتأكد عند انتهاء الحساب أنها لم تتغير
        project.cutParts = parts
        project.cutStocks = stocks
        computeTask?.cancel()
        computing = true
        note = nil
        computeTask = Task {
            if delay { try? await Task.sleep(for: .milliseconds(300)) }
            if Task.isCancelled { return }
            let work = Task.detached(priority: .userInitiated) {
                CuttingOptimizer.optimize(parts: parts, stocks: input, settings: settings)
            }
            let r = await withTaskCancellationHandler { await work.value } onCancel: { work.cancel() }
            if Task.isCancelled { return }
            computing = false
            guard project.cutParts == parts, project.cutStocks == stocks, newCut || !project.cutCommitted else { return }
            if newCut { project.cutCommitted = false }
            let old = project.cutLayouts
            layouts = r.layouts; unplaced = r.unplaced
            project.cutLayouts = r.layouts
            updateRequirements(replacing: old, with: r.layouts, stocks: stocks)
            if r.sheetsUsed == 0 { note = "لم توضع أي قطعة؛ تأكد من مقاسات الألواح وسماكتها." }
        }
    }

    /// متطلبات المخزون: عدد الألواح الجديدة لكل خامة.
    private func updateRequirements(replacing old: [SheetLayout], with layouts: [SheetLayout], stocks: [StockSheet]) {
        func key(_ s: StockSheet) -> String {
            let name = s.label ?? mainMaterial
            let base = materials.first { $0.name == name }?.thickness
            return base == s.thickness ? name : "\(name) \(NumberParser.format(s.thickness)) مم"
        }
        var counts: [String: Double] = [:]
        for l in layouts where l.sheet.offcutID == nil { counts[key(l.sheet), default: 0] += 1 }
        let mine = Set(stocks.map(key) + old.map { key($0.sheet) })
        var reqs = project.requirements.filter { !mine.contains($0.name) }
        reqs.append(contentsOf: counts.sorted { $0.key < $1.key }.map { MaterialRequirement(name: $0.key, needed: $0.value) })
        project.requirements = reqs
    }

    private func importFromDesign() {
        let cabinets: [Cabinet]
        if project.kind == .kitchen, let k = project.kitchen { cabinets = KitchenGenerator.cabinets(k) }
        else if let c = project.cabinet { cabinets = [c] }
        else { note = "لا يوجد تصميم."; return }
        var imported: [CutPart] = []
        for (n, c) in cabinets.enumerated() {
            let prefix = cabinets.count > 1 ? "و\(n + 1) " : ""
            for p in c.parts() where p.quantity > 0 {
                imported.append(CutPart(name: prefix + p.name, length: max(p.length, p.width), width: min(p.length, p.width),
                                        quantity: p.quantity, thickness: p.thickness))
            }
        }
        // إضافة لوح لكل سماكة غير متوفرة
        for t in Set(imported.compactMap(\.thickness)).sorted() where !stocks.contains(where: { abs($0.thickness - t) < 0.1 }) {
            let m = materials.first { abs($0.thickness - t) < 0.1 }
            stocks.append(StockSheet(length: 2440, width: 1220, thickness: t, price: m?.price ?? 0, grain: m?.grain ?? .none, label: m?.name ?? mainMaterial))
        }
        parts = imported
        note = "استُوردت \(imported.reduce(0) { $0 + $1.quantity }) قطعة. راجع أسعار الألواح المضافة."
    }

    private func sendCost() {
        var items = project.costItems.filter { !$0.name.hasPrefix("[تلقائي] ألواح") }
        items.append(contentsOf: CostCalculator.sheetItems(layouts))
        project.costItems = items
        note = "أُضيفت تكلفة الألواح إلى حساب التكاليف."
    }

    private func commit() {
        let usedIDs = Set(layouts.compactMap(\.sheet.offcutID))
        let existing = Set(offcuts.map(\.uid))
        guard usedIDs.isSubset(of: existing) else {
            note = "بعض البقايا المستعملة لم تعد موجودة (استعملها مشروع آخر). أعد التوزيع."; return
        }
        for o in offcuts where usedIDs.contains(o.uid) { ctx.delete(o) }
        for l in layouts {
            for o in CuttingOptimizer.offcuts(of: l, settings: settings) {
                ctx.insert(OffcutRecord(materialName: l.sheet.label ?? mainMaterial, length: o.length.rounded(.down), width: o.width.rounded(.down),
                                        thickness: l.sheet.thickness, grain: l.sheet.grain, source: project.name))
            }
        }
        project.cutCommitted = true
        try? ctx.save()
        note = nil
    }
}

private struct StockRow: View {
    @Binding var stock: StockSheet
    let currency: String
    var body: some View {
        DisclosureGroup("\(stock.label ?? "لوح") \(Units.text(stock.thickness)) — \(Units.num(stock.length)) × \(Units.text(stock.width))") {
            NumberField(title: "الطول", value: $stock.length, unit: "mm")
            NumberField(title: "العرض", value: $stock.width, unit: "mm")
            NumberField(title: "السماكة", value: $stock.thickness, unit: "mm")
            Stepper("المتاح: \(stock.quantity == 0 ? "غير محدود" : "\(stock.quantity)")", value: $stock.quantity, in: 0...500)
            NumberField(title: "سعر اللوح", value: $stock.price, unit: currency)
            Picker("اتجاه العروق", selection: $stock.grain) {
                Text("بدون").tag(GrainDirection.none); Text("مع الطول").tag(GrainDirection.alongLength); Text("مع العرض").tag(GrainDirection.alongWidth)
            }
        }
    }
}

private struct PartRow: View {
    @Binding var part: CutPart
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            TextField("الاسم", text: $part.name).font(.headline)
            NumberField(title: "الطول", value: $part.length, unit: "mm")
            NumberField(title: "العرض", value: $part.width, unit: "mm")
            Stepper("الكمية: \(part.quantity)", value: $part.quantity, in: 1...500)
            NumberField(title: "السماكة", value: Binding(get: { part.thickness ?? 0 }, set: { part.thickness = $0 > 0 ? $0 : nil }), unit: "mm")
            Toggle("يمكن تدويرها", isOn: $part.canRotate)
            Picker("العروق", selection: $part.grain) {
                Text("بدون").tag(GrainDirection.none); Text("مع الطول").tag(GrainDirection.alongLength); Text("مع العرض").tag(GrainDirection.alongWidth)
            }
        }.padding(.vertical, 4)
    }
}
