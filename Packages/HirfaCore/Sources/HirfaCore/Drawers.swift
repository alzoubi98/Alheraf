import Foundation

public enum SlideType: String, Codable, CaseIterable, Sendable {
    case sideMount, undermount, woodRunner

    public var arabicName: String {
        switch self {
        case .sideMount: return "سكة جانبية (رمان بلي)"
        case .undermount: return "سكة سفلية مخفية"
        case .woodRunner: return "مجرى خشبي"
        }
    }
    /// الخلوص الشائع لكل جانب (مم). يجب مطابقته مع نشرة مصنع السكة.
    public var sideClearance: Double {
        switch self {
        case .sideMount: return 12.7
        case .undermount: return 5
        case .woodRunner: return 1
        }
    }
}

public struct DrawerSpec: Equatable, Sendable {
    public var boxWidth: Double
    public var boxHeight: Double
    public var slideLength: Double
    public var boxThickness: Double
    public var sideClearance: Double
    public var sideLength: Double
    public var frontBackLength: Double
    public var bottomWidth: Double
    public var bottomLength: Double
}

public enum DrawerCalculator {
    public static let standardSlides: [Double] = [250, 300, 350, 400, 450, 500, 550, 600]

    /// أطول سكة قياسية تتسع في العمق مع ترك 10 مم خلفها.
    public static func slideLength(forDepth depth: Double) -> Double? {
        standardSlides.last { $0 <= depth - 10 }
    }

    /// - openingWidth/Height: فتحة الدرج الصافية. depth: العمق الداخلي المتاح.
    public static func calculate(openingWidth: Double, openingHeight: Double, depth: Double, slide: SlideType,
                                 boxThickness t: Double, bottomThickness: Double, sideClearance: Double? = nil) -> DrawerSpec? {
        let c = sideClearance ?? slide.sideClearance
        let w = openingWidth - 2 * c
        let h = openingHeight - 40   // 15 مم أسفل الصندوق و25 مم فوقه
        guard t > 0, bottomThickness >= 0, c >= 0, w > 2 * t + 50, h >= 40,
              let len = slideLength(forDepth: depth) else { return nil }
        // القاع يثبت من الأسفل بعرض وطول الصندوق، فيُطرح سمكه من ارتفاع الجوانب
        return DrawerSpec(boxWidth: w, boxHeight: h - bottomThickness, slideLength: len, boxThickness: t, sideClearance: c,
                          sideLength: len, frontBackLength: w - 2 * t, bottomWidth: w, bottomLength: len)
    }
}

public enum DoorMount: String, Codable, CaseIterable, Sendable {
    case fullOverlay, halfOverlay, inset
    public var arabicName: String {
        switch self {
        case .fullOverlay: return "تغطية كاملة"
        case .halfOverlay: return "تغطية نصفية"
        case .inset: return "داخلي"
        }
    }
    /// مقدار التغطية لكل جانب (سالب = خلوص للباب الداخلي).
    public func overlay(thickness: Double) -> Double {
        switch self {
        case .fullOverlay: return thickness - 1.5
        case .halfOverlay: return thickness / 2 - 1.5
        case .inset: return -2
        }
    }
}

public struct DoorSpec: Equatable, Sendable {
    public var doorWidth: Double
    public var doorHeight: Double
    public var doors: Int
    public var hingesPerDoor: Int
    public var hingePositions: [Double]   // من أسفل الباب
    public var weightKg: Double           // تقديري لكثافة MDF
}

public enum DoorCalculator {
    public static let cupDiameter: Double = 35
    public static let cupDepth: Double = 12.5
    public static let cupCenterFromEdge: Double = 22.5
    public static let plateFromFront: Double = 37

    public static func hingeCount(height: Double, width: Double) -> Int {
        var n: Int
        switch height {
        case ...900: n = 2
        case ...1600: n = 3
        case ...2000: n = 4
        case ...2400: n = 5
        default: n = 6
        }
        if width > 600 { n += 1 }
        return n
    }

    /// مفصلتان على بعد 100 مم من الطرفين (أو أقل للأبواب القصيرة) والباقي بالتساوي.
    public static func hingePositions(height: Double, count: Int) -> [Double] {
        guard height > 0, count > 0 else { return [] }
        if count == 1 { return [height / 2] }
        let end = min(100, height / 4)
        let step = (height - 2 * end) / Double(count - 1)
        return (0..<count).map { end + Double($0) * step }
    }

    public static func calculate(openingWidth: Double, openingHeight: Double, thickness: Double,
                                 mount: DoorMount, doors: Int) -> DoorSpec? {
        guard openingWidth > 0, openingHeight > 0, thickness > 0, doors >= 1, doors <= 2 else { return nil }
        let o = mount.overlay(thickness: thickness)
        let w = (openingWidth + 2 * o - Double(doors - 1) * 3) / Double(doors)
        let h = openingHeight + 2 * o
        guard w >= 100, h >= 100 else { return nil }
        let n = hingeCount(height: h, width: w)
        return DoorSpec(doorWidth: w, doorHeight: h, doors: doors, hingesPerDoor: n,
                        hingePositions: hingePositions(height: h, count: n),
                        weightKg: w * h * thickness / 1_000_000_000 * 750)
    }
}
