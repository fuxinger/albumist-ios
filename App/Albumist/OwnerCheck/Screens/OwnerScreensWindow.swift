#if ALBUMIST_OWNER
import SwiftUI
import UIKit

/// The window the pages open in: over the whole app, without its touches. Only the bar at the lower edge answers.
@MainActor
final class OwnerScreensWindow {
    private let window: UIWindow
    private let room = OwnerScreensRoom()

    /// nil: the app has no scene on the screen.
    init?() {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        guard let scene = scenes.first(where: { $0.activationState == .foregroundActive }) ?? scenes.first else { return nil }
        window = UIWindow(windowScene: scene)
        window.windowLevel = .normal + 1
        window.rootViewController = room
        window.isHidden = false
    }

    /// The page as it lies there, without the bar.
    var page: UIView? { room.page?.view }

    func covers(with bar: some View) { room.setBar(UIHostingController(rootView: AnyView(bar))) }

    /// Puts a page in, laid out but not drawn yet. `largest`: dark, with the largest letters.
    func shows(_ view: some View, largest: Bool) {
        let host = UIHostingController(rootView: AnyView(
            // A window of its own knows no phase of the app.
            view.environment(\.scenePhase, .active)
        ))
        if largest {
            host.traitOverrides.preferredContentSizeCategory = .accessibilityExtraExtraExtraLarge
            host.overrideUserInterfaceStyle = .dark
        } else {
            host.overrideUserInterfaceStyle = .light
        }
        room.setPage(host)
    }

    func empties() { room.setPage(nil) }

    func close() {
        window.isHidden = true
        window.rootViewController = nil
    }
}

/// The page below and the bar above it.
private final class OwnerScreensRoom: UIViewController {
    private(set) var page: UIViewController?
    private var bar: UIViewController?

    override var childForStatusBarStyle: UIViewController? { page }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemBackground
    }

    func setPage(_ new: UIViewController?) {
        page.map(leaves)
        page = new
        if let new {
            // Nothing on a page is ever tapped: it could make an album or answer a question for him.
            new.view.isUserInteractionEnabled = false
            comes(new)
            new.view.frame = view.bounds
            new.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        }
        if let bar { view.bringSubviewToFront(bar.view) }
        setNeedsStatusBarAppearanceUpdate()
    }

    func setBar(_ new: UIHostingController<AnyView>) {
        bar.map(leaves)
        bar = new
        new.sizingOptions = .intrinsicContentSize
        new.view.backgroundColor = .clear
        new.view.translatesAutoresizingMaskIntoConstraints = false
        comes(new)
        NSLayoutConstraint.activate([
            new.view.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            new.view.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor, constant: -8),
            new.view.widthAnchor.constraint(lessThanOrEqualTo: view.widthAnchor, constant: -32),
        ])
    }

    private func comes(_ child: UIViewController) {
        addChild(child)
        view.addSubview(child.view)
        child.didMove(toParent: self)
    }

    private func leaves(_ child: UIViewController) {
        child.willMove(toParent: nil)
        child.view.removeFromSuperview()
        child.removeFromParent()
    }
}
#endif
