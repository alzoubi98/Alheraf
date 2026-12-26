import SwiftUI
import HirfaCore

/// وحدة عرض القياسات. القيم مخزنة دائماً بالمليمتر وتُحوَّل عند العرض والإدخال.
enum Units {
    static var current: LengthUnit { Prefs.defaultUnit }
    static func short(_ u: LengthUnit) -> String {
        switch u {
        case .mm: return "مم"
        case .cm: return "سم"
        case .m: return "م"
        case .inch: return "إنش"
        case .ft: return "قدم"
        }
    }
    static func digits(_ u: LengthUnit) -> Int {
        switch u {
        case .mm: return 1
        case .cm: return 2
        case .m: return 4
        case .inch, .ft: return 3
        }
    }
    /// رقم بالوحدة المختارة دون رمز.
    static func num(_ mm: Double) -> String { NumberParser.format(current.fromMM(mm), maxFractionDigits: digits(current)) }
    /// رقم مع رمز الوحدة.
    static func text(_ mm: Double) -> String { "\(num(mm)) \(short(current))" }
}

/// حقل رقمي: يحتفظ بالنص أثناء الكتابة ولا يعيد تنسيقه حتى ينتهي التحرير،
/// فلا يختفي الرقم ولا تضيع الفاصلة العشرية. يقبل الأرقام العربية والفاصلة والنقطة.
/// unit == "mm" يعني أن القيمة طول مخزن بالمليمتر ويظهر بوحدة المستخدم.
struct NumberField: View {
    let title: String
    @Binding var value: Double
    var unit: String? = nil
    var maxFraction = 3
    /// لا تحويل: القيمة أصلاً بالوحدة المعروضة.
    var raw = false

    @AppStorage("defaultUnit") private var unitCode = "cm"
    @State private var text = ""
    @FocusState private var focused: Bool

    private var lengthUnit: LengthUnit? {
        unit == "mm" && !raw ? (LengthUnit(rawValue: unitCode) ?? .cm) : nil
    }
    private var symbol: String? { lengthUnit.map(Units.short) ?? unit }

    private func shown(_ v: Double) -> String {
        if let u = lengthUnit { return NumberParser.format(u.fromMM(v), maxFractionDigits: Units.digits(u)) }
        return NumberParser.format(v, maxFractionDigits: maxFraction)
    }

    var body: some View {
        HStack {
            Text(title)
            Spacer()
            TextField("0", text: $text)
                .keyboardType(.decimalPad)
                .multilineTextAlignment(.trailing)
                .focused($focused)
                .frame(minWidth: 60, maxWidth: 140)
                .environment(\.layoutDirection, .leftToRight)
            if let symbol { Text(symbol).foregroundStyle(.secondary).font(.footnote) }
        }
        .onAppear { text = shown(value) }
        .onChange(of: text) { _, new in
            guard focused else { return }     // التنسيق البرمجي لا يغير القيمة
            if new.isEmpty { value = 0 }
            else if let v = NumberParser.parse(new) { value = lengthUnit?.toMM(v) ?? v }
        }
        .onChange(of: value) { _, new in
            if !focused { text = shown(new) }
        }
        .onChange(of: unitCode) { _, _ in text = shown(value) }
        .onChange(of: focused) { _, f in
            if !f { text = shown(value) }
        }
    }
}

/// حقل عدد صحيح.
struct IntField: View {
    let title: String
    @Binding var value: Int
    var range: ClosedRange<Int> = 0...999
    var body: some View {
        Stepper(value: $value, in: range) {
            HStack { Text(title); Spacer(); Text("\(value)").monospacedDigit().foregroundStyle(.secondary) }
        }
    }
}

struct SectionCard<Content: View>: View {
    let title: String
    @ViewBuilder var content: Content
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.headline)
            content
        }
        .padding()
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.background.secondary, in: RoundedRectangle(cornerRadius: 14))
    }
}

func money(_ v: Double, _ currency: String) -> String {
    "\(NumberParser.format(v, maxFractionDigits: 2)) \(currency)"
}

func areaText(_ mm2: Double) -> String {
    "\(NumberParser.format(mm2 / 1_000_000, maxFractionDigits: 3)) م²"
}

extension Color {
    init(hex: String) {
        var s = hex.trimmingCharacters(in: CharacterSet(charactersIn: "#"))
        if s.count != 6 { s = "C8A97E" }
        var rgb: UInt64 = 0
        Scanner(string: s).scanHexInt64(&rgb)
        self.init(red: Double((rgb >> 16) & 0xFF) / 255, green: Double((rgb >> 8) & 0xFF) / 255, blue: Double(rgb & 0xFF) / 255)
    }
    var hexString: String {
        let ui = UIColor(self)
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        ui.getRed(&r, green: &g, blue: &b, alpha: &a)
        return String(format: "#%02X%02X%02X", Int(r * 255), Int(g * 255), Int(b * 255))
    }
}

/// الإعدادات الافتراضية المشتركة.
enum Prefs {
    static var defaultUnit: LengthUnit {
        LengthUnit(rawValue: UserDefaults.standard.string(forKey: "defaultUnit") ?? "cm") ?? .cm
    }
    static var kerf: Double {
        let v = UserDefaults.standard.double(forKey: "kerf"); return v == 0 && UserDefaults.standard.object(forKey: "kerf") == nil ? 3 : v
    }
    static var margin: Double { UserDefaults.standard.double(forKey: "margin") }
    static var currency: String { UserDefaults.standard.string(forKey: "currency") ?? "USD" }
    static var taxPercent: Double { UserDefaults.standard.double(forKey: "taxPercent") }
    static var companyName: String { UserDefaults.standard.string(forKey: "companyName") ?? "" }
}

/// تنبيه عند وجود بيانات محفوظة تعذرت قراءتها: تبقى كما هي ولا يُكتب فوقها.
struct UnreadableDataWarning: View {
    let project: Project
    var body: some View {
        let sections = project.unreadableSections
        if !sections.isEmpty {
            Section {
                Label("تعذرت قراءة: \(sections.joined(separator: "، ")). البيانات القديمة محفوظة كما هي، ولن تُحفظ التعديلات على هذه الأقسام. أنشئ نسخة احتياطية من الإعدادات.",
                      systemImage: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange).font(.footnote)
            }
        }
    }
}
