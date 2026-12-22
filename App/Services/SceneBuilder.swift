import SceneKit
import UIKit
import HirfaCore

/// بناء مشاهد SceneKit من بيانات التصميم. الوحدة: متر (مم ÷ 1000).
/// أسماء العقد تحمل معرّف العنصر ليمكن سحبه وتعديله مباشرة.
enum SceneBuilder {
    static let rootName = "designRoot"

    static func box(_ w: Double, _ h: Double, _ d: Double, color: UIColor, name: String) -> SCNNode {
        let g = SCNBox(width: w / 1000, height: h / 1000, length: d / 1000, chamferRadius: 0)
        let m = SCNMaterial()
        m.diffuse.contents = color
        m.lightingModel = .blinn
        g.materials = [m]
        let n = SCNNode(geometry: g)
        n.name = name
        return n
    }

    static func baseScene() -> SCNScene {
        let scene = SCNScene()
        scene.background.contents = UIColor.systemBackground
        let cam = SCNNode(); cam.name = "camera"
        cam.camera = SCNCamera(); cam.camera?.zNear = 0.05; cam.camera?.zFar = 50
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
    /// يبني الخزانة: المركز عند منتصف العرض، الأرضية عند y = 0، الواجهة نحو +z.
    static func cabinetNode(_ c: Cabinet, color: UIColor, hiddenParts: Set<String>, showDoors: Bool) -> SCNNode {
        let root = SCNNode(); root.name = rootName
        let t = c.thickness
        let W = c.width, H = c.height, D = c.depth
        let wood = color
        let dark = color.withAlphaComponent(0.95)

        func add(_ key: String, _ w: Double, _ h: Double, _ d: Double, x: Double, y: Double, z: Double, name: String? = nil, col: UIColor? = nil) {
            guard !hiddenParts.contains(key) else { return }
            let n = box(w, h, d, color: col ?? wood, name: name ?? key)
            // x من الحافة اليسرى للخزانة، y من الأرضية، z من الظهر
            n.position = SCNVector3((x + w / 2 - W / 2) / 1000, (y + h / 2) / 1000, (z + d / 2 - D / 2) / 1000)
            root.addChildNode(n)
        }

        add("side", t, H, D, x: 0, y: 0, z: 0, name: "side:L")
        add("side", t, H, D, x: W - t, y: 0, z: 0, name: "side:R")
        add("top", c.innerWidth, t, D, x: t, y: H - t, z: 0, name: "top")
        add("bottom", c.innerWidth, t, D, x: t, y: 0, z: 0, name: "bottom")
        if c.hasBack {
            add("back", W - 2, H - 2, c.backThickness, x: 1, y: 1, z: 0, name: "back", col: dark)
        }
        var x = t
        let sd = c.shelfDepth
        let zFront = c.hasBack ? c.backThickness : 0
        for (si, s) in c.sections.enumerated() {
            for sh in s.shelves {
                add("shelves", s.width, t, sd, x: x, y: t + sh.y, z: zFront, name: "shelf:\(si):\(sh.id.uuidString)")
            }
            if showDoors && s.doors > 0 {
                let dw = (s.width + t) / Double(s.doors)
                for k in 0..<s.doors {
                    add("doors", dw - 3, H - 4, t, x: x - t / 2 + Double(k) * dw + 1.5, y: 2, z: D, name: "door:\(si):\(k)", col: color.withAlphaComponent(0.55))
                }
            }
            if showDoors && s.drawers > 0 {
                let fh = c.innerHeight / Double(max(1, s.drawers))
                for k in 0..<s.drawers {
                    add("drawers", s.width - 3, fh - 3, t, x: x + 1.5, y: t + Double(k) * fh + 1.5, z: D, name: "drawer:\(si):\(k)", col: color.withAlphaComponent(0.7))
                }
            }
            x += s.width
            if si < c.sections.count - 1 {
                add("dividers", t, c.innerHeight, sd, x: x, y: t, z: zFront, name: "divider:\(si)")
                x += t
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

    static func kitchenNode(_ d: KitchenDesign, color: UIColor, counter: UIColor) -> SCNNode {
        let root = SCNNode(); root.name = rootName
        // أرضية
        let floorW = max(d.room.wall1Length, 1000), floorD = max(d.room.wall2Length, d.room.width, 2500)
        let floor = box(floorW, 10, floorD, color: UIColor.systemGray5, name: "floor")
        floor.position = SCNVector3(floorW / 2000, -0.005, floorD / 2000)
        root.addChildNode(floor)

        for u in d.units {
            let f = wallFrame(u.wall, design: d)
            // أبعاد على المحاور: على طول الجدار = width، متعامد = depth
            let alongX = f.dir.0 != 0
            let sizeX = alongX ? u.width : u.depth
            let sizeZ = alongX ? u.depth : u.width
            let y0 = u.isUpper ? d.wallBottom : 0
            // مركز الوحدة
            let along = u.offset + u.width / 2
            let across = u.depth / 2
            let cx = f.origin.0 + f.dir.0 * along + f.normal.0 * across
            let cz = f.origin.1 + f.dir.1 * along + f.normal.1 * across
            let col: UIColor
            switch u.type {
            case .fridge: col = UIColor.systemGray3
            case .oven: col = UIColor.darkGray
            case .sink: col = UIColor.systemBlue.withAlphaComponent(0.5)
            default: col = color
            }
            let n = box(sizeX - 4, u.height, sizeZ - 4, color: col, name: "unit:\(u.id.uuidString)")
            n.position = SCNVector3(cx / 1000, (y0 + u.height / 2) / 1000, cz / 1000)
            root.addChildNode(n)
            if !u.isUpper && u.type != .fridge {
                let top = box(sizeX, d.counterThickness, sizeZ + (alongX ? 20 : 0), color: counter, name: "counter")
                top.position = SCNVector3(cx / 1000, (u.height + d.counterThickness / 2) / 1000, cz / 1000)
                root.addChildNode(top)
            }
        }
        // جدران خلفية شفافة للدلالة على حدود الغرفة
        let wall = box(d.room.wall1Length, d.room.height, 20, color: UIColor.systemGray6.withAlphaComponent(0.35), name: "wall0")
        wall.position = SCNVector3(d.room.wall1Length / 2000, d.room.height / 2000, -0.01)
        root.addChildNode(wall)
        return root
    }

    static func replaceRoot(in scene: SCNScene, with node: SCNNode) {
        scene.rootNode.childNode(withName: rootName, recursively: false)?.removeFromParentNode()
        scene.rootNode.addChildNode(node)
    }

    static func frameCamera(_ scene: SCNScene, center: SCNVector3, distance: Float) {
        guard let cam = scene.rootNode.childNode(withName: "camera", recursively: false) else { return }
        cam.position = SCNVector3(center.x, center.y + distance * 0.2, center.z + distance)
        cam.look(at: center)
    }
}
