import SwiftUI
import HirfaCore

struct CalculatorView: View {
    @State private var mode = 0
    var body: some View {
        VStack(spacing: 0) {
            Picker("", selection: $mode) {
                Text("حاسبة").tag(0); Text("مساحة/حجم").tag(1); Text("ألواح").tag(2); Text("تقسيم/زوايا").tag(3)
            }.pickerStyle(.segmented).padding()
            switch mode {
            case 0: BasicCalc()
            case 1: ShapeCalc()
            case 2: SheetCalc()
            default: DivisionCalc()
            }
        }
        .hirfaScreen()
        .navigationTitle("حاسبة النجارة")
        .navigationBarTitleDisplayMode(.inline)
    }
}

private struct BasicCalc: View {
    @State private var expr = ""
    @State private var unit: LengthUnit = Prefs.defaultUnit
    private let rows: [[String]] = [["7", "8", "9", "÷"], ["4", "5", "6", "×"], ["1", "2", "3", "-"], [".", "0", "(", "+"], [")", "%", "⌫", "C"]]

    private var result: Result<Double, CalcError>? {
        if expr.isEmpty { return nil }
        do { return .success(try ExpressionEvaluator.evaluate(expr)) } catch { return .failure(error as? CalcError ?? .syntax) }
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 12) {
                VStack(alignment: .trailing, spacing: 4) {
                    Text(expr.isEmpty ? "0" : expr).font(.title2.monospaced()).environment(\.layoutDirection, .leftToRight)
                    switch result {
                    case .success(let v): Text("= \(NumberParser.format(v, maxFractionDigits: 6))").font(.title.bold()).foregroundStyle(Theme.brass)
                    case .failure(let e): Text(e == .divisionByZero ? "قسمة على صفر" : "تعبير غير مكتمل").opacity(0.7).font(.footnote)
                    case nil: Text(" ")
                    }
                }
                .foregroundStyle(Theme.onWalnut)
                .frame(maxWidth: .infinity, minHeight: 86, alignment: .trailing).padding()
                .background(Theme.walnut, in: RoundedRectangle(cornerRadius: Theme.radius, style: .continuous))

                Picker("وحدة النتيجة", selection: $unit) {
                    ForEach(LengthUnit.allCases, id: \.self) { Text($0.symbol).tag($0) }
                }.pickerStyle(.segmented)

                if case .success(let v) = result {
                    SectionCard(title: "التحويل بين الوحدات") {
                        ForEach(LengthUnit.allCases, id: \.self) { u in
                            HStack {
                                Text(u.arabicName)
                                Spacer()
                                Text(NumberParser.format(LengthUnit.convert(v, from: unit, to: u), maxFractionDigits: 4)).monospacedDigit()
                            }
                        }
                        Button { UIPasteboard.general.string = NumberParser.format(v, maxFractionDigits: 6) } label: {
                            Label("نسخ النتيجة", systemImage: "doc.on.doc")
                        }
                    }
                }

                ForEach(rows, id: \.self) { row in
                    HStack(spacing: 8) { ForEach(row, id: \.self) { key in keyButton(key) } }
                }
            }.padding(.horizontal)
        }
        .environment(\.layoutDirection, .leftToRight)
    }

    private func keyButton(_ k: String) -> some View {
        Button {
            switch k {
            case "C": expr = ""
            case "⌫": if !expr.isEmpty { expr.removeLast() }
            default: expr += k
            }
        } label: {
            Text(k).font(.system(.title2, design: .rounded).weight(.medium))
                .foregroundStyle(k == "C" || k == "⌫" ? Color.red : ["÷", "×", "-", "+"].contains(k) ? Theme.accent : Theme.ink)
                .frame(maxWidth: .infinity, minHeight: 54)
                .panel(["÷", "×", "-", "+"].contains(k) ? Theme.accent.opacity(0.14) : Theme.surface)
        }.buttonStyle(PressStyle())
    }
}

private struct ShapeCalc: View {
    @State private var unit: LengthUnit = Prefs.defaultUnit
    @State private var l = 0.0
    @State private var w = 0.0
    @State private var t = 0.0
    var body: some View {
        Form {
            Picker("الوحدة", selection: $unit) { ForEach(LengthUnit.allCases, id: \.self) { Text($0.symbol).tag($0) } }.pickerStyle(.segmented)
            Section("الأبعاد") {
                NumberField(title: "الطول", value: $l, unit: unit.symbol, raw: true)
                NumberField(title: "العرض", value: $w, unit: unit.symbol, raw: true)
                NumberField(title: "السماكة", value: $t, unit: unit.symbol, raw: true)
            }
            Section("النتائج") {
                let lm = unit.toMM(l), wm = unit.toMM(w), tm = unit.toMM(t)
                row("المساحة", "\(NumberParser.format(WoodworkMath.rectArea(lm, wm) / 1_000_000, maxFractionDigits: 4)) م²")
                row("المحيط", "\(NumberParser.format(unit.fromMM(WoodworkMath.rectPerimeter(lm, wm)), maxFractionDigits: 3)) \(unit.symbol)")
                row("الحجم", "\(NumberParser.format(WoodworkMath.volume(lm, wm, tm) / 1_000_000_000, maxFractionDigits: 5)) م³")
            }
        }.scrollDismissesKeyboard(.interactively)
    }
    private func row(_ a: String, _ b: String) -> some View {
        HStack { Text(a); Spacer(); Text(b).monospacedDigit(); Button { UIPasteboard.general.string = b } label: { Image(systemName: "doc.on.doc") }.buttonStyle(.plain) }
    }
}

private struct SheetCalc: View {
    @State private var unit: LengthUnit = Prefs.defaultUnit
    @State private var sl = 2440.0
    @State private var sw = 1220.0
    @State private var parts = 0.0     // مجموع مساحة القطع بالمتر المربع
    @State private var waste = 15.0
    @State private var usedArea = 0.0
    @State private var totalArea = 0.0
    var body: some View {
        Form {
            Section("اللوح") {
                NumberField(title: "الطول", value: $sl, unit: "mm")
                NumberField(title: "العرض", value: $sw, unit: "mm")
                row("مساحة اللوح", "\(NumberParser.format(sl * sw / 1_000_000, maxFractionDigits: 4)) م²")
            }
            Section("عدد الألواح") {
                NumberField(title: "مجموع مساحة القطع", value: $parts, unit: "م²")
                NumberField(title: "نسبة الهدر المتوقعة", value: $waste, unit: "%")
                row("الألواح المطلوبة", "\(WoodworkMath.sheetsNeeded(totalPartsArea: parts * 1_000_000, sheetArea: sl * sw, wastePercent: waste))")
            }
            Section("نسبة الهدر الفعلية") {
                NumberField(title: "المساحة المستعملة", value: $usedArea, unit: "م²")
                NumberField(title: "المساحة الكلية", value: $totalArea, unit: "م²")
                row("الهدر", "\(NumberParser.format(WoodworkMath.wastePercent(usedArea: usedArea, totalArea: totalArea), maxFractionDigits: 2))%")
            }
        }.scrollDismissesKeyboard(.interactively)
    }
    private func row(_ a: String, _ b: String) -> some View { HStack { Text(a); Spacer(); Text(b).monospacedDigit() } }
}

private struct DivisionCalc: View {
    @State private var total = 1000.0
    @State private var count = 3
    @State private var divider = 18.0
    @State private var width = 100.0
    @State private var angle = 45.0
    @State private var corner = 90.0
    var body: some View {
        Form {
            Section("تقسيم مسافة بقواطع") {
                NumberField(title: "المسافة الكلية", value: $total, unit: "mm")
                IntField(title: "عدد الأقسام", value: $count, range: 1...50)
                NumberField(title: "سماكة القاطع", value: $divider, unit: "mm")
                if let w = WoodworkMath.equalDivisions(total: total, count: count, dividerThickness: divider) {
                    HStack { Text("عرض القسم الصافي"); Spacer(); Text(Units.text(w)).monospacedDigit() }
                } else { Text("المسافة لا تكفي").foregroundStyle(.red) }
            }
            Section("زوايا القص") {
                NumberField(title: "الزاوية بين القطعتين", value: $corner, unit: "°")
                HStack { Text("زاوية القص لكل قطعة"); Spacer(); Text("\(NumberParser.format(WoodworkMath.miterAngle(forCornerDegrees: corner)))°") }
                NumberField(title: "عرض القطعة", value: $width, unit: "mm")
                NumberField(title: "زاوية المنشار", value: $angle, unit: "°")
                if let m = WoodworkMath.miterLength(width: width, angleDegrees: angle) {
                    HStack { Text("طول القص المائل"); Spacer(); Text(Units.text(m)).monospacedDigit() }
                } else { Text("زاوية غير صالحة").foregroundStyle(.red) }
            }
        }.scrollDismissesKeyboard(.interactively)
    }
}
