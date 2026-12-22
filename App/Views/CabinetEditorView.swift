import SwiftUI
import SwiftData
import SceneKit
import HirfaCore

struct CabinetEditorView: View {
    @Bindable var project: Project
    @Query(sort: \MaterialRecord.name) private var materials: [MaterialRecord]

    @State private var cabinet = Cabinet()
    @State private var scene = SceneBuilder.baseScene()
    @State private var loaded = false
    @State private var materialName = "MDF"
    @State private var hidden: Set<String> = []
    @State private var showDoors = true
    @State private var selectedShelf: (section: Int, id: UUID)?
    @State private var dragStartY: Double?
    @State private var dragStartKey: String?
    @State private var dividerApplied: Double = 0
    @State private var message: String?
    @State private var sectionCount = 1
    @State private var shelfCount = 3

    private var color: UIColor {
        UIColor(Color(hex: materials.first(where: { $0.name == materialName })?.colorHex ?? "#C8A97E"))
    }

    var body: some View {
        VStack(spacing: 0) {
            EditableSceneView(
                scene: scene,
                draggablePrefixes: ["shelf:", "divider:"],
                plane: .frontal,
                target: SCNVector3(0, Float(cabinet.height) / 2000, 0),
                distance: Float(max(cabinet.height, cabinet.width)) / 1000 * 1.9,
                onDrag: handleDrag,
                onDragEnd: { dragStartY = nil; dragStartKey = nil; dividerApplied = 0; save() },
                onTapNode: handleTap)
                .frame(height: 320)
                .overlay(alignment: .topLeading) {
                    Text("اسحب الرف أو القاطع لتعديله • اسحب الفراغ للتدوير • اقرص للتكبير")
                        .font(.caption2).padding(6).background(.ultraThinMaterial, in: Capsule()).padding(6)
                }

            Form {
                if let message { Section { Text(message).foregroundStyle(.red).font(.footnote) } }

                if let sel = selectedShelf, let shelf = cabinet.sections[safe: sel.section]?.shelves.first(where: { $0.id == sel.id }) {
                    Section("الرف المحدد (قسم \(sel.section + 1))") {
                        NumberField(title: "ارتفاعه عن الأرضية", value: Binding(
                            get: { shelf.y + cabinet.thickness },
                            set: { v in applyShelfHeight(sel, v - cabinet.thickness) }), unit: "mm")
                        Button("حذف الرف", role: .destructive) { deleteShelf(sel) }
                    }
                }

                Section("الأبعاد (مم)") {
                    NumberField(title: "الارتفاع", value: dimBinding(\.height, min: 300), unit: "mm")
                    NumberField(title: "العرض", value: dimBinding(\.width, min: 300), unit: "mm")
                    NumberField(title: "العمق", value: dimBinding(\.depth, min: 150), unit: "mm")
                    NumberField(title: "سماكة الألواح", value: Binding(get: { cabinet.thickness }, set: { if $0 >= 3 && $0 <= 60 { cabinet.thickness = $0; rebalance() } }), unit: "mm")
                    Toggle("ظهر", isOn: $cabinet.hasBack)
                }

                Section("الأقسام والرفوف") {
                    Picker("النوع", selection: $cabinet.kind) {
                        Text("ملابس").tag(CabinetKind.wardrobe); Text("مطبخ سفلي").tag(CabinetKind.kitchenBase)
                        Text("مطبخ علوي").tag(CabinetKind.kitchenWall); Text("تخزين").tag(CabinetKind.storage)
                        Text("أدراج").tag(CabinetKind.drawers); Text("مخصص").tag(CabinetKind.custom)
                    }
                    Stepper("عدد الأقسام: \(sectionCount)", value: $sectionCount, in: 1...8)
                    Stepper("رفوف لكل قسم: \(shelfCount)", value: $shelfCount, in: 0...15)
                    Button("إعادة التوزيع التلقائي") { redistribute() }
                    ForEach(cabinet.sections.indices, id: \.self) { i in
                        VStack(alignment: .leading) {
                            Text("القسم \(i + 1) — العرض \(NumberParser.format(cabinet.sections[i].width, maxFractionDigits: 1)) مم").font(.subheadline.bold())
                            Stepper("الرفوف: \(cabinet.sections[i].shelves.count)", onIncrement: { addShelf(i) }, onDecrement: { removeLastShelf(i) })
                            IntField(title: "الأبواب", value: Binding(get: { cabinet.sections[i].doors }, set: { cabinet.sections[i].doors = $0 }), range: 0...3)
                            IntField(title: "الأدراج", value: Binding(get: { cabinet.sections[i].drawers }, set: { cabinet.sections[i].drawers = $0 }), range: 0...8)
                            NumberField(title: "عرض القسم", value: Binding(get: { cabinet.sections[i].width }, set: { _ = cabinet.setSectionWidth(i, to: $0) }), unit: "mm")
                        }
                    }
                }

                Section("الخامة والعرض") {
                    Picker("الخامة", selection: $materialName) { ForEach(materials) { Text($0.name).tag($0.name) } }
                    Toggle("إظهار الأبواب والأدراج", isOn: $showDoors)
                    ForEach([("shelves", "الرفوف"), ("dividers", "القواطع"), ("back", "الظهر"), ("side", "الجوانب")], id: \.0) { key, title in
                        Toggle(title, isOn: Binding(get: { !hidden.contains(key) }, set: { if $0 { hidden.remove(key) } else { hidden.insert(key) } }))
                    }
                }

                Section("قائمة القطع") {
                    ForEach(Array(cabinet.parts().enumerated()), id: \.offset) { _, p in
                        HStack {
                            Text("\(p.quantity)×").bold(); Text(p.name); Spacer()
                            Text("\(NumberParser.format(p.length, maxFractionDigits: 1)) × \(NumberParser.format(p.width, maxFractionDigits: 1))").font(.footnote).monospacedDigit()
                        }
                    }
                    Text("المفصلات: \(cabinet.hingeCount) • الأدراج: \(cabinet.drawerCount)").font(.footnote).foregroundStyle(.secondary)
                }
            }
            .scrollDismissesKeyboard(.interactively)
        }
        .navigationTitle("تصميم الخزائن")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear(perform: load)
        .onChange(of: cabinet) { _, _ in rebuild(); validate() }
        .onChange(of: materialName) { _, _ in rebuild() }
        .onChange(of: hidden) { _, _ in rebuild() }
        .onChange(of: showDoors) { _, _ in rebuild() }
        .onChange(of: sectionCount) { _, n in if loaded && n != cabinet.sections.count { applySections(n) } }
        .onChange(of: shelfCount) { _, n in
            guard loaded else { return }
            for i in cabinet.sections.indices { cabinet.redistributeShelves(inSection: i, count: n) }
        }
    }

    // MARK: التحميل والحفظ
    private func load() {
        guard !loaded else { return }
        cabinet = project.cabinet ?? Cabinet(name: project.name)
        sectionCount = cabinet.sections.count
        shelfCount = cabinet.sections.first?.shelves.count ?? 0
        if let m = materials.first { materialName = materials.contains { $0.name == cabinet.materialName } ? cabinet.materialName : m.name }
        loaded = true
        rebuild()
        SceneBuilder.frameCamera(scene, center: SCNVector3(0, Float(cabinet.height) / 2000, 0), distance: Float(max(cabinet.height, cabinet.width)) / 1000 * 1.9)
    }

    private func save() {
        cabinet.materialName = materialName
        project.cabinet = cabinet
    }

    private func rebuild() {
        guard loaded else { return }
        SceneBuilder.replaceRoot(in: scene, with: SceneBuilder.cabinetNode(cabinet, color: color, hiddenParts: hidden, showDoors: showDoors))
    }

    private func validate() {
        let issues = cabinet.validate()
        message = issues.first
        if issues.isEmpty { save() }
    }

    // MARK: التعديل
    private func dimBinding(_ kp: WritableKeyPath<Cabinet, Double>, min: Double) -> Binding<Double> {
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

    private func rebalance() {
        var c = cabinet
        try? c.setSections(count: c.sections.count, shelvesPerSection: c.sections.first?.shelves.count ?? 0)
        cabinet = c
    }

    private func applySections(_ n: Int) {
        let doors = cabinet.sections.map(\.doors), drawers = cabinet.sections.map(\.drawers)
        do {
            try cabinet.setSections(count: n, shelvesPerSection: shelfCount)
            for i in cabinet.sections.indices {
                cabinet.sections[i].doors = i < doors.count ? doors[i] : 0
                cabinet.sections[i].drawers = i < drawers.count ? drawers[i] : 0
            }
        } catch { message = "العرض لا يكفي لهذا العدد من الأقسام"; sectionCount = cabinet.sections.count }
    }

    private func redistribute() {
        for i in cabinet.sections.indices { cabinet.redistributeShelves(inSection: i, count: shelfCount) }
    }

    private func addShelf(_ i: Int) {
        let n = cabinet.sections[i].shelves.count + 1
        cabinet.redistributeShelves(inSection: i, count: n)
    }
    private func removeLastShelf(_ i: Int) {
        let n = max(0, cabinet.sections[i].shelves.count - 1)
        cabinet.redistributeShelves(inSection: i, count: n)
    }
    private func deleteShelf(_ s: (section: Int, id: UUID)) {
        cabinet.sections[s.section].shelves.removeAll { $0.id == s.id }
        selectedShelf = nil
    }
    private func applyShelfHeight(_ s: (section: Int, id: UUID), _ y: Double) {
        guard cabinet.moveShelf(section: s.section, shelf: s.id, toY: y) != nil else { return }
    }

    // MARK: السحب المباشر من العرض ثلاثي الأبعاد
    private func handleDrag(_ name: String, _ delta: SIMD3<Double>) {
        let parts = name.split(separator: ":").map(String.init)
        if parts[0] == "shelf", parts.count == 3, let si = Int(parts[1]), let id = UUID(uuidString: parts[2]) {
            if dragStartKey != name {
                dragStartKey = name
                dragStartY = cabinet.sections[safe: si]?.shelves.first { $0.id == id }?.y
                selectedShelf = (si, id)
            }
            if let y0 = dragStartY { cabinet.moveShelf(section: si, shelf: id, toY: y0 + delta.y) }
        } else if parts[0] == "divider", parts.count == 2, let si = Int(parts[1]) {
            if dragStartKey != name { dragStartKey = name; dividerApplied = 0 }
            let inc = delta.x - dividerApplied
            if cabinet.moveDivider(afterSection: si, delta: inc) { dividerApplied = delta.x }
        }
    }

    private func handleTap(_ name: String?) {
        guard let name else { selectedShelf = nil; return }
        let parts = name.split(separator: ":").map(String.init)
        if parts[0] == "shelf", parts.count == 3, let si = Int(parts[1]), let id = UUID(uuidString: parts[2]) { selectedShelf = (si, id) }
    }
}

extension Array {
    subscript(safe i: Int) -> Element? { indices.contains(i) ? self[i] : nil }
}
