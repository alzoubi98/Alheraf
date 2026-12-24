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

    static func image(_ p: Panel) -> UIImage {
        let canvas = CGSize(width: 600, height: 600)
        let inset: CGFloat = 60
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

            let attrs: [NSAttributedString.Key: Any] = [.font: UIFont.boldSystemFont(ofSize: 18), .foregroundColor: UIColor.black]
            func text(_ t: String, _ c: CGPoint) {
                let str = t as NSString
                let size = str.size(withAttributes: attrs)
                str.draw(at: CGPoint(x: c.x - size.width / 2, y: c.y - size.height / 2), withAttributes: attrs)
            }
            text(NumberParser.format(p.width, maxFractionDigits: 1), CGPoint(x: canvas.width / 2, y: y0 + h + 22))
            text(NumberParser.format(p.height, maxFractionDigits: 1), CGPoint(x: max(35, x0 - 38), y: canvas.height / 2))
            text(p.code, CGPoint(x: canvas.width / 2, y: max(16, y0 - 20)))

            // الأصل أسفل اليسار
            for hole in p.holes {
                let c = CGPoint(x: x0 + CGFloat(hole.x) * s, y: y0 + h - CGFloat(hole.y) * s)
                let r = max(3.5, CGFloat(hole.diameter) * s / 2)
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
                    NavigationLink("\(u.name) — \(NumberParser.format(u.width)) مم — الجدار \(u.wall + 1)") {
                        ManufacturingList(cabinet: c, grain: grain(c.materialName), materialName: c.materialName)
                    }
                }
            }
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
            Section("الملخص") {
                row("الخامة", materialName)
                row("اتجاه العروق", grain)
                row("المفصلات", "\(plan.hingeCount)")
                row("أزواج سكك الأدراج", "\(plan.slidePairs)")
                row("حوامل الرفوف", "\(plan.shelfPins)")
                row("المقابض", "\(plan.handleCount)")
                row("براغي/ثقوب التجميع", "\(screwCount(plan))")
                row("طول شريط التلبيس", "\(NumberParser.format(plan.bandingLength / 1000, maxFractionDigits: 2)) م")
            }
            Section("القطع والرسومات") {
                ForEach(plan.panels) { p in
                    NavigationLink {
                        PanelDetail(panel: p, grain: grain, materialName: materialName)
                    } label: {
                        VStack(alignment: .leading) {
                            Text("\(p.code) — \(p.name)").bold()
                            Text("\(NumberParser.format(p.width, maxFractionDigits: 1)) × \(NumberParser.format(p.height, maxFractionDigits: 1)) × \(NumberParser.format(p.thickness)) مم • العدد \(p.quantity) • ثقوب \(p.holes.count)")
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
        .navigationTitle("تعليمات التصنيع")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func screwCount(_ plan: ManufacturingPlan) -> Int {
        plan.panels.reduce(0) { total, p in total + p.holes.filter { $0.kind == .assembly }.count * p.quantity }
    }
    private func row(_ a: String, _ b: String) -> some View {
        HStack { Text(a); Spacer(); Text(b).foregroundStyle(.secondary) }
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
                Text("\(NumberParser.format(panel.width, maxFractionDigits: 1)) × \(NumberParser.format(panel.height, maxFractionDigits: 1)) × \(NumberParser.format(panel.thickness)) مم")
                Text("الخامة: \(materialName) • العروق: \(grain) • العدد: \(panel.quantity)")
                Text(panel.banding.isEmpty ? "بدون تلبيس" : "تلبيس الحواف: " + panel.banding.arabicNames.joined(separator: "، "))
                ForEach(panel.notes, id: \.self) { Text($0).font(.footnote).foregroundStyle(.secondary) }
            }
            if !panel.holes.isEmpty {
                Section("الثقوب (من أسفل يسار الرسم، مم)") {
                    ForEach(Array(panel.holes.enumerated()), id: \.offset) { _, h in
                        HStack {
                            Circle().fill(Color(PanelRenderer.color(h.kind))).frame(width: 8, height: 8)
                            Text(h.kind.arabicName)
                            Spacer()
                            Text("X \(NumberParser.format(h.x, maxFractionDigits: 1))  Y \(NumberParser.format(h.y, maxFractionDigits: 1))  ⌀\(NumberParser.format(h.diameter)) \(h.depth == 0 ? "نافذ" : "عمق " + NumberParser.format(h.depth))")
                                .monospacedDigit()
                        }.font(.caption)
                    }
                }
            }
        }
        .navigationTitle(panel.name)
        .navigationBarTitleDisplayMode(.inline)
    }
}

struct ExplodedView: View {
    let cabinet: Cabinet
    @State private var scene = SceneBuilder.baseScene()
    @State private var options = SceneOptions(mode: .exterior, showDims: false, explode: 0.7)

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
        .navigationTitle("التفكيك")
        .onAppear(perform: rebuild)
        .onChange(of: options) { _, _ in rebuild() }
    }

    private func rebuild() {
        let c = UIColor(Color(hex: cabinet.bodyColorHex ?? "#C8A97E"))
        SceneBuilder.replaceRoot(in: scene, with: SceneBuilder.cabinetNode(cabinet, color: c, front: c.shaded(0.93), options: options))
    }
}
