import SwiftUI
import HirfaCore

/// حقل رقمي: يحتفظ بالنص أثناء الكتابة ولا يعيد تنسيقه حتى ينتهي التحرير،
/// فلا يختفي الرقم ولا تضيع الفاصلة العشرية. يقبل الأرقام العربية والفاصلة والنقطة.
struct NumberField: View {
    let title: String
    @Binding var value: Double
    var unit: String? = nil
    var maxFraction = 3

    @State private var text = ""
    @FocusState private var focused: Bool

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
            if let unit { Text(unit).foregroundStyle(.secondary).font(.footnote) }
        }
        .onAppear { text = NumberParser.format(value, maxFractionDigits: maxFraction) }
        .onChange(of: text) { _, new in
            if new.isEmpty { value = 0 }
            else if let v = NumberParser.parse(new) { value = v }
        }
        .onChange(of: value) { _, new in
            if !focused { text = NumberParser.format(new, maxFractionDigits: maxFraction) }
        }
        .onChange(of: focused) { _, f in
            if !f { text = NumberParser.format(value, maxFractionDigits: maxFraction) }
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
        LengthUnit(rawValue: UserDefaults.standard.string(forKey: "defaultUnit") ?? "mm") ?? .mm
    }
    static var kerf: Double {
        let v = UserDefaults.standard.double(forKey: "kerf"); return v == 0 && UserDefaults.standard.object(forKey: "kerf") == nil ? 3 : v
    }
    static var margin: Double { UserDefaults.standard.double(forKey: "margin") }
    static var currency: String { UserDefaults.standard.string(forKey: "currency") ?? "USD" }
    static var taxPercent: Double { UserDefaults.standard.double(forKey: "taxPercent") }
    static var companyName: String { UserDefaults.standard.string(forKey: "companyName") ?? "" }
}
