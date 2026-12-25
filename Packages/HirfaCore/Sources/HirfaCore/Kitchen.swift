import Foundation

public enum KitchenShape: String, Codable, CaseIterable, Sendable {
    case straight, lShape, uShape, parallel, island, custom
}

public enum UnitType: String, Codable, CaseIterable, Sendable {
    case base, wall, corner, drawers, sink, oven, fridge, tall
}

/// جدار من الغرفة: رقمه ضمن المخطط وطوله.
public struct KitchenOpening: Codable, Equatable, Sendable, Identifiable {
    public enum Kind: String, Codable, Sendable { case door, window, column, plumbing, drain, electric }
    public var id: UUID
    public var kind: Kind
    public var wall: Int          // 0 = الجدار الأول، 1 = الثاني...
    public var offset: Double     // المسافة من بداية الجدار (مم)
    public var width: Double
    public init(id: UUID = UUID(), kind: Kind, wall: Int, offset: Double, width: Double) {
        self.id = id; self.kind = kind; self.wall = wall; self.offset = offset; self.width = width
    }
}

public struct KitchenUnit: Codable, Equatable, Sendable, Identifiable {
    public var id: UUID
    public var type: UnitType
    public var wall: Int
    public var offset: Double     // موضع بداية الوحدة على الجدار
    public var width: Double
    public var height: Double
    public var depth: Double
    public var isUpper: Bool
    public var name: String
    public init(id: UUID = UUID(), type: UnitType, wall: Int, offset: Double, width: Double, height: Double, depth: Double, isUpper: Bool, name: String) {
        self.id = id; self.type = type; self.wall = wall; self.offset = offset; self.width = width
        self.height = height; self.depth = depth; self.isUpper = isUpper; self.name = name
    }
}

public struct KitchenRoom: Codable, Equatable, Sendable {
    public var wall1Length: Double
    public var wall2Length: Double
    public var width: Double          // عرض الغرفة (للمتوازي والجزيرة)
    public var height: Double
    public var openings: [KitchenOpening]
    /// طول الجدار الثالث (حرف U). nil = مثل الثاني.
    public var wall3Length: Double?
    public init(wall1Length: Double, wall2Length: Double = 0, width: Double = 0, height: Double = 2600, openings: [KitchenOpening] = []) {
        self.wall1Length = wall1Length; self.wall2Length = wall2Length; self.width = width
        self.height = height; self.openings = openings
    }
}

public struct KitchenDesign: Codable, Equatable, Sendable {
    public var shape: KitchenShape
    public var room: KitchenRoom
    public var units: [KitchenUnit]
    public var baseHeight: Double = 870
    public var baseDepth: Double = 600
    public var wallHeight: Double = 720
    public var wallDepth: Double = 330
    public var wallBottom: Double = 1450      // ارتفاع أسفل الخزائن العلوية عن الأرض
    public var counterThickness: Double = 30
    public var islandClearance: Double = 1000 // ممر حول الجزيرة

    public init(shape: KitchenShape, room: KitchenRoom, units: [KitchenUnit] = []) {
        self.shape = shape; self.room = room; self.units = units
    }
}

public enum KitchenGenerator {
    public static let standardWidths: [Double] = [900, 800, 600, 500, 450, 400, 300]

    /// أي جدران يستخدمها الشكل، مع طول كل جدار مستخدم (بعد خصم عمق الخزائن في الزوايا).
    static func wallLengths(shape: KitchenShape, room: KitchenRoom, depth: Double) -> [(wall: Int, length: Double, start: Double)] {
        switch shape {
        case .straight, .island, .custom:
            return [(0, room.wall1Length, 0)]
        case .lShape:
            // الجدار الأول كامل، الثاني بعد خصم عمق خزائن الجدار الأول
            return [(0, room.wall1Length, 0), (1, max(0, room.wall2Length - depth), depth)]
        case .uShape:
            let side = max(0, room.wall2Length - depth)
            let third = max(0, (room.wall3Length ?? room.wall2Length) - depth)
            return [(0, room.wall1Length, 0), (1, side, depth), (2, third, depth)]
        case .parallel:
            return [(0, room.wall1Length, 0), (1, room.wall1Length, 0)]
        }
    }

    /// يملأ طول جدار بوحدات بعرض قياسي مع تجنب الفتحات (أبواب/أعمدة/نوافذ للعلوي)، ويوزع الفائض بالتساوي.
    /// يرجع قائمة عروض للوحدات المتتالية؛ الفتحات تُعامل كفراغات.
    public static func fill(length: Double, blocked: [(start: Double, end: Double)]) -> [(offset: Double, width: Double)] {
        // مقاطع حرة بين الفتحات
        var cursor = 0.0
        var segments: [(Double, Double)] = []
        for b in blocked.sorted(by: { $0.start < $1.start }) {
            if b.start > cursor { segments.append((cursor, min(b.start, length))) }
            cursor = max(cursor, b.end)
        }
        if cursor < length { segments.append((cursor, length)) }

        var result: [(Double, Double)] = []
        for (a, b) in segments {
            var remaining = b - a
            var pos = a
            guard remaining >= 300 else { continue }
            var widths: [Double] = []
            // اختيار عروض قياسية بالترتيب التنازلي
            while remaining >= 300 {
                if let w = standardWidths.first(where: { $0 <= remaining + 1e-9 && (remaining - $0 == 0 || remaining - $0 >= 300) }) {
                    widths.append(w); remaining -= w
                } else { break }
            }
            // الفائض الصغير يوزع على الوحدات بالتساوي
            if !widths.isEmpty && remaining > 0 {
                let extra = remaining / Double(widths.count)
                widths = widths.map { $0 + extra }
            }
            for w in widths { result.append((pos, w)); pos += w }
        }
        return result
    }

    public static func generate(shape: KitchenShape, room: KitchenRoom,
                                withSink: Bool = true, withOven: Bool = true, withFridge: Bool = true) -> KitchenDesign {
        var d = KitchenDesign(shape: shape, room: room)
        var units: [KitchenUnit] = []
        let walls = wallLengths(shape: shape, room: room, depth: d.baseDepth)
        var fridgePlaced = !withFridge
        var sinkPlaced = !withSink
        var ovenPlaced = !withOven

        for (wall, length, start) in walls {
            let blocked: [(Double, Double)] = room.openings
                .filter { $0.wall == wall && ($0.kind == .door || $0.kind == .column) }
                .map { ($0.offset - start, $0.offset - start + $0.width) }
            let slots = fill(length: length, blocked: blocked)
            // الثلاجة تُوضع في آخر مقطع عرضه 600 مم فأكثر على هذا الجدار
            func underAnyWindow(_ offset: Double, _ width: Double) -> Bool {
                room.openings.contains {
                    $0.wall == wall && $0.kind == .window && $0.offset < offset + width && $0.offset + $0.width > offset
                }
            }
            let fridgeIdx = fridgePlaced ? -1 : (slots.lastIndex(where: {
                $0.width >= 600 && !underAnyWindow(start + $0.offset, min($0.width, 700))
            }) ?? -1)
            for (idx, slot) in slots.enumerated() {
                var type: UnitType = slot.width >= 800 ? .drawers : .base
                var width = slot.width
                var name = "وحدة سفلية"
                if !fridgePlaced && idx == fridgeIdx {
                    type = .fridge; fridgePlaced = true; name = "ثلاجة"
                    width = min(width, 700)
                } else if !sinkPlaced && width >= 800 {
                    type = .sink; sinkPlaced = true; name = "حوض"
                } else if !ovenPlaced && width >= 600 && type != .sink {
                    type = .oven; ovenPlaced = true; name = "فرن"
                } else if type == .drawers { name = "وحدة أدراج" }
                let h = type == .fridge ? 1800 : d.baseHeight
                units.append(KitchenUnit(type: type, wall: wall, offset: start + slot.offset, width: width, height: h,
                                         depth: d.baseDepth, isUpper: false, name: name))
                // خزانة علوية فوق الوحدات العادية، وليس فوق نافذة
                let underWindow = room.openings.contains {
                    $0.wall == wall && $0.kind == .window &&
                    $0.offset < start + slot.offset + width && $0.offset + $0.width > start + slot.offset
                }
                if (type == .base || type == .drawers || type == .sink) && !underWindow {
                    units.append(KitchenUnit(type: .wall, wall: wall, offset: start + slot.offset, width: width,
                                             height: d.wallHeight, depth: d.wallDepth, isUpper: true, name: "وحدة علوية"))
                }
            }
        }

        if shape == .island {
            let islandLen = min(room.wall1Length * 0.5, 2400)
            if room.width >= d.baseDepth + d.islandClearance + 900 + d.islandClearance {
                units.append(KitchenUnit(type: .base, wall: 9, offset: (room.wall1Length - islandLen) / 2, width: islandLen,
                                         height: d.baseHeight, depth: 900, isUpper: false, name: "جزيرة"))
            }
        }
        d.units = units
        return d
    }

    /// هل تتقاطع الوحدة مع باب أو عمود (أي وحدة) أو نافذة (العلوية والطويلة)؟
    public static func isBlocked(_ u: KitchenUnit, in d: KitchenDesign) -> Bool {
        let tall = u.isUpper || u.type == .tall || u.type == .fridge
        return d.room.openings.contains { o in
            let applies = o.kind == .door || o.kind == .column || (o.kind == .window && tall)
            return applies && o.wall == u.wall && u.offset < o.offset + o.width - 1e-6 && u.offset + u.width > o.offset + 1e-6
        }
    }

    /// يحرك وحدة بعد التحقق من الحدود وعدم التداخل مع وحدات مماثلة على الجدار نفسه.
    @discardableResult
    public static func move(unit id: UUID, toOffset newOffset: Double, in design: inout KitchenDesign) -> Bool {
        guard let i = design.units.firstIndex(where: { $0.id == id }) else { return false }
        let u = design.units[i]
        var moved = u
        moved.offset = newOffset
        if isBlocked(moved, in: design) { return false }
        let lens = wallLengths(shape: design.shape, room: design.room, depth: design.baseDepth)
        guard let w = lens.first(where: { $0.wall == u.wall }) else {
            // جزيرة أو جدار مخصص: حدود الجدار الأول
            let limit = design.room.wall1Length
            guard newOffset >= 0, newOffset + u.width <= limit else { return false }
            design.units[i].offset = newOffset
            return true
        }
        guard newOffset >= w.start - 1e-6, newOffset + u.width <= w.start + w.length + 1e-6 else { return false }
        for (j, o) in design.units.enumerated() where j != i && o.wall == u.wall && o.isUpper == u.isUpper {
            if newOffset < o.offset + o.width - 1e-6 && newOffset + u.width > o.offset + 1e-6 { return false }
        }
        design.units[i].offset = newOffset
        return true
    }

    @discardableResult
    public static func resize(unit id: UUID, width: Double? = nil, height: Double? = nil, depth: Double? = nil, in design: inout KitchenDesign) -> Bool {
        guard let i = design.units.firstIndex(where: { $0.id == id }) else { return false }
        var u = design.units[i]
        if let v = width { u.width = v }
        if let v = height { u.height = v }
        if let v = depth { u.depth = v }
        guard u.width >= 200, u.height >= 200, u.depth >= 200 else { return false }
        let old = design.units[i]
        if isBlocked(u, in: design) && !isBlocked(old, in: design) { return false }
        let wallEnd = wallLengths(shape: design.shape, room: design.room, depth: design.baseDepth)
            .first { $0.wall == u.wall }.map { $0.start + $0.length } ?? design.room.wall1Length
        if u.offset + u.width > wallEnd + 1e-6 && u.width > old.width { return false }
        design.units[i] = u
        // تحقق من التداخل بعد التغيير
        for (j, o) in design.units.enumerated() where j != i && o.wall == u.wall && o.isUpper == u.isUpper {
            if u.offset < o.offset + o.width - 1e-6 && u.offset + u.width > o.offset + 1e-6 {
                design.units[i] = old; return false
            }
        }
        return true
    }

    public static func remove(unit id: UUID, from design: inout KitchenDesign) {
        design.units.removeAll { $0.id == id }
    }

    /// أسطح العمل: طول وعرض لكل جدار للوحدات السفلية المتصلة.
    public static func countertops(_ design: KitchenDesign) -> [(wall: Int, length: Double, depth: Double)] {
        var out: [(Int, Double, Double)] = []
        let walls = Set(design.units.filter { !$0.isUpper && $0.type != .fridge }.map(\.wall))
        for w in walls.sorted() {
            let us = design.units.filter { $0.wall == w && !$0.isUpper && $0.type != .fridge }
            let lo = us.map(\.offset).min() ?? 0
            let hi = us.map { $0.offset + $0.width }.max() ?? 0
            out.append((w, hi - lo, us.map(\.depth).max() ?? design.baseDepth))
        }
        return out.map { (wall: $0.0, length: $0.1, depth: $0.2) }
    }

    /// خزانة الوحدة الواحدة؛ nil للثلاجة لأنها جهاز.
    public static func cabinet(for u: KitchenUnit, thickness: Double = 18) -> Cabinet? {
        if u.type == .fridge { return nil }
        var c = Cabinet(name: u.name, kind: u.isUpper ? .kitchenWall : .kitchenBase, height: u.height, width: u.width,
                        depth: u.depth, thickness: thickness)
        try? c.setSections(count: 1, shelvesPerSection: u.type == .drawers ? 0 : 1)
        if u.type == .drawers {
            c.sections[0].drawers = 3
            c.sections[0].drawerHeight = c.innerHeight / 3
        } else {
            c.sections[0].doors = u.width > 600 ? 2 : 1
        }
        return c
    }

    /// قائمة قطع تقريبية للمطبخ بالاعتماد على خزانة لكل وحدة.
    public static func cabinets(_ design: KitchenDesign, thickness: Double = 18) -> [Cabinet] {
        design.units.compactMap { cabinet(for: $0, thickness: thickness) }
    }
}
