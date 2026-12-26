import SwiftUI
import UIKit

/// هوية حِرفة: ورشة هادئة، خشب جوز ونحاس، حدود دقيقة وعلامات المسطرة.
enum Theme {
    static let canvas = dynamic(0xF3F1EC, 0x151311)
    static let surface = dynamic(0xFFFFFF, 0x201D1A)
    static let line = dynamic(0xE2DCD2, 0x36312B)
    static let ink = dynamic(0x231D17, 0xF2ECE3)
    static let inkSoft = dynamic(0x6B6157, 0xABA195)
    static let accent = dynamic(0x8C5322, 0xD99B5C)
    static let onAccent = dynamic(0xFFFFFF, 0x21140A)
    /// سطح الجوز الداكن لبطاقة العمل الحالي، ثابت في الوضعين.
    static let walnut = dynamic(0x33261C, 0x2C221A)
    static let onWalnut = Color(red: 0.96, green: 0.93, blue: 0.88)
    static let brass = Color(red: 0.86, green: 0.66, blue: 0.40)

    static let radius: CGFloat = 12
    static let gap: CGFloat = 24

    private static func dynamic(_ light: UInt32, _ dark: UInt32) -> Color {
        Color(uiColor: UIColor { trait in
            let v = trait.userInterfaceStyle == .dark ? dark : light
            return UIColor(red: CGFloat((v >> 16) & 0xFF) / 255, green: CGFloat((v >> 8) & 0xFF) / 255,
                           blue: CGFloat(v & 0xFF) / 255, alpha: 1)
        })
    }
}

extension View {
    /// سطح بحد دقيق بدل الظلال الثقيلة.
    func panel(_ fill: Color = Theme.surface) -> some View {
        background(fill, in: RoundedRectangle(cornerRadius: Theme.radius, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: Theme.radius, style: .continuous).strokeBorder(Theme.line, lineWidth: 1))
    }
}

/// تدريج مسطرة؛ العلامة المميزة للهوية.
struct RulerStrip: View {
    var color: Color = Theme.inkSoft
    var body: some View {
        Canvas { ctx, size in
            var i = 0
            var x: CGFloat = 0.5
            while x <= size.width {
                let h: CGFloat = i % 10 == 0 ? size.height : i % 5 == 0 ? size.height * 0.65 : size.height * 0.35
                ctx.fill(Path(CGRect(x: x, y: 0, width: 1, height: h)), with: .color(color.opacity(0.55)))
                x += 6
                i += 1
            }
        }
        .frame(height: 10)
        .accessibilityHidden(true)
    }
}

/// عنوان قسم.
struct SectionTitle: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View {
        Text(text).font(.headline).foregroundStyle(Theme.ink)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityAddTraits(.isHeader)
    }
}

struct PrimaryButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline)
            .foregroundStyle(Theme.onAccent)
            .frame(maxWidth: .infinity, minHeight: 50)
            .background(Theme.accent, in: RoundedRectangle(cornerRadius: Theme.radius, style: .continuous))
            .opacity(configuration.isPressed ? 0.75 : 1)
    }
}

/// ضغطة خفيفة لكل العناصر القابلة للمس.
struct PressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.contentShape(Rectangle()).opacity(configuration.isPressed ? 0.6 : 1)
    }
}
