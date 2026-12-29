import SwiftUI
import UIKit

/// Shows its content in a window of its own, laid exactly over the space this view takes up.
/// The app's sheets, alerts and keyboard then stay inside that window, so the demo bar above it
/// is never covered, whichever screen is open.
struct DemoWindow: UIViewRepresentable {
    /// Which content this is. The window only swaps its content when this changes; the screens
    /// inside keep themselves up to date.
    let id: AnyHashable
    let content: AnyView

    func makeUIView(context: Context) -> DemoWindowAnchor { DemoWindowAnchor(id: id, content: content) }

    func updateUIView(_ anchor: DemoWindowAnchor, context: Context) { anchor.show(id: id, content: content) }

    static func dismantleUIView(_ anchor: DemoWindowAnchor, coordinator: ()) { anchor.close() }
}

final class DemoWindowAnchor: UIView {
    private var contentID: AnyHashable
    private var host: DemoHostingController?
    private var overlay: UIWindow?
    private weak var previousKeyWindow: UIWindow?

    init(id: AnyHashable, content: AnyView) {
        contentID = id
        host = DemoHostingController(rootView: content)
        super.init(frame: .zero)
        backgroundColor = .clear
    }

    required init?(coder: NSCoder) { fatalError("Not used from a storyboard") }

    func show(id: AnyHashable, content: AnyView) {
        guard id != contentID else { return }
        contentID = id
        host?.rootView = content
    }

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
        overlay.backgroundColor = UIColor(named: "AppBackground")
        host.view.backgroundColor = UIColor(named: "AppBackground")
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

/// The window starts below the status bar, but UIKit still gives it the full screen's top safe
/// area. This takes that back off, so there's no gap under the demo bar.
final class DemoHostingController: UIHostingController<AnyView> {
    override func viewSafeAreaInsetsDidChange() {
        super.viewSafeAreaInsetsDidChange()
        removeTopInset()
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        removeTopInset()
    }

    private func removeTopInset() {
        // What UIKit put there, without our own correction.
        let given = view.safeAreaInsets.top - additionalSafeAreaInsets.top
        if abs(additionalSafeAreaInsets.top + given) > 0.5 { additionalSafeAreaInsets.top = -given }
    }
}
