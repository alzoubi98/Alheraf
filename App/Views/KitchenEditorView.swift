import SwiftUI
import SwiftData
import SceneKit
import HirfaCore

struct KitchenEditorView: View {
    @Environment(\.modelContext) private var ctx
    @Bindable var project: Project
    @Query(sort: \MaterialRecord.name) private var materials: [MaterialRecord]

    @State private var design = KitchenGenerator.generate(shape: .straight, room: KitchenRoom(wall1Length: 3000))
    @State private var scene = SceneBuilder.baseScene()
    @State private var loaded = false
    @State private var shape: KitchenShape = .straight
    @State private var materialName = "MDF"
    @State private var selected: UUID?
    @State private var dragBase: KitchenDesign?
    @State private var history = History<KitchenDesign>()
    @State private var restoring = false
    @State private var options = SceneOptions()
    @State private var preset: CameraPreset?
    @State private var message: String?
    @State private var showPlan = true
    @State private var tab = 0
    @State private var expanded = false
    @AppStorage("sceneWood") private var wood = true

    private var color: UIColor { UIColor(Color(hex: materials.first(where: { $0.name == materialName })?.colorHex ?? "#C8A97E")) }
    private var camTarget: SCNVector3 {
        SCNVector3(Float(design.room.wall1Length) / 2000, 0.6, Float(max(design.room.wall2Length, design.room.width, 2000)) / 4000)
    }
    private var camDistance: Float { Float(max(design.room.wall1Length, design.room.wall2Length, 3000)) / 1000 * 1.5 }

    var body: some View {
        VStack(spacing: 0) {
            viewport
            SceneToolbar(mode: $options.mode, showDims: $options.showDims, preset: $preset,
                         canUndo: history.canUndo, canRedo: history.canRedo, undo: undo, redo: redo)

            if !expanded {
            Form {
                if let message { Section { Text(message).foregroundStyle(.red).font(.footnote) } }

                if let u = design.units.first(where: { $0.id == selected }) { unitSection(u) }

                Section {
                    Picker("قسم التحرير", selection: $tab) {
                        Text("الغرفة").tag(0); Text("الوحدات").tag(1); Text("المخطط والألواح").tag(2)
                    }
                    .pickerStyle(.segmented)
                    .bareRow()
                }

                if tab == 0 {
                Section("الغرفة") {
                    Picker("الشكل", selection: $shape) {
                        Text("مستقيم").tag(KitchenShape.straight); Text("حرف L").tag(KitchenShape.lShape)
                        Text("حرف U").tag(KitchenShape.uShape); Text("متوازي").tag(KitchenShape.parallel)
                        Text("جزيرة").tag(KitchenShape.island); Text("مخصص").tag(KitchenShape.custom)
                    }
                    NumberField(title: "طول الجدار الأول", value: $design.room.wall1Length, unit: "mm")
                    if [.lShape, .uShape].contains(shape) { NumberField(title: "طول الجدار الثاني", value: $design.room.wall2Length, unit: "mm") }
                    if shape == .uShape {
                        NumberField(title: "طول الجدار الثالث", value: Binding(
                            get: { design.room.wall3Length ?? design.room.wall2Length },
                            set: { design.room.wall3Length = $0 }), unit: "mm")
                    }
                    if [.parallel, .island, .uShape].contains(shape) { NumberField(title: "عرض الغرفة", value: $design.room.width, unit: "mm") }
                    NumberField(title: "ارتفاع الغرفة", value: $design.room.height, unit: "mm")
                    Button { generate() } label: { Label("إنشاء التصميم من القياسات", systemImage: "wand.and.stars") }
                }

                Section("الفتحات والتمديدات") {
                    ForEach($design.room.openings) { $o in
                        VStack(alignment: .leading) {
                            Text(label(o.kind)).font(.subheadline.bold())
                            Stepper("الجدار: \(o.wall + 1)", value: $o.wall, in: 0...2)
                            NumberField(title: "المسافة من بداية الجدار", value: $o.offset, unit: "mm")
                            NumberField(title: "العرض", value: $o.width, unit: "mm")
                        }
                    }.onDelete { design.room.openings.remove(atOffsets: $0) }
                    Menu {
                        ForEach([KitchenOpening.Kind.door, .window, .column, .plumbing, .drain, .electric], id: \.self) { k in
                            Button(label(k)) { design.room.openings.append(KitchenOpening(kind: k, wall: 0, offset: 0, width: k == .door ? 900 : 600)) }
                        }
                    } label: { Label("إضافة", systemImage: "plus") }
                    if design.units.contains(where: { KitchenGenerator.isBlocked($0, in: design) }) {
                        Label("توجد وحدات تتقاطع مع باب أو عمود أو نافذة", systemImage: "exclamationmark.triangle.fill").foregroundStyle(.red).font(.footnote)
                    }
                    Text("أعد الإنشاء بعد تعديل الفتحات ليتجنبها التصميم (الأبواب والأعمدة).").font(.caption).foregroundStyle(.secondary)
                }

                }

                if tab == 1 {
                Section("الوحدات (\(design.units.count))") {
                    ForEach(design.units) { u in
                        Button { selected = u.id } label: {
                            HStack {
                                Text(u.name); Spacer()
                                Text("\(Units.num(u.width)) × \(Units.num(u.height)) × \(Units.num(u.depth))").font(.caption).monospacedDigit()
                            }.foregroundStyle(selected == u.id ? Theme.accent : .primary)
                        }
                    }
                    Menu {
                        ForEach([UnitType.base, .wall, .corner, .drawers, .sink, .oven, .fridge, .tall], id: \.self) { t in Button(typeName(t)) { addUnit(t) } }
                    } label: { Label("إضافة وحدة", systemImage: "plus") }
                }

                Section("الخامة") {
                    Picker("الخامة", selection: $materialName) { ForEach(materials) { Text($0.name).tag($0.name) } }
                }

                }

                if tab == 2 {
                SheetEstimateSection(project: project, cabinets: KitchenGenerator.cabinets(design))

                Section("المخطط ثنائي الأبعاد") {
                    KitchenPlan(design: design, selected: selected).frame(height: 200).zoomable(aspect: 1.6)
                }

                Section("أسطح العمل") {
                    ForEach(KitchenGenerator.countertops(design), id: \.wall) { c in
                        HStack { Text("الجدار \(c.wall + 1)"); Spacer(); Text("\(Units.num(c.length)) × \(Units.text(c.depth))").font(.footnote).monospacedDigit() }
                    }
                }
                }
            }.scrollDismissesKeyboard(.interactively)
            }
        }
        .hirfaScreen()
        .navigationTitle("تصميم المطابخ")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear(perform: load)
        .onDisappear {
            ProjectSync.designChanged(project, ctx)
            try? ctx.save()
        }
        .onChange(of: design) { old, _ in changed(from: old) }
        .onChange(of: options) { old, new in
            rebuild()
            if new.mode == .open && old.mode != .open { SceneBuilder.animateOpening(in: scene) }
        }
        .onChange(of: wood) { _, v in options.wood = v }
        .onChange(of: selected) { _, id in options.selected = id.map { "unit:\($0.uuidString)" } }
        .onChange(of: materialName) { _, _ in rebuild() }
        .onChange(of: shape) { _, s in design.shape = s }
    }

    private var viewport: some View {
        EditableSceneView(scene: scene, draggablePrefixes: ["unit:"], plane: .horizontal,
                          target: camTarget, distance: camDistance, preset: preset,
                          onDragStart: { name in
                              dragBase = design
                              selected = UUID(uuidString: String(name.dropFirst(5)))
                          },
                          onDrag: handleDrag,
                          onDragEnd: endDrag,
                          onTapNode: { name in
                              if let n = name, n.hasPrefix("unit:") { selected = UUID(uuidString: String(n.dropFirst(5))) } else { selected = nil }
                          })
            .sceneViewport(expanded: $expanded, wood: $wood, preset: $preset, height: 320,
                           hint: "اسحب أي وحدة لتحريكها • اضغط للتحديد • اسحب الفراغ للتدوير • اقرص للتكبير",
                           selection: design.units.first { $0.id == selected }?.name)
    }

    private func changed(from old: KitchenDesign) {
        guard loaded else { return }
        rebuild()
        if project.kitchen == design { restoring = false; return }
        if !restoring && dragBase == nil && project.kitchen != nil { history.record(old) }
        restoring = false
        save()
    }
    private func undo() {
        guard let v = history.undo(current: design) else { return }
        restoring = true; design = v; shape = v.shape; selected = nil
    }
    private func redo() {
        guard let v = history.redo(current: design) else { return }
        restoring = true; design = v; shape = v.shape; selected = nil
    }
    private func endDrag() {
        if let base = dragBase, base != design { history.record(base, coalescing: 0) }
        dragBase = nil
    }
    private func duplicate(_ u: KitchenUnit) {
        let same = design.units.filter { $0.wall == u.wall && $0.isUpper == u.isUpper }
        let start = same.map { $0.offset + $0.width }.max() ?? 0
        let limit = u.wall == 0 ? design.room.wall1Length : max(design.room.wall2Length, design.room.wall1Length)
        guard start + u.width <= limit + 1e-6 else { message = "لا توجد مساحة لنسخة من الوحدة"; return }
        let copy = KitchenUnit(type: u.type, wall: u.wall, offset: start, width: u.width, height: u.height,
                               depth: u.depth, isUpper: u.isUpper, name: u.name)
        guard !KitchenGenerator.isBlocked(copy, in: design) else { message = "موضع النسخة يقع على باب أو نافذة"; return }
        design.units.append(copy)
        selected = copy.id; message = nil
    }

    @ViewBuilder private func unitSection(_ u: KitchenUnit) -> some View {
        Section("الوحدة المحددة: \(u.name)") {
            NumberField(title: "العرض", value: Binding(get: { u.width }, set: { setSize(u.id, w: $0) }), unit: "mm")
            NumberField(title: "الارتفاع", value: Binding(get: { u.height }, set: { setSize(u.id, h: $0) }), unit: "mm")
            NumberField(title: "العمق", value: Binding(get: { u.depth }, set: { setSize(u.id, d: $0) }), unit: "mm")
            NumberField(title: "الموضع على الجدار", value: Binding(get: { u.offset }, set: { v in
                if !KitchenGenerator.move(unit: u.id, toOffset: v, in: &design) { message = "الموضع غير صالح (تداخل أو خارج الجدار أو فوق فتحة)" } else { message = nil }
            }), unit: "mm")
            Button("نسخ الوحدة") { duplicate(u) }
            NavigationLink("تعليمات تصنيع هذه الوحدة") {
                if let c = KitchenGenerator.cabinet(for: u) { ManufacturingList(cabinet: c, grain: "بدون", materialName: materialName) }
                else { Text("الثلاجة جهاز وليست خزانة") }
            }
            Button("حذف الوحدة", role: .destructive) { KitchenGenerator.remove(unit: u.id, from: &design); selected = nil }
        }
    }

    private func setSize(_ id: UUID, w: Double? = nil, h: Double? = nil, d: Double? = nil) {
        guard (w ?? 200) >= 200, (h ?? 200) >= 200, (d ?? 200) >= 200 else { return }
        if !KitchenGenerator.resize(unit: id, width: w, height: h, depth: d, in: &design) { message = "التغيير يسبب تداخلاً مع وحدة مجاورة أو فتحة" } else { message = nil }
    }

    private func label(_ k: KitchenOpening.Kind) -> String {
        switch k { case .door: return "باب"; case .window: return "نافذة"; case .column: return "عمود"
        case .plumbing: return "تمديدات مياه"; case .drain: return "صرف"; case .electric: return "كهرباء" }
    }
    private func typeName(_ t: UnitType) -> String {
        switch t { case .base: return "وحدة سفلية"; case .wall: return "وحدة علوية"; case .corner: return "وحدة زاوية"
        case .drawers: return "أدراج"; case .sink: return "حوض"; case .oven: return "فرن"; case .fridge: return "ثلاجة"; case .tall: return "وحدة طويلة" }
    }

    private func addUnit(_ t: UnitType) {
        let upper = t == .wall
        let width = t == .fridge ? 700.0 : 600
        let existing = design.units.filter { $0.wall == 0 && $0.isUpper == upper }
        let start = existing.map { $0.offset + $0.width }.max() ?? 0
        guard start + width <= design.room.wall1Length + 1e-6 else { message = "لا توجد مساحة كافية على الجدار الأول"; return }
        let h: Double = t == .fridge ? 1800 : t == .tall ? 2100 : upper ? design.wallHeight : design.baseHeight
        let unit = KitchenUnit(type: t, wall: 0, offset: start, width: width, height: h,
                               depth: upper ? design.wallDepth : design.baseDepth, isUpper: upper, name: typeName(t))
        guard !KitchenGenerator.isBlocked(unit, in: design) else { message = "الموضع التالي يقع على باب أو نافذة"; return }
        design.units.append(unit)
        message = nil
    }

    private func generate() {
        guard design.room.wall1Length >= 600 else { message = "طول الجدار الأول قصير جداً"; return }
        if [.lShape, .uShape].contains(shape), design.room.wall2Length < 900 { message = "أدخل طول الجدار الثاني"; return }
        design = KitchenGenerator.generate(shape: shape, room: design.room)
        selected = nil; message = nil
    }

    private func handleDrag(_ name: String, _ delta: SIMD3<Double>) {
        guard name.hasPrefix("unit:"), let id = UUID(uuidString: String(name.dropFirst(5))),
              let base = dragBase, let u = base.units.first(where: { $0.id == id }) else { return }
        let f = SceneBuilder.wallFrame(u.wall, design: base)
        let move = f.dir.0 != 0 ? delta.x * f.dir.0 : delta.z * f.dir.1
        // الإزاحة بالمليمتر، مع التقاط كل 10 مم
        _ = KitchenGenerator.move(unit: id, toOffset: ((u.offset + move) / 10).rounded() * 10, in: &design)
    }

    private func load() {
        guard !loaded else { return }
        if let k = project.kitchen { design = k; shape = k.shape }
        if let m = materials.first { materialName = m.name }
        loaded = true
        options.wood = wood
        rebuild()
    }
    private func save() { if loaded { project.kitchen = design } }
    private func rebuild() {
        guard loaded else { return }
        SceneBuilder.replaceRoot(in: scene, with: SceneBuilder.kitchenNode(design, color: color, front: color.shaded(0.93), counter: UIColor(white: 0.27, alpha: 1), options: options))
    }
}

/// مخطط علوي ثنائي الأبعاد للمطبخ، يتحدث مع كل تعديل.
struct KitchenPlan: View {
    let design: KitchenDesign
    let selected: UUID?
    var body: some View {
        Canvas { ctx, size in
            let rw = max(design.room.wall1Length, 1000)
            let rd = max(design.room.wall2Length, design.room.width, 2500)
            let s = min(size.width / rw, size.height / rd)
            ctx.stroke(Path(CGRect(x: 0, y: 0, width: rw * s, height: rd * s)), with: .color(.gray), lineWidth: 1)
            for u in design.units where !u.isUpper {
                let f = SceneBuilder.wallFrame(u.wall, design: design)
                let along = f.dir.0 != 0
                let x0 = f.origin.0 + f.dir.0 * u.offset + (f.normal.0 < 0 ? -u.depth : 0)
                let y0 = f.origin.1 + f.dir.1 * u.offset + (f.normal.1 < 0 ? -u.depth : 0)
                let r = CGRect(x: x0 * s, y: y0 * s, width: (along ? u.width : u.depth) * s, height: (along ? u.depth : u.width) * s)
                ctx.fill(Path(r), with: .color(u.id == selected ? Theme.accent.opacity(0.6) : Color.brown.opacity(0.35)))
                ctx.stroke(Path(r), with: .color(.brown), lineWidth: 0.8)
            }
            for o in design.room.openings {
                let f = SceneBuilder.wallFrame(o.wall, design: design)
                let a = CGPoint(x: (f.origin.0 + f.dir.0 * o.offset) * s, y: (f.origin.1 + f.dir.1 * o.offset) * s)
                let b = CGPoint(x: (f.origin.0 + f.dir.0 * (o.offset + o.width)) * s, y: (f.origin.1 + f.dir.1 * (o.offset + o.width)) * s)
                var p = Path(); p.move(to: a); p.addLine(to: b)
                ctx.stroke(p, with: .color(o.kind == .door ? .green : o.kind == .window ? .blue : .red), lineWidth: 4)
            }
        }
        .environment(\.layoutDirection, .leftToRight)
    }
}
