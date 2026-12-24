import SwiftUI
import SwiftData
import HirfaCore

struct CuttingView: View {
    @Bindable var project: Project
    @Query(sort: \MaterialRecord.name) private var materials: [MaterialRecord]

    @State private var sheet = StockSheet(length: 2440, width: 1220, thickness: 18, quantity: 0, price: 0)
    @State private var settings = CutSettings(kerf: Prefs.kerf, edgeMargin: Prefs.margin)
    @State private var materialName = "MDF"
    @State private var parts: [CutPart] = []
    @State private var layouts: [SheetLayout] = []
    @State private var unplaced: [CutPart] = []
    @State private var manual = false
    @State private var loaded = false
    @State private var note: String?

    private var result: CutResult { CutResult(layouts: layouts, unplaced: unplaced) }

    var body: some View {
        List {
            Section("اللوح الأصلي (مم)") {
                if !materials.isEmpty {
                    Picker("المادة", selection: $materialName) {
                        ForEach(materials) { Text($0.name).tag($0.name) }
                    }
                    .onChange(of: materialName) { _, n in
                        if let m = materials.first(where: { $0.name == n }) {
                            sheet.thickness = m.thickness; sheet.price = m.price; sheet.grain = m.grain
                        }
                    }
                }
                NumberField(title: "الطول", value: $sheet.length, unit: "mm")
                NumberField(title: "العرض", value: $sheet.width, unit: "mm")
                NumberField(title: "السماكة", value: $sheet.thickness, unit: "mm")
                Stepper("عدد الألواح المتاحة: \(sheet.quantity == 0 ? "غير محدود" : "\(sheet.quantity)")", value: $sheet.quantity, in: 0...500)
                NumberField(title: "سعر اللوح", value: $sheet.price, unit: project.currency)
                Picker("اتجاه العروق", selection: $sheet.grain) {
                    Text("بدون").tag(GrainDirection.none); Text("مع الطول").tag(GrainDirection.alongLength); Text("مع العرض").tag(GrainDirection.alongWidth)
                }
            }
            Section("إعدادات القص") {
                NumberField(title: "سماكة الشفرة (Kerf)", value: $settings.kerf, unit: "mm")
                NumberField(title: "هامش الحواف", value: $settings.edgeMargin, unit: "mm")
            }
            Section {
                ForEach($parts) { $p in PartRow(part: $p) }
                    .onDelete { parts.remove(atOffsets: $0) }
                Button { parts.append(CutPart(name: "قطعة \(parts.count + 1)", length: 600, width: 400)) } label: { Label("إضافة قطعة", systemImage: "plus") }
                if project.cabinet != nil {
                    Button { importFromDesign() } label: { Label("استيراد قطع التصميم", systemImage: "square.and.arrow.down") }
                }
            } header: { Text("القطع المطلوبة") }

            Section {
                Button { runAuto() } label: { Label("توزيع تلقائي", systemImage: "wand.and.stars") }.disabled(parts.isEmpty)
                Toggle("وضع التوزيع اليدوي (اسحب القطع)", isOn: $manual).disabled(layouts.isEmpty)
                if let note { Text(note).font(.footnote).foregroundStyle(.secondary) }
            }

            if !layouts.isEmpty || !unplaced.isEmpty { resultsSection }
        }
        .navigationTitle("تقطيع الألواح")
        .onAppear(perform: load)
        .onChange(of: parts) { _, p in if loaded { project.cutParts = p } }
        .scrollDismissesKeyboard(.interactively)
    }

    private var resultsSection: some View {
        Group {
            Section("النتائج") {
                stat("الألواح المستخدمة", "\(result.sheetsUsed)")
                stat("المساحة المستغلة", areaText(result.usedArea))
                stat("المساحة المتبقية", areaText(result.totalArea - result.usedArea))
                stat("نسبة الهدر", "\(NumberParser.format(result.wastePercent, maxFractionDigits: 1))%")
                stat("التكلفة الإجمالية", money(result.totalCost, project.currency))
                if !unplaced.isEmpty {
                    Text("قطع لا تتسع في اللوح: " + unplaced.map(\.name).joined(separator: "، ")).foregroundStyle(.red).font(.footnote)
                }
            }
            ForEach($layouts) { $layout in
                Section("اللوح \(layout.id) — هدر \(NumberParser.format(layout.wastePercent, maxFractionDigits: 1))%") {
                    SheetCanvas(layout: $layout, settings: settings, manual: manual, onChange: persist)
                        .frame(height: 220)
                    ForEach(layout.placements) { pl in
                        HStack {
                            Text("\(pl.cutOrder)").font(.caption.bold()).frame(width: 24)
                            Text(pl.name)
                            Spacer()
                            Text("\(NumberParser.format(pl.length)) × \(NumberParser.format(pl.width))\(pl.rotated ? " ↻" : "")").monospacedDigit().font(.footnote)
                        }
                    }
                }
            }
        }
    }

    private func stat(_ a: String, _ b: String) -> some View { HStack { Text(a); Spacer(); Text(b).monospacedDigit().bold() } }

    private func load() {
        guard !loaded else { return }
        parts = project.cutParts
        layouts = project.cutLayouts
        if let first = layouts.first { sheet = first.sheet }
        loaded = true
    }

    private func persist() {
        project.cutLayouts = layouts
    }

    private func runAuto() {
        let r = CuttingOptimizer.optimize(parts: parts, sheet: sheet, settings: settings)
        layouts = r.layouts; unplaced = r.unplaced
        manual = false
        persist()
        // متطلبات المخزون: عدد الألواح من هذه المادة
        var reqs = project.requirements.filter { $0.name != materialName }
        reqs.append(MaterialRequirement(name: materialName, needed: Double(r.sheetsUsed)))
        project.requirements = reqs
        note = "تمت تجربة \(15) ترتيباً واختيار الأفضل."
    }

    private func importFromDesign() {
        guard let c = project.cabinet else { return }
        let imported = c.parts().filter { !$0.isBack }.map {
            CutPart(name: $0.name, length: max($0.length, $0.width), width: min($0.length, $0.width), quantity: $0.quantity)
        }
        parts = imported
        note = "استُوردت قطع التصميم (الظهر وقيعان الأدراج تُقطع من لوح رقيق منفصل)."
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
            Toggle("يمكن تدويرها", isOn: $part.canRotate)
            Picker("العروق", selection: $part.grain) {
                Text("بدون").tag(GrainDirection.none); Text("مع الطول").tag(GrainDirection.alongLength); Text("مع العرض").tag(GrainDirection.alongWidth)
            }
        }.padding(.vertical, 4)
    }
}

/// رسم لوح مع سحب القطع يدوياً (يمنع التداخل ويظهر المساحات غير المستخدمة بلون مختلف).
struct SheetCanvas: View {
    @Binding var layout: SheetLayout
    let settings: CutSettings
    let manual: Bool
    var onChange: () -> Void

    @State private var dragID: UUID?
    @State private var dragDelta: CGSize = .zero
    @State private var selected: UUID?

    var body: some View {
        GeometryReader { geo in
            let scale = min(geo.size.width / layout.sheet.length, geo.size.height / layout.sheet.width)
            let W = layout.sheet.length * scale, H = layout.sheet.width * scale
            ZStack(alignment: .topLeading) {
                Rectangle().fill(Color.gray.opacity(0.18)).frame(width: W, height: H)
                    .overlay(Rectangle().stroke(Color.gray, lineWidth: 1))
                ForEach(layout.placements) { p in
                    let isDrag = dragID == p.id
                    let nx = p.x + (isDrag ? Double(dragDelta.width) / scale : 0)
                    let ny = p.y + (isDrag ? Double(dragDelta.height) / scale : 0)
                    let valid = !isDrag || CuttingOptimizer.canPlace(x: nx, y: ny, length: p.length, width: p.width, in: layout, excluding: p.id, settings: settings)
                    Rectangle()
                        .fill((valid ? Color(hue: hue(p.name), saturation: 0.45, brightness: 0.9) : Color.red.opacity(0.7)))
                        .overlay(Rectangle().stroke(selected == p.id ? Color.blue : Color.black.opacity(0.5), lineWidth: selected == p.id ? 2 : 0.5))
                        .overlay(Text("\(p.cutOrder)").font(.system(size: 10, weight: .bold)).foregroundStyle(.black.opacity(0.7)))
                        .frame(width: max(2, p.length * scale), height: max(2, p.width * scale))
                        .offset(x: nx * scale, y: ny * scale)
                        .onTapGesture { if manual { selected = p.id } }
                        .gesture(manual ? DragGesture()
                            .onChanged { v in dragID = p.id; dragDelta = v.translation }
                            .onEnded { v in
                                let x = (p.x + Double(v.translation.width) / scale).rounded()
                                let y = (p.y + Double(v.translation.height) / scale).rounded()
                                if CuttingOptimizer.canPlace(x: x, y: y, length: p.length, width: p.width, in: layout, excluding: p.id, settings: settings),
                                   let i = layout.placements.firstIndex(where: { $0.id == p.id }) {
                                    layout.placements[i].x = x; layout.placements[i].y = y
                                    reorder(); onChange()
                                }
                                dragID = nil; dragDelta = .zero
                            } : nil)
                }
            }
            .frame(width: geo.size.width, height: geo.size.height, alignment: .topLeading)
            .overlay(alignment: .bottomTrailing) {
                if manual, let sel = selected, let p = layout.placements.first(where: { $0.id == sel }) {
                    Button { rotate(p) } label: { Label("تدوير", systemImage: "rotate.right") }
                        .buttonStyle(.borderedProminent).controlSize(.small).padding(4)
                }
            }
        }
    }

    private func hue(_ s: String) -> Double { Double(abs(s.hashValue) % 360) / 360 }

    private func reorder() {
        layout.placements.sort { ($0.y, $0.x) < ($1.y, $1.x) }
        for i in layout.placements.indices { layout.placements[i].cutOrder = i + 1 }
    }

    private func rotate(_ p: PlacedPart) {
        guard let i = layout.placements.firstIndex(where: { $0.id == p.id }) else { return }
        if CuttingOptimizer.canPlace(x: p.x, y: p.y, length: p.width, width: p.length, in: layout, excluding: p.id, settings: settings) {
            layout.placements[i].length = p.width; layout.placements[i].width = p.length
            layout.placements[i].rotated.toggle()
            onChange()
        }
    }
}
