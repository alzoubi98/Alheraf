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
        HStack(spacing: 14) {
            Button(action: undo) { Image(systemName: "arrow.uturn.backward") }.disabled(!canUndo)
            Button(action: redo) { Image(systemName: "arrow.uturn.forward") }.disabled(!canRedo)
            Picker("العرض", selection: $mode) {
                ForEach(ViewMode.allCases) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented)
            Button { showDims.toggle() } label: { Image(systemName: showDims ? "ruler.fill" : "ruler") }
            Menu {
                Button("أمامي") { set(0, 0) }
                Button("خلفي") { set(.pi, 0) }
                Button("جانب أيمن") { set(.pi / 2, 0) }
                Button("جانب أيسر") { set(-.pi / 2, 0) }
                Button("علوي") { set(0, 1.5) }
                Button("منظوري") { set(0.45, 0.25) }
            } label: { Image(systemName: "camera.rotate") }
        }
        .padding(.horizontal)
        .padding(.vertical, 8)
        .background(Theme.surface)
        .overlay(alignment: .bottom) { Theme.line.frame(height: 1) }
    }

    private func set(_ yaw: Float, _ pitch: Float) {
        preset = CameraPreset(yaw: yaw, pitch: pitch, serial: (preset?.serial ?? 0) + 1)
    }
}
