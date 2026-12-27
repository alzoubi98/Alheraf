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

extension View {
    /// خلفية موحدة للقوائم والنماذج.
    /// assistant: يضيف زر النجار الصغير في الشريط العلوي (يُعطّل في النوافذ المنبثقة).
    func hirfaScreen(assistant: Bool = true) -> some View {
        scrollContentBackground(.hidden).background(Theme.canvas.ignoresSafeArea())
            .modifier(AssistantToolbar(enabled: assistant))
    }
    /// صف داخل قائمة يعرض لوحة مستقلة دون خلفية الصف الافتراضية.
    func bareRow() -> some View {
        listRowInsets(EdgeInsets()).listRowBackground(Color.clear).listRowSeparator(.hidden)
    }
}

/// لوحة قراءة: رقم رئيسي كبير وأرقام مساندة على سطح الجوز.
struct Readout<Extra: View>: View {
    let title: String
    let value: String
    var stats: [(String, String)] = []
    @ViewBuilder var extra: Extra

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.subheadline).opacity(0.75)
                Text(value).font(.system(.largeTitle, design: .rounded).weight(.semibold)).monospacedDigit()
                    .lineLimit(1).minimumScaleFactor(0.5).foregroundStyle(Theme.brass)
            }
            .accessibilityElement(children: .combine)
            extra
            if !stats.isEmpty {
                LazyVGrid(columns: [GridItem(.flexible(), alignment: .leading), GridItem(.flexible(), alignment: .leading)], spacing: 10) {
                    ForEach(Array(stats.enumerated()), id: \.offset) { _, s in
                        VStack(alignment: .leading, spacing: 1) {
                            Text(s.1).font(.headline).monospacedDigit().lineLimit(1).minimumScaleFactor(0.6)
                            Text(s.0).font(.caption).opacity(0.7)
                        }
                        .accessibilityElement(children: .combine)
                    }
                }
            }
        }
        .foregroundStyle(Theme.onWalnut)
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.walnut, in: RoundedRectangle(cornerRadius: Theme.radius, style: .continuous))
    }
}

extension Readout where Extra == EmptyView {
    init(title: String, value: String, stats: [(String, String)] = []) {
        self.init(title: title, value: value, stats: stats) { EmptyView() }
    }
}

/// شريط نسب مع مفتاح.
struct ProportionBar: View {
    let parts: [(String, Double)]
    private let shades: [Color] = [Theme.brass, Theme.onWalnut.opacity(0.85), Color(red: 0.66, green: 0.42, blue: 0.27), Theme.onWalnut.opacity(0.4)]

    var body: some View {
        let total = parts.reduce(0) { $0 + max(0, $1.1) }
        if total > 0 {
            VStack(alignment: .leading, spacing: 8) {
                GeometryReader { geo in
                    HStack(spacing: 2) {
                        ForEach(Array(parts.enumerated()), id: \.offset) { i, p in
                            if p.1 > 0 {
                                shades[i % shades.count].frame(width: max(2, (geo.size.width - 6) * p.1 / total))
                            }
                        }
                    }
                }
                .frame(height: 8).clipShape(Capsule())
                LazyVGrid(columns: [GridItem(.flexible(), alignment: .leading), GridItem(.flexible(), alignment: .leading)], spacing: 4) {
                    ForEach(Array(parts.enumerated()), id: \.offset) { i, p in
                        if p.1 > 0 {
                            HStack(spacing: 6) {
                                Circle().fill(shades[i % shades.count]).frame(width: 8, height: 8)
                                Text("\(p.0) \(Int((p.1 / total * 100).rounded()))%").font(.caption)
                            }
                        }
                    }
                }
            }
            .accessibilityElement(children: .combine)
        }
    }
}

/// مراحل المشروع.
struct StageBar: View {
    let index: Int
    let count: Int
    var on: Color = Theme.accent
    var off: Color = Theme.line
    var body: some View {
        HStack(spacing: 4) {
            ForEach(0..<count, id: \.self) { i in Capsule().fill(i <= index ? on : off).frame(height: 4) }
        }
        .accessibilityHidden(true)
    }
}

/// أيقونة داخل مربع بحد دقيق، لصفوف القوائم.
struct IconTile: View {
    let name: String
    var body: some View {
        Image(systemName: name).font(.body).foregroundStyle(Theme.accent)
            .frame(width: 40, height: 40).panel(Theme.canvas)
            .accessibilityHidden(true)
    }
}

private struct OpenAssistantKey: EnvironmentKey { static let defaultValue: (() -> Void)? = nil }
extension EnvironmentValues {
    var openAssistant: (() -> Void)? {
        get { self[OpenAssistantKey.self] }
        set { self[OpenAssistantKey.self] = newValue }
    }
}

/// زر في الشريط العلوي بدل الزر العائم حتى لا يغطي الأرقام والأزرار.
private struct AssistantToolbar: ViewModifier {
    let enabled: Bool
    @Environment(\.openAssistant) private var open
    func body(content: Content) -> some View {
        content.toolbar {
            if enabled, let open {
                ToolbarItem(placement: .primaryAction) {
                    Button { open() } label: { Image(systemName: Tool.assistant.icon) }
                        .accessibilityLabel("النجار الصغير")
                }
            }
        }
    }
}
