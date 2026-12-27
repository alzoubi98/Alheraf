import SwiftUI
import HirfaCore

/// شريط أدوات المحرر: تراجع/إعادة، وضع العرض، زوايا الكاميرا، القياسات.
struct SceneToolbar: View {
    @Binding var mode: ViewMode
    @Binding var showDims: Bool
    @Binding var preset: CameraPreset?
    let canUndo: Bool
    let canRedo: Bool
    let undo: () -> Void
    let redo: () -> Void

    var body: some View {
        HStack(spacing: 6) {
            Button(action: undo) { icon("arrow.uturn.backward") }.disabled(!canUndo).accessibilityLabel("تراجع")
            Button(action: redo) { icon("arrow.uturn.forward") }.disabled(!canRedo).accessibilityLabel("إعادة")
            Picker("العرض", selection: $mode) {
                ForEach(ViewMode.allCases) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented)
            Button { showDims.toggle() } label: { icon(showDims ? "ruler.fill" : "ruler") }
                .accessibilityLabel(showDims ? "إخفاء القياسات" : "إظهار القياسات")
            Menu {
                Button("منظوري") { set(0.45, 0.25) }
                Button("أمامي") { set(0, 0) }
                Button("خلفي") { set(.pi, 0) }
                Button("جانب أيمن") { set(.pi / 2, 0) }
                Button("جانب أيسر") { set(-.pi / 2, 0) }
                Button("علوي") { set(0, 1.5) }
            } label: { icon("camera.rotate") }
                .accessibilityLabel("زاوية الكاميرا")
        }
        .padding(.horizontal)
        .padding(.vertical, 8)
        .background(Theme.surface)
        .overlay(alignment: .bottom) { Theme.line.frame(height: 1) }
    }

    private func icon(_ name: String) -> some View {
        Image(systemName: name).font(.body).frame(width: 40, height: 40).contentShape(Rectangle())
    }

    private func set(_ yaw: Float, _ pitch: Float) {
        preset = CameraPreset(yaw: yaw, pitch: pitch, serial: (preset?.serial ?? 0) + 1)
    }
}

/// أدوات فوق المجسم: ملء الشاشة، ضبط المنظور، خشب/دهان، ومساعدة الإيماءات.
private struct SceneViewport: ViewModifier {
    @Binding var expanded: Bool
    @Binding var wood: Bool
    @Binding var preset: CameraPreset?
    let height: CGFloat
    let hint: String
    let selection: String?
    @State private var showHint = false

    func body(content: Content) -> some View {
        content
            .frame(minHeight: height, maxHeight: expanded ? .infinity : height)
            .overlay(alignment: .topLeading) {
                VStack(spacing: 8) {
                    control(expanded ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right",
                            expanded ? "تصغير العرض" : "ملء الشاشة") { expanded.toggle() }
                    control("scope", "إعادة ضبط المنظور") {
                        preset = CameraPreset(yaw: 0.45, pitch: 0.25, serial: (preset?.serial ?? 0) + 1)
                    }
                    control(wood ? "tree.fill" : "paintbrush.fill", wood ? "المظهر: خشب. اضغط للدهان" : "المظهر: دهان. اضغط للخشب") { wood.toggle() }
                    control("questionmark", "طريقة التحكم") { showHint.toggle() }
                }
                .padding(10)
            }
            .overlay(alignment: .bottom) {
                VStack(spacing: 6) {
                    if expanded, let selection {
                        Button { expanded = false } label: {
                            Label("تعديل \(selection)", systemImage: "slider.horizontal.3").font(.subheadline.weight(.semibold))
                        }
                        .buttonStyle(.borderedProminent)
                    }
                    if showHint {
                        Text(hint).font(.caption).multilineTextAlignment(.center).foregroundStyle(Theme.ink)
                            .padding(10).panel()
                            .onTapGesture { showHint = false }
                    }
                }
                .padding(10)
            }
    }

    private func control(_ icon: String, _ label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon).font(.footnote.weight(.semibold)).foregroundStyle(Theme.ink)
                .frame(width: 38, height: 38)
                .background(Theme.surface.opacity(0.92), in: Circle())
                .overlay(Circle().strokeBorder(Theme.line, lineWidth: 1))
        }
        .buttonStyle(PressStyle())
        .accessibilityLabel(label)
    }
}

extension View {
    func sceneViewport(expanded: Binding<Bool>, wood: Binding<Bool>, preset: Binding<CameraPreset?>,
                       height: CGFloat, hint: String, selection: String?) -> some View {
        modifier(SceneViewport(expanded: expanded, wood: wood, preset: preset, height: height, hint: hint, selection: selection))
    }
}
