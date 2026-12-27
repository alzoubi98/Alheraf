import SwiftUI
import SwiftData
import SceneKit
import HirfaCore

struct CabinetEditorView: View {
    @Environment(\.modelContext) private var ctx
    @Bindable var project: Project
    @Query(sort: \MaterialRecord.name) private var materials: [MaterialRecord]

    @State private var cabinet = Cabinet()
    @State private var scene = SceneBuilder.baseScene()
    @State private var loaded = false
    @State private var options = SceneOptions()
    @State private var preset: CameraPreset?
    @State private var history = History<Cabinet>()
    @State private var restoring = false
    @State private var dragBase: Cabinet?
    @State private var shelfCount = 3
    @State private var tab = 0
    @State private var expanded = false
    @AppStorage("sceneWood") private var wood = true

    // MARK: الألوان
    private var materialHex: String {
        materials.first(where: { $0.name == cabinet.materialName })?.colorHex ?? "#C8A97E"
    }
    private var bodyColor: UIColor { UIColor(Color(hex: cabinet.bodyColorHex ?? materialHex)) }
    private var frontColor: UIColor { UIColor(Color(hex: cabinet.frontColorHex ?? materialHex)).shaded(0.93) }

    var body: some View {
        VStack(spacing: 0) {
            viewport
            SceneToolbar(mode: $options.mode, showDims: $options.showDims, preset: $preset,
                         canUndo: history.canUndo, canRedo: history.canRedo, undo: undo, redo: redo)
            if !expanded {
            Form {
                issuesSection
                selectionSection
                Section {
                    Picker("قسم التحرير", selection: $tab) {
                        Text("الأبعاد").tag(0); Text("الأقسام").tag(1); Text("المظهر").tag(2); Text("القطع").tag(3)
                    }
                    .pickerStyle(.segmented)
                    .bareRow()
                }
                switch tab {
                case 0:
                    dimensionsSection
                    if cabinet.hasBack { backSection }
                case 1:
                    layoutSection
                case 2:
                    hardwareSection
                    appearanceSection
                default:
                    SheetEstimateSection(project: project, cabinets: [cabinet])
                    partsSection
                }
            }
            .scrollDismissesKeyboard(.interactively)
            }
        }
        .hirfaScreen()
        .navigationTitle("تصميم الخزائن")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear(perform: load)
        .onDisappear {
            ProjectSync.designChanged(project, ctx)
            try? ctx.save()
        }
        .onChange(of: cabinet) { old, _ in changed(from: old) }
        .onChange(of: options) { old, new in
            rebuild()
            if new.mode == .open && old.mode != .open { SceneBuilder.animateOpening(in: scene) }
        }
        .onChange(of: wood) { _, v in options.wood = v }
        .onChange(of: materialHex) { _, _ in rebuild() }
    }

    private var viewport: some View {
        EditableSceneView(
            scene: scene,
            draggablePrefixes: ["shelf:", "divider:", "drawer:", "door:"],
            plane: .frontal,
            target: SCNVector3(0, Float(cabinet.height) / 2000, 0),
            distance: Float(max(cabinet.height, cabinet.width)) / 1000 * 1.9,
            preset: preset,
            onDragStart: { name in dragBase = cabinet; options.selected = name },
            onDrag: handleDrag,
            onDragEnd: endDrag,
            onTapNode: { options.selected = $0 })
            .sceneViewport(expanded: $expanded, wood: $wood, preset: $preset, height: 340,
                           hint: "اسحب العنصر لتعديله • اسحب الفراغ للتدوير • إصبعان للتحريك • اقرص للتكبير",
                           selection: selectionTitle)
    }

    private var selectionTitle: String? {
        switch String(options.selected?.split(separator: ":").first ?? "") {
        case "shelf": return "رف"
        case "divider": return "قاطع"
        case "drawer": return "درج"
        case "door": return "باب"
        default: return nil
        }
    }

    // MARK: الأقسام
    @ViewBuilder private var issuesSection: some View {
        let issues = cabinet.validate()
        if !issues.isEmpty {
            Section("تحذيرات") {
                ForEach(issues, id: \.self) { Label($0, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.red).font(.footnote) }
                Button("إصلاح تعارض الرفوف تلقائياً") {
                    var c = cabinet
                    for i in c.sections.indices { c.resolveConflicts(section: i) }
                    cabinet = c
                }
            }
        }
    }

    @ViewBuilder private var selectionSection: some View {
        let parts = (options.selected ?? "").split(separator: ":").map(String.init)
        if parts.count >= 2, let si = Int(parts[1]), cabinet.sections.indices.contains(si) {
            switch parts[0] {
            case "shelf":
                if parts.count == 3, let id = UUID(uuidString: parts[2]),
                   let shelf = cabinet.sections[si].shelves.first(where: { $0.id == id }) {
                    shelfPanel(si, shelf)
                }
            case "divider": dividerPanel(si)
            case "drawer": drawerPanel(si)
            case "door": doorPanel(si)
            default: EmptyView()
            }
        }
    }

    private func shelfPanel(_ si: Int, _ shelf: Shelf) -> some View {
        Section("رف — قسم \(si + 1)") {
            NumberField(title: "ارتفاعه عن أسفل الخزانة", value: Binding(
                get: { shelf.y + cabinet.thickness },
                set: { v in cabinet.moveShelf(section: si, shelf: shelf.id, toY: v - cabinet.thickness) }), unit: "mm")
            info("العرض × العمق × السماكة", "\(fmt(cabinet.sections[si].width - (shelf.isFixed ? 0 : 1))) × \(fmt(cabinet.shelfDepth - (shelf.isFixed ? 0 : 2))) × \(fmt(cabinet.thickness))")
            Toggle("قاطع أفقي ثابت", isOn: fixedShelf(si, shelf.id))
            Button("نسخ الرف") {
                if let id = cabinet.addShelf(section: si) { options.selected = "shelf:\(si):\(id.uuidString)" }
            }
            Button("حذف الرف", role: .destructive) {
                cabinet.removeShelf(section: si, id: shelf.id); options.selected = nil
            }
        }
    }

    private func dividerPanel(_ si: Int) -> some View {
        Section("قاطع رأسي \(si + 1)") {
            NumberField(title: "عرض القسم الذي قبله", value: Binding(
                get: { cabinet.sections[safe: si]?.width ?? 0 },
                set: { v in
                    guard let w = cabinet.sections[safe: si]?.width else { return }
                    cabinet.moveDivider(afterSection: si, delta: v - w)
                }), unit: "mm")
            info("الارتفاع × العمق × السماكة", "\(fmt(cabinet.innerHeight)) × \(fmt(cabinet.shelfDepth)) × \(fmt(cabinet.thickness))")
            Button("حذف القاطع ودمج القسمين", role: .destructive) {
                cabinet.removeDivider(afterSection: si); options.selected = nil
            }
        }
    }

    private func drawerPanel(_ si: Int) -> some View {
        Section("أدراج — قسم \(si + 1)") {
            NumberField(title: "ارتفاع فتحة الدرج", value: Binding(
                get: { cabinet.drawerSlotHeight(section: si) },
                set: { v in
                    guard v >= Cabinet.minDrawerHeight else { return }
                    cabinet.setDrawerHeight(section: si, to: v)
                }), unit: "mm")
            IntField(title: "عدد الأدراج", value: drawerCount(si), range: 0...8)
            innerDrawerControls(si)
            if let box = cabinet.drawerBox(section: si) {
                info("الصندوق (عرض × ارتفاع × عمق)", "\(fmt(box.boxWidth)) × \(fmt(box.boxHeight)) × \(fmt(box.slideLength))")
                info("طول السكة", Units.text(box.slideLength))
            }
            Button("حذف الأدراج", role: .destructive) { cabinet.setDrawers(section: si, count: 0); options.selected = nil }
        }
    }

    private func doorPanel(_ si: Int) -> some View {
        Section("أبواب — قسم \(si + 1)") {
            IntField(title: "عدد الأبواب", value: doorCount(si), range: 0...2)
            NumberField(title: "عرض القسم", value: sectionWidth(si), unit: "mm")
            doorSideControls(si)
            if let d = cabinet.doorLayouts(section: si).first {
                info("الباب (عرض × ارتفاع × سماكة)", "\(fmt(d.width)) × \(fmt(d.height)) × \(fmt(cabinet.thickness))")
                info("المفصلات لكل باب", "\(cabinet.hinges(forDoorHeight: d.height, width: d.width))")
            }
            Button("حذف الأبواب", role: .destructive) { cabinet.setDoors(section: si, count: 0); options.selected = nil }
        }
    }

    @ViewBuilder private func innerDrawerControls(_ si: Int) -> some View {
        if let s = cabinet.sections[safe: si], s.drawers > 0 {
            if s.doors > 0 {
                Toggle("الأدراج داخلية خلف الباب", isOn: Binding(
                    get: { cabinet.isInner(section: si) },
                    set: { cabinet.setInnerDrawers(section: si, $0) }))
                if let y = cabinet.coverShelfY(section: si) {
                    info("أسفل رف التغطية من سطح القاعدة", Units.text(y))
                }
            } else {
                Text("أضف باباً لهذا القسم ليغطي الأدراج").font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    @ViewBuilder private func doorSideControls(_ si: Int) -> some View {
        if cabinet.sections[safe: si]?.doors == 1 {
            Picker("مفصلات الباب", selection: Binding(
                get: { cabinet.sections[safe: si]?.hingeRight ?? false },
                set: { if cabinet.sections.indices.contains(si) { cabinet.sections[si].hingeRight = $0 } })) {
                Text("يسار").tag(false); Text("يمين").tag(true)
            }.pickerStyle(.segmented)
        }
        if cabinet.sections.count > 1 {
            HStack {
                Button("انقل القسم يساراً") { swap(si, si - 1) }.disabled(si == 0)
                Spacer()
                Button("انقل القسم يميناً") { swap(si, si + 1) }.disabled(si >= cabinet.sections.count - 1)
            }
            .buttonStyle(.borderless).font(.footnote)
        }
    }

    private func swap(_ a: Int, _ b: Int) {
        cabinet.swapSections(a, b)
        options.selected = nil
    }

    private var dimensionsSection: some View {
        Section("الأبعاد") {
            NumberField(title: "الارتفاع", value: dimension(\.height, min: 300), unit: "mm")
            NumberField(title: "العرض", value: dimension(\.width, min: 300), unit: "mm")
            NumberField(title: "العمق", value: dimension(\.depth, min: 150), unit: "mm")
            NumberField(title: "سماكة الألواح", value: Binding(
                get: { cabinet.thickness },
                set: { if $0 >= 9 && $0 <= 60 { cabinet.setThickness($0) } }), unit: "mm")
            Toggle("ظهر", isOn: $cabinet.hasBack)
        }
    }

    private var backSection: some View {
        let ws = cabinet.backColumnWidths, hs = cabinet.backRowHeights
        return Section("تقسيم الظهر") {
            Stepper("قطع أفقياً (أعمدة): \(ws.count)", value: Binding(
                get: { ws.count }, set: { cabinet.setBackSplit(columns: $0, rows: hs.count) }), in: 1...BackSplit.maxPerAxis)
            Stepper("قطع رأسياً (صفوف): \(hs.count)", value: Binding(
                get: { hs.count }, set: { cabinet.setBackSplit(columns: ws.count, rows: $0) }), in: 1...BackSplit.maxPerAxis)
            Button("اقتراح تلقائي حسب مقاس اللوح") {
                let sheet = project.cutStocks.first { abs($0.thickness - cabinet.backThickness) < 0.1 }
                cabinet.suggestBackSplit(sheetLength: sheet?.length ?? 2440, sheetWidth: sheet?.width ?? 1220)
            }
            if ws.count > 1 {
                ForEach(ws.indices, id: \.self) { i in
                    NumberField(title: "عرض العمود \(i + 1) (من اليسار)", value: backSize(i, columns: true), unit: "mm")
                }
            }
            if hs.count > 1 {
                ForEach(hs.indices, id: \.self) { i in
                    NumberField(title: "ارتفاع الصف \(i + 1) (من الأسفل)", value: backSize(i, columns: false), unit: "mm")
                }
            }
            info("المقاس الكلي للظهر", "\(fmt(cabinet.backWidth)) × \(fmt(cabinet.backHeight))")
        }
    }

    private func backSize(_ i: Int, columns: Bool) -> Binding<Double> {
        Binding(get: { (columns ? cabinet.backColumnWidths : cabinet.backRowHeights)[safe: i] ?? 0 },
                set: { v in
                    let sizes = columns ? cabinet.backColumnWidths : cabinet.backRowHeights
                    // القيم غير الصالحة (أثناء الكتابة) تُهمل
                    guard abs((sizes[safe: i] ?? v) - v) > 0.01,
                          let custom = BackSplit.setting(sizes, index: i, to: v) else { return }
                    if columns { cabinet.backSplit?.columnWidths = custom }
                    else { cabinet.backSplit?.rowHeights = custom }
                })
    }

    private var hardwareSection: some View {
        Section("المقابض") {
            Picker("النوع", selection: Binding(get: { cabinet.handleStyle }, set: { cabinet.handle = $0 })) {
                ForEach(HandleStyle.allCases, id: \.self) { Text($0.arabicName).tag($0) }
            }
            if cabinet.handleStyle == .bar {
                Picker("المسافة بين الثقبين", selection: Binding(get: { cabinet.handlePitch }, set: { cabinet.handleSpacing = $0 })) {
                    ForEach([96.0, 128, 160, 192], id: \.self) { Text(Units.text($0)).tag($0) }
                }
            }
        }
    }

    private var layoutSection: some View {
        Section("الأقسام والرفوف") {
            Menu {
                ForEach(CabinetTemplate.allCases) { t in
                    Button(t.arabicName) {
                        var c = t.make(name: cabinet.name)
                        c.materialName = cabinet.materialName
                        if let s = cabinet.backSplit { c.setBackSplit(columns: s.columns, rows: s.rows) }
                        cabinet = c
                        shelfCount = c.sections.first?.shelves.count ?? 0
                        options.selected = nil
                    }
                }
            } label: { Label("تطبيق قالب (يمكن التراجع)", systemImage: "square.grid.2x2") }
            Picker("النوع", selection: $cabinet.kind) {
                Text("ملابس").tag(CabinetKind.wardrobe); Text("مطبخ سفلي").tag(CabinetKind.kitchenBase)
                Text("مطبخ علوي").tag(CabinetKind.kitchenWall); Text("تخزين").tag(CabinetKind.storage)
                Text("أدراج").tag(CabinetKind.drawers); Text("مخصص").tag(CabinetKind.custom)
            }
            Stepper("عدد الأقسام: \(cabinet.sections.count)", value: Binding(
                get: { cabinet.sections.count }, set: { applySections($0) }), in: 1...8)
            Stepper("رفوف لكل قسم: \(shelfCount)", value: $shelfCount, in: 0...15)
            Button("توزيع الرفوف بالتساوي") {
                var c = cabinet
                for i in c.sections.indices { c.redistributeShelves(inSection: i, count: shelfCount) }
                cabinet = c
            }
            ForEach(Array(cabinet.sections.enumerated()), id: \.element.id) { i, s in
                VStack(alignment: .leading) {
                    Text("القسم \(i + 1) — العرض \(Units.text(s.width))").font(.subheadline.bold())
                    Stepper("الرفوف: \(s.shelves.count)",
                            onIncrement: { cabinet.addShelf(section: i) },
                            onDecrement: {
                                if let last = cabinet.sections[safe: i]?.shelves.last { cabinet.removeShelf(section: i, id: last.id) }
                            })
                    IntField(title: "الأبواب", value: doorCount(i), range: 0...2)
                    doorSideControls(i)
                    IntField(title: "الأدراج", value: drawerCount(i), range: 0...8)
                    innerDrawerControls(i)
                    NumberField(title: "عرض القسم", value: sectionWidth(i), unit: "mm")
                }
            }
        }
    }

    private var appearanceSection: some View {
        Section("الخامة والألوان") {
            Picker("الخامة", selection: $cabinet.materialName) {
                ForEach(materials) { Text($0.name).tag($0.name) }
            }
            ColorPicker("لون الهيكل", selection: colorBinding(\.bodyColorHex), supportsOpacity: false)
            ColorPicker("لون الأبواب والأدراج", selection: colorBinding(\.frontColorHex), supportsOpacity: false)
            Button("العودة إلى لون الخامة") { cabinet.bodyColorHex = nil; cabinet.frontColorHex = nil }
            HStack {
                Text("تفكيك القطع")
                Slider(value: $options.explode, in: 0...1)
            }
            ForEach([("doors", "الأبواب"), ("drawers", "الأدراج"), ("shelves", "الرفوف"),
                     ("dividers", "القواطع"), ("back", "الظهر"), ("side", "الجوانب")], id: \.0) { key, title in
                Toggle(title, isOn: Binding(
                    get: { !options.hidden.contains(key) },
                    set: { if $0 { options.hidden.remove(key) } else { options.hidden.insert(key) } }))
            }
        }
    }

    private var partsSection: some View {
        Section("قائمة القطع") {
            NavigationLink { ManufacturingView(project: project) } label: {
                Label("تعليمات التصنيع والتجميع", systemImage: "wrench.and.screwdriver")
            }
            ForEach(Array(cabinet.parts().enumerated()), id: \.offset) { _, p in
                HStack {
                    Text("\(p.quantity)×").bold(); Text(p.name); Spacer()
                    Text("\(fmt(p.length)) × \(fmt(p.width)) × \(fmt(p.thickness))").font(.footnote).monospacedDigit()
                }
            }
            Text("المفصلات: \(cabinet.hingeCount) • الأدراج: \(cabinet.drawerCount)").font(.footnote).foregroundStyle(.secondary)
        }
    }

    // MARK: روابط مساعدة
    private func fmt(_ v: Double) -> String { Units.num(v) }
    private func info(_ a: String, _ b: String) -> some View {
        HStack { Text(a); Spacer(); Text(b).monospacedDigit().foregroundStyle(.secondary) }.font(.footnote)
    }
    private func fixedShelf(_ si: Int, _ id: UUID) -> Binding<Bool> {
        Binding(get: { cabinet.sections[safe: si]?.shelves.first { $0.id == id }?.isFixed ?? false },
                set: { v in
                    guard cabinet.sections.indices.contains(si),
                          let k = cabinet.sections[si].shelves.firstIndex(where: { $0.id == id }) else { return }
                    cabinet.sections[si].shelves[k].fixed = v
                })
    }
    private func drawerCount(_ i: Int) -> Binding<Int> {
        Binding(get: { cabinet.sections[safe: i]?.drawers ?? 0 }, set: { cabinet.setDrawers(section: i, count: $0) })
    }
    private func doorCount(_ i: Int) -> Binding<Int> {
        Binding(get: { cabinet.sections[safe: i]?.doors ?? 0 },
                set: { cabinet.setDoors(section: i, count: $0) })
    }
    private func sectionWidth(_ i: Int) -> Binding<Double> {
        Binding(get: { cabinet.sections[safe: i]?.width ?? 0 }, set: { _ = cabinet.setSectionWidth(i, to: $0) })
    }
    private func colorBinding(_ kp: WritableKeyPath<Cabinet, String?>) -> Binding<Color> {
        Binding(get: { Color(hex: cabinet[keyPath: kp] ?? materialHex) }, set: { cabinet[keyPath: kp] = $0.hexString })
    }
    private func dimension(_ kp: WritableKeyPath<Cabinet, Double>, min: Double) -> Binding<Double> {
        Binding(get: { cabinet[keyPath: kp] }, set: { v in
            guard v >= min else { return }     // لا نطبق القيم الوسيطة أثناء الكتابة
            var c = cabinet
            switch kp {
            case \Cabinet.height: c.resize(height: v)
            case \Cabinet.width: c.resize(width: v)
            default: c.resize(depth: v)
            }
            let minNet = Double(c.sections.count) * 80 + Double(max(0, c.sections.count - 1)) * c.thickness
            if c.innerWidth >= minNet && c.innerHeight > 100 { cabinet = c }
        })
    }

    // MARK: التحميل والحفظ
    private func load() {
        guard !loaded else { return }
        cabinet = project.cabinet ?? Cabinet(name: project.name)
        shelfCount = cabinet.sections.first?.shelves.count ?? 0
        loaded = true
        options.wood = wood
        rebuild()
    }

    /// كل تغيير: تسجيل للتراجع، إعادة رسم، حفظ تلقائي.
    private func changed(from old: Cabinet) {
        guard loaded else { return }
        rebuild()
        // تجاهل التغيير الناتج عن التحميل الأول أو عن المقارنة بالحالة المحفوظة
        guard let saved = project.cabinet else { project.cabinet = cabinet; return }
        if saved == cabinet { restoring = false; return }
        if !restoring && dragBase == nil { history.record(old) }
        restoring = false
        project.cabinet = cabinet
    }

    private func rebuild() {
        guard loaded else { return }
        SceneBuilder.replaceRoot(in: scene, with: SceneBuilder.cabinetNode(cabinet, color: bodyColor, front: frontColor, options: options))
    }

    private func undo() {
        guard let v = history.undo(current: cabinet) else { return }
        restoring = true; cabinet = v; options.selected = nil
    }
    private func redo() {
        guard let v = history.redo(current: cabinet) else { return }
        restoring = true; cabinet = v; options.selected = nil
    }

    private func applySections(_ n: Int) {
        let old = cabinet.sections
        var c = cabinet
        do {
            try c.setSections(count: n, shelvesPerSection: shelfCount)
            for i in c.sections.indices where i < old.count {
                c.sections[i].doors = old[i].doors
                c.sections[i].hingeRight = old[i].hingeRight
                c.sections[i].innerDrawers = old[i].innerDrawers
                c.sections[i].drawerHeight = old[i].drawerHeight
                c.setDrawers(section: i, count: old[i].drawers)
            }
            cabinet = c
            options.selected = nil
        } catch {}
    }

    // MARK: السحب المباشر من العرض ثلاثي الأبعاد
    /// كل حساب يبدأ من نسخة التصميم عند بداية السحب، والإزاحة تراكمية.
    private func handleDrag(_ name: String, _ delta: SIMD3<Double>) {
        guard let base = dragBase else { return }
        let parts = name.split(separator: ":").map(String.init)
        guard parts.count >= 2, let si = Int(parts[1]), base.sections.indices.contains(si) else { return }
        var c = base
        switch parts[0] {
        case "shelf":
            guard parts.count == 3, let id = UUID(uuidString: parts[2]),
                  let y = base.sections[si].shelves.first(where: { $0.id == id })?.y else { return }
            c.moveShelf(section: si, shelf: id, toY: (y + delta.y).rounded())
        case "divider":
            c.moveDivider(afterSection: si, delta: delta.x.rounded())
        case "drawer":
            guard parts.count == 3, let k = Int(parts[2]) else { return }
            c.setDrawerHeight(section: si, to: (base.drawerSlotHeight(section: si) + delta.y / Double(k + 1)).rounded())
        case "door":
            if base.sections.count == 1 {
                let w = (base.width + delta.x * 2).rounded()
                if w >= 300 { c.resize(width: w) }
            } else if si < base.sections.count - 1 {
                c.moveDivider(afterSection: si, delta: delta.x.rounded())
            } else {
                c.moveDivider(afterSection: si - 1, delta: delta.x.rounded())
            }
        default: return
        }
        if c != cabinet { cabinet = c }
    }

    private func endDrag() {
        if let base = dragBase, base != cabinet { history.record(base, coalescing: 0) }
        dragBase = nil
    }
}

extension Array {
    subscript(safe i: Int) -> Element? { indices.contains(i) ? self[i] : nil }
}
