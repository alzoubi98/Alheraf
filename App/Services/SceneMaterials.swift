import SceneKit
import UIKit

/// نوع سطح القطعة في المشهد.
enum Finish: String {
    case wood, paint, metal, steel, stone, glass, plain, floorWood, tile
}

/// خامات PBR وأنسجة مولّدة داخل التطبيق (دون ملفات أو إنترنت).
enum SceneMaterials {
    private static let textures = NSCache<NSString, UIImage>()
    /// مقاس البلاطة الواحدة من النسيج على القطعة (مم).
    private static let tile = 600.0

    private static func key(_ color: UIColor) -> String {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        color.getRed(&r, green: &g, blue: &b, alpha: &a)
        return "\(Int(r * 255)),\(Int(g * 255)),\(Int(b * 255))"
    }

    static func make(_ finish: Finish, color: UIColor) -> SCNMaterial {
        let m = SCNMaterial()
        m.lightingModel = .physicallyBased
        m.diffuse.contents = color
        m.metalness.contents = 0.0
        m.roughness.contents = 0.6
        switch finish {
        case .wood: m.roughness.contents = 0.48
        case .paint: m.roughness.contents = 0.38
        case .metal: m.metalness.contents = 0.95; m.roughness.contents = 0.28
        case .steel: m.metalness.contents = 0.75; m.roughness.contents = 0.34
        case .stone: m.roughness.contents = 0.2
        case .glass: m.metalness.contents = 0.4; m.roughness.contents = 0.06
        case .plain: m.roughness.contents = 0.8
        case .floorWood: m.roughness.contents = 0.55
        case .tile: m.roughness.contents = 0.18
        }
        return m
    }

    /// ست خامات لأوجه SCNBox (أمام، يمين، خلف، يسار، أعلى، أسفل) بمقاس نسيج حقيقي.
    /// العروق تتبع أطول بُعد في القطعة كما في القص الفعلي.
    static func box(_ finish: Finish, color: UIColor, w: Double, h: Double, d: Double) -> [SCNMaterial] {
        guard finish == .wood || finish == .stone || finish == .floorWood || finish == .tile else {
            return [make(finish, color: color)]
        }
        let longest = w >= h && w >= d ? 0 : (h >= d ? 1 : 2)   // 0 = x ، 1 = y ، 2 = z
        // (محور u، محور v) لكل وجه
        let faces = [(0, 1), (2, 1), (0, 1), (2, 1), (0, 2), (0, 2)]
        let size = [w, h, d]
        return faces.map { u, v in
            let m = make(finish, color: color)
            let horizontal = longest == u || (longest != v && size[u] > size[v])
            m.diffuse.contents = texture(finish, color: color, horizontal: horizontal && finish == .wood)
            m.diffuse.wrapS = .repeat
            m.diffuse.wrapT = .repeat
            m.diffuse.mipFilter = .linear
            m.diffuse.maxAnisotropy = 8
            let t = finish == .tile ? 300.0 : finish == .floorWood ? 1200.0 : tile
            m.diffuse.contentsTransform = SCNMatrix4MakeScale(Float(size[u] / t), Float(size[v] / t), 1)
            return m
        }
    }

    private static func texture(_ finish: Finish, color: UIColor, horizontal: Bool) -> UIImage {
        let id = "\(finish.rawValue)|\(key(color))|\(horizontal)" as NSString
        if let cached = textures.object(forKey: id) { return cached }
        let side: CGFloat = 512
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let image = UIGraphicsImageRenderer(size: CGSize(width: side, height: side), format: format).image { r in
            let ctx = r.cgContext
            color.setFill()
            ctx.fill(CGRect(x: 0, y: 0, width: side, height: side))
            var random = SeededRandom(seed: 7)
            if horizontal { ctx.translateBy(x: side, y: 0); ctx.rotate(by: .pi / 2) }
            switch finish {
            case .wood: grain(ctx, side: side, color: color, random: &random)
            case .floorWood:
                grain(ctx, side: side, color: color, random: &random)
                UIColor.black.withAlphaComponent(0.22).setFill()
                for i in 0..<6 {
                    let x = CGFloat(i) * side / 6
                    ctx.fill(CGRect(x: x, y: 0, width: 1.5, height: side))
                    ctx.fill(CGRect(x: x, y: CGFloat(random.next()) * side, width: side / 6, height: 1.5))
                }
            case .stone:
                for i in 0..<2600 {
                    (i % 3 == 0 ? UIColor.white : UIColor.black).withAlphaComponent(0.05 + 0.2 * random.next()).setFill()
                    let s = 1 + 3 * CGFloat(random.next())
                    ctx.fillEllipse(in: CGRect(x: CGFloat(random.next()) * side, y: CGFloat(random.next()) * side, width: s, height: s))
                }
            case .tile:
                UIColor.black.withAlphaComponent(0.14).setFill()
                ctx.fill(CGRect(x: 0, y: 0, width: side, height: 5))
                ctx.fill(CGRect(x: 0, y: side / 2, width: side, height: 5))
                ctx.fill(CGRect(x: 0, y: 0, width: 5, height: side / 2))
                ctx.fill(CGRect(x: side / 2, y: side / 2, width: 5, height: side / 2))
            default: break
            }
        }
        textures.setObject(image, forKey: id)
        return image
    }

    /// عروق رأسية متموجة تتكرر دون فواصل في الاتجاهين.
    private static func grain(_ ctx: CGContext, side: CGFloat, color: UIColor, random: inout SeededRandom) {
        for i in 0..<150 {
            let x = CGFloat(random.next()) * side
            let amp = 2 + 7 * CGFloat(random.next())
            let phase = CGFloat(random.next()) * 2 * .pi
            let cycles = CGFloat(1 + Int(random.next() * 2))
            let wide = i % 14 == 0
            let width: CGFloat = wide ? 7 + 9 * CGFloat(random.next()) : 0.6 + 2 * CGFloat(random.next())
            let tone = i % 4 == 0 ? color.shaded(1.14) : color.shaded(0.66)
            tone.withAlphaComponent(wide ? 0.16 : 0.18 + 0.3 * random.next()).setStroke()
            ctx.setLineWidth(width)
            for shift in [-side, 0, side] {
                ctx.beginPath()
                var y: CGFloat = 0
                while y <= side {
                    let p = CGPoint(x: x + shift + amp * sin(2 * .pi * cycles * y / side + phase), y: y)
                    if y == 0 { ctx.move(to: p) } else { ctx.addLine(to: p) }
                    y += 16
                }
                ctx.strokePath()
            }
        }
    }
}

/// أرقام شبه عشوائية ثابتة حتى لا يتغير شكل الخشب مع كل إعادة رسم.
private struct SeededRandom {
    var seed: UInt64
    mutating func next() -> Double {
        seed = seed &* 6364136223846793005 &+ 1442695040888963407
        return Double(seed >> 33) / Double(1 << 31)
    }
}
