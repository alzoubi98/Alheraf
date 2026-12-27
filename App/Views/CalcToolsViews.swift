import SwiftUI
import HirfaCore

private func mm(_ v: Double) -> String { Units.text(v) }

private struct ResultRow: View {
    let title: String
    let value: String
    var body: some View {
        HStack { Text(title).foregroundStyle(Theme.inkSoft); Spacer(); Text(value).font(.body.weight(.semibold)).monospacedDigit() }
    }
}

/// حاسبة أبعاد صندوق الدرج والخلوص ومقاسات السكك.
struct DrawerCalcView: View {
    @State private var width = 500.0
    @State private var height = 200.0
    @State private var depth = 550.0
    @State private var slide: SlideType = .sideMount
    @State private var clearance = SlideType.sideMount.sideClearance
    @State private var thickness = 16.0
    @State private var bottom = 6.0

    var body: some View {
        Form {
            Section("فتحة الدرج") {
                NumberField(title: "عرض الفتحة", value: $width, unit: "mm")
                NumberField(title: "ارتفاع الفتحة", value: $height, unit: "mm")
                NumberField(title: "العمق الداخلي", value: $depth, unit: "mm")
            }
            Section("السكة والخامة") {
                Picker("نوع السكة", selection: $slide) {
                    ForEach(SlideType.allCases, id: \.self) { Text($0.arabicName).tag($0) }
                }
                NumberField(title: "الخلوص لكل جانب", value: $clearance, unit: "mm")
                NumberField(title: "سماكة خشب الصندوق", value: $thickness, unit: "mm")
                NumberField(title: "سماكة القاع", value: $bottom, unit: "mm")
                Text("الخلوص يختلف بين المصنّعين؛ طابقه مع نشرة السكة التي ستشتريها.").font(.caption).foregroundStyle(.secondary)
            }
            results
        }
        .hirfaScreen()
        .navigationTitle("حاسبة الأدراج")
        .scrollDismissesKeyboard(.interactively)
        .onChange(of: slide) { _, s in clearance = s.sideClearance }
    }

    @ViewBuilder private var results: some View {
        if let d = DrawerCalculator.calculate(openingWidth: width, openingHeight: height, depth: depth, slide: slide,
                                              boxThickness: thickness, bottomThickness: bottom, sideClearance: clearance) {
            Section("الصندوق") {
                ResultRow(title: "العرض الخارجي", value: mm(d.boxWidth))
                ResultRow(title: "ارتفاع الجوانب", value: mm(d.boxHeight))
                ResultRow(title: "طول السكة القياسي", value: mm(d.slideLength))
                SaveCalcButton(title: "صندوق درج", lines: [
                    "العرض الخارجي: \(mm(d.boxWidth))", "ارتفاع الجوانب: \(mm(d.boxHeight))", "طول السكة: \(mm(d.slideLength))",
                    "جانبان: \(mm(d.sideLength)) × \(mm(d.boxHeight))", "أمام وخلف: \(mm(d.frontBackLength)) × \(mm(d.boxHeight))",
                    "قاع: \(mm(d.bottomWidth)) × \(mm(d.bottomLength))"])
            }
            Section("قائمة القص للدرج الواحد") {
                ResultRow(title: "جانبان", value: "\(mm(d.sideLength)) × \(mm(d.boxHeight))")
                ResultRow(title: "أمام وخلف", value: "\(mm(d.frontBackLength)) × \(mm(d.boxHeight))")
                ResultRow(title: "قاع", value: "\(mm(d.bottomWidth)) × \(mm(d.bottomLength))")
            }
            Section("تركيب السكة") {
                ResultRow(title: "محور السكة من أسفل الفتحة", value: mm(15 + (d.boxHeight + bottom) / 2))
                ResultRow(title: "أول برغي من الحافة الأمامية", value: mm(37))
            }
        } else {
            Text("المقاسات لا تكفي: تأكد أن العمق \(Units.text(260)) على الأقل وأن العرض والارتفاع يتسعان للصندوق.").foregroundStyle(.red)
        }
    }
}

/// حاسبة أبعاد الأبواب وعدد المفصلات ومواقعها.
struct DoorCalcView: View {
    @State private var width = 564.0
    @State private var height = 684.0
    @State private var thickness = 18.0
    @State private var mount: DoorMount = .fullOverlay
    @State private var doors = 1

    var body: some View {
        Form {
            Section("فتحة الخزانة الداخلية") {
                NumberField(title: "العرض", value: $width, unit: "mm")
                NumberField(title: "الارتفاع", value: $height, unit: "mm")
                NumberField(title: "سماكة الجوانب", value: $thickness, unit: "mm")
                Picker("طريقة التركيب", selection: $mount) {
                    ForEach(DoorMount.allCases, id: \.self) { Text($0.arabicName).tag($0) }
                }
                IntField(title: "عدد الأبواب", value: $doors, range: 1...2)
            }
            results
        }
        .hirfaScreen()
        .navigationTitle("الأبواب والمفصلات")
        .scrollDismissesKeyboard(.interactively)
    }

    @ViewBuilder private var results: some View {
        if let d = DoorCalculator.calculate(openingWidth: width, openingHeight: height, thickness: thickness, mount: mount, doors: doors) {
            Section("الأبواب") {
                ResultRow(title: "عرض الباب", value: mm(d.doorWidth))
                ResultRow(title: "ارتفاع الباب", value: mm(d.doorHeight))
                ResultRow(title: "الوزن التقديري (MDF)", value: "\(NumberParser.format(d.weightKg, maxFractionDigits: 1)) كغ")
                ResultRow(title: "المفصلات لكل باب", value: "\(d.hingesPerDoor)")
                ResultRow(title: "مجموع المفصلات", value: "\(d.hingesPerDoor * d.doors)")
                SaveCalcButton(title: "أبواب ومفصلات", lines: [
                    "الباب: \(mm(d.doorWidth)) × \(mm(d.doorHeight)) — العدد \(d.doors)", "المفصلات لكل باب: \(d.hingesPerDoor)",
                    "المواقع من الأسفل: \(d.hingePositions.map(mm).joined(separator: "، "))"])
            }
            Section("مواقع المفصلات من أسفل الباب") {
                ForEach(Array(d.hingePositions.enumerated()), id: \.offset) { i, y in
                    ResultRow(title: "مفصلة \(i + 1)", value: mm(y))
                }
                ResultRow(title: "قطر الكأس × العمق", value: "35 × 12.5 مم")
                ResultRow(title: "مركز الكأس من حافة الباب", value: mm(DoorCalculator.cupCenterFromEdge))
                ResultRow(title: "قاعدة المفصلة من الحافة الأمامية", value: mm(DoorCalculator.plateFromFront))
            }
            Section("رسم الباب") {
                Image(uiImage: PanelRenderer.image(panel(d))).resizable().scaledToFit()
                    .environment(\.layoutDirection, .leftToRight)
            }
        } else {
            Text("المقاسات غير صالحة لباب.").foregroundStyle(.red)
        }
    }

    private func panel(_ d: DoorSpec) -> Panel {
        let holes = d.hingePositions.map {
            Hole(x: DoorCalculator.cupCenterFromEdge, y: $0, diameter: DoorCalculator.cupDiameter, depth: DoorCalculator.cupDepth, kind: .hingeCup)
        }
        return Panel(id: 1, code: "باب", name: "باب", width: d.doorWidth, height: d.doorHeight, thickness: thickness, holes: holes, banding: .all)
    }
}
