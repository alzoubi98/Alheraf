import SwiftUI
import SwiftData
import SceneKit
import UIKit
import HirfaCore

/// رسم تفصيلي لقطعة واحدة: الأبعاد، الثقوب، حواف التلبيس. يستخدم في الشاشة وفي PDF.
enum PanelRenderer {
    static func color(_ k: Hole.Kind) -> UIColor {
        switch k {
        case .assembly: return .black
        case .shelfPin: return .systemBlue
        case .hingeCup, .hingePlate: return .systemPurple
        case .slide: return .systemGreen
        case .handle: return .systemRed
        }
    }

    /// رسم القطعة مع خطوط قياس: بعد كل ثقب عن الحافة اليسرى (أسفل) وعن الحافة السفلية (يساراً).
    static func image(_ p: Panel) -> UIImage {
        let canvas = CGSize(width: 800, height: 800)
        let inset: CGFloat = 130
        let s = min((canvas.width - 2 * inset) / CGFloat(max(1, p.width)), (canvas.height - 2 * inset) / CGFloat(max(1, p.height)))
        let w = CGFloat(p.width) * s, h = CGFloat(p.height) * s
        let x0 = (canvas.width - w) / 2, y0 = (canvas.height - h) / 2
        return UIGraphicsImageRenderer(size: canvas).image { ctx in
            UIColor.white.setFill(); ctx.fill(CGRect(origin: .zero, size: canvas))
            let rect = CGRect(x: x0, y: y0, width: w, height: h)
            UIColor(red: 0.96, green: 0.90, blue: 0.80, alpha: 1).setFill(); ctx.fill(rect)
            UIColor.black.setStroke(); ctx.stroke(rect)

            // حواف التلبيس بخط أحمر عريض
            let edges = UIBezierPath(); edges.lineWidth = 5
            func line(_ a: CGPoint, _ b: CGPoint) { edges.move(to: a); edges.addLine(to: b) }
            if p.banding.contains(.top) { line(CGPoint(x: x0, y: y0), CGPoint(x: x0 + w, y: y0)) }
            if p.banding.contains(.bottom) { line(CGPoint(x: x0, y: y0 + h), CGPoint(x: x0 + w, y: y0 + h)) }
            if p.banding.contains(.left) { line(CGPoint(x: x0, y: y0), CGPoint(x: x0, y: y0 + h)) }
            if p.banding.contains(.right) { line(CGPoint(x: x0 + w, y: y0), CGPoint(x: x0 + w, y: y0 + h)) }
            UIColor.systemRed.setStroke(); edges.stroke()

            func attrs(_ size: CGFloat, _ color: UIColor) -> [NSAttributedString.Key: Any] {
                [.font: UIFont.boldSystemFont(ofSize: size), .foregroundColor: color]
            }
            func text(_ t: String, _ c: CGPoint, size: CGFloat = 20, color: UIColor = .black, vertical: Bool = false) {
                let str = t as NSString
                let a = attrs(size, color)
                let box = str.size(withAttributes: a)
                ctx.cgContext.saveGState()
                ctx.cgContext.translateBy(x: c.x, y: c.y)
                if vertical { ctx.cgContext.rotate(by: -.pi / 2) }
                str.draw(at: CGPoint(x: -box.width / 2, y: -box.height / 2), withAttributes: a)
                ctx.cgContext.restoreGState()
            }

            let guides = UIBezierPath(); guides.lineWidth = 0.7
            guides.setLineDash([4, 4], count: 2, phase: 0)
            func unique(_ v: [Double]) -> [Double] { Array(Set(v.map { ($0 * 10).rounded() / 10 })).sorted() }

            // قياسات X أسفل القطعة
            var lastX: CGFloat = -100
            var level = 0
            for v in unique(p.holes.map(\.x)) {
                let x = x0 + CGFloat(v) * s
                level = x - lastX < 22 ? (level + 1) % 2 : 0
                lastX = x
                let yText = y0 + h + 34 + CGFloat(level) * 44
                guides.move(to: CGPoint(x: x, y: y0)); guides.addLine(to: CGPoint(x: x, y: yText - 22))
                text(Units.num(v), CGPoint(x: x, y: yText), size: 16, color: .systemBlue, vertical: true)
            }
            // قياسات Y على يسار القطعة
            var lastY: CGFloat = 10_000
            var column = 0
            for v in unique(p.holes.map(\.y)) {
                let y = y0 + h - CGFloat(v) * s
                column = lastY - y < 20 ? (column + 1) % 2 : 0
                lastY = y
                let xText = x0 - 34 - CGFloat(column) * 52
                guides.move(to: CGPoint(x: x0 + w, y: y)); guides.addLine(to: CGPoint(x: xText + 26, y: y))
                text(Units.num(v), CGPoint(x: xText, y: y), size: 16, color: .systemBlue)
            }
            UIColor.systemBlue.setStroke(); guides.stroke()

            // المقاس الكلي: العرض أعلى القطعة والارتفاع يمينها
            text("\(p.code) — \(Units.text(p.width))", CGPoint(x: canvas.width / 2, y: max(20, y0 - 28)))
            text(Units.text(p.height), CGPoint(x: min(canvas.width - 20, x0 + w + 30), y: canvas.height / 2), vertical: true)

            // الأصل أسفل اليسار
            for hole in p.holes {
                let c = CGPoint(x: x0 + CGFloat(hole.x) * s, y: y0 + h - CGFloat(hole.y) * s)
                let r = max(4, CGFloat(hole.diameter) * s / 2)
                color(hole.kind).setStroke()
                let circle = UIBezierPath(ovalIn: CGRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r))
                circle.lineWidth = 2
                circle.stroke()
            }
        }
    }
}

struct ManufacturingView: View {
    let project: Project
    @Query(sort: \MaterialRecord.name) private var materials: [MaterialRecord]

    private func grain(_ name: String) -> String {
        switch materials.first(where: { $0.name == name })?.grain ?? GrainDirection.none {
        case .none: return "بدون"
        case .alongLength: return "مع الطول"
        case .alongWidth: return "مع العرض"
        }
    }

    var body: some View {
        if project.kind == .kitchen, let k = project.kitchen {
            List(k.units) { u in
                if let c = KitchenGenerator.cabinet(for: u) {
                    NavigationLink("\(u.name) — \(Units.text(u.width)) — الجدار \(u.wall + 1)") {
                        ManufacturingList(cabinet: c, grain: grain(c.materialName), materialName: c.materialName)
                    }
                }
            }
            .hirfaScreen()
            .navigationTitle("اختر الوحدة")
        } else if let c = project.cabinet {
            ManufacturingList(cabinet: c, grain: grain(c.materialName), materialName: c.materialName)
        } else {
            ContentUnavailableView("لا يوجد تصميم", systemImage: "cabinet", description: Text("صمم خزانة أو مطبخاً أولاً"))
        }
    }
}

struct ManufacturingList: View {
    let cabinet: Cabinet
    let grain: String
    let materialName: String

    var body: some View {
        let plan = ManufacturingPlan.make(cabinet)
        List {
            Section {
                Readout(title: "الخامة • العروق \(grain)", value: materialName, stats: [
                    ("المفصلات", "\(plan.hingeCount)"), ("أزواج سكك الأدراج", "\(plan.slidePairs)"),
                    ("حوامل الرفوف", "\(plan.shelfPins)"), ("المقابض", "\(plan.handleCount)"),
                    ("براغي/ثقوب التجميع", "\(screwCount(plan))"),
                    ("طول شريط التلبيس", "\(NumberParser.format(plan.bandingLength / 1000, maxFractionDigits: 2)) م")])
                .bareRow()
            }
            Section("القطع والرسومات") {
                ForEach(plan.panels) { p in
                    NavigationLink {
                        PanelDetail(panel: p, grain: grain, materialName: materialName)
                    } label: {
                        VStack(alignment: .leading) {
                            Text("\(p.code) — \(p.name)").bold()
                            Text("\(Units.num(p.width)) × \(Units.num(p.height)) × \(Units.text(p.thickness)) • العدد \(p.quantity) • ثقوب \(p.holes.count)")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
            }
            Section("خطوات التصنيع") { steps(plan.manufacturingSteps) }
            Section("خطوات التجميع") {
                steps(plan.assemblySteps)
                NavigationLink { ExplodedView(cabinet: cabinet) } label: { Label("عرض التفكيك ثلاثي الأبعاد", systemImage: "cube.transparent") }
            }
        }
        .hirfaScreen()
        .navigationTitle("تعليمات التصنيع")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func screwCount(_ plan: ManufacturingPlan) -> Int {
        plan.panels.reduce(0) { total, p in total + p.holes.filter { $0.kind == .assembly }.count * p.quantity }
    }
    private func steps(_ list: [String]) -> some View {
        ForEach(Array(list.enumerated()), id: \.offset) { i, t in
            HStack(alignment: .top) { Text("\(i + 1).").bold(); Text(t) }
        }
    }
}

struct PanelDetail: View {
    let panel: Panel
    let grain: String
    let materialName: String

    var body: some View {
        List {
            Image(uiImage: PanelRenderer.image(panel)).resizable().scaledToFit()
                .environment(\.layoutDirection, .leftToRight)
            Section("القطعة") {
                Text("\(Units.num(panel.width)) × \(Units.num(panel.height)) × \(Units.text(panel.thickness))")
                Text("الخامة: \(materialName) • العروق: \(grain) • العدد: \(panel.quantity)")
                Text(panel.banding.isEmpty ? "بدون تلبيس" : "تلبيس الحواف: " + panel.banding.arabicNames.joined(separator: "، "))
                ForEach(panel.notes, id: \.self) { Text($0).font(.footnote).foregroundStyle(.secondary) }
            }
            if !panel.holes.isEmpty {
                Section("بعد كل ثقب عن الحواف (\(Units.short(Units.current)))، والأقطار بالمليمتر") {
                    ForEach(Array(panel.holes.enumerated()), id: \.offset) { i, h in
                        VStack(alignment: .leading, spacing: 2) {
                            HStack {
                                Circle().fill(Color(PanelRenderer.color(h.kind))).frame(width: 8, height: 8)
                                Text("\(i + 1). \(h.kind.arabicName)").bold()
                                Spacer()
                                Text("⌀\(NumberParser.format(h.diameter)) مم \(h.depth == 0 ? "نافذ" : "عمق " + NumberParser.format(h.depth))")
                            }
                            Text("من اليسار \(Units.num(h.x)) • من اليمين \(Units.num(panel.width - h.x))")
                            Text("من الأسفل \(Units.num(h.y)) • من الأعلى \(Units.num(panel.height - h.y))")
                        }.font(.caption).monospacedDigit()
                    }
                }
            }
        }
        .hirfaScreen()
        .navigationTitle(panel.name)
        .navigationBarTitleDisplayMode(.inline)
    }
}

struct ExplodedView: View {
    let cabinet: Cabinet
    @State private var scene = SceneBuilder.baseScene()
    @State private var options = SceneOptions(mode: .exterior, showDims: false, explode: 0.7)
    @AppStorage("sceneWood") private var wood = true

    var body: some View {
        VStack {
            EditableSceneView(scene: scene, draggablePrefixes: [], plane: .frontal,
                              target: SCNVector3(0, Float(cabinet.height) / 2000, 0),
                              distance: Float(max(cabinet.height, cabinet.width)) / 1000 * 2.6,
                              onDrag: { _, _ in })
            HStack {
                Text("مجمّع")
                Slider(value: $options.explode, in: 0...1)
                Text("مفكك")
            }.padding()
        }
        .hirfaScreen()
        .navigationTitle("التفكيك")
        .onAppear(perform: rebuild)
        .onChange(of: options) { _, _ in rebuild() }
    }

    private func rebuild() {
        options.wood = wood
        let c = UIColor(Color(hex: cabinet.bodyColorHex ?? "#C8A97E"))
        SceneBuilder.replaceRoot(in: scene, with: SceneBuilder.cabinetNode(cabinet, color: c, front: c.shaded(0.93), options: options))
    }
}
