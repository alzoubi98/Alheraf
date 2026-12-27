import SwiftUI
import HirfaCore

/// درجات خشب هادئة تميز القطع؛ نفس الاسم يأخذ نفس الدرجة.
private func partColor(_ name: String) -> Color {
    let tones = ["#E4C79A", "#D2A877", "#C99A86", "#D9D0A6", "#B9C4A8", "#E8B98C", "#BFAE98", "#A9C0C2"]
    let sum = name.unicodeScalars.reduce(0) { $0 &+ Int($1.value) }
    return Color(hex: tones[sum % tones.count])
}

/// تحويل إحداثيات اللوح إلى الشاشة. على الشاشة الطولية يُعرض اللوح واقفاً ليكبر.
private struct SheetMapping {
    let scale: Double
    let turned: Bool
    let size: CGSize

    init(sheet: StockSheet, in available: CGSize) {
        turned = available.height > available.width && sheet.length > sheet.width
        let w = turned ? sheet.width : sheet.length
        let h = turned ? sheet.length : sheet.width
        scale = max(0.001, min(Double(available.width) / max(1, w), Double(available.height) / max(1, h)))
        size = CGSize(width: w * scale, height: h * scale)
    }

    func rect(_ p: PlacedPart) -> CGRect {
        turned ? CGRect(x: p.y * scale, y: p.x * scale, width: p.width * scale, height: p.length * scale)
               : CGRect(x: p.x * scale, y: p.y * scale, width: p.length * scale, height: p.width * scale)
    }

    /// إزاحة على الشاشة إلى إزاحة على اللوح.
    func toSheet(_ t: CGSize) -> (dx: Double, dy: Double) {
        let a = Double(t.width) / scale, b = Double(t.height) / scale
        return turned ? (b, a) : (a, b)
    }
}

private struct PartShape: View {
    let part: PlacedPart
    let frame: CGRect
    let selected: Bool

    var body: some View {
        Rectangle()
            .fill(partColor(part.name))
            .overlay(Rectangle().stroke(selected ? Color.blue : Color.black.opacity(0.55), lineWidth: selected ? 3 : 0.7))
            .overlay {
                VStack(spacing: 0) {
                    Text("\(part.cutOrder)").font(.system(size: 11, weight: .bold))
                    if frame.width > 46 && frame.height > 34 {
                        Text("\(Units.num(part.length))×\(Units.num(part.width))").font(.system(size: 9))
                    }
                }.foregroundStyle(.black.opacity(0.75))
            }
            .frame(width: max(2, frame.width), height: max(2, frame.height))
    }
}

/// معاينة غير تفاعلية داخل القائمة.
struct SheetPreview: View {
    let layout: SheetLayout
    var body: some View {
        GeometryReader { geo in
            let m = SheetMapping(sheet: layout.sheet, in: geo.size)
            ZStack(alignment: .topLeading) {
                Rectangle().fill(Theme.line).frame(width: m.size.width, height: m.size.height)
                ForEach(layout.placements) { p in
                    let r = m.rect(p)
                    PartShape(part: p, frame: r, selected: false).offset(x: r.minX, y: r.minY)
                }
            }
            .frame(width: geo.size.width, height: geo.size.height, alignment: .topLeading)
        }
        .environment(\.layoutDirection, .leftToRight)   // الإحداثيات من اليسار دائماً
    }
}

/// محرر يدوي بملء الشاشة: سحب مع التقاط الحواف، تدوير، تحريك دقيق، ونقل بين الألواح.
struct SheetEditorView: View {
    @Environment(\.dismiss) private var dismiss
    @Binding var layouts: [SheetLayout]
    let settings: CutSettings
    let parts: [CutPart]
    var onChange: () -> Void

    @State private var index = 0
    @State private var selected: UUID?
    @State private var dragID: UUID?
    @State private var drag: CGSize = .zero
    @State private var message: String?
    @State private var undoStack: [[SheetLayout]] = []

    private var current: SheetLayout? { layouts[safe: index] ?? layouts.first }
    private var picked: PlacedPart? { current?.placements.first { $0.id == selected } }

    var body: some View {
        NavigationStack {
            VStack(spacing: 8) {
                sheetPicker
                if let layout = current { canvas(layout) }
                if let message { Text(message).font(.footnote).foregroundStyle(.red) }
                controls
            }
            .padding(.horizontal)
            .background(Theme.canvas.ignoresSafeArea())
            .hirfaScreen(assistant: false)
            .navigationTitle("تعديل التوزيع")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("تم") { dismiss() } }
                ToolbarItem(placement: .cancellationAction) {
                    Button { undo() } label: { Image(systemName: "arrow.uturn.backward") }.disabled(undoStack.isEmpty)
                }
            }
        }
    }

    private var sheetPicker: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack {
                ForEach(Array(layouts.enumerated()), id: \.offset) { i, l in
                    Button("لوح \(i + 1) • \(Units.text(l.sheet.thickness))") { index = i; selected = nil; message = nil }
                        .buttonStyle(.bordered)
                        .tint(i == index ? Theme.accent : .gray)
                }
            }
        }
    }

    private func canvas(_ layout: SheetLayout) -> some View {
        GeometryReader { geo in
            let m = SheetMapping(sheet: layout.sheet, in: geo.size)
            ZStack(alignment: .topLeading) {
                Rectangle().fill(Theme.line).frame(width: m.size.width, height: m.size.height)
                    .onTapGesture { selected = nil }
                ForEach(layout.placements) { p in
                    let r = m.rect(p)
                    let moving = dragID == p.id
                    PartShape(part: p, frame: r, selected: selected == p.id)
                        .opacity(moving ? 0.7 : 1)
                        .contentShape(Rectangle())
                        .onTapGesture { selected = p.id; message = nil }
                        .gesture(DragGesture(minimumDistance: 3, coordinateSpace: .global)
                            .onChanged { v in dragID = p.id; selected = p.id; drag = v.translation }
                            .onEnded { v in drop(p, m.toSheet(v.translation), mapping: m) })
                        .offset(x: r.minX + (moving ? drag.width : 0), y: r.minY + (moving ? drag.height : 0))
                        .zIndex(moving ? 1 : 0)
                }
            }
            .frame(width: geo.size.width, height: geo.size.height, alignment: .topLeading)
        }
        .environment(\.layoutDirection, .leftToRight)
    }

    @ViewBuilder private var controls: some View {
        if let p = picked, let layout = current {
            VStack(spacing: 8) {
                Text("\(p.name): \(Units.num(p.length)) × \(Units.text(p.width))").font(.footnote.bold())
                Text("من اليسار \(Units.num(p.x)) • من الأعلى \(Units.num(p.y)) (\(Units.short(Units.current)))")
                    .font(.caption).foregroundStyle(.secondary)
                HStack(spacing: 14) {
                    nudge("arrow.left", -1, 0)
                    nudge("arrow.up", 0, -1)
                    nudge("arrow.down", 0, 1)
                    nudge("arrow.right", 1, 0)
                    Button { rotate(p) } label: { Image(systemName: "rotate.right") }
                    Menu {
                        ForEach(Array(layouts.enumerated()), id: \.offset) { i, l in
                            if i != index && abs(l.sheet.thickness - layout.sheet.thickness) < 0.1 {
                                Button("إلى لوح \(i + 1)") { send(p, to: i) }
                            }
                        }
                        if layout.sheet.offcutID == nil {
                            Button("إلى لوح جديد") { send(p, to: layouts.count) }
                        }
                    } label: { Label("نقل", systemImage: "arrow.right.doc.on.clipboard") }
                }
                .buttonStyle(.bordered)
                .environment(\.layoutDirection, .leftToRight)
            }
            .padding(.bottom, 6)
        } else {
            Text("اضغط على قطعة لتحديدها، أو اسحبها مباشرة").font(.footnote).foregroundStyle(.secondary).padding(.bottom, 6)
        }
    }

    /// سهم يحرك القطعة 1 سم باتجاه الشاشة.
    private func nudge(_ icon: String, _ sx: Double, _ sy: Double) -> some View {
        Button {
            guard let p = picked, let layout = current else { return }
            let turned = isTurned(layout)
            let dx = (turned ? sy : sx) * 10, dy = (turned ? sx : sy) * 10
            if CuttingOptimizer.canPlace(x: p.x + dx, y: p.y + dy, length: p.length, width: p.width, in: layout, excluding: p.id, settings: settings) {
                apply(p.id) { $0.x += dx; $0.y += dy }
            } else { message = "لا يمكن التحريك أكثر بهذا الاتجاه" }
        } label: { Image(systemName: icon) }
    }

    /// مطابق لقاعدة SheetMapping على شاشة طولية.
    private func isTurned(_ l: SheetLayout) -> Bool {
        let screen = UIScreen.main.bounds
        return screen.height > screen.width && l.sheet.length > l.sheet.width
    }

    // MARK: العمليات
    private func apply(_ id: UUID, _ change: (inout PlacedPart) -> Void) {
        guard layouts.indices.contains(index),
              let i = layouts[index].placements.firstIndex(where: { $0.id == id }) else { return }
        undoStack.append(layouts)
        change(&layouts[index].placements[i])
        layouts[index].placements.sort { ($0.y, $0.x) < ($1.y, $1.x) }
        for k in layouts[index].placements.indices { layouts[index].placements[k].cutOrder = k + 1 }
        message = nil
        onChange()
    }

    private func drop(_ p: PlacedPart, _ d: (dx: Double, dy: Double), mapping: SheetMapping) {
        defer { dragID = nil; drag = .zero }
        guard let layout = current,
              let spot = CuttingOptimizer.snapped(x: p.x + d.dx, y: p.y + d.dy, length: p.length, width: p.width,
                                                  in: layout, excluding: p.id, settings: settings,
                                                  tolerance: 14 / mapping.scale) else {
            message = "لا يوجد مكان فارغ قريب من موضع الإفلات"; return
        }
        apply(p.id) { $0.x = spot.x; $0.y = spot.y }
    }

    private func rotate(_ p: PlacedPart) {
        guard let layout = current else { return }
        if let part = parts.first(where: { $0.id == p.partID }),
           CuttingOptimizer.orientationsFor(part, sheet: layout.sheet).count < 2 {
            message = "هذه القطعة لا يُسمح بتدويرها (العروق أو الإعدادات)"; return
        }
        guard let spot = CuttingOptimizer.snapped(x: p.x, y: p.y, length: p.width, width: p.length, in: layout,
                                                  excluding: p.id, settings: settings, tolerance: 100) else {
            message = "لا يوجد مكان لتدوير القطعة هنا"; return
        }
        apply(p.id) { q in
            let l = q.length
            q.length = q.width; q.width = l; q.rotated.toggle(); q.x = spot.x; q.y = spot.y
        }
    }

    private func send(_ p: PlacedPart, to target: Int) {
        guard let layout = current else { return }
        var fresh = layout.sheet
        fresh.offcutID = nil
        guard let result = CuttingOptimizer.move(placement: p.id, from: index, to: target, in: layouts,
                                                 part: parts.first { $0.id == p.partID }, settings: settings, newSheet: fresh) else {
            message = "لا يوجد مكان كافٍ في ذلك اللوح"; return
        }
        undoStack.append(layouts)
        layouts = result
        index = min(index, layouts.count - 1)
        selected = nil; message = nil
        onChange()
    }

    private func undo() {
        guard let last = undoStack.popLast() else { return }
        layouts = last
        index = min(index, max(0, layouts.count - 1))
        selected = nil; message = nil
        onChange()
    }
}
