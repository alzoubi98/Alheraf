import SceneKit
import UIKit

/// «الاستوديو»: الإضاءة والخلفية والكاميرا والأرضية وبطاقات القياس.
extension SceneBuilder {
    static func baseScene() -> SCNScene {
        let scene = SCNScene()
        applyBackdrop(scene, dark: false)
        scene.lightingEnvironment.contents = environmentImage
        scene.lightingEnvironment.intensity = 1.25

        let cam = SCNNode(); cam.name = "camera"
        let camera = SCNCamera()
        camera.zNear = 0.05; camera.zFar = 80
        camera.fieldOfView = 45
        camera.wantsHDR = true
        camera.wantsExposureAdaptation = false
        camera.screenSpaceAmbientOcclusionIntensity = 0.9
        camera.screenSpaceAmbientOcclusionRadius = 0.12
        camera.screenSpaceAmbientOcclusionBias = 0.02
        cam.camera = camera
        cam.position = SCNVector3(0, 1.2, 4)
        scene.rootNode.addChildNode(cam)

        let key = SCNNode()
        let sun = SCNLight()
        sun.type = .directional
        sun.intensity = 850
        sun.temperature = 5600
        sun.castsShadow = true
        sun.shadowColor = UIColor.black.withAlphaComponent(0.38)
        sun.shadowRadius = 6
        sun.shadowSampleCount = 16
        sun.shadowMapSize = CGSize(width: 2048, height: 2048)
        sun.shadowBias = 2
        key.light = sun
        key.eulerAngles = SCNVector3(-0.85, 0.55, 0)
        scene.rootNode.addChildNode(key)

        let fill = SCNNode()
        fill.light = SCNLight()
        fill.light?.type = .directional
        fill.light?.intensity = 220
        fill.light?.temperature = 7200
        fill.eulerAngles = SCNVector3(-0.25, -0.9, 0)
        scene.rootNode.addChildNode(fill)
        return scene
    }

    private static let lightBackdrop = gradient([UIColor(white: 0.97, alpha: 1), UIColor(red: 0.82, green: 0.80, blue: 0.76, alpha: 1)])
    private static let darkBackdrop = gradient([UIColor(red: 0.22, green: 0.20, blue: 0.18, alpha: 1), UIColor(red: 0.09, green: 0.08, blue: 0.07, alpha: 1)])
    /// محيط بسيط يعطي انعكاسات ناعمة: سقف فاتح وأرض دافئة.
    private static let environmentImage = gradient([UIColor(white: 1, alpha: 1), UIColor(white: 0.72, alpha: 1), UIColor(red: 0.35, green: 0.30, blue: 0.26, alpha: 1)],
                                                   size: CGSize(width: 512, height: 256))

    static func applyBackdrop(_ scene: SCNScene, dark: Bool) {
        scene.background.contents = dark ? darkBackdrop : lightBackdrop
    }

    private static func gradient(_ colors: [UIColor], size: CGSize = CGSize(width: 16, height: 512)) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: size, format: format).image { r in
            guard let g = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
                                     colors: colors.map(\.cgColor) as CFArray, locations: nil) else { return }
            r.cgContext.drawLinearGradient(g, start: .zero, end: CGPoint(x: 0, y: size.height), options: [])
        }
    }

    /// أرضية شفافة الأطراف تستقبل الظل. المقاسات بالمليمتر.
    static func studioFloor(size: Double, y: Double) -> SCNNode {
        let plane = SCNPlane(width: size / 1000, height: size / 1000)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let image = UIGraphicsImageRenderer(size: CGSize(width: 256, height: 256), format: format).image { r in
            let colors = [UIColor(white: 0.72, alpha: 1).cgColor, UIColor(white: 0.72, alpha: 0).cgColor] as CFArray
            guard let g = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors, locations: [0.35, 1]) else { return }
            let c = CGPoint(x: 128, y: 128)
            r.cgContext.drawRadialGradient(g, startCenter: c, startRadius: 0, endCenter: c, endRadius: 128, options: [])
        }
        let m = SceneMaterials.make(.plain, color: .white)
        m.diffuse.contents = image
        m.writesToDepthBuffer = false
        plane.materials = [m]
        let n = SCNNode(geometry: plane)
        n.name = "floor"
        n.eulerAngles.x = -.pi / 2
        n.position = SCNVector3(0, Float(y / 1000) - 0.001, 0)
        n.renderingOrder = -10
        n.castsShadow = false
        return n
    }

    /// بطاقة قياس واضحة تواجه الكاميرا دائماً. size = ارتفاع الخط بالمليمتر.
    static func label(_ text: String, size: Double) -> SCNNode {
        let font = UIFont.monospacedDigitSystemFont(ofSize: 48, weight: .semibold)
        let attributes: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: UIColor(red: 0.14, green: 0.11, blue: 0.09, alpha: 1)]
        let textSize = (text as NSString).size(withAttributes: attributes)
        let canvas = CGSize(width: ceil(textSize.width) + 36, height: ceil(textSize.height) + 16)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 2
        let image = UIGraphicsImageRenderer(size: canvas, format: format).image { _ in
            let pill = UIBezierPath(roundedRect: CGRect(origin: .zero, size: canvas).insetBy(dx: 2, dy: 2), cornerRadius: canvas.height / 2)
            UIColor.white.withAlphaComponent(0.93).setFill()
            pill.fill()
            UIColor(red: 0.55, green: 0.33, blue: 0.13, alpha: 0.7).setStroke()
            pill.lineWidth = 3
            pill.stroke()
            (text as NSString).draw(at: CGPoint(x: 18, y: 8), withAttributes: attributes)
        }
        let h = size * 1.45 / 1000
        let plane = SCNPlane(width: h * canvas.width / canvas.height, height: h)
        let m = SCNMaterial()
        m.diffuse.contents = image
        m.lightingModel = .constant
        m.readsFromDepthBuffer = false
        m.writesToDepthBuffer = false
        plane.materials = [m]
        let n = SCNNode(geometry: plane)
        n.constraints = [SCNBillboardConstraint()]
        n.renderingOrder = 100
        n.castsShadow = false
        n.name = "label"
        return n
    }

    // MARK: قطع تفصيلية
    static func cylinder(radius: Double, length: Double, finish: Finish = .metal, color: UIColor, name: String) -> SCNNode {
        let g = SCNCylinder(radius: radius / 1000, height: length / 1000)
        g.materials = [SceneMaterials.make(finish, color: color)]
        let n = SCNNode(geometry: g)
        n.name = name
        return n
    }

    /// مقبض معدني حقيقي: قضيب على قاعدتين، أو زر كروي. center على سطح الواجهة (متر).
    static func handle(knob: Bool, length: Double, vertical: Bool, center c: SCNVector3, color: UIColor, name: String) -> SCNNode {
        let group = SCNNode()
        group.name = name
        group.position = c
        if knob {
            let neck = cylinder(radius: 6, length: 16, color: color, name: name)
            neck.eulerAngles.x = .pi / 2
            neck.position = SCNVector3(0, 0, 0.008)
            let ball = SCNSphere(radius: 0.015)
            ball.materials = [SceneMaterials.make(.metal, color: color)]
            let head = SCNNode(geometry: ball)
            head.name = name
            head.position = SCNVector3(0, 0, 0.024)
            group.addChildNode(neck)
            group.addChildNode(head)
        } else {
            let bar = cylinder(radius: 6, length: length, color: color, name: name)
            if !vertical { bar.eulerAngles.z = .pi / 2 }
            bar.position = SCNVector3(0, 0, 0.028)
            group.addChildNode(bar)
            let offset = Float(max(10, length / 2 - 18) / 1000)
            for side in [-offset, offset] {
                let post = cylinder(radius: 4.5, length: 28, color: color, name: name)
                post.eulerAngles.x = .pi / 2
                post.position = SCNVector3(vertical ? 0 : side, vertical ? side : 0, 0.014)
                group.addChildNode(post)
            }
        }
        return group
    }

    /// حركة فتح ناعمة للأبواب والأدراج من وضع الإغلاق.
    static func animateOpening(in scene: SCNScene) {
        guard !UIAccessibility.isReduceMotionEnabled,
              let root = scene.rootNode.childNode(withName: rootName, recursively: false) else { return }
        root.enumerateChildNodes { node, _ in
            if let angle = node.value(forKey: "openAngle") as? NSNumber {
                node.eulerAngles.y = 0
                let a = SCNAction.rotateTo(x: 0, y: CGFloat(angle.floatValue), z: 0, duration: 0.7)
                a.timingMode = .easeInEaseOut
                node.runAction(a)
            }
            if let pull = node.value(forKey: "openPull") as? NSNumber {
                let end = node.position
                node.position.z = end.z - pull.floatValue
                let a = SCNAction.move(to: end, duration: 0.7)
                a.timingMode = .easeInEaseOut
                node.runAction(a)
            }
        }
    }
}
