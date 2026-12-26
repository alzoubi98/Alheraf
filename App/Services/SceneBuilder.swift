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
}

/// بناء مشاهد SceneKit من بيانات التصميم. الوحدة: متر (مم ÷ 1000).
/// أسماء العقد تحمل معرّف العنصر ليمكن سحبه وتعديله مباشرة.
enum SceneBuilder {
    static let rootName = "designRoot"

    static func material(_ color: UIColor) -> SCNMaterial {
        let m = SCNMaterial()
        m.diffuse.contents = color
        m.lightingModel = .blinn
        return m
    }

    static func box(_ w: Double, _ h: Double, _ d: Double, color: UIColor, name: String, edges: Bool = false) -> SCNNode {
        let g = SCNBox(width: w / 1000, height: h / 1000, length: d / 1000, chamferRadius: edges ? 0.0015 : 0)
        g.materials = [material(color)]
        let n = SCNNode(geometry: g)
        n.name = name
        return n
    }

    /// نص قياس يواجه الكاميرا دائماً ويظهر فوق المجسم.
    static func label(_ text: String, size: Double) -> SCNNode {
        let t = SCNText(string: text, extrusionDepth: 0)
        t.font = UIFont.systemFont(ofSize: 10, weight: .semibold)
        t.flatness = 0.2
        let m = SCNMaterial()
        m.diffuse.contents = UIColor.label
        m.lightingModel = .constant
        m.readsFromDepthBuffer = false
        t.materials = [m]
        let n = SCNNode(geometry: t)
        let (lo, hi) = n.boundingBox
        n.pivot = SCNMatrix4MakeTranslation((lo.x + hi.x) / 2, (lo.y + hi.y) / 2, 0)
        let s = Float(size / 1000 / 10)
        n.scale = SCNVector3(s, s, s)
        n.constraints = [SCNBillboardConstraint()]
        n.renderingOrder = 100
        n.name = "label"
        return n
    }

    static func baseScene() -> SCNScene {
        let scene = SCNScene()
        scene.background.contents = UIColor.systemBackground
        let cam = SCNNode(); cam.name = "camera"
        cam.camera = SCNCamera(); cam.camera?.zNear = 0.05; cam.camera?.zFar = 80
        cam.position = SCNVector3(0, 1.2, 4)
        scene.rootNode.addChildNode(cam)
        let amb = SCNNode(); amb.light = SCNLight(); amb.light?.type = .ambient; amb.light?.intensity = 600
        scene.rootNode.addChildNode(amb)
        let dir = SCNNode(); dir.light = SCNLight(); dir.light?.type = .directional; dir.light?.intensity = 800
        dir.eulerAngles = SCNVector3(-0.8, 0.6, 0)
        scene.rootNode.addChildNode(dir)
        return scene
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
        func tinted(_ base: UIColor, _ name: String) -> UIColor {
            o.selected == name ? UIColor.systemOrange : base
        }
        @discardableResult
        func add(_ parent: SCNNode, _ name: String, _ w: Double, _ h: Double, _ d: Double,
                 _ p: SCNVector3, _ col: UIColor) -> SCNNode {
            let n = box(w, h, d, color: tinted(col, name), name: name, edges: true)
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
                    add(root, "back", 4, H - 2, c.backThickness + 1, pos(x - 2, 1, -0.5), seam)
                }
                var y = 1.0
                for h in c.backRowHeights.dropLast() {
                    y += h
                    add(root, "back", W - 2, 4, c.backThickness + 1, pos(1, y - 2, -0.5), seam)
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
                let faceColor = o.mode == .interior ? front.withAlphaComponent(0.3) : front
                add(group, name, f.width, f.height, t, pos(f.x, f.y, inner ? boxFront : D + 1), faceColor)
                if c.handleStyle != .none {
                    let gw = c.handleStyle == .knob ? 28 : min(c.handlePitch + 30, f.width * 0.8)
                    add(group, name, gw, c.handleStyle == .knob ? 28 : 12, 22, pos(f.x + (f.width - gw) / 2, f.y + f.height / 2 - 6, inner ? boxFront + t : D + t + 1), UIColor.darkGray)
                }
                let pulled = o.mode == .open ? spec.slideLength * 0.7 : 0
                group.position = SCNVector3(0, 0, Float((pulled + e * 1.6) / 1000))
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
                    let knob = c.handleStyle == .knob
                    let hw = knob ? 28.0 : 12
                    let hh = knob ? 28.0 : min(c.handlePitch + 30, d.height * 0.8)
                    add(pivot, name, hw, hh, 22, SCNVector3((handleX - hw / 2) / 1000, (d.height - hh) / 2000, t / 1000), UIColor.darkGray)
                }
                if o.mode == .open { pivot.eulerAngles.y = d.hingeLeft ? -1.75 : 1.75 }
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

        if o.showDims {
            let fs = max(H, W) * 0.035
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
        let floor = box(floorW, 10, floorD, color: UIColor.systemGray5, name: "floor")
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
                inner.showDims = false; inner.explode = 0; inner.selected = nil
                if u.type == .oven { inner.hidden.insert("doors") }
                let n = cabinetNode(cab, color: color, front: front, options: inner)
                n.name = "cab"
                holder.addChildNode(n)
                if u.type == .oven {
                    let oven = box(u.width - 30, u.height * 0.65, 20, color: .darkGray, name: "oven")
                    oven.position = SCNVector3(0, u.height * 0.55 / 1000, (u.depth / 2 + 10) / 1000)
                    holder.addChildNode(oven)
                }
            } else {
                let fridge = box(u.width - 4, u.height, u.depth, color: .systemGray3, name: "fridge")
                fridge.position = SCNVector3(0, u.height / 2000, 0)
                holder.addChildNode(fridge)
            }
            if !u.isUpper && u.type != .fridge && u.type != .tall {
                let top = box(u.width, d.counterThickness, u.depth + 30, color: counter, name: "counter")
                top.position = SCNVector3(0, (u.height + d.counterThickness / 2) / 1000, 0.015)
                holder.addChildNode(top)
                if u.type == .sink {
                    let sink = box(u.width * 0.6, 4, u.depth * 0.6, color: .systemTeal, name: "sink")
                    sink.position = SCNVector3(0, (u.height + d.counterThickness + 3) / 1000, 0)
                    holder.addChildNode(sink)
                }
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
        let wall = box(d.room.wall1Length, d.room.height, 20, color: UIColor.systemGray6.withAlphaComponent(0.35), name: "wall0")
        wall.position = SCNVector3(d.room.wall1Length / 2000, d.room.height / 2000, -0.012)
        root.addChildNode(wall)
        if o.showDims {
            let l = label(Units.num(d.room.wall1Length), size: 140)
            l.position = SCNVector3(d.room.wall1Length / 2000, d.room.height / 1000 + 0.1, 0)
            root.addChildNode(l)
        }
        return root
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
