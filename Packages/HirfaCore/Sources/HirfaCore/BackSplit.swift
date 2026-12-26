import Foundation

/// تقسيم ظهر الخزانة إلى قطع أفقياً ورأسياً. المقاسات المخصصة لكل القطع ما عدا الأخيرة،
/// والأخيرة تأخذ الباقي فيبقى مجموع القطع مساوياً لمقاس الظهر تماماً.
public struct BackSplit: Codable, Equatable, Sendable {
    public var columns: Int
    public var rows: Int
    public var columnWidths: [Double]?   // من اليسار
    public var rowHeights: [Double]?     // من الأسفل

    public static let maxPerAxis = 8
    public static let minPiece: Double = 50

    public init(columns: Int = 1, rows: Int = 1, columnWidths: [Double]? = nil, rowHeights: [Double]? = nil) {
        self.columns = columns; self.rows = rows
        self.columnWidths = columnWidths; self.rowHeights = rowHeights
    }

    /// مقاسات القطع على محور واحد. المقاسات غير الصالحة تُهمل ويُقسم بالتساوي.
    public static func sizes(total: Double, count: Int, custom: [Double]?) -> [Double] {
        let n = min(max(1, count), maxPerAxis)
        if let c = custom, c.count == n - 1, c.allSatisfy({ $0 >= minPiece }) {
            let last = total - c.reduce(0, +)
            if last >= minPiece - 1e-9 { return c + [last] }
        }
        return Array(repeating: total / Double(n), count: n)
    }

    /// يغير مقاس قطعة واحدة؛ الفرق تأخذه القطعة الأخيرة (أو التي قبلها إن عُدلت الأخيرة).
    public static func setting(_ sizes: [Double], index: Int, to value: Double) -> [Double]? {
        guard sizes.count > 1, sizes.indices.contains(index), value >= minPiece else { return nil }
        var out = sizes
        let partner = index == sizes.count - 1 ? index - 1 : sizes.count - 1
        let rest = out[partner] - (value - out[index])
        guard rest >= minPiece else { return nil }
        out[index] = value; out[partner] = rest
        return Array(out.dropLast())
    }
}

public struct BackPanel: Equatable, Sendable {
    public var column: Int
    public var row: Int
    public var x: Double      // من يسار الخزانة
    public var y: Double      // من أسفل الخزانة
    public var width: Double
    public var height: Double
    public var name: String
}

extension Cabinet {
    /// المقاس الكلي للظهر (يقل 1 مم من كل جانب عن الخزانة).
    public var backWidth: Double { width - 2 }
    public var backHeight: Double { height - 2 }

    public var backColumnWidths: [Double] {
        BackSplit.sizes(total: backWidth, count: backSplit?.columns ?? 1, custom: backSplit?.columnWidths)
    }
    public var backRowHeights: [Double] {
        BackSplit.sizes(total: backHeight, count: backSplit?.rows ?? 1, custom: backSplit?.rowHeights)
    }

    /// قطع الظهر مرتبة من الأسفل ثم من اليسار. فارغة إن كانت الخزانة بلا ظهر.
    public func backPanels() -> [BackPanel] {
        guard hasBack else { return [] }
        let ws = backColumnWidths, hs = backRowHeights
        var out: [BackPanel] = []
        var y = 1.0
        for (r, h) in hs.enumerated() {
            var x = 1.0
            for (c, w) in ws.enumerated() {
                let name = ws.count * hs.count == 1 ? "ظهر" : "ظهر صف \(r + 1) عمود \(c + 1)"
                out.append(BackPanel(column: c, row: r, x: x, y: y, width: w, height: h, name: name))
                x += w
            }
            y += h
        }
        return out
    }

    /// مقاسات الأعمدة بحيث تقع الوصلات على منتصف القواطع الرأسية.
    private var dividerAlignedWidths: [Double] {
        var out: [Double] = []
        var previous = 1.0
        for i in 0..<max(0, sections.count - 1) {
            let joint = sectionX(i) + sections[i].width + thickness / 2
            out.append(joint - previous)
            previous = joint
        }
        out.append(width - 1 - previous)
        return out
    }

    /// توزيع تلقائي حسب العدد المختار: على القواطع إن ساوى عدد الأعمدة عدد الأقسام، وإلا بالتساوي.
    public mutating func setBackSplit(columns: Int, rows: Int) {
        let c = min(max(1, columns), BackSplit.maxPerAxis), r = min(max(1, rows), BackSplit.maxPerAxis)
        guard c * r > 1 else { backSplit = nil; return }
        let aligned = c > 1 && c == sections.count ? Array(dividerAlignedWidths.dropLast()) : nil
        backSplit = BackSplit(columns: c, rows: r, columnWidths: aligned)
    }

    /// أقل عدد قطع تتسع في اللوح، مع تفضيل وضع الوصلات على القواطع.
    public mutating func suggestBackSplit(sheetLength: Double = 2440, sheetWidth: Double = 1220) {
        let long = max(sheetLength, sheetWidth), short = min(sheetLength, sheetWidth)
        func fits(_ w: Double, _ h: Double) -> Bool { max(w, h) <= long + 1e-6 && min(w, h) <= short + 1e-6 }
        var best: (c: Int, r: Int)?
        for r in 1...BackSplit.maxPerAxis {
            for c in 1...BackSplit.maxPerAxis where fits(backWidth / Double(c), backHeight / Double(r)) {
                if best == nil || c * r < best!.c * best!.r { best = (c, r) }
            }
        }
        guard let b = best else { return }
        let n = sections.count
        if n > 1, n <= BackSplit.maxPerAxis {
            let widest = dividerAlignedWidths.max() ?? backWidth
            if let r = (1...BackSplit.maxPerAxis).first(where: { fits(widest, backHeight / Double($0)) }), n * r <= b.c * b.r + 1 {
                setBackSplit(columns: n, rows: r); return
            }
        }
        setBackSplit(columns: b.c, rows: b.r)
    }
}
