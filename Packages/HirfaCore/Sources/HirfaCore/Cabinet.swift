import Foundation

public enum CabinetKind: String, Codable, CaseIterable, Sendable {
    case wardrobe, kitchenBase, kitchenWall, storage, drawers, custom
}

public enum HandleStyle: String, Codable, CaseIterable, Sendable {
    case bar, knob, none
    public var arabicName: String {
        switch self {
        case .bar: return "مقبض طولي"
        case .knob: return "مقبض كروي"
        case .none: return "بدون مقبض"
        }
    }
}

public struct Shelf: Codable, Equatable, Sendable, Identifiable {
    public var id: UUID
    /// ارتفاع السطح السفلي للرف من أرضية التجويف الداخلي (مم).
    public var y: Double
    /// قاطع أفقي ثابت (يثبت ببراغي) بدلاً من رف متحرك. اختياري للتوافق مع التصاميم القديمة.
    public var fixed: Bool?
    public var isFixed: Bool { fixed == true }
    public init(id: UUID = UUID(), y: Double, fixed: Bool? = nil) { self.id = id; self.y = y; self.fixed = fixed }
}

public struct CabinetSection: Codable, Equatable, Sendable, Identifiable {
    public var id: UUID
    /// العرض الصافي للقسم (مم).
    public var width: Double
    public var shelves: [Shelf]
    public var drawers: Int
    public var doors: Int
    /// ارتفاع فتحة الدرج الواحد (مم). nil = القيمة الافتراضية. اختياري حتى تُقرأ التصاميم القديمة.
    public var drawerHeight: Double?
    /// مفصلات الباب المفرد على اليمين. nil = يسار.
    public var hingeRight: Bool?
    public init(id: UUID = UUID(), width: Double, shelves: [Shelf] = [], drawers: Int = 0, doors: Int = 0, drawerHeight: Double? = nil) {
        self.id = id; self.width = width; self.shelves = shelves; self.drawers = drawers; self.doors = doors
        self.drawerHeight = drawerHeight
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
    /// الحد الأدنى لعدد المفصلات لكل باب؛ يزداد تلقائياً مع ارتفاع الباب.
    public var hingesPerDoor: Int
    /// لون الهيكل ولون الواجهات (اختياريان، وإلا يُستخدم لون الخامة).
    public var bodyColorHex: String?
    public var frontColorHex: String?
    public var handle: HandleStyle?
    /// المسافة بين ثقبي المقبض الطولي (مم).
    public var handleSpacing: Double?
    public var handleStyle: HandleStyle { handle ?? .bar }
    public var handlePitch: Double { handleSpacing ?? 128 }
    public var handleCount: Int {
        handleStyle == .none ? 0 : sections.indices.reduce(0) { $0 + doorLayouts(section: $1).count + sections[$1].drawers }
    }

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
    /// ارتفاع الجانبين: يركبان فوق القاعدة ويركب السقف فوقهما.
    public var sideHeight: Double { height - 2 * thickness }

    /// موضع لوح من الهيكل في الواجهة (x من اليسار، y من أسفل الخزانة).
    public struct CarcassPanel: Equatable { public var x, y, width, height: Double }
    /// الهيكل كما يُرسم: القاعدة تحت الجانبين، والسقف فوقهما.
    public var carcass: (bottom: CarcassPanel, left: CarcassPanel, right: CarcassPanel, top: CarcassPanel) {
        (CarcassPanel(x: 0, y: 0, width: width, height: thickness),
         CarcassPanel(x: 0, y: thickness, width: thickness, height: sideHeight),
         CarcassPanel(x: width - thickness, y: thickness, width: thickness, height: sideHeight),
         CarcassPanel(x: 0, y: height - thickness, width: width, height: thickness))
    }

    /// يبدل موضع قسمين بكامل محتواهما (أبواب وأدراج ورفوف).
    public mutating func swapSections(_ a: Int, _ b: Int) {
        guard sections.indices.contains(a), sections.indices.contains(b) else { return }
        sections.swapAt(a, b)
    }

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
        let zone = drawerZoneHeight(section: index)
        let old = sections[index].shelves
        sections[index].shelves = Cabinet.evenShelves(count: count, innerHeight: innerHeight - zone, thickness: thickness)
            .enumerated().map { k, sh in Shelf(id: sh.id, y: sh.y + zone, fixed: k < old.count ? old[k].fixed : nil) }
    }

    /// يحرك رفاً مباشرة (من العرض ثلاثي الأبعاد) مع منع التداخل والخروج.
    @discardableResult
    public mutating func moveShelf(section si: Int, shelf id: UUID, toY newY: Double) -> Double? {
        guard sections.indices.contains(si), let i = sections[si].shelves.firstIndex(where: { $0.id == id }) else { return nil }
        let others = sections[si].shelves.filter { $0.id != id }
        var lo = drawerZoneHeight(section: si), hi = innerHeight - thickness
        for o in others {
            if o.y < sections[si].shelves[i].y { lo = max(lo, o.y + thickness) }
            else { hi = min(hi, o.y - thickness) }
        }
        guard lo <= hi else { return nil }
        let clamped = min(max(newY, lo), hi)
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

    /// قطع الخزانة. الظهر يُثبَّت خلف الهيكل، لذلك عمق الهيكل = العمق الكلي − سماكة الظهر.
    public func parts() -> [PartSpec] {
        var out: [PartSpec] = []
        // الجانبان فوق القاعدة، والسقف فوق الجانبين؛ السقف والقاعدة بكامل العرض
        out.append(PartSpec(name: "جانب", length: sideHeight, width: shelfDepth, quantity: 2, thickness: thickness, isBack: false))
        out.append(PartSpec(name: "سقف", length: width, width: shelfDepth, quantity: 1, thickness: thickness, isBack: false))
        out.append(PartSpec(name: "قاعدة", length: width, width: shelfDepth, quantity: 1, thickness: thickness, isBack: false))
        if sections.count > 1 {
            out.append(PartSpec(name: "قاطع رأسي", length: innerHeight, width: shelfDepth, quantity: sections.count - 1, thickness: thickness, isBack: false))
        }
        for (i, s) in sections.enumerated() {
            let fixed = s.shelves.filter(\.isFixed).count
            let loose = s.shelves.count - fixed
            if loose > 0 {
                out.append(PartSpec(name: "رف قسم \(i + 1)", length: s.width - 1, width: shelfDepth - 2, quantity: loose, thickness: thickness, isBack: false))
            }
            if fixed > 0 {
                out.append(PartSpec(name: "قاطع أفقي قسم \(i + 1)", length: s.width, width: shelfDepth, quantity: fixed, thickness: thickness, isBack: false))
            }
        }
        if hasBack {
            out.append(PartSpec(name: "ظهر", length: height - 2, width: width - 2, quantity: 1, thickness: backThickness, isBack: true))
        }
        for (i, s) in sections.enumerated() {
            if let d = doorLayouts(section: i).first {
                out.append(PartSpec(name: "باب قسم \(i + 1)", length: d.height, width: d.width, quantity: s.doors, thickness: thickness, isBack: false))
            }
            let fronts = drawerFronts(section: i)
            if fronts.isEmpty { continue }
            // الدرج السفلي واجهته أطول لأنها تغطي حافة القاعدة
            for (k, f) in fronts.prefix(2).enumerated() {
                let q = k == 0 ? 1 : fronts.count - 1
                out.append(PartSpec(name: k == 0 ? "واجهة درج سفلي قسم \(i + 1)" : "واجهة درج قسم \(i + 1)",
                                    length: f.width, width: f.height, quantity: q, thickness: thickness, isBack: false))
            }
            if let box = drawerBox(section: i) {
                let n = fronts.count
                out.append(PartSpec(name: "جنب صندوق درج قسم \(i + 1)", length: box.sideLength, width: box.boxHeight, quantity: 2 * n, thickness: box.boxThickness, isBack: false))
                out.append(PartSpec(name: "أمام/خلف صندوق درج قسم \(i + 1)", length: box.frontBackLength, width: box.boxHeight, quantity: 2 * n, thickness: box.boxThickness, isBack: false))
                out.append(PartSpec(name: "قاع درج قسم \(i + 1)", length: box.bottomLength, width: box.bottomWidth, quantity: n, thickness: backThickness, isBack: true))
            }
        }
        return out
    }

    // MARK: هندسة الأدراج والأبواب (مصدر واحد لقائمة القطع والعرض ثلاثي الأبعاد والتصنيع)
    public static let defaultDrawerHeight: Double = 200
    public static let minDrawerHeight: Double = 90
    public static let frontGap: Double = 3

    public func drawerSlotHeight(section i: Int) -> Double {
        guard sections.indices.contains(i), sections[i].drawers > 0 else { return 0 }
        let wanted = sections[i].drawerHeight ?? Cabinet.defaultDrawerHeight
        return min(max(wanted, Cabinet.minDrawerHeight), innerHeight / Double(sections[i].drawers))
    }

    /// ارتفاع منطقة الأدراج من أرضية التجويف.
    public func drawerZoneHeight(section i: Int) -> Double {
        guard sections.indices.contains(i) else { return 0 }
        return drawerSlotHeight(section: i) * Double(max(0, sections[i].drawers))
    }

    /// المسافة من الحافة اليسرى للخزانة إلى بداية تجويف القسم.
    public func sectionX(_ i: Int) -> Double {
        sections.prefix(max(0, i)).reduce(thickness) { $0 + $1.width + thickness }
    }

    /// كم تغطي الواجهة من اللوح المجاور: كامل على الجانب الخارجي، ونصفي على القاطع.
    public func overlays(section i: Int) -> (left: Double, right: Double) {
        let full = thickness - Cabinet.frontGap / 2, half = thickness / 2 - Cabinet.frontGap / 2
        return (i == 0 ? full : half, i == sections.count - 1 ? full : half)
    }

    public struct FrontRect: Equatable, Sendable {
        public var x: Double      // من يسار الخزانة
        public var y: Double      // من أسفل الخزانة
        public var width: Double
        public var height: Double
        public var hingeLeft: Bool
    }

    public func drawerFronts(section i: Int) -> [FrontRect] {
        let h = drawerSlotHeight(section: i)
        guard h > 0 else { return [] }
        let o = overlays(section: i)
        let x = sectionX(i) - o.left, w = sections[i].width + o.left + o.right
        return (0..<sections[i].drawers).map { k in
            let bottom = k == 0 ? 2 : thickness + Double(k) * h + Cabinet.frontGap / 2
            let top = thickness + Double(k + 1) * h - Cabinet.frontGap / 2
            return FrontRect(x: x, y: bottom, width: w, height: top - bottom, hingeLeft: false)
        }
    }

    /// الأبواب تغطي ما فوق منطقة الأدراج.
    public func doorLayouts(section i: Int) -> [FrontRect] {
        guard sections.indices.contains(i), sections[i].doors > 0 else { return [] }
        let n = sections[i].doors
        let zone = drawerZoneHeight(section: i)
        let bottom = zone > 0 ? thickness + zone + Cabinet.frontGap / 2 : 2
        let height = (self.height - 2) - bottom
        guard height >= 100 else { return [] }
        let o = overlays(section: i)
        let total = sections[i].width + o.left + o.right
        let w = (total - Double(n - 1) * Cabinet.frontGap) / Double(n)
        let x0 = sectionX(i) - o.left
        return (0..<n).map { k in
            FrontRect(x: x0 + Double(k) * (w + Cabinet.frontGap), y: bottom, width: w, height: height,
                      hingeLeft: n == 1 ? !(sections[i].hingeRight ?? false) : k == 0)
        }
    }

    public func drawerBox(section i: Int) -> DrawerSpec? {
        let h = drawerSlotHeight(section: i)
        guard h > 0 else { return nil }
        return DrawerCalculator.calculate(openingWidth: sections[i].width, openingHeight: h, depth: shelfDepth,
                                          slide: .sideMount, boxThickness: thickness, bottomThickness: backThickness)
    }

    /// معرّفات الرفوف التي تتقاطع مع منطقة الأدراج.
    public func shelfConflicts(section i: Int) -> Set<UUID> {
        let zone = drawerZoneHeight(section: i)
        guard zone > 0 else { return [] }
        return Set(sections[i].shelves.filter { $0.y < zone - 1e-6 }.map(\.id))
    }

    /// يغير عدد الأدراج ويعيد توزيع الرفوف فوقها إن حدث تعارض.
    public mutating func setDrawers(section i: Int, count: Int) {
        guard sections.indices.contains(i) else { return }
        sections[i].drawers = max(0, count)
        resolveConflicts(section: i)
    }

    public mutating func setDrawerHeight(section i: Int, to value: Double) {
        guard sections.indices.contains(i), sections[i].drawers > 0 else { return }
        let maxH = innerHeight / Double(sections[i].drawers)
        sections[i].drawerHeight = min(max(value, Cabinet.minDrawerHeight), maxH)
    }

    public mutating func resolveConflicts(section i: Int) {
        guard !shelfConflicts(section: i).isEmpty else { return }
        let free = innerHeight - drawerZoneHeight(section: i)
        var n = sections[i].shelves.count
        while n > 0 && (free - Double(n) * thickness) / Double(n + 1) <= 0 { n -= 1 }
        redistributeShelves(inSection: i, count: n)
    }

    /// تغيير السماكة مع الحفاظ على الأبواب والأدراج ومواضع الرفوف.
    public mutating func setThickness(_ value: Double) {
        let oldInner = sections.reduce(0) { $0 + $1.width }
        thickness = value
        let net = innerWidth - Double(max(0, sections.count - 1)) * thickness
        if oldInner > 0, net > 0 {
            for i in sections.indices { sections[i].width = sections[i].width / oldInner * net }
        }
        for s in sections.indices {
            for h in sections[s].shelves.indices {
                sections[s].shelves[h].y = min(sections[s].shelves[h].y, max(0, innerHeight - thickness))
            }
        }
    }

    public var doorCount: Int { sections.reduce(0) { $0 + $1.doors } }
    public var drawerCount: Int { sections.reduce(0) { $0 + $1.drawers } }
    public func hinges(forDoorHeight h: Double, width w: Double) -> Int {
        max(hingesPerDoor, DoorCalculator.hingeCount(height: h, width: w))
    }
    public var hingeCount: Int {
        sections.indices.reduce(0) { total, i in
            total + doorLayouts(section: i).reduce(0) { $0 + hinges(forDoorHeight: $1.height, width: $1.width) }
        }
    }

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
            if !shelfConflicts(section: i).isEmpty { issues.append("تعارض بين الرفوف والأدراج في القسم \(i + 1)") }
            if s.doors > 2 { issues.append("القسم \(i + 1): أكثر من بابين، الباب الأوسط لا يجد لوحاً لمفصلاته") }
            if s.drawers > 0 && drawerBox(section: i) == nil { issues.append("القسم \(i + 1): المقاس أو العمق لا يكفي لصندوق درج") }
        }
        return issues
    }
}
