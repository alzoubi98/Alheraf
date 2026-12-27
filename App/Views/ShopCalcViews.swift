import SwiftUI
import SwiftData
import HirfaCore

/// زر حفظ نتيجة حاسبة داخل مشروع.
struct SaveCalcButton: View {
    let title: String
    let lines: [String]
    @Environment(\.modelContext) private var ctx
    @Query(filter: #Predicate<Project> { !$0.isArchived }, sort: \Project.updatedAt, order: .reverse) private var projects: [Project]
    @State private var saved: String?

    var body: some View {
        Menu {
            ForEach(projects) { p in
                Button(p.name) {
                    p.savedCalcs = [SavedCalc(title: title, lines: lines)] + p.savedCalcs
                    try? ctx.save()
                    saved = p.name
                }
            }
        } label: { Label("حفظ النتيجة في مشروع", systemImage: "square.and.arrow.down") }
        .disabled(projects.isEmpty)
        if let saved { Text("حُفظت في: \(saved)").font(.footnote).foregroundStyle(.secondary) }
    }
}

/// نتائج بشكل (اسم، قيمة) مع زر الحفظ.
struct CalcResults: View {
    let title: String
    let rows: [(String, String)]
    var body: some View {
        Section("النتيجة") {
            if let first = rows.first {
                Readout(title: first.0, value: first.1, stats: rows.count > 1 && rows.count < 4 ? rows.dropFirst().map { ($0.0, $0.1) } : [])
                    .bareRow()
            }
            if rows.count >= 4 {
                ForEach(Array(rows.dropFirst().enumerated()), id: \.offset) { _, r in
                    HStack { Text(r.0); Spacer(); Text(r.1).monospacedDigit().foregroundStyle(Theme.inkSoft) }
                }
            }
            SaveCalcButton(title: title, lines: rows.map { "\($0.0): \($0.1)" })
        }
    }
}

private func num(_ v: Double, _ d: Int = 2) -> String { NumberParser.format(v, maxFractionDigits: d) }

struct ShopCalcView: View {
    var body: some View {
        ScrollView {
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                tile("تلبيس الحواف", "rectangle.dashed") { BandingCalc() }
                tile("حجم الخشب", "cube") { VolumeCalc() }
                tile("الزوايا", "angle") { AngleCalc() }
                tile("الوصلات الخشبية", "puzzlepiece") { JointCalc() }
                tile("استهلاك المواد", "square.stack.3d.up") { ConsumptionCalc() }
                tile("تكلفة القطعة الواحدة", "tag") { PieceCostCalc() }
                tile("المفصلات", "door.left.hand.closed") { DoorCalcView() }
                tile("مجاري الأدراج", "tray.2") { DrawerCalcView() }
            }
            .padding(16)
            .padding(.bottom, 70)
        }
        .hirfaScreen()
        .navigationTitle("حاسبات الورشة")
    }

    private func tile<D: View>(_ title: String, _ icon: String, @ViewBuilder destination: () -> D) -> some View {
        NavigationLink(destination: destination()) {
            VStack(alignment: .leading, spacing: 18) {
                Image(systemName: icon).font(.title2).foregroundStyle(Theme.accent)
                Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.ink)
                    .multilineTextAlignment(.leading)
            }
            .padding(14)
            .frame(maxWidth: .infinity, minHeight: 104, alignment: .leading)
            .panel()
        }
        .buttonStyle(PressStyle())
    }
}

private struct BandingCalc: View {
    @State private var l = 600.0
    @State private var w = 400.0
    @State private var q = 1
    @State private var long = 2
    @State private var short = 2
    @State private var allowance = 30.0
    @State private var price = 0.0
    var body: some View {
        let total = ShopMath.banding(length: l, width: w, quantity: q, longEdges: long, shortEdges: short, allowance: allowance)
        Form {
            NumberField(title: "الطول", value: $l, unit: "mm")
            NumberField(title: "العرض", value: $w, unit: "mm")
            IntField(title: "عدد القطع", value: $q, range: 1...200)
            IntField(title: "الحواف الطويلة", value: $long, range: 0...2)
            IntField(title: "الحواف القصيرة", value: $short, range: 0...2)
            NumberField(title: "زيادة التشذيب لكل حافة", value: $allowance, unit: "mm")
            NumberField(title: "سعر المتر", value: $price, unit: Prefs.currency)
            CalcResults(title: "تلبيس الحواف", rows: [("طول الشريط", "\(num(total / 1000)) م"), ("التكلفة", money(total / 1000 * price, Prefs.currency))])
        }.hirfaScreen().navigationTitle("تلبيس الحواف")
    }
}

private struct VolumeCalc: View {
    @State private var l = 2000.0
    @State private var w = 200.0
    @State private var t = 25.0
    @State private var q = 1
    @State private var price = 0.0
    var body: some View {
        let v = ShopMath.volumeM3(length: l, width: w, thickness: t, quantity: q)
        Form {
            NumberField(title: "الطول", value: $l, unit: "mm")
            NumberField(title: "العرض", value: $w, unit: "mm")
            NumberField(title: "السماكة", value: $t, unit: "mm")
            IntField(title: "العدد", value: $q, range: 1...500)
            NumberField(title: "سعر المتر المكعب", value: $price, unit: Prefs.currency)
            CalcResults(title: "حجم الخشب", rows: [("الحجم", "\(num(v, 4)) م³"), ("التكلفة", money(v * price, Prefs.currency))])
        }.hirfaScreen().navigationTitle("حجم الخشب")
    }
}

private struct AngleCalc: View {
    @State private var sides = 6
    @State private var diameter = 500.0
    @State private var corner = 90.0
    @State private var rise = 300.0
    @State private var run = 400.0
    var body: some View {
        Form {
            Section("إطار متعدد الأضلاع") {
                IntField(title: "عدد الأضلاع", value: $sides, range: 3...24)
                NumberField(title: "القطر الخارجي (من رأس لرأس)", value: $diameter, unit: "mm")
            }
            if let p = ShopMath.polygon(sides: sides, outerDiameter: diameter) {
                CalcResults(title: "زوايا الإطار", rows: [("ضبط المنشار", "\(num(p.miter))°"), ("الزاوية الداخلية", "\(num(p.interior))°"), ("طول الضلع الخارجي", Units.text(p.side))])
            }
            Section("وصل قطعتين") { NumberField(title: "زاوية الركن", value: $corner, unit: "°") }
            CalcResults(title: "زاوية القص", rows: [("ضبط المنشار لكل قطعة", "\(num(ShopMath.miter(forCorner: corner)))°")])
            Section("ميل") {
                NumberField(title: "الارتفاع", value: $rise, unit: "mm")
                NumberField(title: "الامتداد", value: $run, unit: "mm")
            }
            CalcResults(title: "الميل", rows: [("الزاوية", "\(num(ShopMath.slope(rise: rise, run: run).angle))°"), ("طول الوتر", Units.text(ShopMath.slope(rise: rise, run: run).diagonal))])
        }.hirfaScreen().navigationTitle("الزوايا")
    }
}

private struct JointCalc: View {
    @State private var t = 18.0
    @State private var w = 400.0
    var body: some View {
        Form {
            NumberField(title: "سماكة الخشب", value: $t, unit: "mm")
            NumberField(title: "عرض الوصلة", value: $w, unit: "mm")
            if let j = ShopMath.joints(thickness: t, width: w) {
                CalcResults(title: "الوصلات", rows: [
                    ("سماكة اللسان", Units.text(j.tenonThickness)), ("طول اللسان", Units.text(j.tenonLength)),
                    ("عمق النقر", Units.text(j.mortiseDepth)), ("عمق المجرى", Units.text(j.dadoDepth)),
                    ("عمق الفرز", Units.text(j.rabbetDepth)), ("قطر الدسرة", "\(num(j.dowelDiameter)) مم"),
                    ("مواضع الدسر من الحافة", j.dowelPositions.map(Units.num).joined(separator: "، ") + " " + Units.short(Units.current))])
                Text("قيم إرشادية شائعة، عدلها حسب نوع الخشب والحمل.").font(.caption).foregroundStyle(.secondary)
            } else {
                Text("السماكة أو العرض أصغر من اللازم").foregroundStyle(.red)
            }
        }.hirfaScreen().navigationTitle("الوصلات")
    }
}

private struct ConsumptionCalc: View {
    @State private var l = 600.0
    @State private var w = 400.0
    @State private var q = 10
    @State private var sheetL = 2440.0
    @State private var sheetW = 1220.0
    @State private var waste = 15.0
    var body: some View {
        let area = l * w * Double(q)
        let n = ShopMath.sheetsNeeded(partsArea: area, sheetArea: sheetL * sheetW, wastePercent: waste)
        Form {
            Section("القطع") {
                NumberField(title: "الطول", value: $l, unit: "mm")
                NumberField(title: "العرض", value: $w, unit: "mm")
                IntField(title: "العدد", value: $q, range: 1...1000)
            }
            Section("اللوح") {
                NumberField(title: "الطول", value: $sheetL, unit: "mm")
                NumberField(title: "العرض", value: $sheetW, unit: "mm")
                NumberField(title: "نسبة الهدر المتوقعة", value: $waste, unit: "%")
            }
            CalcResults(title: "استهلاك المواد", rows: [("مساحة القطع", "\(num(area / 1e6)) م²"), ("الألواح المطلوبة (تقدير)", "\(n)")])
        }.hirfaScreen().navigationTitle("استهلاك المواد")
    }
}

private struct PieceCostCalc: View {
    @State private var l = 600.0
    @State private var w = 400.0
    @State private var sheetL = 2440.0
    @State private var sheetW = 1220.0
    @State private var sheetPrice = 0.0
    @State private var waste = 15.0
    @State private var banding = 2000.0
    @State private var bandingPrice = 0.0
    @State private var hardware = 0.0
    @State private var labor = 0.0
    @State private var profit = 20.0
    var body: some View {
        let cost = ShopMath.pieceCost(area: l * w, sheetArea: sheetL * sheetW, sheetPrice: sheetPrice, wastePercent: waste,
                                      bandingLength: banding, bandingPricePerMeter: bandingPrice, hardware: hardware, labor: labor)
        let cur = Prefs.currency
        Form {
            Section("القطعة") {
                NumberField(title: "الطول", value: $l, unit: "mm")
                NumberField(title: "العرض", value: $w, unit: "mm")
                NumberField(title: "طول التلبيس", value: $banding, unit: "mm")
            }
            Section("الأسعار") {
                NumberField(title: "طول اللوح", value: $sheetL, unit: "mm")
                NumberField(title: "عرض اللوح", value: $sheetW, unit: "mm")
                NumberField(title: "سعر اللوح", value: $sheetPrice, unit: cur)
                NumberField(title: "نسبة الهدر", value: $waste, unit: "%")
                NumberField(title: "سعر متر التلبيس", value: $bandingPrice, unit: cur)
                NumberField(title: "إكسسوارات", value: $hardware, unit: cur)
                NumberField(title: "أجرة", value: $labor, unit: cur)
                NumberField(title: "نسبة الربح", value: $profit, unit: "%")
            }
            CalcResults(title: "تكلفة القطعة", rows: [("التكلفة", money(cost, cur)), ("سعر البيع", money(cost * (1 + profit / 100), cur))])
        }.hirfaScreen().navigationTitle("تكلفة القطعة")
    }
}
