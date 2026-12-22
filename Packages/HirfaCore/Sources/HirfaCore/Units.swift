import Foundation

/// وحدات الطول المدعومة. القيمة الأساسية الداخلية دائماً بالمليمتر.
public enum LengthUnit: String, CaseIterable, Codable, Sendable {
    case mm, cm, m, inch, ft

    /// عدد المليمترات في الوحدة الواحدة.
    public var millimeters: Double {
        switch self {
        case .mm: return 1
        case .cm: return 10
        case .m: return 1000
        case .inch: return 25.4
        case .ft: return 304.8
        }
    }

    public var symbol: String {
        switch self {
        case .mm: return "mm"
        case .cm: return "cm"
        case .m: return "m"
        case .inch: return "in"
        case .ft: return "ft"
        }
    }

    public var arabicName: String {
        switch self {
        case .mm: return "مليمتر"
        case .cm: return "سنتيمتر"
        case .m: return "متر"
        case .inch: return "بوصة"
        case .ft: return "قدم"
        }
    }

    public func toMM(_ value: Double) -> Double { value * millimeters }
    public func fromMM(_ mm: Double) -> Double { mm / millimeters }

    public static func convert(_ value: Double, from: LengthUnit, to: LengthUnit) -> Double {
        to.fromMM(from.toMM(value))
    }
}

public enum Area {
    /// مساحة بالمتر المربع من مليمتر مربع.
    public static func squareMeters(fromMM2 v: Double) -> Double { v / 1_000_000 }
}
