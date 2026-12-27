import SwiftUI
import UIKit
import HirfaCore

/// رسم المساقط والرسم الهندسي إلى PDF بخطوط متجهة.
enum DrawingExport {
    static let page = CGRect(x: 0, y: 0, width: 595, height: 842)

    private static func text(_ s: String, at c: CGPoint, size: CGFloat = 11) {
        let a: [NSAttributedString.Key: Any] = [.font: UIFont.systemFont(ofSize: size), .foregroundColor: UIColor.black]
        let b = (s as NSString).size(withAttributes: a)
        (s as NSString).draw(at: CGPoint(x: c.x - b.width / 2, y: c.y - b.height / 2), withAttributes: a)
    }

    static func drawProjection(_ cab: Cabinet, view: ProjectionView, fronts: Bool, in box: CGRect) {
        let p = cab.projection(view, fronts: fronts)
        let s = min((box.width - 80) / CGFloat(max(1, p.width)), (box.height - 80) / CGFloat(max(1, p.height)))
        let w = CGFloat(p.width) * s, h = CGFloat(p.height) * s
        let x0 = box.midX - w / 2, y0 = box.midY - h / 2
        for r in p.rects {
            let path = UIBezierPath(rect: CGRect(x: x0 + CGFloat(r.x) * s, y: y0 + h - CGFloat(r.y + r.height) * s,
                                                 width: CGFloat(r.width) * s, height: CGFloat(r.height) * s))
            path.lineWidth = r.dashed ? 0.6 : 1
            if r.dashed { path.setLineDash([5, 3], count: 2, phase: 0); UIColor.systemBlue.setStroke() }
            else { UIColor.black.setStroke() }
            path.stroke()
        }
        // خطوط المقاس الكلي
        let dim = UIBezierPath()
        dim.move(to: CGPoint(x: x0, y: y0 + h + 16)); dim.addLine(to: CGPoint(x: x0 + w, y: y0 + h + 16))
        dim.move(to: CGPoint(x: x0 - 16, y: y0)); dim.addLine(to: CGPoint(x: x0 - 16, y: y0 + h))
        for x in [x0, x0 + w] { dim.move(to: CGPoint(x: x, y: y0 + h + 12)); dim.addLine(to: CGPoint(x: x, y: y0 + h + 20)) }
        for y in [y0, y0 + h] { dim.move(to: CGPoint(x: x0 - 20, y: y)); dim.addLine(to: CGPoint(x: x0 - 12, y: y)) }
        dim.lineWidth = 0.6; UIColor.darkGray.setStroke(); dim.stroke()
        text(Units.text(p.width), at: CGPoint(x: box.midX, y: y0 + h + 28))
        text(Units.text(p.height), at: CGPoint(x: x0 - 16, y: y0 - 12))
        text("المسقط ال\(view.arabicName)", at: CGPoint(x: box.midX, y: box.minY + 12), size: 14)
    }

    static func image(_ cab: Cabinet, view: ProjectionView, fronts: Bool) -> UIImage {
        let box = CGRect(x: 0, y: 0, width: 500, height: 500)
        return UIGraphicsImageRenderer(size: box.size).image { c in
            UIColor.white.setFill(); c.fill(box)
            drawProjection(cab, view: view, fronts: fronts, in: box)
        }
    }

    static func projectionsPDF(_ cab: Cabinet, fronts: Bool) -> Data {
        UIGraphicsPDFRenderer(bounds: page).pdfData { c in
            for v in ProjectionView.allCases {
                c.beginPage()
                text(cab.name, at: CGPoint(x: page.midX, y: 30), size: 16)
                drawProjection(cab, view: v, fronts: fronts, in: page.insetBy(dx: 30, dy: 60))
            }
        }
    }

    static func shapesPDF(_ shapes: [DrawingShape], title: String) -> Data {
        UIGraphicsPDFRenderer(bounds: page).pdfData { c in
            c.beginPage()
            text(title, at: CGPoint(x: page.midX, y: 30), size: 16)
            // الدائرة تُحسب بحدودها الكاملة
            let pts: [DrawingPoint] = shapes.flatMap { s -> [DrawingPoint] in
                guard s.kind == .circle, s.points.count >= 2 else { return s.points }
                let o = s.points[0], r = hypot(s.points[1].x - o.x, s.points[1].y - o.y)
                return [DrawingPoint(x: o.x - r, y: o.y - r), DrawingPoint(x: o.x + r, y: o.y + r)]
            }
            guard let x0 = pts.map(\.x).min(), let x1 = pts.map(\.x).max(),
                  let y0 = pts.map(\.y).min(), let y1 = pts.map(\.y).max() else { return }
            let box = page.insetBy(dx: 50, dy: 80)
            let s = min(box.width / CGFloat(max(1, x1 - x0)), box.height / CGFloat(max(1, y1 - y0)))
            func pt(_ p: DrawingPoint) -> CGPoint { CGPoint(x: box.minX + CGFloat(p.x - x0) * s, y: box.minY + CGFloat(p.y - y0) * s) }
            func length(_ a: DrawingPoint, _ b: DrawingPoint) -> Double { hypot(b.x - a.x, b.y - a.y) }
            for sh in shapes {
                let q = sh.points.map(pt)
                guard q.count >= 2 else { continue }
                let path = UIBezierPath()
                switch sh.kind {
                case .line, .dimension:
                    path.move(to: q[0]); path.addLine(to: q[1])
                    if sh.kind == .dimension { path.setLineDash([4, 3], count: 2, phase: 0) }
                    text(Units.text(length(sh.points[0], sh.points[1])), at: CGPoint(x: (q[0].x + q[1].x) / 2, y: (q[0].y + q[1].y) / 2 - 8), size: 9)
                case .rect, .square:
                    let r = CGRect(x: min(q[0].x, q[1].x), y: min(q[0].y, q[1].y), width: abs(q[1].x - q[0].x), height: abs(q[1].y - q[0].y))
                    path.append(UIBezierPath(rect: r))
                    text("\(Units.num(abs(sh.points[1].x - sh.points[0].x))) × \(Units.num(abs(sh.points[1].y - sh.points[0].y)))", at: CGPoint(x: r.midX, y: r.midY), size: 9)
                case .circle:
                    let r = hypot(q[1].x - q[0].x, q[1].y - q[0].y)
                    path.append(UIBezierPath(ovalIn: CGRect(x: q[0].x - r, y: q[0].y - r, width: 2 * r, height: 2 * r)))
                    text("⌀\(Units.num(length(sh.points[0], sh.points[1]) * 2))", at: q[0], size: 9)
                case .polygon:
                    path.move(to: q[0]); for p in q.dropFirst() { path.addLine(to: p) }; path.close()
                }
                path.lineWidth = 1; UIColor.black.setStroke(); path.stroke()
            }
        }
    }

    /// يكتب الملف مؤقتاً لمشاركته.
    static func file(_ data: Data, name: String) -> URL? {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(name)
        return (try? data.write(to: url)) == nil ? nil : url
    }
}

struct SharedFile: Identifiable { let id = UUID(); let url: URL }

/// المساقط الأمامية والجانبية والعلوية من تصميم الخزانة أو وحدات المطبخ.
struct ProjectionsView: View {
    let project: Project
    @State private var unit = 0
    @State private var fronts = true
    @State private var share: SharedFile?

    private var cabinets: [Cabinet] {
        if project.kind == .kitchen, let k = project.kitchen { return KitchenGenerator.cabinets(k) }
        return project.cabinet.map { [$0] } ?? []
    }

    var body: some View {
        ScrollView {
            if let c = cabinets[safe: unit] {
                VStack(spacing: 12) {
                    if cabinets.count > 1 {
                        Picker("الوحدة", selection: $unit) {
                            ForEach(Array(cabinets.enumerated()), id: \.offset) { i, c in Text("\(i + 1). \(c.name)").tag(i) }
                        }
                    }
                    Toggle("إظهار الأبواب وواجهات الأدراج", isOn: $fronts)
                    ForEach(ProjectionView.allCases, id: \.self) { v in
                        Image(uiImage: DrawingExport.image(c, view: v, fronts: fronts)).resizable().scaledToFit()
                            .environment(\.layoutDirection, .leftToRight)
                    }
                    Button {
                        share = DrawingExport.file(DrawingExport.projectionsPDF(c, fronts: fronts), name: "projections.pdf").map(SharedFile.init)
                    } label: { Label("تصدير المساقط PDF", systemImage: "square.and.arrow.up") }
                        .buttonStyle(.borderedProminent)
                }.padding()
            } else {
                ContentUnavailableView("لا يوجد تصميم", systemImage: "cabinet", description: Text("صمم خزانة أو مطبخاً أولاً"))
            }
        }
        .hirfaScreen()
        .navigationTitle("المساقط")
        .sheet(item: $share) { ShareSheet(items: [$0.url]) }
    }
}
