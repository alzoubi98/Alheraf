import SwiftUI
import UIKit

private struct ZoomImage: Identifiable { let id = UUID(); let image: UIImage }

private final class ZoomProxy {
    weak var scroll: UIScrollView?
    func zoom(by factor: CGFloat) {
        guard let s = scroll else { return }
        s.setZoomScale(min(s.maximumZoomScale, max(s.minimumZoomScale, s.zoomScale * factor)), animated: true)
    }
    func reset() { scroll?.setZoomScale(1, animated: true) }
}

/// صورة قابلة للتكبير بالقرص والنقر المزدوج والسحب.
private struct ZoomScroll: UIViewRepresentable {
    let image: UIImage
    let proxy: ZoomProxy

    func makeUIView(context: Context) -> UIScrollView {
        let scroll = UIScrollView()
        scroll.minimumZoomScale = 1
        scroll.maximumZoomScale = 8
        scroll.delegate = context.coordinator
        scroll.showsVerticalScrollIndicator = false
        scroll.showsHorizontalScrollIndicator = false
        let view = UIImageView(image: image)
        view.contentMode = .scaleAspectFit
        view.translatesAutoresizingMaskIntoConstraints = false
        scroll.addSubview(view)
        NSLayoutConstraint.activate([
            view.leadingAnchor.constraint(equalTo: scroll.contentLayoutGuide.leadingAnchor),
            view.trailingAnchor.constraint(equalTo: scroll.contentLayoutGuide.trailingAnchor),
            view.topAnchor.constraint(equalTo: scroll.contentLayoutGuide.topAnchor),
            view.bottomAnchor.constraint(equalTo: scroll.contentLayoutGuide.bottomAnchor),
            view.widthAnchor.constraint(equalTo: scroll.frameLayoutGuide.widthAnchor),
            view.heightAnchor.constraint(equalTo: scroll.frameLayoutGuide.heightAnchor),
        ])
        let double = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.doubleTap(_:)))
        double.numberOfTapsRequired = 2
        scroll.addGestureRecognizer(double)
        context.coordinator.content = view
        proxy.scroll = scroll
        return scroll
    }

    func updateUIView(_ v: UIScrollView, context: Context) {}
    func makeCoordinator() -> Coordinator { Coordinator() }

    final class Coordinator: NSObject, UIScrollViewDelegate {
        weak var content: UIView?
        func viewForZooming(in scrollView: UIScrollView) -> UIView? { content }

        @objc func doubleTap(_ g: UITapGestureRecognizer) {
            guard let scroll = g.view as? UIScrollView, let content else { return }
            if scroll.zoomScale > 1.01 { scroll.setZoomScale(1, animated: true); return }
            let p = g.location(in: content)
            let size = CGSize(width: scroll.bounds.width / 3, height: scroll.bounds.height / 3)
            scroll.zoom(to: CGRect(x: p.x - size.width / 2, y: p.y - size.height / 2, width: size.width, height: size.height), animated: true)
        }
    }
}

private struct ZoomScreen: View {
    let image: UIImage
    @Environment(\.dismiss) private var dismiss
    @State private var proxy = ZoomProxy()

    var body: some View {
        NavigationStack {
            ZoomScroll(image: image, proxy: proxy)
                .background(Color.white)
                .ignoresSafeArea(edges: .horizontal)
                .navigationTitle("تكبير الرسم")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("إغلاق") { dismiss() } }
                    ToolbarItemGroup(placement: .bottomBar) {
                        Button { proxy.zoom(by: 1 / 1.6) } label: { Image(systemName: "minus.magnifyingglass") }
                            .accessibilityLabel("تصغير")
                        Spacer()
                        Button("ملاءمة الشاشة") { proxy.reset() }
                        Spacer()
                        Button { proxy.zoom(by: 1.6) } label: { Image(systemName: "plus.magnifyingglass") }
                            .accessibilityLabel("تكبير")
                    }
                }
        }
    }
}

private struct ZoomButtonLabel: View {
    var body: some View {
        Image(systemName: "plus.magnifyingglass").font(.body.weight(.semibold)).foregroundStyle(Theme.ink)
            .frame(width: 40, height: 40)
            .background(Theme.surface.opacity(0.94), in: Circle())
            .overlay(Circle().strokeBorder(Theme.line, lineWidth: 1))
            .padding(6)
    }
}

/// رسم جاهز كصورة: اضغط عليه لفتحه بملء الشاشة.
struct ZoomableImage: View {
    let image: UIImage
    @State private var shown: ZoomImage?

    var body: some View {
        Image(uiImage: image).resizable().scaledToFit()
            .environment(\.layoutDirection, .leftToRight)
            .contentShape(Rectangle())
            .onTapGesture { shown = ZoomImage(image: image) }
            .overlay(alignment: .topTrailing) {
                Button { shown = ZoomImage(image: image) } label: { ZoomButtonLabel() }
                    .buttonStyle(.borderless)
                    .accessibilityLabel("تكبير الرسم")
            }
            .fullScreenCover(item: $shown) { ZoomScreen(image: $0.image) }
    }
}

/// يضيف زر تكبير لرسم مبني بـ SwiftUI: يحوَّل إلى صورة عالية الدقة عند الطلب.
private struct ZoomableDrawing: ViewModifier {
    let aspect: CGFloat
    @State private var shown: ZoomImage?

    func body(content: Content) -> some View {
        content
            .overlay(alignment: .topTrailing) {
                Button {
                    let renderer = ImageRenderer(content: content
                        .frame(width: 400, height: 400 / max(0.2, aspect))
                        .padding(12)
                        .background(Color.white)
                        .environment(\.colorScheme, .light))
                    renderer.scale = 5
                    shown = renderer.uiImage.map { ZoomImage(image: $0) }
                } label: { ZoomButtonLabel() }
                    .buttonStyle(.borderless)
                    .accessibilityLabel("تكبير الرسم")
            }
            .fullScreenCover(item: $shown) { ZoomScreen(image: $0.image) }
    }
}

extension View {
    /// aspect = العرض ÷ الارتفاع للرسم.
    func zoomable(aspect: CGFloat) -> some View { modifier(ZoomableDrawing(aspect: aspect)) }
}
