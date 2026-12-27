import SwiftUI
import UIKit
import HirfaCore

/// رسم التقسيم: الأقسام والقواطع مع مقاس كل قسم وبعد كل قاطع عن البداية.
enum DivisionRenderer {
    static func image(total: Double, count: Int, divider: Double, section: Double) -> UIImage {
        // ارتفاع سطر لكل قاطع في الأسفل حتى لا تتزاحم الأرقام
        let marks = DivisionLayout.dividerStarts(count: count, section: section, dividerThickness: divider)
        let width: CGFloat = 900
        let barX: CGFloat = 70, barW = width - 2 * barX
        let barY: CGFloat = 150, barH: CGFloat = 260
        let rowH: CGFloat = 30
        let height = barY + barH + 80 + CGFloat(marks.count) * rowH + 30
        let s = barW / CGFloat(max(1, total))

        func text(_ string: String, at c: CGPoint, size: CGFloat, color: UIColor = .black) {
            let a: [NSAttributedString.Key: Any] = [.font: UIFont.monospacedDigitSystemFont(ofSize: size, weight: .semibold), .foregroundColor: color]
            let b = (string as NSString).size(withAttributes: a)
            (string as NSString).draw(at: CGPoint(x: c.x - b.width / 2, y: c.y - b.height / 2), withAttributes: a)
        }
        func line(_ a: CGPoint, _ b: CGPoint, color: UIColor = .darkGray, width: CGFloat = 1.5) {
            let p = UIBezierPath()
            p.move(to: a); p.addLine(to: b); p.lineWidth = width
            color.setStroke(); p.stroke()
        }
        func dimension(from x0: CGFloat, to x1: CGFloat, y: CGFloat, color: UIColor = .darkGray) {
            line(CGPoint(x: x0, y: y), CGPoint(x: x1, y: y), color: color)
            for x in [x0, x1] { line(CGPoint(x: x, y: y - 8), CGPoint(x: x, y: y + 8), color: color) }
        }

        let format = UIGraphicsImageRendererFormat()
        format.scale = 3
        return UIGraphicsImageRenderer(size: CGSize(width: width, height: height), format: format).image { ctx in
            UIColor.white.setFill(); ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))

            // المقاس الكلي
            dimension(from: barX, to: barX + barW, y: 60)
            text("المسافة الكلية \(Units.text(total))", at: CGPoint(x: width / 2, y: 32), size: 26)

            UIColor(red: 0.95, green: 0.90, blue: 0.82, alpha: 1).setFill()
            ctx.fill(CGRect(x: barX, y: barY, width: barW, height: barH))
            UIColor(red: 0.55, green: 0.33, blue: 0.13, alpha: 1).setFill()
            for start in marks {
                ctx.fill(CGRect(x: barX + CGFloat(start) * s, y: barY, width: max(2, CGFloat(divider) * s), height: barH))
            }
            UIColor.black.setStroke()
            let border = UIBezierPath(rect: CGRect(x: barX, y: barY, width: barW, height: barH))
            border.lineWidth = 2
            border.stroke()

            // مقاس كل قسم؛ عند ضيق الأقسام تتناوب الأرقام وتُدار
            let cell = CGFloat(section) * s
            for i in 0..<count {
                let x0 = barX + CGFloat(Double(i) * (section + divider)) * s
                dimension(from: x0, to: x0 + cell, y: barY - 24)
                let center = CGPoint(x: x0 + cell / 2, y: barY + barH / 2)
                if cell >= 90 {
                    text(Units.num(section), at: center, size: 24)
                    text("\(i + 1)", at: CGPoint(x: center.x, y: barY + 24), size: 18, color: .darkGray)
                } else if cell >= 18 {
                    ctx.cgContext.saveGState()
                    ctx.cgContext.translateBy(x: center.x, y: center.y)
                    ctx.cgContext.rotate(by: -.pi / 2)
                    text(Units.num(section), at: .zero, size: min(20, cell * 0.8))
                    ctx.cgContext.restoreGState()
                }
            }

            // بعد بداية كل قاطع عن طرف البداية (اليسار)
            let brown = UIColor(red: 0.55, green: 0.33, blue: 0.13, alpha: 1)
            for (i, start) in marks.enumerated() {
                let x = barX + CGFloat(start) * s
                let y = barY + barH + 50 + CGFloat(i) * rowH
                line(CGPoint(x: x, y: barY + barH), CGPoint(x: x, y: y), color: brown.withAlphaComponent(0.45), width: 1)
                dimension(from: barX, to: x, y: y, color: brown)
                let label = "قاطع \(i + 1): \(Units.num(start))"
                text(label, at: CGPoint(x: x < width / 2 ? x + 80 : x - 80, y: y - 13), size: 17, color: brown)
            }
            line(CGPoint(x: barX, y: barY + barH), CGPoint(x: barX, y: height - 30), color: brown.withAlphaComponent(0.45), width: 1)
        }
    }
}

/// قسم مستقل: تقسيم مسافة إلى أقسام متساوية بقواطع.
struct DivisionView: View {
    @AppStorage("divisionTotal") private var total = 1000.0
    @AppStorage("divisionCount") private var count = 3
    @AppStorage("divisionThickness") private var divider = 18.0

    var body: some View {
        Form {
            Section("المقاسات") {
                NumberField(title: "المسافة الكلية (من الداخل)", value: $total, unit: "mm")
                IntField(title: "عدد الأقسام", value: $count, range: 1...30)
                NumberField(title: "سماكة القاطع", value: $divider, unit: "mm")
            }
            if let w = WoodworkMath.equalDivisions(total: total, count: count, dividerThickness: divider), divider >= 0 {
                let starts = DivisionLayout.dividerStarts(count: count, section: w, dividerThickness: divider)
                Section {
                    Readout(title: "عرض كل قسم", value: Units.text(w),
                            stats: [("عدد القواطع", "\(starts.count)"), ("عدد الأقسام", "\(count)")])
                        .bareRow()
                }
                Section("الرسم التوضيحي") {
                    ZoomableImage(image: DivisionRenderer.image(total: total, count: count, divider: divider, section: w))
                }
                if !starts.isEmpty {
                    Section("علامات التثبيت من طرف البداية (يسار الرسم)") {
                        ForEach(Array(starts.enumerated()), id: \.offset) { i, x in
                            VStack(alignment: .leading, spacing: 2) {
                                Text("قاطع \(i + 1)").font(.subheadline.bold())
                                Text("بدايته \(Units.text(x)) • محوره \(Units.text(x + divider / 2)) • نهايته \(Units.text(x + divider))")
                                    .font(.footnote).monospacedDigit().foregroundStyle(.secondary)
                            }
                        }
                    }
                }
                Section {
                    SaveCalcButton(title: "تقسيم مسافة بقواطع", lines: [
                        "المسافة الكلية: \(Units.text(total)) — سماكة القاطع: \(Units.text(divider))",
                        "عدد الأقسام: \(count) — عرض القسم: \(Units.text(w))",
                        "بدايات القواطع: \(starts.map { Units.num($0) }.joined(separator: "، "))"])
                }
            } else {
                Text("المسافة لا تكفي لهذا العدد من الأقسام والقواطع.").foregroundStyle(.red)
            }
        }
        .hirfaScreen()
        .navigationTitle("تقسيم المسافات")
        .scrollDismissesKeyboard(.interactively)
    }
}
