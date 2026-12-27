import SwiftUI
import HirfaCore

/// محرر رسم هندسي ثنائي الأبعاد. الإحداثيات بالمليمتر؛ الشبكة 50 مم مع التقاط.
struct DrawingView: View {
    @Bindable var project: Project
    enum Tool: String, CaseIterable { case select = "تحديد", line = "خط", rect = "مستطيل", square = "مربع", circle = "دائرة", poly = "مضلع", dim = "بُعد" }

    @State private var shapes: [DrawingShape] = []
    @State private var undoStack: [[DrawingShape]] = []
    @State private var redoStack: [[DrawingShape]] = []
    @State private var tool: Tool = .select
    @State private var selected: UUID?
    @State private var draft: [DrawingPoint] = []
    @State private var zoom: Double = 0.2          // بكسل لكل مم
    @State private var pan = CGSize.zero
    @State private var panStart = CGSize.zero
    @State private var snap = true
    @State private var loaded = false
    @State private var dragMoved: Double = 0
    @State private var dragBase: [DrawingShape]?
    @State private var vertex: Int?
    @State private var share: SharedFile?

    private let grid = 50.0

    var body: some View {
        VStack(spacing: 0) {
            toolbar
            canvas
            if let sel = selected, let i = shapes.firstIndex(where: { $0.id == sel }) { inspector(i) }
        }
        .hirfaScreen()
        .navigationTitle("الرسم الهندسي")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                NavigationLink { ProjectionsView(project: project) } label: { Image(systemName: "cube") }
                    .accessibilityLabel("مساقط من التصميم")
                Button {
                    share = DrawingExport.file(DrawingExport.shapesPDF(shapes, title: project.name), name: "drawing.pdf").map(SharedFile.init)
                } label: { Image(systemName: "square.and.arrow.up") }
                    .disabled(shapes.isEmpty)
                    .accessibilityLabel("تصدير PDF")
            }
        }
        .sheet(item: $share) { ShareSheet(items: [$0.url]) }
        .onAppear { if !loaded { shapes = project.drawing; loaded = true } }
    }

    private var toolbar: some View {
        VStack(spacing: 6) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack {
                    ForEach(Tool.allCases, id: \.self) { t in
                        Button { tool = t; draft = [] } label: { Text(t.rawValue).padding(.horizontal, 10).padding(.vertical, 6)
                            .background(tool == t ? Theme.accent : Theme.surface, in: Capsule())
                            .overlay(Capsule().strokeBorder(Theme.line))
                            .foregroundStyle(tool == t ? Theme.onAccent : Theme.ink) }
                    }
                }.padding(.horizontal)
            }
            HStack {
                Button { undo() } label: { Image(systemName: "arrow.uturn.backward") }.disabled(undoStack.isEmpty)
                Button { redo() } label: { Image(systemName: "arrow.uturn.forward") }.disabled(redoStack.isEmpty)
                Divider().frame(height: 18)
                Button { zoom = min(2, zoom * 1.25) } label: { Image(systemName: "plus.magnifyingglass") }
                Button { zoom = max(0.03, zoom / 1.25) } label: { Image(systemName: "minus.magnifyingglass") }
                Toggle("التقاط", isOn: $snap).toggleStyle(.button).controlSize(.small)
                Spacer()
                if tool == .poly && draft.count >= 3 { Button("إنهاء المضلع") { commitPolygon() } }
                Button { duplicateSelected() } label: { Image(systemName: "doc.on.doc") }.disabled(selected == nil)
                Button(role: .destructive) { deleteSelected() } label: { Image(systemName: "trash") }.disabled(selected == nil)
            }.padding(.horizontal)
        }.padding(.vertical, 6)
    }

    private var canvas: some View {
        GeometryReader { geo in
            Canvas { ctx, size in
                // شبكة
                let step = grid * zoom
                if step > 6 {
                    var gp = Path()
                    var x = pan.width.truncatingRemainder(dividingBy: step)
                    while x < size.width { gp.move(to: CGPoint(x: x, y: 0)); gp.addLine(to: CGPoint(x: x, y: size.height)); x += step }
                    var y = pan.height.truncatingRemainder(dividingBy: step)
                    while y < size.height { gp.move(to: CGPoint(x: 0, y: y)); gp.addLine(to: CGPoint(x: size.width, y: y)); y += step }
                    ctx.stroke(gp, with: .color(.gray.opacity(0.18)), lineWidth: 0.5)
                }
                for s in shapes { draw(s, ctx: &ctx, color: s.id == selected ? Theme.accent : .primary) }
                if tool == .select, let s = shapes.first(where: { $0.id == selected }) {
                    for p in s.points.map(toScreen) {
                        ctx.fill(Path(ellipseIn: CGRect(x: p.x - 6, y: p.y - 6, width: 12, height: 12)), with: .color(Theme.accent))
                    }
                }
                if !draft.isEmpty { drawDraft(&ctx) }
            }
            .background(Theme.surface)
            .gesture(DragGesture(minimumDistance: 0)
                .onChanged { v in handleChanged(v, size: geo.size) }
                .onEnded { v in handleEnded(v, size: geo.size) })
            .simultaneousGesture(MagnificationGesture().onChanged { s in zoom = min(2, max(0.03, zoom * (1 + (s - 1) * 0.05))) })
            .environment(\.layoutDirection, .leftToRight)
        }
    }

    // MARK: تحويل الإحداثيات
    private func toWorld(_ p: CGPoint) -> DrawingPoint {
        var x = (Double(p.x) - Double(pan.width)) / zoom, y = (Double(p.y) - Double(pan.height)) / zoom
        if snap { x = (x / grid).rounded() * grid; y = (y / grid).rounded() * grid }
        return DrawingPoint(x: x, y: y)
    }
    private func toScreen(_ p: DrawingPoint) -> CGPoint { CGPoint(x: p.x * zoom + Double(pan.width), y: p.y * zoom + Double(pan.height)) }

    // MARK: الرسم
    private func draw(_ s: DrawingShape, ctx: inout GraphicsContext, color: Color) {
        let pts = s.points.map(toScreen)
        var path = Path()
        switch s.kind {
        case .line, .dimension:
            guard pts.count >= 2 else { return }
            path.move(to: pts[0]); path.addLine(to: pts[1])
            ctx.stroke(path, with: .color(color), style: StrokeStyle(lineWidth: s.kind == .dimension ? 1 : 2, dash: s.kind == .dimension ? [4, 3] : []))
            if s.kind == .dimension {
                let len = hypot(s.points[1].x - s.points[0].x, s.points[1].y - s.points[0].y)
                ctx.draw(Text(Units.text(len)).font(.caption2), at: CGPoint(x: (pts[0].x + pts[1].x) / 2, y: (pts[0].y + pts[1].y) / 2 - 8))
            }
        case .rect, .square:
            guard pts.count >= 2 else { return }
            let r = CGRect(x: min(pts[0].x, pts[1].x), y: min(pts[0].y, pts[1].y), width: abs(pts[1].x - pts[0].x), height: abs(pts[1].y - pts[0].y))
            path.addRect(r)
            ctx.stroke(path, with: .color(color), lineWidth: 2)
            let w = abs(s.points[1].x - s.points[0].x), h = abs(s.points[1].y - s.points[0].y)
            ctx.draw(Text("\(Units.num(w)) × \(Units.num(h))").font(.caption2), at: CGPoint(x: r.midX, y: r.midY))
        case .circle:
            guard pts.count >= 2 else { return }
            let rad = hypot(pts[1].x - pts[0].x, pts[1].y - pts[0].y)
            path.addEllipse(in: CGRect(x: pts[0].x - rad, y: pts[0].y - rad, width: rad * 2, height: rad * 2))
            ctx.stroke(path, with: .color(color), lineWidth: 2)
            let rmm = hypot(s.points[1].x - s.points[0].x, s.points[1].y - s.points[0].y)
            ctx.draw(Text("⌀\(Units.num(rmm * 2))").font(.caption2), at: pts[0])
        case .polygon:
            guard pts.count >= 3 else { return }
            path.move(to: pts[0]); for p in pts.dropFirst() { path.addLine(to: p) }; path.closeSubpath()
            ctx.stroke(path, with: .color(color), lineWidth: 2)
        }
    }

    private func drawDraft(_ ctx: inout GraphicsContext) {
        let pts = draft.map(toScreen)
        var p = Path(); p.move(to: pts[0]); for q in pts.dropFirst() { p.addLine(to: q) }
        ctx.stroke(p, with: .color(.blue), style: StrokeStyle(lineWidth: 1.5, dash: [5, 3]))
        for q in pts { ctx.fill(Path(ellipseIn: CGRect(x: q.x - 3, y: q.y - 3, width: 6, height: 6)), with: .color(.blue)) }
    }

    // MARK: التفاعل
    @State private var dragStartWorld: DrawingPoint?
    @State private var dragStartScreen: CGPoint = .zero
    @State private var panning = false

    private func handleChanged(_ v: DragGesture.Value, size: CGSize) {
        switch tool {
        case .select:
            if dragStartWorld == nil {
                dragStartScreen = v.startLocation
                dragStartWorld = toWorld(v.startLocation)
                // سحب نقطة من الشكل المحدد يعدّلها وحدها
                vertex = nil
                if let sel = selected, let s = shapes.first(where: { $0.id == sel }) {
                    vertex = s.points.indices.first { i in
                        if s.kind == .circle && i == 0 { return false }     // المركز يحرك الدائرة كلها
                        let q = toScreen(s.points[i])
                        return hypot(q.x - v.startLocation.x, q.y - v.startLocation.y) < 18
                    }
                }
                if vertex != nil { dragBase = shapes; panning = false }
                else if let hit = hitTest(v.startLocation) { selected = hit.id; dragBase = shapes; panning = false }
                else { selected = nil; panning = true; panStart = pan }
            }
            if panning { pan = CGSize(width: panStart.width + v.translation.width, height: panStart.height + v.translation.height) }
            else if let base = dragBase, let sel = selected, let i = shapes.firstIndex(where: { $0.id == sel }), let bi = base.firstIndex(where: { $0.id == sel }) {
                let dx = snapped(Double(v.translation.width) / zoom), dy = snapped(Double(v.translation.height) / zoom)
                if let k = vertex, base[bi].points.indices.contains(k) {
                    shapes[i].points[k] = toWorld(v.location)
                } else {
                    shapes[i].points = base[bi].points.map { DrawingPoint(x: $0.x + dx, y: $0.y + dy) }
                }
            }
        case .line, .rect, .square, .circle, .dim:
            if dragStartWorld == nil { dragStartWorld = toWorld(v.startLocation) }
            let a = dragStartWorld!
            var b = toWorld(v.location)
            if tool == .square { let d = max(abs(b.x - a.x), abs(b.y - a.y)); b = DrawingPoint(x: a.x + (b.x >= a.x ? d : -d), y: a.y + (b.y >= a.y ? d : -d)) }
            draft = [a, b]
        case .poly: break
        }
    }

    private func handleEnded(_ v: DragGesture.Value, size: CGSize) {
        defer { dragStartWorld = nil; dragBase = nil; panning = false }
        switch tool {
        case .select:
            if !panning, let base = dragBase, base != shapes { pushUndo(base); persist() }
        case .line, .rect, .square, .circle, .dim:
            guard draft.count == 2, draft[0] != draft[1] else { draft = []; return }
            let kind: DrawingShape.Kind = tool == .line ? .line : tool == .rect ? .rect : tool == .square ? .square : tool == .circle ? .circle : .dimension
            pushUndo(shapes)
            let s = DrawingShape(kind: kind, points: draft)
            shapes.append(s); selected = s.id; draft = []; persist()
        case .poly:
            if hypot(v.translation.width, v.translation.height) < 6 { draft.append(toWorld(v.location)) }
        }
    }

    private func snapped(_ d: Double) -> Double { snap ? (d / grid).rounded() * grid : d }

    private func hitTest(_ p: CGPoint) -> DrawingShape? {
        for s in shapes.reversed() {
            let pts = s.points.map(toScreen)
            switch s.kind {
            case .line, .dimension:
                if pts.count >= 2, distToSegment(p, pts[0], pts[1]) < 14 { return s }
            case .rect, .square:
                if pts.count >= 2, CGRect(x: min(pts[0].x, pts[1].x), y: min(pts[0].y, pts[1].y), width: abs(pts[1].x - pts[0].x), height: abs(pts[1].y - pts[0].y)).insetBy(dx: -10, dy: -10).contains(p) { return s }
            case .circle:
                if pts.count >= 2, hypot(p.x - pts[0].x, p.y - pts[0].y) <= hypot(pts[1].x - pts[0].x, pts[1].y - pts[0].y) + 10 { return s }
            case .polygon:
                var path = Path(); if let f = pts.first { path.move(to: f); pts.dropFirst().forEach { path.addLine(to: $0) }; path.closeSubpath() }
                if path.contains(p) { return s }
            }
        }
        return nil
    }

    private func distToSegment(_ p: CGPoint, _ a: CGPoint, _ b: CGPoint) -> CGFloat {
        let dx = b.x - a.x, dy = b.y - a.y
        let l2 = dx * dx + dy * dy
        if l2 == 0 { return hypot(p.x - a.x, p.y - a.y) }
        let t = max(0, min(1, ((p.x - a.x) * dx + (p.y - a.y) * dy) / l2))
        return hypot(p.x - (a.x + t * dx), p.y - (a.y + t * dy))
    }

    // MARK: التحرير
    private func pushUndo(_ s: [DrawingShape]) { undoStack.append(s); redoStack = [] }
    private func undo() { guard let last = undoStack.popLast() else { return }; redoStack.append(shapes); shapes = last; persist() }
    private func redo() { guard let n = redoStack.popLast() else { return }; undoStack.append(shapes); shapes = n; persist() }
    private func persist() { project.drawing = shapes }
    private func commitPolygon() {
        guard draft.count >= 3 else { return }
        pushUndo(shapes); let s = DrawingShape(kind: .polygon, points: draft); shapes.append(s); selected = s.id; draft = []; persist()
    }
    private func deleteSelected() { guard let sel = selected else { return }; pushUndo(shapes); shapes.removeAll { $0.id == sel }; selected = nil; persist() }
    private func duplicateSelected() {
        guard let sel = selected, let s = shapes.first(where: { $0.id == sel }) else { return }
        pushUndo(shapes)
        var c = s; c.id = UUID(); c.points = s.points.map { DrawingPoint(x: $0.x + 100, y: $0.y + 100) }
        shapes.append(c); selected = c.id; persist()
    }

    @ViewBuilder private func inspector(_ i: Int) -> some View {
        HStack {
            Button { rotate(i, 90) } label: { Label("تدوير 90°", systemImage: "rotate.right") }
            Button { scale(i, 1.1) } label: { Label("تكبير", systemImage: "arrow.up.left.and.arrow.down.right") }
            Button { scale(i, 1 / 1.1) } label: { Label("تصغير", systemImage: "arrow.down.right.and.arrow.up.left") }
            Button { align(i) } label: { Label("محاذاة للشبكة", systemImage: "squareshape.split.2x2.dotted") }
        }.font(.footnote).padding(8).frame(maxWidth: .infinity).background(Theme.surface)
    }

    private func center(_ pts: [DrawingPoint]) -> DrawingPoint {
        DrawingPoint(x: pts.map(\.x).reduce(0, +) / Double(pts.count), y: pts.map(\.y).reduce(0, +) / Double(pts.count))
    }
    private func rotate(_ i: Int, _ deg: Double) {
        pushUndo(shapes)
        let c = shapes[i].kind == .circle ? shapes[i].points[0] : center(shapes[i].points)
        let a = deg * .pi / 180
        // المستطيل/المربع يُحوَّل إلى مضلع عند التدوير حتى يبقى الشكل صحيحاً
        var pts = shapes[i].points
        if shapes[i].kind == .rect || shapes[i].kind == .square, pts.count == 2 {
            let p0 = pts[0], p1 = pts[1]
            pts = [p0, DrawingPoint(x: p1.x, y: p0.y), p1, DrawingPoint(x: p0.x, y: p1.y)]
            shapes[i].kind = .polygon
        }
        shapes[i].points = pts.map { p in
            let dx = p.x - c.x, dy = p.y - c.y
            return DrawingPoint(x: c.x + dx * cos(a) - dy * sin(a), y: c.y + dx * sin(a) + dy * cos(a))
        }
        persist()
    }
    private func scale(_ i: Int, _ f: Double) {
        pushUndo(shapes)
        // الدائرة تُكبَّر حول مركزها (النقطة الأولى)
        let c = shapes[i].kind == .circle ? shapes[i].points[0] : center(shapes[i].points)
        shapes[i].points = shapes[i].points.map { DrawingPoint(x: c.x + ($0.x - c.x) * f, y: c.y + ($0.y - c.y) * f) }
        persist()
    }
    private func align(_ i: Int) {
        pushUndo(shapes)
        shapes[i].points = shapes[i].points.map { DrawingPoint(x: ($0.x / grid).rounded() * grid, y: ($0.y / grid).rounded() * grid) }
        persist()
    }
}
