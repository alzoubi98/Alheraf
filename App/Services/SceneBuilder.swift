import SceneKit
import UIKit
import HirfaCore

enum ViewMode: Int, CaseIterable, Identifiable {
    case exterior, interior, open
    var id: Int { rawValue }
    var title: String {
        switch self {
        case .exterior: return "خارجي"
        case .interior: return "داخلي"
        case .open: return "مفتوح"
        }
    }
}

struct SceneOptions: Equatable {
    var mode: ViewMode = .exterior
    var hidden: Set<String> = []
    var showDims = true
    var explode: Double = 0        // 0...1
    var selected: String?
    var wood = true                // false = دهان أملس
    var floor = true
}

/// بناء مشاهد SceneKit من بيانات التصميم. الوحدة: متر (مم ÷ 1000).
/// أسماء العقد تحمل معرّف العنصر ليمكن سحبه وتعديله مباشرة.
enum SceneBuilder {
    static let rootName = "designRoot"

    static let metalColor = UIColor(red: 0.62, green: 0.62, blue: 0.64, alpha: 1)

    static func box(_ w: Double, _ h: Double, _ d: Double, color: UIColor, name: String, edges: Bool = false,
                    finish: Finish = .plain) -> SCNNode {
        let chamfer = edges ? min(0.002, min(w, h, d) / 2500) : 0
        let g = SCNBox(width: w / 1000, height: h / 1000, length: d / 1000, chamferRadius: chamfer)
        g.materials = SceneMaterials.box(finish, color: color, w: w, h: h, d: d)
        let n = SCNNode(geometry: g)
        n.name = name
        return n
    }

    // MARK: خزانة
    /// يبني الخزانة: المركز عند منتصف العرض والعمق، الأرضية عند y = 0، الواجهة نحو +z.
    /// الأبواب وواجهات الأدراج أمام الهيكل، من z = العمق إلى العمق + السماكة.
    static func cabinetNode(_ c: Cabinet, color: UIColor, front: UIColor, options o: SceneOptions) -> SCNNode {
        let root = SCNNode(); root.name = rootName
        let t = c.thickness
        let W = c.width, H = c.height, D = c.depth
        let zBody = c.hasBack ? c.backThickness : 0
        let bodyDepth = D - zBody
        let e = o.explode * 300     // مم

        /// موضع زاوية القطعة (x من اليسار، y من الأرضية، z من الظهر) إلى إحداثيات المشهد.
        func pos(_ x: Double, _ y: Double, _ z: Double) -> SCNVector3 {
            SCNVector3((x - W / 2) / 1000, y / 1000, (z - D / 2) / 1000)
        }
        let surface: Finish = o.wood ? .wood : .paint
        @discardableResult
        func add(_ parent: SCNNode, _ name: String, _ w: Double, _ h: Double, _ d: Double,
                 _ p: SCNVector3, _ col: UIColor, _ finish: Finish? = nil) -> SCNNode {
            let n = box(w, h, d, color: col, name: name, edges: true, finish: finish ?? surface)
            if o.selected == name {
                n.geometry?.materials.forEach {
                    $0.emission.contents = UIColor(red: 0.95, green: 0.55, blue: 0.12, alpha: 1)
                    $0.emission.intensity = 0.45
                }
            }
            n.position = SCNVector3(p.x + Float(w / 2000), p.y + Float(h / 2000), p.z + Float(d / 2000))
            parent.addChildNode(n)
            return n
        }
        func visible(_ key: String) -> Bool { !o.hidden.contains(key) }
        let edge = color.shaded(0.88)

        let body = c.carcass
        func panel(_ name: String, _ p: Cabinet.CarcassPanel, dx: Double = 0, dy: Double = 0, _ col: UIColor) {
            add(root, name, p.width, p.height, bodyDepth, pos(p.x + dx, p.y + dy, zBody), col)
        }
        if visible("side") {
            panel("side:L", body.left, dx: -e, color)
            panel("side:R", body.right, dx: e, color)
        }
        panel("top", body.top, dy: e, edge)
        panel("bottom", body.bottom, dy: -e * 0.5, edge)
        if c.hasBack && visible("back") {
            let panels = c.backPanels()
            for (i, b) in panels.enumerated() {
                // تباعد قطع الظهر عند التفكيك
                let dx = (Double(b.column) - Double(c.backColumnWidths.count - 1) / 2) * e * 0.3
                let dy = (Double(b.row) - Double(c.backRowHeights.count - 1) / 2) * e * 0.3
                add(root, "back", b.width, b.height, c.backThickness, pos(b.x + dx, b.y + dy, -e),
                    color.shaded(i % 2 == 0 ? 0.75 : 0.7))
            }
            // خطوط الوصلات
            if o.explode == 0 {
                let seam = UIColor.black.withAlphaComponent(0.8)
                var x = 1.0
                for w in c.backColumnWidths.dropLast() {
                    x += w
                    add(root, "back", 4, H - 2, c.backThickness + 1, pos(x - 2, 1, -0.5), seam, .plain)
                }
                var y = 1.0
                for h in c.backRowHeights.dropLast() {
                    y += h
                    add(root, "back", W - 2, 4, c.backThickness + 1, pos(1, y - 2, -0.5), seam, .plain)
                }
            }
        }

        func drawers(section si: Int) {
            guard let spec = c.drawerBox(section: si) else { return }
            let slot = c.drawerSlotHeight(section: si)
            let x = c.drawerOpening(section: si).x + spec.sideClearance
            // واجهة الصندوق: مقدمة الهيكل، أو متراجعة خلف الباب
            let boxFront = D - c.drawerFrontOffset(section: si)
            let inner = c.isInner(section: si)
            let bt = spec.boxThickness
            for (k, f) in c.drawerFronts(section: si).enumerated() {
                let name = "drawer:\(si):\(k)"
                let group = SCNNode(); group.name = name
                let y = t + Double(k) * slot + 15
                let z0 = boxFront - spec.slideLength
                let wood = color.shaded(1.15)
                add(group, name, bt, spec.boxHeight, spec.slideLength, pos(x, y + c.backThickness, z0), wood)
                add(group, name, bt, spec.boxHeight, spec.slideLength, pos(x + spec.boxWidth - bt, y + c.backThickness, z0), wood)
                add(group, name, spec.frontBackLength, spec.boxHeight, bt, pos(x + bt, y + c.backThickness, z0), wood)
                add(group, name, spec.frontBackLength, spec.boxHeight, bt, pos(x + bt, y + c.backThickness, boxFront - bt), wood)
                add(group, name, spec.bottomWidth, c.backThickness, spec.bottomLength, pos(x, y, z0), color.shaded(0.8))
                let face = add(group, name, f.width, f.height, t, pos(f.x, f.y, inner ? boxFront : D + 1), front)
                if o.mode == .interior { face.opacity = 0.3 }
                if c.handleStyle != .none {
                    let surfaceZ = (inner ? boxFront : D + 1) + t
                    group.addChildNode(handle(knob: c.handleStyle == .knob, length: min(c.handlePitch + 30, f.width * 0.8), vertical: false,
                                              center: pos(f.x + f.width / 2, f.y + f.height / 2, surfaceZ), color: metalColor, name: name))
                }
                let pulled = o.mode == .open ? spec.slideLength * 0.7 : 0
                group.position = SCNVector3(0, 0, Float((pulled + e * 1.6) / 1000))
                if pulled > 0 { group.setValue(NSNumber(value: Float(pulled / 1000)), forKey: "openPull") }
                root.addChildNode(group)
            }
        }

        func doors(section si: Int) {
            for (k, d) in c.doorLayouts(section: si).enumerated() {
                let name = "door:\(si):\(k)"
                // محور الدوران عند حافة المفصلات
                let hingeX = d.hingeLeft ? d.x : d.x + d.width
                let pivot = SCNNode(); pivot.name = name
                pivot.position = pos(hingeX, d.y, D + 1 + e * 1.6)
                let startX = d.hingeLeft ? 0 : -d.width
                add(pivot, name, d.width, d.height, t, SCNVector3(startX / 1000, 0, 0), front)
                if c.handleStyle != .none {
                    let handleX = d.hingeLeft ? d.width - 40 : -d.width + 40
                    pivot.addChildNode(handle(knob: c.handleStyle == .knob, length: min(c.handlePitch + 30, d.height * 0.8), vertical: true,
                                              center: SCNVector3(handleX / 1000, d.height / 2000, t / 1000), color: metalColor, name: name))
                }
                if o.mode == .open {
                    let angle: Float = d.hingeLeft ? -1.75 : 1.75
                    pivot.eulerAngles.y = angle
                    pivot.setValue(NSNumber(value: angle), forKey: "openAngle")
                }
                root.addChildNode(pivot)
            }
        }

        for (si, s) in c.sections.enumerated() {
            let x = c.sectionX(si)
            // رف التغطية والحشوات للأدراج الداخلية
            if let y = c.coverShelfY(section: si) {
                if visible("shelves") {
                    add(root, "cover:\(si)", s.width, t, bodyDepth, pos(x, t + y, zBody + e * 0.6), color.shaded(1.08))
                }
                if visible("drawers") {
                    let sp = c.spacers(section: si)
                    let w = c.shelfDepth - c.drawerFrontOffset(section: si)
                    if sp.left { add(root, "spacer:\(si):L", t, y, w, pos(x, t, zBody + e), color.shaded(0.8)) }
                    if sp.right { add(root, "spacer:\(si):R", t, y, w, pos(x + s.width - t, t, zBody + e), color.shaded(0.8)) }
                }
            }
            let conflicts = c.shelfConflicts(section: si)
            if visible("shelves") {
                for sh in s.shelves {
                    let col = conflicts.contains(sh.id) ? UIColor.systemRed : color.shaded(1.08)
                    let gap = sh.isFixed ? 0.0 : 0.5
                    add(root, "shelf:\(si):\(sh.id.uuidString)", s.width - gap * 2, t, bodyDepth - gap * 4,
                        pos(x + gap, t + sh.y, zBody + e * 0.6), col)
                }
            }
            if si < c.sections.count - 1 && visible("dividers") {
                add(root, "divider:\(si)", t, c.innerHeight, bodyDepth, pos(x + s.width, t, zBody), edge)
            }
            if visible("drawers") { drawers(section: si) }
            if visible("doors") && o.mode != .interior { doors(section: si) }
        }

        if o.floor {
            root.addChildNode(studioFloor(size: max(H, W) * 2.6, y: -e * 0.5))
        }

        if o.showDims {
            let fs = max(H, W) * 0.038
            let zf = D + t + 40
            func dim(_ v: Double, _ x: Double, _ y: Double, _ z: Double, size: Double) {
                let n = label(Units.num(v), size: size)
                n.position = pos(x, y, z)
                root.addChildNode(n)
            }
            dim(W, W / 2, H + fs * 1.2 + e, D, size: fs)
            dim(H, -fs * 2 - e, H / 2, D, size: fs)
            dim(D, W + fs * 2 + e, fs, D / 2, size: fs)
            for (si, s) in c.sections.enumerated() {
                let x = c.sectionX(si) + s.width / 2
                dim(s.width, x, -fs - e * 0.5, zf, size: fs * 0.8)
                if o.mode == .exterior { continue }
                // الفراغات الصافية بين الرفوف
                var bottom = c.drawerReservedHeight(section: si)
                for y in s.shelves.map(\.y).sorted() + [c.innerHeight] {
                    if y - bottom > fs { dim(y - bottom, x, t + (bottom + y) / 2, D, size: fs * 0.65) }
                    bottom = y + t
                }
                if s.drawers > 0 { dim(c.drawerSlotHeight(section: si), x, t + c.drawerSlotHeight(section: si) / 2, zf + 40, size: fs * 0.65) }
            }
        }
        return root
    }

    // MARK: مطبخ
    /// إطار الجدار: نقطة البداية، اتجاه الجدار، واتجاه امتداد الخزائن (بالمليمتر على مستوى x,z).
    static func wallFrame(_ wall: Int, design d: KitchenDesign) -> (origin: (Double, Double), dir: (Double, Double), normal: (Double, Double)) {
        switch wall {
        case 0: return ((0, 0), (1, 0), (0, 1))
        case 1:
            if d.shape == .parallel { return ((0, d.room.width), (1, 0), (0, -1)) }
            return ((0, 0), (0, 1), (1, 0))
        case 2: return ((d.room.wall1Length, 0), (0, 1), (-1, 0))
        default: return ((0, d.room.width / 2 - 450), (1, 0), (0, 1))
        }
    }

    static func kitchenNode(_ d: KitchenDesign, color: UIColor, front: UIColor, counter: UIColor, options o: SceneOptions) -> SCNNode {
        let root = SCNNode(); root.name = rootName
        let floorW = max(d.room.wall1Length, 1000), floorD = max(d.room.wall2Length, d.room.width, 2500)
        let floor = box(floorW, 10, floorD, color: UIColor(red: 0.72, green: 0.62, blue: 0.50, alpha: 1), name: "floor", finish: .floorWood)
        floor.position = SCNVector3(floorW / 2000, -0.005, floorD / 2000)
        root.addChildNode(floor)

        for u in d.units {
            let f = wallFrame(u.wall, design: d)
            let y0 = u.isUpper ? d.wallBottom : 0
            let along = u.offset + u.width / 2
            let across = u.depth / 2
            let cx = f.origin.0 + f.dir.0 * along + f.normal.0 * across
            let cz = f.origin.1 + f.dir.1 * along + f.normal.1 * across
            let name = "unit:\(u.id.uuidString)"

            let holder = SCNNode(); holder.name = name
            holder.position = SCNVector3(cx / 1000, y0 / 1000, cz / 1000)
            holder.eulerAngles.y = Float(atan2(f.normal.0, f.normal.1))

            if let cab = KitchenGenerator.cabinet(for: u) {
                var inner = o
                inner.showDims = false; inner.explode = 0; inner.selected = nil; inner.floor = false
                if u.type == .oven { inner.hidden.insert("doors") }
                let n = cabinetNode(cab, color: color, front: front, options: inner)
                n.name = "cab"
                holder.addChildNode(n)
                if u.type == .oven { addOven(to: holder, unit: u) }
            } else {
                addFridge(to: holder, unit: u)
            }
            if !u.isUpper && u.type != .fridge && u.type != .tall {
                let top = box(u.width, d.counterThickness, u.depth + 30, color: counter, name: "counter", edges: true, finish: .stone)
                top.position = SCNVector3(0, (u.height + d.counterThickness / 2) / 1000, 0.015)
                holder.addChildNode(top)
                let surfaceY = u.height + d.counterThickness
                if u.type == .sink { addSink(to: holder, unit: u, y: surfaceY) }
                if u.type == .oven { addHob(to: holder, unit: u, y: surfaceY) }
            }
            if o.selected == name {
                let mark = box(u.width + 20, u.height + 20, u.depth + 60, color: UIColor.systemOrange.withAlphaComponent(0.35), name: "mark")
                mark.position = SCNVector3(0, u.height / 2000, 0.02)
                holder.addChildNode(mark)
            }
            if o.showDims {
                let l = label(Units.num(u.width), size: 90)
                l.position = SCNVector3(0, (u.height / 2) / 1000, (u.depth / 2 + 80) / 1000)
                holder.addChildNode(l)
            }
            root.addChildNode(holder)
        }
        let paint = UIColor(red: 0.93, green: 0.91, blue: 0.87, alpha: 1)
        let wall = box(d.room.wall1Length, d.room.height, 20, color: paint, name: "wall0")
        wall.position = SCNVector3(d.room.wall1Length / 2000, d.room.height / 2000, -0.012)
        // الجدار يختفي عند النظر من الخلف حتى لا يحجب التصميم
        let hiddenSide = SceneMaterials.make(.plain, color: paint)
        hiddenSide.transparency = 0
        hiddenSide.writesToDepthBuffer = false
        let shown = SceneMaterials.make(.plain, color: paint)
        wall.geometry?.materials = [shown, shown, hiddenSide, shown, shown, shown]
        root.addChildNode(wall)

        // بلاط بين سطح العمل والخزائن العلوية
        let splashBottom = d.baseHeight + d.counterThickness
        if d.wallBottom > splashBottom + 50 {
            let splash = box(d.room.wall1Length, d.wallBottom - splashBottom, 4, color: UIColor(white: 0.94, alpha: 1), name: "splash", finish: .tile)
            splash.position = SCNVector3(d.room.wall1Length / 2000, (splashBottom + d.wallBottom) / 2000, 0)
            root.addChildNode(splash)
        }
        if o.showDims {
            let l = label(Units.num(d.room.wall1Length), size: 140)
            l.position = SCNVector3(d.room.wall1Length / 2000, d.room.height / 1000 + 0.1, 0)
            root.addChildNode(l)
        }
        return root
    }

    // MARK: أجهزة المطبخ (للعرض فقط)
    private static func addOven(to holder: SCNNode, unit u: KitchenUnit) {
        let z = (u.depth / 2 + 10) / 1000
        let body = box(u.width - 30, u.height * 0.65, 20, color: UIColor(white: 0.62, alpha: 1), name: "oven", edges: true, finish: .steel)
        body.position = SCNVector3(0, u.height * 0.55 / 1000, z)
        holder.addChildNode(body)
        let glass = box(u.width - 90, u.height * 0.40, 4, color: UIColor(white: 0.05, alpha: 1), name: "oven", edges: true, finish: .glass)
        glass.position = SCNVector3(0, u.height * 0.49 / 1000, z + 0.012)
        holder.addChildNode(glass)
        holder.addChildNode(handle(knob: false, length: u.width * 0.6, vertical: false,
                                   center: SCNVector3(0, u.height * 0.74 / 1000, z + 0.01), color: metalColor, name: "oven"))
        for i in -1...1 {
            let dial = cylinder(radius: 14, length: 14, color: UIColor(white: 0.25, alpha: 1), name: "oven")
            dial.eulerAngles.x = .pi / 2
            dial.position = SCNVector3(Double(i) * 0.09, u.height * 0.82 / 1000, z + 0.014)
            holder.addChildNode(dial)
        }
    }

    private static func addFridge(to holder: SCNNode, unit u: KitchenUnit) {
        let steel = UIColor(white: 0.72, alpha: 1)
        let split = u.height * 0.34
        let front = u.depth / 2
        let body = box(u.width - 4, u.height, u.depth - 30, color: steel.shaded(0.8), name: "fridge", edges: true, finish: .steel)
        body.position = SCNVector3(0, u.height / 2000, -0.015)
        holder.addChildNode(body)
        for (y, h) in [(0.0, split - 5), (split + 5, u.height - split - 5)] {
            let door = box(u.width - 4, h, 30, color: steel, name: "fridge", edges: true, finish: .steel)
            door.position = SCNVector3(0, (y + h / 2) / 1000, (front - 15) / 1000)
            holder.addChildNode(door)
            holder.addChildNode(handle(knob: false, length: min(500, h * 0.6), vertical: true,
                                       center: SCNVector3((u.width / 2 - 60) / 1000, (y + h / 2) / 1000, front / 1000),
                                       color: metalColor, name: "fridge"))
        }
    }

    private static func addSink(to holder: SCNNode, unit u: KitchenUnit, y: Double) {
        let steel = UIColor(white: 0.75, alpha: 1)
        let rim = box(u.width * 0.66, 6, u.depth * 0.66, color: steel, name: "sink", edges: true, finish: .steel)
        rim.position = SCNVector3(0, (y + 3) / 1000, 0.01)
        holder.addChildNode(rim)
        let basin = box(u.width * 0.56, 2, u.depth * 0.5, color: steel.shaded(0.45), name: "sink", finish: .steel)
        basin.position = SCNVector3(0, (y + 7) / 1000, 0.025)
        holder.addChildNode(basin)
        let back = -u.depth * 0.29
        let neck = cylinder(radius: 13, length: 260, color: metalColor, name: "sink")
        neck.position = SCNVector3(0, (y + 130) / 1000, back / 1000)
        holder.addChildNode(neck)
        let spout = cylinder(radius: 11, length: 170, color: metalColor, name: "sink")
        spout.eulerAngles.x = .pi / 2
        spout.position = SCNVector3(0, (y + 258) / 1000, (back + 80) / 1000)
        holder.addChildNode(spout)
    }

    private static func addHob(to holder: SCNNode, unit u: KitchenUnit, y: Double) {
        let glass = box(u.width * 0.9, 6, u.depth * 0.82, color: UIColor(white: 0.04, alpha: 1), name: "hob", edges: true, finish: .glass)
        glass.position = SCNVector3(0, (y + 3) / 1000, 0.012)
        holder.addChildNode(glass)
        for x in [-0.22, 0.22] {
            for z in [-0.2, 0.2] {
                let ring = SCNTorus(ringRadius: u.width * 0.12 / 1000, pipeRadius: 0.004)
                ring.materials = [SceneMaterials.make(.metal, color: UIColor(white: 0.45, alpha: 1))]
                let n = SCNNode(geometry: ring)
                n.name = "hob"
                n.position = SCNVector3(x * u.width / 1000, (y + 8) / 1000, z * u.depth / 1000 + 0.012)
                holder.addChildNode(n)
            }
        }
    }

    static func replaceRoot(in scene: SCNScene, with node: SCNNode) {
        scene.rootNode.childNode(withName: rootName, recursively: false)?.removeFromParentNode()
        scene.rootNode.addChildNode(node)
    }
}

extension UIColor {
    /// يغيّر سطوع اللون لتمييز القطع المتجاورة.
    func shaded(_ factor: CGFloat) -> UIColor {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        guard getRed(&r, green: &g, blue: &b, alpha: &a) else { return self }
        return UIColor(red: min(1, r * factor), green: min(1, g * factor), blue: min(1, b * factor), alpha: a)
    }
}
