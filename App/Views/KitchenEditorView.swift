import SwiftUI
import SwiftData
import SceneKit
import HirfaCore

struct KitchenEditorView: View {
    @Bindable var project: Project
    @Query(sort: \MaterialRecord.name) private var materials: [MaterialRecord]

    @State private var design = KitchenGenerator.generate(shape: .straight, room: KitchenRoom(wall1Length: 3000))
    @State private var scene = SceneBuilder.baseScene()
    @State private var loaded = false
    @State private var shape: KitchenShape = .straight
    @State private var materialName = "MDF"
    @State private var selected: UUID?
    @State private var dragStartOffset: Double?
    @State private var dragKey: String?
    @State private var message: String?
    @State private var showPlan = true

    private var color: UIColor { UIColor(Color(hex: materials.first(where: { $0.name == materialName })?.colorHex ?? "#C8A97E")) }
    private var camTarget: SCNVector3 {
        SCNVector3(Float(design.room.wall1Length) / 2000, 0.6, Float(max(design.room.wall2Length, design.room.width, 2000)) / 4000)
    }
    private var camDistance: Float { Float(max(design.room.wall1Length, design.room.wall2Length, 3000)) / 1000 * 1.5 }

    var body: some View {
        VStack(spacing: 0) {
            EditableSceneView(scene: scene, draggablePrefixes: ["unit:"], plane: .horizontal,
                              target: camTarget, distance: camDistance,
                              onDrag: handleDrag, onDragEnd: { dragStartOffset = nil; dragKey = nil; save() },
                              onTapNode: { name in
                                  if let n = name, n.hasPrefix("unit:") { selected = UUID(uuidString: String(n.dropFirst(5))) } else { selected = nil }
                              })
                .frame(height: 300)
                .overlay(alignment: .topLeading) {
                    Text("اسحب أي وحدة لتحريكها • اضغط للتحديد").font(.caption2).padding(6)
                        .background(.ultraThinMaterial, in: Capsule()).padding(6)
                }

            Form {
                if let message { Section { Text(message).foregroundStyle(.red).font(.footnote) } }

                Section("الغرفة (مم)") {
                    Picker("الشكل", selection: $shape) {
                        Text("مستقيم").tag(KitchenShape.straight); Text("حرف L").tag(KitchenShape.lShape)
                        Text("حرف U").tag(KitchenShape.uShape); Text("متوازي").tag(KitchenShape.parallel)
                        Text("جزيرة").tag(KitchenShape.island); Text("مخصص").tag(KitchenShape.custom)
                    }
                    NumberField(title: "طول الجدار الأول", value: $design.room.wall1Length, unit: "mm")
                    if [.lShape, .uShape].contains(shape) { NumberField(title: "طول الجدار الثاني", value: $design.room.wall2Length, unit: "mm") }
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
                    Text("أعد الإنشاء بعد تعديل الفتحات ليتجنبها التصميم (الأبواب والأعمدة).").font(.caption).foregroundStyle(.secondary)
                }

                if let u = design.units.first(where: { $0.id == selected }) { unitSection(u) }

                Section("الوحدات (\(design.units.count))") {
                    ForEach(design.units) { u in
                        Button { selected = u.id } label: {
                            HStack {
                                Text(u.name); Spacer()
                                Text("\(NumberParser.format(u.width)) × \(NumberParser.format(u.height)) × \(NumberParser.format(u.depth))").font(.caption).monospacedDigit()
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

                Section("المخطط ثنائي الأبعاد") {
                    KitchenPlan(design: design, selected: selected).frame(height: 200)
                }

                Section("أسطح العمل") {
                    ForEach(KitchenGenerator.countertops(design), id: \.wall) { c in
                        HStack { Text("الجدار \(c.wall + 1)"); Spacer(); Text("\(NumberParser.format(c.length)) × \(NumberParser.format(c.depth)) مم").font(.footnote).monospacedDigit() }
                    }
                }
            }.scrollDismissesKeyboard(.interactively)
        }
        .navigationTitle("تصميم المطابخ")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear(perform: load)
        .onChange(of: design) { _, _ in rebuild(); save() }
        .onChange(of: materialName) { _, _ in rebuild() }
        .onChange(of: shape) { _, s in design.shape = s }
    }

    @ViewBuilder private func unitSection(_ u: KitchenUnit) -> some View {
        Section("الوحدة المحددة: \(u.name)") {
            NumberField(title: "العرض", value: Binding(get: { u.width }, set: { setSize(u.id, w: $0) }), unit: "mm")
            NumberField(title: "الارتفاع", value: Binding(get: { u.height }, set: { setSize(u.id, h: $0) }), unit: "mm")
            NumberField(title: "العمق", value: Binding(get: { u.depth }, set: { setSize(u.id, d: $0) }), unit: "mm")
            NumberField(title: "الموضع على الجدار", value: Binding(get: { u.offset }, set: { v in
                if !KitchenGenerator.move(unit: u.id, toOffset: v, in: &design) { message = "الموضع غير صالح (تداخل أو خارج الجدار)" } else { message = nil }
            }), unit: "mm")
            Button("حذف الوحدة", role: .destructive) { KitchenGenerator.remove(unit: u.id, from: &design); selected = nil }
        }
    }

    private func setSize(_ id: UUID, w: Double? = nil, h: Double? = nil, d: Double? = nil) {
        guard (w ?? 200) >= 200, (h ?? 200) >= 200, (d ?? 200) >= 200 else { return }
        if !KitchenGenerator.resize(unit: id, width: w, height: h, depth: d, in: &design) { message = "التغيير يسبب تداخلاً مع وحدة مجاورة" } else { message = nil }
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
        design.units.append(KitchenUnit(type: t, wall: 0, offset: start, width: width, height: h,
                                        depth: upper ? design.wallDepth : design.baseDepth, isUpper: upper, name: typeName(t)))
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
              let u = design.units.first(where: { $0.id == id }) else { return }
        if dragKey != name { dragKey = name; dragStartOffset = u.offset; selected = id }
        guard let s = dragStartOffset else { return }
        let f = SceneBuilder.wallFrame(u.wall, design: design)
        let move = f.dir.0 != 0 ? delta.x * f.dir.0 : delta.z * f.dir.1
        _ = KitchenGenerator.move(unit: id, toOffset: (s + move / 10).rounded() * 10, in: &design)
    }

    private func load() {
        guard !loaded else { return }
        if let k = project.kitchen { design = k; shape = k.shape }
        if let m = materials.first { materialName = m.name }
        loaded = true
        rebuild()
        SceneBuilder.frameCamera(scene, center: camTarget, distance: camDistance)
    }
    private func save() { if loaded { project.kitchen = design } }
    private func rebuild() {
        guard loaded else { return }
        SceneBuilder.replaceRoot(in: scene, with: SceneBuilder.kitchenNode(design, color: color, counter: .darkGray))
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
