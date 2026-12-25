import Foundation

/// حسابات الورشة المستقلة. الأطوال بالمليمتر.
public enum ShopMath {
    /// طول شريط التلبيس مع زيادة التشذيب لكل حافة.
    public static func banding(length: Double, width: Double, quantity: Int, longEdges: Int, shortEdges: Int, allowance: Double) -> Double {
        let long = Double(min(2, max(0, longEdges))), short = Double(min(2, max(0, shortEdges)))
        return Double(max(0, quantity)) * (long * (max(length, width) + allowance) + short * (min(length, width) + allowance))
    }

    public static func volumeM3(length: Double, width: Double, thickness: Double, quantity: Int) -> Double {
        max(0, length) * max(0, width) * max(0, thickness) * Double(max(0, quantity)) / 1e9
    }

    /// إطار منتظم من n ضلعاً: زاوية ضبط المنشار، الزاوية الداخلية، وطول الضلع الخارجي.
    public static func polygon(sides: Int, outerDiameter: Double) -> (miter: Double, interior: Double, side: Double)? {
        guard sides >= 3 else { return nil }
        let n = Double(sides)
        return (180 / n, 180 * (n - 2) / n, outerDiameter * sin(.pi / n))
    }

    /// زاوية ضبط المنشار لوصل قطعتين بزاوية ركن معينة.
    public static func miter(forCorner angle: Double) -> Double { (180 - angle) / 2 }

    public static func slope(rise: Double, run: Double) -> (angle: Double, diagonal: Double) {
        (atan2(rise, run) * 180 / .pi, (rise * rise + run * run).squareRoot())
    }

    public struct Joints: Equatable, Sendable {
        public var tenonThickness, tenonLength, mortiseDepth, dadoDepth, rabbetDepth, dowelDiameter: Double
        public var dowelPositions: [Double]
    }
    /// قيم إرشادية شائعة حسب سماكة الخشب وعرض الوصلة.
    public static func joints(thickness t: Double, width: Double) -> Joints? {
        guard t >= 8, width >= 40 else { return nil }
        let dowel = [12.0, 10, 8, 6].first { $0 <= t / 2 } ?? 4
        let count = max(2, Int(width / 150) + 2)
        let edge = min(30, width / 4)
        let step = (width - 2 * edge) / Double(count - 1)
        return Joints(tenonThickness: t / 3, tenonLength: t * 1.5, mortiseDepth: t * 1.5 + 2,
                      dadoDepth: t / 3, rabbetDepth: t / 2, dowelDiameter: dowel,
                      dowelPositions: (0..<count).map { edge + Double($0) * step })
    }

    /// تقدير عدد الألواح من المساحة (التوزيع الفعلي في قسم التقطيع).
    public static func sheetsNeeded(partsArea: Double, sheetArea: Double, wastePercent: Double) -> Int {
        guard partsArea > 0, sheetArea > 0 else { return 0 }
        return Int((partsArea * (1 + max(0, wastePercent) / 100) / sheetArea - 1e-9).rounded(.up))
    }

    public static func pieceCost(area: Double, sheetArea: Double, sheetPrice: Double, wastePercent: Double,
                                 bandingLength: Double, bandingPricePerMeter: Double,
                                 hardware: Double, labor: Double) -> Double {
        let wood = sheetArea > 0 ? area * (1 + wastePercent / 100) / sheetArea * sheetPrice : 0
        return wood + bandingLength / 1000 * bandingPricePerMeter + hardware + labor
    }
}

/// نتيجة حاسبة محفوظة داخل مشروع.
public struct SavedCalc: Codable, Equatable, Sendable, Identifiable {
    public var id: UUID
    public var title: String
    public var lines: [String]
    public var date: Date
    public init(id: UUID = UUID(), title: String, lines: [String], date: Date = Date()) {
        self.id = id; self.title = title; self.lines = lines; self.date = date
    }
}

public enum CSV {
    /// نص CSV يبدأ بعلامة BOM ليظهر العربي صحيحاً في Excel.
    public static func make(_ rows: [[String]]) -> String {
        func cell(_ s: String) -> String {
            var v = s
            // منع تنفيذ النص كمعادلة
            if let f = v.first, "=+-@".contains(f), Double(v) == nil { v = "'" + v }
            if v.contains(where: { $0 == "," || $0 == "\"" || $0 == "\n" || $0 == "\r\n" }) {
                v = "\"" + v.replacingOccurrences(of: "\"", with: "\"\"") + "\""
            }
            return v
        }
        return "\u{FEFF}" + rows.map { $0.map(cell).joined(separator: ",") }.joined(separator: "\r\n") + "\r\n"
    }
}

public enum ProjectionView: String, CaseIterable, Sendable {
    case front, side, top
    public var arabicName: String { self == .front ? "أمامي" : self == .side ? "جانبي" : "علوي" }
}

public struct ProjectionRect: Equatable, Sendable {
    public var x, y, width, height: Double
    /// خط متقطع: واجهة (باب أو درج) أمام الهيكل.
    public var dashed: Bool
}

extension Cabinet {
    /// مسقط الخزانة. المحور y من الأسفل إلى الأعلى. في المسقط الجانبي الواجهة إلى اليسار.
    public func projection(_ view: ProjectionView, fronts: Bool = true) -> (width: Double, height: Double, rects: [ProjectionRect]) {
        var out: [ProjectionRect] = []
        func add(_ x: Double, _ y: Double, _ w: Double, _ h: Double, dashed: Bool = false) {
            out.append(ProjectionRect(x: x, y: y, width: w, height: h, dashed: dashed))
        }
        let t = thickness
        let back = hasBack ? backThickness : 0
        let hasFronts = fronts && sections.contains { $0.doors > 0 || $0.drawers > 0 }
        let face = hasFronts ? t : 0
        switch view {
        case .front:
            let c = carcass
            for p in [c.bottom, c.left, c.right, c.top] { add(p.x, p.y, p.width, p.height) }
            for (i, s) in sections.enumerated() {
                if i < sections.count - 1 { add(sectionX(i) + s.width, t, t, innerHeight) }
                for sh in s.shelves { add(sectionX(i), t + sh.y, s.width, t) }
                if let y = coverShelfY(section: i) { add(sectionX(i), t + y, s.width, t) }
                guard fronts else { continue }
                for f in drawerFronts(section: i) { add(f.x, f.y, f.width, f.height, dashed: true) }
                for d in doorLayouts(section: i) { add(d.x, d.y, d.width, d.height, dashed: true) }
            }
            return (width, height, out)
        case .side:
            add(face, 0, depth - back, t)
            add(face, t, depth - back, sideHeight)
            add(face, height - t, depth - back, t)
            if hasBack { add(face + depth - back, 1, back, height - 2) }
            if hasFronts { add(0, 0, face, height, dashed: true) }
            return (depth + face, height, out)
        case .top:
            add(0, face, width, depth - back)
            if hasBack { add(1, face + depth - back, width - 2, back) }
            if hasFronts { add(0, 0, width, face, dashed: true) }
            return (width, depth + face, out)
        }
    }
}
