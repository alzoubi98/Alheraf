import SwiftUI
import SwiftData
import UIKit
import SceneKit
import Metal
import HirfaCore

enum ReportKind: String, CaseIterable, Identifiable {
    case full, cutList, materials, costs, profit, design, manufacturing, inventory
    var id: String { rawValue }
    var detail: String {
        switch self {
        case .full: return "التصميم والتصنيع والقص والمواد والتكاليف"
        case .cutList: return "توزيع القطع على الألواح وترتيب القص"
        case .materials: return "المواد والإكسسوارات المطلوبة"
        case .costs: return "البنود والإجمالي وسعر البيع"
        case .profit: return "المتوقع مقابل الفعلي"
        case .design: return "صورة التصميم والقياسات"
        case .manufacturing: return "رسومات القطع وخطوات التنفيذ"
        case .inventory: return "الأرصدة وقيمتها"
        }
    }
    var title: String {
        switch self {
        case .full: return "تقرير المشروع الكامل"
        case .cutList: return "تقرير قائمة القص"
        case .materials: return "تقرير المواد"
        case .costs: return "تقرير التكاليف"
        case .profit: return "تقرير الأرباح"
        case .design: return "تقرير التصميم"
        case .manufacturing: return "تقرير التصنيع والتجميع"
        case .inventory: return "تقرير المخزون"
        }
    }
}

struct ReportsView: View {
    @Environment(\.modelContext) private var ctx
    let project: Project
    @Query private var stock: [InventoryItem]
    @State private var shareURL: URL?
    @State private var showShare = false

    var body: some View {
        List {
        Section("PDF") {
        ForEach(ReportKind.allCases) { k in
            Button {
                let data = PDFReport.make(kind: k, project: project, stock: stock)
#if targetEnvironment(simulator)
                if ProcessInfo.processInfo.arguments.contains("-dumpPDF") {
                    try? data.write(to: URL(fileURLWithPath: "/tmp/shots/report.pdf"))
                }
#endif
                let name = "\(k.rawValue)-\(project.name.filter { $0.isLetter || $0.isNumber }).pdf"
                let url = FileManager.default.temporaryDirectory.appendingPathComponent(name)
                try? data.write(to: url)
                shareURL = url; showShare = true
            } label: {
                HStack(spacing: 12) {
                    IconTile(name: "doc.richtext")
                    VStack(alignment: .leading, spacing: 2) {
                        Text(k.title).font(.body.weight(.medium)).foregroundStyle(Theme.ink)
                        Text(k.detail).font(.caption).foregroundStyle(Theme.inkSoft)
                    }
                    Spacer()
                    Image(systemName: "square.and.arrow.up").foregroundStyle(Theme.accent)
                }
            }
        }
        }
        Section("CSV (لفتحها في Excel)") {
            Button { shareCSV(partsRows, name: "parts.csv") } label: { Label("قائمة القطع", systemImage: "tablecells") }
                .disabled(partsRows.count < 2)
            Button { shareCSV(materialRows, name: "materials.csv") } label: { Label("المواد والتكاليف", systemImage: "tablecells") }
                .disabled(materialRows.count < 2)
        }
        }
        .hirfaScreen()
        .navigationTitle("التقارير")
        .disabled(SyncStatus.shared.isBusy(project))
        .overlay { if SyncStatus.shared.isBusy(project) { ProgressView("جارٍ تحديث الأرقام…") } }
        .task { await ProjectSync.refresh(project, ctx) }
        .sheet(isPresented: $showShare) { if let u = shareURL { ShareSheet(items: [u]) } }
    }
}

extension ReportsView {
    private var partsRows: [[String]] {
        let u = Units.short(Units.current)
        var rows = [["الخزانة", "القطعة", "الكمية", "الطول (\(u))", "العرض (\(u))", "السماكة (\(u))", "الخامة"]]
        var cabinets: [Cabinet] = []
        if project.kind == .kitchen, let k = project.kitchen { cabinets = KitchenGenerator.cabinets(k) }
        else if let c = project.cabinet { cabinets = [c] }
        for c in cabinets {
            for p in c.parts() {
                rows.append([c.name, p.name, "\(p.quantity)", Units.num(p.length), Units.num(p.width), Units.num(p.thickness), c.materialName])
            }
        }
        // قطع أضيفت يدوياً في التقطيع
        if cabinets.isEmpty {
            for p in project.cutParts {
                rows.append(["", p.name, "\(p.quantity)", Units.num(p.length), Units.num(p.width), p.thickness.map(Units.num) ?? "", ""])
            }
        }
        return rows
    }

    private var materialRows: [[String]] {
        let f = { (v: Double) in NumberParser.format(v, maxFractionDigits: 2) }
        return [["البند", "الفئة", "الكمية", "السعر", "الإجمالي", "الفعلي", "العملة"]] + project.costItems.map {
            [$0.name, $0.category.arabicName, f($0.quantity), f($0.unitPrice), f($0.total), $0.actualTotal.map(f) ?? "", project.currency]
        }
    }

    private func shareCSV(_ rows: [[String]], name: String) {
        guard let url = DrawingExport.file(Data(CSV.make(rows).utf8), name: name) else { return }
        shareURL = url; showShare = true
    }
}

struct ShareSheet: UIViewControllerRepresentable {
    let items: [Any]
    func makeUIViewController(context: Context) -> UIActivityViewController { UIActivityViewController(activityItems: items, applicationActivities: nil) }
    func updateUIViewController(_ vc: UIActivityViewController, context: Context) {}
}

/// مولّد PDF باستخدام UIGraphicsPDFRenderer + NSAttributedString (يدعم العربية وRTL بشكل صحيح عبر CoreText).
enum PDFReport {
    static let pageW: CGFloat = 595, pageH: CGFloat = 842, margin: CGFloat = 40

    private final class Writer {
        let ctx: UIGraphicsPDFRendererContext
        var y: CGFloat = margin
        init(_ c: UIGraphicsPDFRendererContext) { ctx = c; ctx.beginPage() }

        func para(_ text: String, size: CGFloat = 12, bold: Bool = false, color: UIColor = .black, align: NSTextAlignment = .right) {
            let ps = NSMutableParagraphStyle()
            ps.alignment = align
            ps.baseWritingDirection = .rightToLeft
            let attrs: [NSAttributedString.Key: Any] = [
                .font: bold ? UIFont.boldSystemFont(ofSize: size) : UIFont.systemFont(ofSize: size),
                .foregroundColor: color, .paragraphStyle: ps]
            let s = NSAttributedString(string: text, attributes: attrs)
            let w = pageW - 2 * margin
            let h = ceil(s.boundingRect(with: CGSize(width: w, height: .greatestFiniteMagnitude), options: [.usesLineFragmentOrigin], context: nil).height) + 4
            if y + h > pageH - margin { ctx.beginPage(); y = margin }
            s.draw(in: CGRect(x: margin, y: y, width: w, height: h))
            y += h
        }

        /// ترويسة بلون الجوز مع تدريج المسطرة.
        func header(title: String, company: String) {
            let walnut = UIColor(red: 0.20, green: 0.15, blue: 0.11, alpha: 1)
            let brass = UIColor(red: 0.86, green: 0.66, blue: 0.40, alpha: 1)
            let band = CGRect(x: margin, y: y, width: pageW - 2 * margin, height: 64)
            walnut.setFill(); UIBezierPath(roundedRect: band, cornerRadius: 6).fill()
            brass.setFill()
            var x = band.maxX - 10
            var i = 0
            while x > band.minX + 10 {
                UIRectFill(CGRect(x: x, y: band.maxY - (i % 5 == 0 ? 10 : 6), width: 0.6, height: i % 5 == 0 ? 10 : 6))
                x -= 6; i += 1
            }
            let ps = NSMutableParagraphStyle(); ps.alignment = .right; ps.baseWritingDirection = .rightToLeft
            (title as NSString).draw(in: band.insetBy(dx: 14, dy: 12),
                                     withAttributes: [.font: UIFont.boldSystemFont(ofSize: 20), .foregroundColor: UIColor.white, .paragraphStyle: ps])
            if !company.isEmpty {
                let left = NSMutableParagraphStyle(); left.alignment = .left; left.baseWritingDirection = .rightToLeft
                (company as NSString).draw(in: CGRect(x: band.minX + 14, y: band.minY + 16, width: band.width / 2.5, height: 30),
                                           withAttributes: [.font: UIFont.systemFont(ofSize: 11), .foregroundColor: brass, .paragraphStyle: left])
            }
            y = band.maxY + 14
        }

        func row(_ cols: [String], widths: [CGFloat], bold: Bool = false) {
            let total = pageW - 2 * margin
            let font = bold ? UIFont.boldSystemFont(ofSize: 10) : UIFont.systemFont(ofSize: 10)
            let ps = NSMutableParagraphStyle(); ps.alignment = .right; ps.baseWritingDirection = .rightToLeft
            let attrs: [NSAttributedString.Key: Any] = [.font: font, .paragraphStyle: ps]
            var maxH: CGFloat = 14
            let strs = cols.map { NSAttributedString(string: $0, attributes: attrs) }
            for (i, s) in strs.enumerated() {
                let h = ceil(s.boundingRect(with: CGSize(width: total * widths[i] - 6, height: .greatestFiniteMagnitude), options: [.usesLineFragmentOrigin], context: nil).height) + 6
                maxH = max(maxH, h)
            }
            if y + maxH > pageH - margin { ctx.beginPage(); y = margin }
            if bold {
                UIColor(red: 0.95, green: 0.91, blue: 0.84, alpha: 1).setFill()
                UIRectFill(CGRect(x: margin, y: y, width: total, height: maxH))
            }
            // RTL: العمود الأول يظهر في أقصى اليمين
            var x = pageW - margin
            for (i, s) in strs.enumerated() {
                let cw = total * widths[i]
                x -= cw
                s.draw(in: CGRect(x: x + 3, y: y + 3, width: cw - 6, height: maxH - 3))
                UIColor(red: 0.82, green: 0.78, blue: 0.72, alpha: 1).setStroke()
                UIBezierPath(rect: CGRect(x: x, y: y, width: cw, height: maxH)).stroke()
            }
            y += maxH
        }

        func image(_ img: UIImage, maxH: CGFloat = 250) {
            let w = pageW - 2 * margin
            let ratio = img.size.height / max(1, img.size.width)
            var h = w * ratio, dw = w
            if h > maxH { h = maxH; dw = h / ratio }
            if y + h > pageH - margin { ctx.beginPage(); y = margin }
            img.draw(in: CGRect(x: pageW - margin - dw, y: y, width: dw, height: h))
            y += h + 8
        }
        func gap(_ g: CGFloat = 8) { y += g }
    }

    static func make(kind: ReportKind, project p: Project, stock: [InventoryItem]) -> Data {
        let r = UIGraphicsPDFRenderer(bounds: CGRect(x: 0, y: 0, width: pageW, height: pageH))
        return r.pdfData { c in
            let w = Writer(c)
            w.header(title: kind.title, company: Prefs.companyName)
            if kind != .inventory {
                w.para("المشروع: \(p.name) — \(p.kind.arabicName)")
                if !p.client.isEmpty { w.para("العميل: \(p.client)") }
                w.para("التاريخ: \(Date().formatted(date: .long, time: .omitted))", size: 10, color: .gray)
            }
            w.gap(10)
            switch kind {
            case .full:
                design(w, p); manufacturing(w, p); cut(w, p); materials(w, p); costs(w, p)
            case .cutList: cut(w, p)
            case .materials: materials(w, p)
            case .costs: costs(w, p)
            case .profit: profit(w, p)
            case .design: design(w, p)
            case .manufacturing: manufacturing(w, p)
            case .inventory: inventory(w, stock)
            }
        }
    }

    private static func n(_ v: Double) -> String { NumberParser.format(v, maxFractionDigits: 2) }
    private static func len(_ v: Double) -> String { Units.num(v) }

    private static func design(_ w: Writer, _ p: Project) {
        w.para("التصميم والقياسات", size: 15, bold: true)
        if let img = snapshot(of: p) { w.image(img) }
        if let c = p.cabinet {
            w.para("الأبعاد: \(len(c.width)) × \(len(c.height)) × \(Units.text(c.depth)) — سماكة \(Units.text(c.thickness)) — الأقسام \(c.sections.count)")
            w.row(["القطعة", "الكمية", "الطول", "العرض", "السماكة"], widths: [0.34, 0.12, 0.18, 0.18, 0.18], bold: true)
            for part in c.parts() { w.row([part.name, "\(part.quantity)", len(part.length), len(part.width), len(part.thickness)], widths: [0.34, 0.12, 0.18, 0.18, 0.18]) }
            w.para("المفصلات: \(c.hingeCount) — الأدراج: \(c.drawerCount)", size: 10)
        }
        if let k = p.kitchen {
            w.para("المطبخ: \(Units.text(k.room.wall1Length)) × \(Units.text(k.room.wall2Length)) — \(k.units.count) وحدة")
            w.row(["الوحدة", "العرض", "الارتفاع", "العمق"], widths: [0.37, 0.21, 0.21, 0.21], bold: true)
            for u in k.units { w.row([u.name, len(u.width), len(u.height), len(u.depth)], widths: [0.37, 0.21, 0.21, 0.21]) }
        }
        let dr = p.drawing
        if !dr.isEmpty, let img = drawingImage(dr) { w.para("الرسم الهندسي", size: 13, bold: true); w.image(img) }
        w.gap()
    }

    private static func manufacturing(_ w: Writer, _ p: Project) {
        w.para("التصنيع والتجميع", size: 15, bold: true)
        let cabinets: [Cabinet]
        if p.kind == .kitchen, let k = p.kitchen { cabinets = KitchenGenerator.cabinets(k) }
        else if let c = p.cabinet { cabinets = [c] }
        else { w.para("لا يوجد تصميم.", color: .gray); return }
        for c in cabinets {
            let plan = ManufacturingPlan.make(c)
            w.para("\(c.name) — \(len(c.width)) × \(len(c.height)) × \(Units.text(c.depth))", size: 13, bold: true)
            w.para("مفصلات: \(plan.hingeCount) — أزواج سكك: \(plan.slidePairs) — حوامل رفوف: \(plan.shelfPins) — تلبيس: \(n(plan.bandingLength / 1000)) م")
            for panel in plan.panels {
                w.para("\(panel.code) — \(panel.name) — \(len(panel.width)) × \(len(panel.height)) × \(Units.text(panel.thickness)) — العدد \(panel.quantity)", size: 11, bold: true)
                w.image(PanelRenderer.image(panel), maxH: 200)
            }
            w.para("خطوات التصنيع", size: 12, bold: true)
            for (i, step) in plan.manufacturingSteps.enumerated() { w.para("\(i + 1). \(step)", size: 11) }
            w.para("خطوات التجميع", size: 12, bold: true)
            for (i, step) in plan.assemblySteps.enumerated() { w.para("\(i + 1). \(step)", size: 11) }
            w.gap()
        }
    }

    private static func cut(_ w: Writer, _ p: Project) {
        w.para("قائمة القص", size: 15, bold: true)
        w.para("القياسات بوحدة: \(Units.short(Units.current))", size: 10, color: .gray)
        let ls = p.cutLayouts
        if ls.isEmpty { w.para("لم يتم تشغيل التقطيع بعد.", color: .gray); return }
        let used = ls.reduce(0) { $0 + $1.usedArea }, total = ls.reduce(0) { $0 + $1.totalArea }
        w.para("الألواح: \(ls.count) — الهدر: \(n(WoodworkMath.wastePercent(usedArea: used, totalArea: total)))% — التكلفة: \(n(ls.reduce(0) { $0 + $1.sheet.price })) \(p.currency)")
        for l in ls {
            w.para("اللوح \(l.id) \(l.sheet.offcutID == nil ? "" : "(من البقايا) ")— \(l.sheet.label ?? "") \(Units.text(l.sheet.thickness)) — \(len(l.sheet.length)) × \(Units.text(l.sheet.width)) — هدر \(n(l.wastePercent))%", size: 12, bold: true)
            w.image(layoutImage(l), maxH: 170)
            w.row(["الترتيب", "القطعة", "الطول", "العرض", "X", "Y"], widths: [0.12, 0.28, 0.15, 0.15, 0.15, 0.15], bold: true)
            for pl in l.placements { w.row(["\(pl.cutOrder)", pl.name + (pl.rotated ? " ↻" : ""), len(pl.length), len(pl.width), len(pl.x), len(pl.y)], widths: [0.12, 0.28, 0.15, 0.15, 0.15, 0.15]) }
            w.gap()
        }
    }

    private static func materials(_ w: Writer, _ p: Project) {
        w.para("المواد المطلوبة", size: 15, bold: true)
        let reqs = p.requirements
        let items = p.costItems.filter { $0.category.isMaterial || $0.category.isAccessory }
        if reqs.isEmpty && items.isEmpty { w.para("لا توجد مواد مسجلة.", color: .gray) }
        for r in reqs { w.row([r.name, n(r.needed)], widths: [0.7, 0.3]) }
        if !items.isEmpty {
            w.gap(); w.para("المواد والإكسسوارات", size: 12, bold: true)
            w.row(["البند", "الفئة", "الكمية"], widths: [0.5, 0.3, 0.2], bold: true)
            for i in items { w.row([i.name, i.category.arabicName, n(i.quantity)], widths: [0.5, 0.3, 0.2]) }
        }
        w.gap()
    }

    private static func costs(_ w: Writer, _ p: Project) {
        w.para("التكاليف", size: 15, bold: true)
        let s = CostCalculator.summarize(items: p.costItems, profitPercent: p.profitPercent, taxPercent: Prefs.taxPercent)
        w.row(["البند", "الفئة", "الكمية", "السعر", "الإجمالي"], widths: [0.28, 0.2, 0.14, 0.18, 0.2], bold: true)
        for i in p.costItems { w.row([i.name, i.category.arabicName, n(i.quantity), n(i.unitPrice), n(i.total)], widths: [0.28, 0.2, 0.14, 0.18, 0.2]) }
        w.gap()
        let c = p.currency
        w.para("المواد: \(n(s.materials)) \(c) — الإكسسوارات: \(n(s.accessories)) \(c) — الأجور: \(n(s.labor)) \(c) — أخرى: \(n(s.other)) \(c)")
        w.para("إجمالي التكلفة: \(n(s.totalCost)) \(c)", bold: true)
        w.para("نسبة الربح: \(n(p.profitPercent))% = \(n(s.profit)) \(c)")
        if s.tax > 0 { w.para("الضريبة: \(n(s.tax)) \(c)") }
        w.para("السعر النهائي: \(n(s.sellingPrice)) \(c)", size: 14, bold: true)
        w.gap()
    }

    private static func profit(_ w: Writer, _ p: Project) {
        let items = p.costItems
        if items.isEmpty { w.para("لا توجد بنود تكلفة.", color: .gray); return }
        let s = CostCalculator.summarize(items: items, profitPercent: p.profitPercent, taxPercent: Prefs.taxPercent)
        let a = CostCalculator.actuals(items: items, summary: s)
        let c = p.currency
        w.row(["", "المتوقع", "حسب الفعلي"], widths: [0.4, 0.3, 0.3], bold: true)
        w.row(["التكلفة", "\(n(s.totalCost)) \(c)", "\(n(a.cost)) \(c)"], widths: [0.4, 0.3, 0.3])
        w.row(["الربح", "\(n(s.profit)) \(c)", "\(n(a.profit)) \(c)"], widths: [0.4, 0.3, 0.3])
        w.gap()
        w.para("سعر البيع: \(n(s.sellingPrice)) \(c)", bold: true)
        w.para("بنود سُجلت قيمها الفعلية: \(a.recorded) من \(items.count)", size: 10, color: .gray)
    }

    private static func inventory(_ w: Writer, _ stock: [InventoryItem]) {
        w.row(["المادة", "الكمية", "الوحدة", "السعر", "القيمة"], widths: [0.3, 0.15, 0.15, 0.2, 0.2], bold: true)
        for i in stock { w.row([i.name, n(i.quantity), i.unitName, n(i.unitPrice), n(i.quantity * i.unitPrice)], widths: [0.3, 0.15, 0.15, 0.2, 0.2]) }
        w.gap()
        w.para("إجمالي قيمة المخزون: \(n(InventoryLogic.totalValue(stock.map(\.entry)))) \(Prefs.currency)", bold: true)
    }

    // MARK: صور
    private static func layoutImage(_ l: SheetLayout) -> UIImage {
        let W: CGFloat = 520, H = W * l.sheet.width / max(1, l.sheet.length)
        let s = W / l.sheet.length
        return UIGraphicsImageRenderer(size: CGSize(width: W, height: H)).image { c in
            UIColor(white: 0.9, alpha: 1).setFill(); c.fill(CGRect(x: 0, y: 0, width: W, height: H))
            for p in l.placements {
                let r = CGRect(x: p.x * s, y: p.y * s, width: p.length * s, height: p.width * s)
                UIColor(hue: CGFloat(abs(p.name.hashValue) % 360) / 360, saturation: 0.4, brightness: 0.95, alpha: 1).setFill(); c.fill(r)
                UIColor.black.setStroke(); c.stroke(r)
                ("\(p.cutOrder)" as NSString).draw(at: CGPoint(x: r.minX + 3, y: r.minY + 2), withAttributes: [.font: UIFont.systemFont(ofSize: 9)])
            }
        }
    }

    private static func drawingImage(_ shapes: [DrawingShape]) -> UIImage? {
        let xs = shapes.flatMap { $0.points.map(\.x) }, ys = shapes.flatMap { $0.points.map(\.y) }
        guard let x0 = xs.min(), let x1 = xs.max(), let y0 = ys.min(), let y1 = ys.max(), x1 > x0 || y1 > y0 else { return nil }
        let W: CGFloat = 520
        let s = (W - 40) / max(1, x1 - x0, (y1 - y0))
        let H = (y1 - y0) * s + 40
        return UIGraphicsImageRenderer(size: CGSize(width: W, height: max(60, H))).image { c in
            UIColor.black.setStroke()
            func pt(_ p: DrawingPoint) -> CGPoint { CGPoint(x: (p.x - x0) * s + 20, y: (p.y - y0) * s + 20) }
            for sh in shapes {
                let path = UIBezierPath(); let q = sh.points.map(pt)
                switch sh.kind {
                case .line, .dimension: if q.count >= 2 { path.move(to: q[0]); path.addLine(to: q[1]) }
                case .rect, .square: if q.count >= 2 { path.append(UIBezierPath(rect: CGRect(x: min(q[0].x, q[1].x), y: min(q[0].y, q[1].y), width: abs(q[1].x - q[0].x), height: abs(q[1].y - q[0].y)))) }
                case .circle: if q.count >= 2 { let r = hypot(q[1].x - q[0].x, q[1].y - q[0].y); path.append(UIBezierPath(ovalIn: CGRect(x: q[0].x - r, y: q[0].y - r, width: 2 * r, height: 2 * r))) }
                case .polygon: if let f = q.first { path.move(to: f); q.dropFirst().forEach { path.addLine(to: $0) }; path.close() }
                }
                path.stroke()
            }
        }
    }

    /// صورة مجسمة حقيقية من SceneKit للتصميم (إن وُجد).
    private static func snapshot(of p: Project) -> UIImage? {
        let scene = SceneBuilder.baseScene()
        let color = UIColor(Color(hex: "#C8A97E"))
        var target = SCNVector3Zero; var dist: Float = 4
        if let c = p.cabinet, p.kind != .kitchen {
            SceneBuilder.replaceRoot(in: scene, with: SceneBuilder.cabinetNode(c, color: color, front: color.shaded(0.93), options: SceneOptions()))
            target = SCNVector3(0, Float(c.height) / 2000, 0); dist = Float(max(c.height, c.width)) / 1000 * 1.9
        } else if let k = p.kitchen {
            SceneBuilder.replaceRoot(in: scene, with: SceneBuilder.kitchenNode(k, color: color, front: color.shaded(0.93), counter: UIColor(white: 0.27, alpha: 1), options: SceneOptions()))
            target = SCNVector3(Float(k.room.wall1Length) / 2000, 0.6, Float(max(k.room.wall2Length, k.room.width, 2000)) / 4000)
            dist = Float(max(k.room.wall1Length, k.room.wall2Length, 3000)) / 1000 * 1.5
        } else { return nil }
        guard let cam = scene.rootNode.childNode(withName: "camera", recursively: false) else { return nil }
        cam.position = SCNVector3(target.x + dist * 0.4, target.y + dist * 0.3, target.z + dist * 0.9)
        cam.look(at: target)
        let r = SCNRenderer(device: MTLCreateSystemDefaultDevice(), options: nil)
        r.scene = scene; r.pointOfView = cam
        return r.snapshot(atTime: 0, with: CGSize(width: 900, height: 600), antialiasingMode: .multisampling4X)
    }
}
