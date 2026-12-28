import SwiftUI
import UIKit

/// Shows its content in a window of its own, laid exactly over the space this view takes up.
/// The app's sheets, alerts and keyboard then stay inside that window, so the demo bar above it
/// is never covered, whichever screen is open.
struct DemoWindow: UIViewRepresentable {
    let content: AnyView

    func makeUIView(context: Context) -> DemoWindowAnchor { DemoWindowAnchor(content: content) }

    func updateUIView(_ anchor: DemoWindowAnchor, context: Context) { anchor.show(content) }

    static func dismantleUIView(_ anchor: DemoWindowAnchor, coordinator: ()) { anchor.close() }
}

final class DemoWindowAnchor: UIView {
    private var host: UIHostingController<AnyView>?
    private var overlay: UIWindow?
    private weak var previousKeyWindow: UIWindow?

    init(content: AnyView) {
        host = UIHostingController(rootView: content)
        super.init(frame: .zero)
        backgroundColor = .clear
    }

    required init?(coder: NSCoder) { fatalError("Not used from a storyboard") }

    func show(_ content: AnyView) { host?.rootView = content }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        setNeedsLayout()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard let window, let scene = window.windowScene, let host, !bounds.isEmpty else { return }
        let frame = convert(bounds, to: nil)
        if let overlay {
            if overlay.frame != frame { overlay.frame = frame }
            return
        }
        let overlay = UIWindow(windowScene: scene)
        overlay.frame = frame
        overlay.windowLevel = window.windowLevel + 1
        overlay.rootViewController = host
        overlay.clipsToBounds = true
        previousKeyWindow = scene.windows.first(where: \.isKeyWindow)
        overlay.makeKeyAndVisible()
        self.overlay = overlay
    }

    func close() {
        guard let overlay else { return }
        overlay.isHidden = true
        overlay.rootViewController = nil
        overlay.windowScene = nil
        self.overlay = nil
        host = nil
        previousKeyWindow?.makeKey()
    }
}
