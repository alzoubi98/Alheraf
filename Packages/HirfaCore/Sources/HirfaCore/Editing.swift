import Foundation

/// سجل تراجع/إعادة عام. التغييرات المتلاحقة خلال مهلة قصيرة تُدمج في خطوة واحدة.
public struct History<Value: Equatable> {
    public private(set) var past: [Value] = []
    public private(set) var future: [Value] = []
    private var lastRecord: Date?
    public let limit: Int

    public init(limit: Int = 60) { self.limit = limit }
    public var canUndo: Bool { !past.isEmpty }
    public var canRedo: Bool { !future.isEmpty }

    /// يسجل الحالة السابقة للتغيير.
    public mutating func record(_ previous: Value, at date: Date = Date(), coalescing window: TimeInterval = 0.6) {
        defer { lastRecord = date }
        future = []
        if let last = lastRecord, date.timeIntervalSince(last) < window, !past.isEmpty { return }
        past.append(previous)
        if past.count > limit { past.removeFirst() }
    }

    public mutating func undo(current: Value) -> Value? {
        guard let v = past.popLast() else { return nil }
        future.append(current); lastRecord = nil
        return v
    }

    public mutating func redo(current: Value) -> Value? {
        guard let v = future.popLast() else { return nil }
        past.append(current); lastRecord = nil
        return v
    }
}

extension Cabinet {
    /// يضيف رفاً في منتصف أكبر فراغ دون تحريك الرفوف الموجودة. يرجع nil إن لم يوجد مكان.
    @discardableResult
    public mutating func addShelf(section i: Int) -> UUID? {
        guard sections.indices.contains(i) else { return nil }
        var bottom = drawerReservedHeight(section: i)
        var best: (start: Double, size: Double) = (0, 0)
        for y in sections[i].shelves.map(\.y).sorted() + [innerHeight] {
            if y - bottom > best.size { best = (bottom, y - bottom) }
            bottom = max(bottom, y + thickness)
        }
        guard best.size >= thickness else { return nil }
        let shelf = Shelf(y: best.start + (best.size - thickness) / 2)
        sections[i].shelves.append(shelf)
        sections[i].shelves.sort { $0.y < $1.y }
        return shelf.id
    }

    public mutating func removeShelf(section i: Int, id: UUID) {
        guard sections.indices.contains(i) else { return }
        sections[i].shelves.removeAll { $0.id == id }
    }

    /// يحذف القاطع بعد القسم i ويدمج القسمين (تبقى رفوف وأبواب وأدراج الأيسر).
    public mutating func removeDivider(afterSection i: Int) {
        guard sections.indices.contains(i), sections.indices.contains(i + 1) else { return }
        sections[i].width += thickness + sections[i + 1].width
        sections.remove(at: i + 1)
    }
}
