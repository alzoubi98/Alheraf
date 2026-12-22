import Foundation

public enum CabinetKind: String, Codable, CaseIterable, Sendable {
    case wardrobe, kitchenBase, kitchenWall, storage, drawers, custom
}

public struct Shelf: Codable, Equatable, Sendable, Identifiable {
    public var id: UUID
    /// ارتفاع السطح السفلي للرف من أرضية التجويف الداخلي (مم).
    public var y: Double
    public init(id: UUID = UUID(), y: Double) { self.id = id; self.y = y }
}

public struct CabinetSection: Codable, Equatable, Sendable, Identifiable {
    public var id: UUID
    /// العرض الصافي للقسم (مم).
    public var width: Double
    public var shelves: [Shelf]
    public var drawers: Int
    public var doors: Int
    public init(id: UUID = UUID(), width: Double, shelves: [Shelf] = [], drawers: Int = 0, doors: Int = 0) {
        self.id = id; self.width = width; self.shelves = shelves; self.drawers = drawers; self.doors = doors
    }
}

public struct Cabinet: Codable, Equatable, Sendable {
    public var name: String
    public var kind: CabinetKind
    public var height: Double
    public var width: Double
    public var depth: Double
    public var thickness: Double
    public var backThickness: Double
    public var hasBack: Bool
    public var sections: [CabinetSection]
    public var materialName: String
    public var hingesPerDoor: Int

    public init(name: String = "خزانة", kind: CabinetKind = .wardrobe, height: Double = 2000, width: Double = 1000,
                depth: Double = 550, thickness: Double = 18, backThickness: Double = 6, hasBack: Bool = true,
                sections: [CabinetSection] = [], materialName: String = "MDF", hingesPerDoor: Int = 2) {
        self.name = name; self.kind = kind; self.height = height; self.width = width; self.depth = depth
        self.thickness = thickness; self.backThickness = backThickness; self.hasBack = hasBack
        self.sections = sections; self.materialName = materialName; self.hingesPerDoor = hingesPerDoor
        if self.sections.isEmpty { try? self.setSections(count: 1, shelvesPerSection: 3) }
    }

    // MARK: أبعاد التجويف
    public var innerWidth: Double { width - 2 * thickness }
    public var innerHeight: Double { height - 2 * thickness }
    public var shelfDepth: Double { depth - (hasBack ? backThickness : 0) }

    public enum CabinetError: Error, Equatable { case tooSmall, invalidCount }

    /// يقسم الخزانة إلى عدد أقسام متساوية ويوزع الرفوف تلقائياً.
    public mutating func setSections(count: Int, shelvesPerSection: Int) throws {
        guard count >= 1 else { throw CabinetError.invalidCount }
        guard let w = WoodworkMath.equalDivisions(total: innerWidth, count: count, dividerThickness: thickness) else {
            throw CabinetError.tooSmall
        }
        sections = (0..<count).map { _ in
            var s = CabinetSection(width: w)
            s.shelves = Cabinet.evenShelves(count: shelvesPerSection, innerHeight: innerHeight, thickness: thickness)
            return s
        }
    }

    /// توزيع رفوف بفراغات متساوية بين الأرضية والسقف.
    public static func evenShelves(count: Int, innerHeight: Double, thickness: Double) -> [Shelf] {
        guard count > 0 else { return [] }
        let gap = (innerHeight - Double(count) * thickness) / Double(count + 1)
        guard gap > 0 else { return [] }
        return (1...count).map { i in Shelf(y: Double(i) * gap + Double(i - 1) * thickness) }
    }

    public mutating func redistributeShelves(inSection index: Int, count: Int) {
        guard sections.indices.contains(index) else { return }
        sections[index].shelves = Cabinet.evenShelves(count: count, innerHeight: innerHeight, thickness: thickness)
    }

    /// يحرك رفاً مباشرة (من العرض ثلاثي الأبعاد) مع منع التداخل والخروج.
    @discardableResult
    public mutating func moveShelf(section si: Int, shelf id: UUID, toY newY: Double) -> Double? {
        guard sections.indices.contains(si), let i = sections[si].shelves.firstIndex(where: { $0.id == id }) else { return nil }
        let others = sections[si].shelves.filter { $0.id != id }
        var lo = 0.0, hi = innerHeight - thickness
        for o in others {
            if o.y < sections[si].shelves[i].y { lo = max(lo, o.y + thickness) }
            else { hi = min(hi, o.y - thickness) }
        }
        let clamped = min(max(newY, lo), hi)
        guard lo <= hi else { return nil }
        sections[si].shelves[i].y = clamped
        sections[si].shelves.sort { $0.y < $1.y }
        return clamped
    }

    /// يحرك القاطع الرأسي بين القسمين si و si+1 بإضافة delta إلى عرض الأول وطرحه من الثاني.
    @discardableResult
    public mutating func moveDivider(afterSection si: Int, delta: Double, minWidth: Double = 100) -> Bool {
        guard sections.indices.contains(si), sections.indices.contains(si + 1) else { return false }
        let a = sections[si].width + delta, b = sections[si + 1].width - delta
        guard a >= minWidth, b >= minWidth else { return false }
        sections[si].width = a; sections[si + 1].width = b
        return true
    }

    public mutating func setSectionWidth(_ index: Int, to newWidth: Double, minWidth: Double = 100) -> Bool {
        guard sections.indices.contains(index), newWidth >= minWidth else { return false }
        // نأخذ الفرق من القسم المجاور الأخير (أو السابق)
        let other = index == sections.count - 1 ? index - 1 : index + 1
        guard sections.indices.contains(other) else { return false }
        let delta = newWidth - sections[index].width
        guard sections[other].width - delta >= minWidth else { return false }
        sections[index].width = newWidth
        sections[other].width -= delta
        return true
    }

    /// تغيير الأبعاد الكلية مع إعادة توزيع الأقسام بنسبها.
    public mutating func resize(width newWidth: Double? = nil, height newHeight: Double? = nil, depth newDepth: Double? = nil) {
        let oldInner = sections.reduce(0) { $0 + $1.width }
        let oldInnerH = innerHeight
        if let v = newWidth { width = v }
        if let v = newHeight { height = v }
        if let v = newDepth { depth = v }
        let net = innerWidth - Double(max(0, sections.count - 1)) * thickness
        if oldInner > 0, net > 0 {
            for i in sections.indices { sections[i].width = sections[i].width / oldInner * net }
        }
        if oldInnerH > 0 {
            let r = innerHeight / oldInnerH
            for s in sections.indices {
                for h in sections[s].shelves.indices {
                    sections[s].shelves[h].y = min(sections[s].shelves[h].y * r, max(0, innerHeight - thickness))
                }
            }
        }
    }

    // MARK: قائمة القطع
    public struct PartSpec: Equatable, Sendable {
        public var name: String
        public var length: Double
        public var width: Double
        public var quantity: Int
        public var thickness: Double
        public var isBack: Bool
    }

    /// قطع الخزانة؛ الأبعاد (length ≥ width عند القطع الأفقية للتوحيد).
    public func parts() -> [PartSpec] {
        var out: [PartSpec] = []
        out.append(PartSpec(name: "جانب", length: height, width: depth, quantity: 2, thickness: thickness, isBack: false))
        out.append(PartSpec(name: "سقف/قاعدة", length: innerWidth, width: depth, quantity: 2, thickness: thickness, isBack: false))
        if sections.count > 1 {
            out.append(PartSpec(name: "قاطع رأسي", length: innerHeight, width: shelfDepth, quantity: sections.count - 1, thickness: thickness, isBack: false))
        }
        for (i, s) in sections.enumerated() where !s.shelves.isEmpty {
            out.append(PartSpec(name: "رف قسم \(i + 1)", length: s.width, width: shelfDepth, quantity: s.shelves.count, thickness: thickness, isBack: false))
        }
        if hasBack {
            out.append(PartSpec(name: "ظهر", length: height - 4, width: width - 4, quantity: 1, thickness: backThickness, isBack: true))
        }
        for (i, s) in sections.enumerated() {
            if s.doors > 0 {
                out.append(PartSpec(name: "باب قسم \(i + 1)", length: height - 4, width: (s.width + thickness) / Double(s.doors) - 3, quantity: s.doors, thickness: thickness, isBack: false))
            }
            if s.drawers > 0 {
                let front = innerHeight / Double(max(1, s.drawers + s.shelves.count + 1))
                out.append(PartSpec(name: "واجهة درج قسم \(i + 1)", length: s.width - 3, width: front, quantity: s.drawers, thickness: thickness, isBack: false))
            }
        }
        return out
    }

    public var doorCount: Int { sections.reduce(0) { $0 + $1.doors } }
    public var drawerCount: Int { sections.reduce(0) { $0 + $1.drawers } }
    public var hingeCount: Int { doorCount * hingesPerDoor }

    /// يتحقق من سلامة التصميم: مجموع العروض وعدم تداخل الرفوف.
    public func validate() -> [String] {
        var issues: [String] = []
        let net = sections.reduce(0) { $0 + $1.width } + Double(max(0, sections.count - 1)) * thickness
        if abs(net - innerWidth) > 0.5 { issues.append("مجموع عروض الأقسام لا يطابق العرض الداخلي") }
        for (i, s) in sections.enumerated() {
            let ys = s.shelves.map(\.y).sorted()
            for k in 0..<ys.count {
                if ys[k] < -1e-6 || ys[k] + thickness > innerHeight + 1e-6 { issues.append("رف خارج حدود القسم \(i + 1)") }
                if k > 0 && ys[k] - ys[k - 1] < thickness - 1e-6 { issues.append("رفوف متداخلة في القسم \(i + 1)") }
            }
        }
        return issues
    }
}
