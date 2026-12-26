import Foundation

/// ثقب على وجه القطعة. الأصل أسفل يسار الرسم، بالمليمتر.
public struct Hole: Equatable, Sendable {
    public enum Kind: String, Sendable {
        case assembly, shelfPin, hingeCup, hingePlate, slide, handle
        public var arabicName: String {
            switch self {
            case .assembly: return "تجميع"
            case .shelfPin: return "حامل رف"
            case .hingeCup: return "كأس مفصلة"
            case .hingePlate: return "قاعدة مفصلة"
            case .slide: return "مجرى درج"
            case .handle: return "مقبض"
            }
        }
    }
    public var x: Double
    public var y: Double
    public var diameter: Double
    public var depth: Double      // 0 = نافذ
    public var kind: Kind
    public init(x: Double, y: Double, diameter: Double, depth: Double, kind: Kind) {
        self.x = x; self.y = y; self.diameter = diameter; self.depth = depth; self.kind = kind
    }
}

public struct EdgeSet: OptionSet, Sendable {
    public let rawValue: Int
    public init(rawValue: Int) { self.rawValue = rawValue }
    public static let top = EdgeSet(rawValue: 1)
    public static let bottom = EdgeSet(rawValue: 2)
    public static let left = EdgeSet(rawValue: 4)
    public static let right = EdgeSet(rawValue: 8)
    public static let all: EdgeSet = [.top, .bottom, .left, .right]

    public var arabicNames: [String] {
        var out: [String] = []
        if contains(.top) { out.append("العلوية") }
        if contains(.bottom) { out.append("السفلية") }
        if contains(.left) { out.append("اليسرى") }
        if contains(.right) { out.append("اليمنى") }
        return out
    }
}

public struct Panel: Equatable, Sendable, Identifiable {
    public var id: Int
    public var code: String
    public var name: String
    public var width: Double      // أفقي في الرسم
    public var height: Double     // رأسي في الرسم
    public var thickness: Double
    public var quantity: Int
    public var holes: [Hole]
    public var banding: EdgeSet
    public var notes: [String]

    public init(id: Int, code: String, name: String, width: Double, height: Double, thickness: Double,
                quantity: Int = 1, holes: [Hole] = [], banding: EdgeSet = [], notes: [String] = []) {
        self.id = id; self.code = code; self.name = name; self.width = width; self.height = height
        self.thickness = thickness; self.quantity = quantity; self.holes = holes; self.banding = banding; self.notes = notes
    }

    /// طول شريط التلبيس لكل الكمية (مم).
    public var bandingLength: Double {
        var l = 0.0
        if banding.contains(.top) { l += width }
        if banding.contains(.bottom) { l += width }
        if banding.contains(.left) { l += height }
        if banding.contains(.right) { l += height }
        return l * Double(quantity)
    }
}

public struct ManufacturingPlan: Equatable, Sendable {
    public var panels: [Panel]
    public var manufacturingSteps: [String]
    public var assemblySteps: [String]
    public var hingeCount: Int
    public var slidePairs: Int
    public var shelfPins: Int
    public var handleCount: Int
    public var bandingLength: Double { panels.reduce(0) { $0 + $1.bandingLength } }

    public static func make(_ c: Cabinet) -> ManufacturingPlan {
        var panels: [Panel] = []
        func add(_ name: String, _ w: Double, _ h: Double, _ t: Double, qty: Int = 1,
                 holes: [Hole] = [], banding: EdgeSet = [], notes: [String] = []) {
            let n = panels.count + 1
            panels.append(Panel(id: n, code: "P\(n)", name: name, width: w, height: h, thickness: t,
                                quantity: qty, holes: holes, banding: banding, notes: notes))
        }

        let t = c.thickness
        let depth = c.shelfDepth          // عمق الهيكل
        let endX = min(50, depth / 4)

        // الجوانب والقواطع: x يقاس من الحافة الأمامية.
        /// ثقوب وجه لوح رأسي يجاور القسم si. base = ارتفاع أرضية التجويف داخل اللوح.
        func faceHoles(section si: Int, base: Double, hingedHere: Bool, leftSide: Bool) -> [Hole] {
            var out: [Hole] = []
            let s = c.sections[si]
            for sh in s.shelves {
                if sh.isFixed {
                    for x in [endX, depth - endX] {
                        out.append(Hole(x: x, y: base + sh.y + t / 2, diameter: 7, depth: 0, kind: .assembly))
                    }
                } else if sh.y >= 5 {       // الرف الملاصق للقاعدة لا يحتاج حوامل
                    for x in [37.0, depth - 37] {
                        out.append(Hole(x: x, y: base + sh.y - 2.5, diameter: 5, depth: 10, kind: .shelfPin))
                    }
                }
            }
            if let y = c.coverShelfY(section: si) {
                for x in [endX, depth - endX] {
                    out.append(Hole(x: x, y: base + y + t / 2, diameter: 7, depth: 0, kind: .assembly))
                }
            }
            // على جهة الحشوة تثبت السكة على الحشوة لا على الجانب
            let sp = c.spacers(section: si)
            if let box = c.drawerBox(section: si), !(leftSide ? sp.left : sp.right) {
                let offset = c.drawerFrontOffset(section: si)
                let slot = c.drawerSlotHeight(section: si)
                for k in 0..<s.drawers {
                    // محور السكة عند منتصف ارتفاع صندوق الدرج
                    let y = base + Double(k) * slot + 15 + (box.boxHeight + c.backThickness) / 2
                    for x in [offset + 37, min(offset + box.slideLength - 35, depth - 10)] {
                        out.append(Hole(x: x, y: y, diameter: 4, depth: 12, kind: .slide))
                    }
                }
            }
            if hingedHere {
                let doors = c.doorLayouts(section: si)
                if let door = leftSide ? doors.first : doors.last, leftSide ? door.hingeLeft : !door.hingeLeft {
                    // تحويل من إحداثيات الخزانة إلى إحداثيات اللوح
                    let origin = c.thickness - base
                    for p in c.hingePositions(section: si, door: door) {
                        for dy in [-16.0, 16.0] {
                            out.append(Hole(x: DoorCalculator.plateFromFront, y: min(max(door.y + p + dy - origin, 8), c.sideHeight - 8), diameter: 5, depth: 12, kind: .hingePlate))
                        }
                    }
                }
            }
            return out
        }

        /// ثقوب المقبض على واجهة بعرض w وارتفاع h حول مركز (cx, cy).
        func handleHoles(cx: Double, cy: Double, h: Double, w: Double, vertical: Bool) -> [Hole] {
            let pitch = c.handlePitch
            switch c.handleStyle {
            case .none: return []
            case .knob: return [Hole(x: cx, y: cy, diameter: 5, depth: 0, kind: .handle)]
            case .bar:
                guard (vertical ? h : w) >= pitch + 40 else { return [Hole(x: cx, y: cy, diameter: 5, depth: 0, kind: .handle)] }
                return [-pitch / 2, pitch / 2].map {
                    Hole(x: vertical ? cx : cx + $0, y: vertical ? cy + $0 : cy, diameter: 5, depth: 0, kind: .handle)
                }
            }
        }
        let last = c.sections.count - 1
        if last >= 0 {
            add("جانب أيسر", depth, c.sideHeight, t, holes: faceHoles(section: 0, base: 0, hingedHere: true, leftSide: true),
                banding: [.left], notes: ["الوجه المرسوم هو الداخلي، والحافة اليسرى في الرسم هي الأمامية"])
            add("جانب أيمن", depth, c.sideHeight, t, holes: faceHoles(section: last, base: 0, hingedHere: true, leftSide: false),
                banding: [.left], notes: ["الوجه المرسوم هو الداخلي، والحافة اليسرى في الرسم هي الأمامية"])
        }

        // البراغي تمر من السقف والقاعدة إلى رأسي كل جانب وقاطع. x من اليسار، y من الأمام
        var topHoles: [Hole] = []
        var bottomHoles: [Hole] = []
        let ys = [endX, depth - endX]
        for x in [t / 2, c.width - t / 2] {
            for y in ys {
                topHoles.append(Hole(x: x, y: y, diameter: 7, depth: 0, kind: .assembly))
                bottomHoles.append(Hole(x: x, y: y, diameter: 7, depth: 0, kind: .assembly))
            }
        }
        for i in 0..<max(0, last) {
            let x = c.sectionX(i) + c.sections[i].width + t / 2
            for y in ys {
                topHoles.append(Hole(x: x, y: y, diameter: 7, depth: 0, kind: .assembly))
                bottomHoles.append(Hole(x: x, y: y, diameter: 7, depth: 0, kind: .assembly))
            }
        }
        add("سقف", c.width, depth, t, holes: topHoles, banding: [.bottom, .left, .right],
            notes: ["يركب فوق الجانبين", "الحافة السفلية في الرسم هي الأمامية"])
        add("قاعدة", c.width, depth, t, holes: bottomHoles, banding: [.bottom, .left, .right], notes: ["يركب الجانبان فوقها", "الحافة السفلية في الرسم هي الأمامية"])

        for i in 0..<max(0, last) {
            add("قاطع \(i + 1) — الوجه الأيسر", depth, c.innerHeight, t,
                holes: faceHoles(section: i, base: 0, hingedHere: true, leftSide: false), banding: [.left],
                notes: ["ثقوب الوجه المجاور للقسم \(i + 1)", "المقاسات من الحافة الأمامية"])
            // الوجه الثاني لنفس القطعة: كمية 0 حتى لا تُحسب مرتين
            add("قاطع \(i + 1) — الوجه الأيمن", depth, c.innerHeight, t, qty: 0,
                holes: faceHoles(section: i + 1, base: 0, hingedHere: true, leftSide: true),
                notes: ["نفس القطعة السابقة، ثقوب الوجه المجاور للقسم \(i + 2)"])
        }

        for (i, s) in c.sections.enumerated() {
            let fixed = s.shelves.filter(\.isFixed).count
            let loose = s.shelves.count - fixed
            if loose > 0 { add("رف قسم \(i + 1)", s.width - 1, depth - 2, t, qty: loose, banding: [.bottom]) }
            if fixed > 0 { add("قاطع أفقي قسم \(i + 1)", s.width, depth, t, qty: fixed, banding: [.bottom], notes: ["يثبت ببراغي من الجانبين"]) }
        }

        for b in c.backPanels() {
            add(b.name, b.width, b.height, c.backThickness, notes: ["يثبت خلف الهيكل بمسامير أو دبابيس كل 15 سم"])
        }

        for (i, s) in c.sections.enumerated() {
            for (k, d) in c.doorLayouts(section: i).enumerated() {
                let x = d.hingeLeft ? DoorCalculator.cupCenterFromEdge : d.width - DoorCalculator.cupCenterFromEdge
                let cups = c.hingePositions(section: i, door: d).map {
                    Hole(x: x, y: $0, diameter: DoorCalculator.cupDiameter, depth: DoorCalculator.cupDepth, kind: .hingeCup)
                }
                let grip = handleHoles(cx: d.hingeLeft ? d.width - 40 : 40, cy: d.height / 2, h: d.height, w: d.width, vertical: true)
                add("باب \(k + 1) قسم \(i + 1)", d.width, d.height, t, holes: cups + grip, banding: .all,
                    notes: ["الرسم يظهر الوجه الخلفي معكوساً أفقياً عند التنفيذ من الخلف", d.hingeLeft ? "المفصلات يساراً" : "المفصلات يميناً"])
            }
            let fronts = c.drawerFronts(section: i)
            if let y = c.coverShelfY(section: i) {
                add("رف تغطية الدرج قسم \(i + 1)", s.width, depth, t, banding: [.bottom],
                    notes: ["أسفل الرف على ارتفاع \(NumberParser.format(y)) مم من سطح القاعدة، ويثبت ببراغي من الجانبين"])
                let sp = c.spacers(section: i)
                let w = depth - c.drawerFrontOffset(section: i)
                for (on, side) in [(sp.left, "يسار"), (sp.right, "يمين")] where on {
                    var holes: [Hole] = []
                    for x in [20, w - 20] { for hy in [20, y - 20] { holes.append(Hole(x: x, y: hy, diameter: 4, depth: 0, kind: .assembly)) } }
                    if let box = c.drawerBox(section: i) {
                        let slot = c.drawerSlotHeight(section: i)
                        for k in 0..<s.drawers {
                            let cy = Double(k) * slot + 15 + (box.boxHeight + c.backThickness) / 2
                            for x in [37.0, box.slideLength - 35] { holes.append(Hole(x: x, y: cy, diameter: 4, depth: 12, kind: .slide)) }
                        }
                    }
                    add("حشوة درج قسم \(i + 1) — \(side)", w, y, t, holes: holes,
                        notes: ["حافتها الأمامية على بعد \(NumberParser.format(c.drawerFrontOffset(section: i))) مم من مقدمة الجانب"])
                }
                if let f = fronts.first {
                    add("واجهة درج داخلي قسم \(i + 1)", f.width, f.height, t, qty: fronts.count,
                        holes: handleHoles(cx: f.width / 2, cy: f.height / 2, h: f.height, w: f.width, vertical: false), banding: .all,
                        notes: ["تثبت على صندوق الدرج خلف الباب"])
                }
            }
            for (k, f) in (c.isInner(section: i) ? [] : Array(fronts.prefix(2))).enumerated() {
                add(k == 0 ? "واجهة درج سفلي قسم \(i + 1)" : "واجهة درج قسم \(i + 1)", f.width, f.height, t,
                    qty: k == 0 ? 1 : fronts.count - 1,
                    holes: handleHoles(cx: f.width / 2, cy: f.height / 2, h: f.height, w: f.width, vertical: false), banding: .all, notes: ["تثبت على صندوق الدرج من الداخل ببراغي"])
            }
            if !fronts.isEmpty, let box = c.drawerBox(section: i) {
                let n = s.drawers
                let half = box.boxThickness / 2
                let joints: [Hole] = [half, box.sideLength - half].flatMap { x in
                    [box.boxHeight * 0.25, box.boxHeight * 0.75].map { Hole(x: x, y: $0, diameter: 4, depth: 0, kind: .assembly) }
                }
                add("جنب صندوق درج قسم \(i + 1)", box.sideLength, box.boxHeight, box.boxThickness, qty: 2 * n, holes: joints, banding: [.top])
                add("أمام/خلف صندوق درج قسم \(i + 1)", box.frontBackLength, box.boxHeight, box.boxThickness, qty: 2 * n, banding: [.top])
                add("قاع درج قسم \(i + 1)", box.bottomWidth, box.bottomLength, c.backThickness, qty: n, notes: ["يثبت أسفل الصندوق"])
            }
        }

        var steps = [
            "مراجعة المقاسات في الموقع قبل القص",
            "قص الألواح حسب قائمة القطع وكتابة رمز كل قطعة عليها",
            "تلبيس الحواف المحددة (قد يلزم إنقاص سماكة الشريط من مقاس القص إن كان سميكاً)",
            "تعليم الثقوب من الحافة الأمامية ومن الأسفل، ثم ثقبها مع محدد عمق"
        ]
        if c.doorCount > 0 { steps.append("حفر كؤوس المفصلات 35 مم بعمق 12.5 مم") }
        if c.drawerCount > 0 { steps.append("تجميع صناديق الأدراج والتأكد من تساوي القطرين") }
        steps.append("تجربة تجميع جافة ثم الصنفرة والتشطيب")

        var asm = [
            "تركيب قواعد المفصلات وأنصاف السكك على الجوانب والقواطع وهي مسطحة",
            "تثبيت الجانبين فوق القاعدة ببراغي من الأسفل"
        ]
        if c.sections.count > 1 { asm.append("تثبيت القواطع على القاعدة") }
        asm.append("وضع السقف فوق الجانبين وتثبيته ببراغي من الأعلى")
        if c.hasBack { asm.append("ضبط الزوايا بقياس القطرين ثم تثبيت الظهر") }
        if c.sections.contains(where: { !$0.shelves.isEmpty }) { asm.append("وضع حوامل الرفوف ثم الرفوف") }
        if c.sections.indices.contains(where: { c.isInner(section: $0) }) {
            asm.append("تثبيت حشوات الأدراج على الجانبين ثم رف التغطية فوق الأدراج مباشرة")
        }
        if c.drawerCount > 0 { asm.append("إدخال صناديق الأدراج ثم ضبط الواجهات بخلوص 3 مم من الأسفل إلى الأعلى") }
        if c.doorCount > 0 { asm.append("تعليق الأبواب وضبط المفصلات") }
        asm.append("تثبيت الخزانة على الجدار إن كانت عالية، ثم تركيب المقابض")

        let pins = c.sections.reduce(0) { $0 + $1.shelves.filter { !$0.isFixed }.count * 4 }
        return ManufacturingPlan(panels: panels, manufacturingSteps: steps, assemblySteps: asm,
                                 hingeCount: c.hingeCount, slidePairs: c.drawerCount, shelfPins: pins, handleCount: c.handleCount)
    }
}
