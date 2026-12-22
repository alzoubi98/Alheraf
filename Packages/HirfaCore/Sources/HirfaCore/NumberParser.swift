import Foundation

/// تحليل الأرقام المدخلة: أرقام عربية/فارسية، فاصلة أو نقطة عشرية، مسافات وفواصل آلاف.
public enum NumberParser {

    /// يحوّل الأرقام العربية-الهندية والفارسية إلى لاتينية ويوحّد الفواصل.
    public static func normalize(_ text: String) -> String {
        var out = ""
        for ch in text {
            switch ch {
            case "٠", "۰": out.append("0")
            case "١", "۱": out.append("1")
            case "٢", "۲": out.append("2")
            case "٣", "۳": out.append("3")
            case "٤", "۴": out.append("4")
            case "٥", "۵": out.append("5")
            case "٦", "۶": out.append("6")
            case "٧", "۷": out.append("7")
            case "٨", "۸": out.append("8")
            case "٩", "۹": out.append("9")
            case "٫", "،", ",": out.append(".")
            case "×", "x", "X", "✕": out.append("*")
            case "÷": out.append("/")
            case "−", "–": out.append("-")
            default:
                if ch.isWhitespace || ch == "\u{200F}" || ch == "\u{200E}" || ch == "\u{066C}" { continue }
                out.append(ch)
            }
        }
        return out
    }

    /// يحلل رقماً واحداً. يرجع nil عند الإدخال غير الصالح.
    /// "12,5" و"12.5" و"١٢٫٥" كلها تعطي 12.5.
    public static func parse(_ text: String) -> Double? {
        let n = normalize(text)
        if n.isEmpty { return nil }
        // أكثر من نقطة عشرية = غير صالح
        if n.filter({ $0 == "." }).count > 1 { return nil }
        return Double(n)
    }

    /// تنسيق عدد للعرض بدون أصفار زائدة.
    public static func format(_ value: Double, maxFractionDigits: Int = 3) -> String {
        if value.isNaN || value.isInfinite { return "—" }
        let f = NumberFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.maximumFractionDigits = maxFractionDigits
        f.minimumFractionDigits = 0
        f.usesGroupingSeparator = false
        return f.string(from: NSNumber(value: value)) ?? String(value)
    }
}
