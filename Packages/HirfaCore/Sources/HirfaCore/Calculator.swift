import Foundation

public enum CalcError: Error, Equatable {
    case syntax
    case divisionByZero
}

/// محلل تعبيرات حسابية: + - * / ( ) ونسبة مئوية بعد الرقم.
public struct ExpressionEvaluator {
    private var chars: [Character]
    private var pos = 0

    public static func evaluate(_ text: String) throws -> Double {
        var e = ExpressionEvaluator(chars: Array(NumberParser.normalize(text)))
        if e.chars.isEmpty { throw CalcError.syntax }
        let v = try e.parseExpr()
        if e.pos != e.chars.count { throw CalcError.syntax }
        if v.isNaN || v.isInfinite { throw CalcError.syntax }
        return v
    }

    private init(chars: [Character]) { self.chars = chars }

    private var peek: Character? { pos < chars.count ? chars[pos] : nil }

    private mutating func parseExpr() throws -> Double {
        var v = try parseTerm()
        while let c = peek, c == "+" || c == "-" {
            pos += 1
            let r = try parseTerm()
            v = c == "+" ? v + r : v - r
        }
        return v
    }

    private mutating func parseTerm() throws -> Double {
        var v = try parseUnary()
        while let c = peek, c == "*" || c == "/" {
            pos += 1
            let r = try parseUnary()
            if c == "*" { v *= r } else {
                if r == 0 { throw CalcError.divisionByZero }
                v /= r
            }
        }
        return v
    }

    private mutating func parseUnary() throws -> Double {
        if let c = peek, c == "-" { pos += 1; return -(try parseUnary()) }
        if let c = peek, c == "+" { pos += 1; return try parseUnary() }
        return try parsePrimary()
    }

    private mutating func parsePrimary() throws -> Double {
        if peek == "(" {
            pos += 1
            let v = try parseExpr()
            guard peek == ")" else { throw CalcError.syntax }
            pos += 1
            return try parsePercent(v)
        }
        let start = pos
        while let c = peek, c.isNumber && c.isASCII || c == "." { pos += 1 }
        guard pos > start, let v = Double(String(chars[start..<pos])) else { throw CalcError.syntax }
        return try parsePercent(v)
    }

    private mutating func parsePercent(_ v: Double) throws -> Double {
        if peek == "%" { pos += 1; return v / 100 }
        return v
    }
}

/// عمليات هندسية للنجارة، كلها بالمليمتر.
public enum WoodworkMath {
    public static func rectArea(_ l: Double, _ w: Double) -> Double { l * w }
    public static func rectPerimeter(_ l: Double, _ w: Double) -> Double { 2 * (l + w) }
    public static func volume(_ l: Double, _ w: Double, _ t: Double) -> Double { l * w * t }

    /// عدد الألواح اللازمة نظرياً (بدون تقطيع فعلي) مع نسبة هدر.
    public static func sheetsNeeded(totalPartsArea: Double, sheetArea: Double, wastePercent: Double) -> Int {
        guard sheetArea > 0 else { return 0 }
        let need = totalPartsArea * (1 + wastePercent / 100)
        return Int((need / sheetArea).rounded(.up))
    }

    public static func wastePercent(usedArea: Double, totalArea: Double) -> Double {
        guard totalArea > 0 else { return 0 }
        return max(0, (totalArea - usedArea) / totalArea * 100)
    }

    /// تقسيم مسافة إلى n أقسام متساوية تفصل بينها n-1 قاطعاً بسماكة معينة.
    /// يرجع عرض القسم الواحد الصافي.
    public static func equalDivisions(total: Double, count: Int, dividerThickness: Double) -> Double? {
        guard count >= 1 else { return nil }
        let net = total - Double(count - 1) * dividerThickness
        guard net > 0 else { return nil }
        return net / Double(count)
    }

    /// طول الوتر لقص بزاوية: طول القطعة بعد القص المائل.
    public static func miterLength(width: Double, angleDegrees: Double) -> Double? {
        let a = angleDegrees * .pi / 180
        let c = cos(a)
        guard abs(c) > 1e-9 else { return nil }
        return width / c
    }

    /// زاوية القص لتشكيل زاوية داخلية معينة بين قطعتين متماثلتين (مثلاً 90° → 45°).
    public static func miterAngle(forCornerDegrees corner: Double) -> Double { corner / 2 }
}

public enum DivisionLayout {
    /// بعد بداية كل قاطع عن طرف البداية.
    public static func dividerStarts(count: Int, section: Double, dividerThickness: Double) -> [Double] {
        guard count > 1 else { return [] }
        return (1..<count).map { Double($0) * section + Double($0 - 1) * dividerThickness }
    }
}
