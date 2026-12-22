import SwiftUI
import SceneKit

enum DragPlane { case frontal, horizontal }

/// عرض ثلاثي الأبعاد حقيقي: تدوير بإصبع على الفراغ، تكبير بالقرص، وسحب عناصر مباشرة.
/// الدوران مُنفَّذ يدوياً (بدل allowsCameraControl) حتى لا يتعارض مع سحب العناصر.
struct EditableSceneView: UIViewRepresentable {
    let scene: SCNScene
    var draggablePrefixes: [String]
    var plane: DragPlane
    var target: SCNVector3
    var distance: Float
    /// (اسم العقدة، الإزاحة التراكمية بالمليمتر على المحاور x,y,z منذ بدء السحب)
    var onDrag: (String, SIMD3<Double>) -> Void
    var onDragEnd: () -> Void = {}
    var onTapNode: (String?) -> Void = { _ in }

    func makeUIView(context: Context) -> SCNView {
        let v = SCNView()
        v.scene = scene
        v.allowsCameraControl = false
        v.antialiasingMode = .multisampling4X
        v.backgroundColor = .clear
        let pan = UIPanGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.pan(_:)))
        pan.maximumNumberOfTouches = 1
        pan.delegate = context.coordinator
        let pinch = UIPinchGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.pinch(_:)))
        let tap = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.tap(_:)))
        v.addGestureRecognizer(pan); v.addGestureRecognizer(pinch); v.addGestureRecognizer(tap)
        context.coordinator.view = v
        context.coordinator.resetCamera(target: target, distance: distance)
        return v
    }

    func updateUIView(_ v: SCNView, context: Context) {
        if v.scene !== scene { v.scene = scene }
        context.coordinator.parent = self
    }

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        var parent: EditableSceneView
        weak var view: SCNView?
        var yaw: Float = 0.35, pitch: Float = 0.2, dist: Float = 4
        var target = SCNVector3Zero
        var dragNode: String?
        var startPoint: SIMD3<Double>?
        var startWorldY: Float = 0
        var startWorldZ: Float = 0
        var orbiting = false
        var pinchStart: Float = 4

        init(_ p: EditableSceneView) { parent = p }

        func resetCamera(target: SCNVector3, distance: Float) {
            self.target = target; dist = distance; applyCamera()
        }

        func applyCamera() {
            guard let cam = view?.scene?.rootNode.childNode(withName: "camera", recursively: false) else { return }
            let x = target.x + dist * sin(yaw) * cos(pitch)
            let y = target.y + dist * sin(pitch)
            let z = target.z + dist * cos(yaw) * cos(pitch)
            cam.position = SCNVector3(x, y, z)
            cam.look(at: target)
        }

        private func draggableName(at p: CGPoint) -> (String, SCNVector3)? {
            guard let v = view else { return nil }
            let hits = v.hitTest(p, options: [.searchMode: SCNHitTestSearchMode.closest.rawValue])
            for h in hits {
                var n: SCNNode? = h.node
                while let node = n {
                    if let name = node.name, parent.draggablePrefixes.contains(where: { name.hasPrefix($0) }) {
                        return (name, h.worldCoordinates)
                    }
                    n = node.parent
                }
            }
            return nil
        }

        private func intersect(_ p: CGPoint, planeValue: Float) -> SIMD3<Double>? {
            guard let v = view else { return nil }
            let a = v.unprojectPoint(SCNVector3(Float(p.x), Float(p.y), 0))
            let b = v.unprojectPoint(SCNVector3(Float(p.x), Float(p.y), 1))
            let d = SIMD3<Float>(b.x - a.x, b.y - a.y, b.z - a.z)
            let o = SIMD3<Float>(a.x, a.y, a.z)
            let t: Float
            switch parent.plane {
            case .frontal:
                guard abs(d.z) > 1e-6 else { return nil }
                t = (planeValue - o.z) / d.z
            case .horizontal:
                guard abs(d.y) > 1e-6 else { return nil }
                t = (planeValue - o.y) / d.y
            }
            let r = o + d * t
            return SIMD3<Double>(Double(r.x), Double(r.y), Double(r.z)) * 1000
        }

        func gestureRecognizerShouldBegin(_ g: UIGestureRecognizer) -> Bool { true }

        @objc func pan(_ g: UIPanGestureRecognizer) {
            guard let v = view else { return }
            let p = g.location(in: v)
            switch g.state {
            case .began:
                if let (name, world) = draggableName(at: p) {
                    dragNode = name
                    startWorldY = world.y; startWorldZ = world.z
                    startPoint = intersect(p, planeValue: parent.plane == .frontal ? world.z : world.y)
                    orbiting = false
                } else { dragNode = nil; orbiting = true }
            case .changed:
                if orbiting {
                    let t = g.translation(in: v)
                    yaw -= Float(t.x) * 0.008
                    pitch = min(1.3, max(-0.2, pitch + Float(t.y) * 0.006))
                    g.setTranslation(.zero, in: v)
                    applyCamera()
                } else if let name = dragNode, let s = startPoint,
                          let cur = intersect(p, planeValue: parent.plane == .frontal ? startWorldZ : startWorldY) {
                    parent.onDrag(name, cur - s)
                }
            case .ended, .cancelled, .failed:
                if dragNode != nil { parent.onDragEnd() }
                dragNode = nil; startPoint = nil; orbiting = false
            default: break
            }
        }

        @objc func pinch(_ g: UIPinchGestureRecognizer) {
            switch g.state {
            case .began: pinchStart = dist
            case .changed: dist = min(15, max(0.8, pinchStart / Float(max(0.1, g.scale)))); applyCamera()
            default: break
            }
        }

        @objc func tap(_ g: UITapGestureRecognizer) {
            guard let v = view else { return }
            let p = g.location(in: v)
            parent.onTapNode(draggableName(at: p)?.0)
        }
    }
}

extension SCNVector3 {
    static func + (a: SCNVector3, b: SCNVector3) -> SCNVector3 { SCNVector3(a.x + b.x, a.y + b.y, a.z + b.z) }
}
