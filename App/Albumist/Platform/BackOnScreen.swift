import UIKit

/// How often the app came back to the screen. iOS refuses an app in the background the graphics chip, so what failed on it while the app was
/// away says nothing about this iPhone and is tried again: the globe said "lässt sich auf diesem iPhone gerade nicht zeichnen", and its tile
/// stayed blue until the next launch, when Albumist was left while they were drawn (finding Z613).
@MainActor
@Observable
final class BackOnScreen {
    static let shared = BackOnScreen()

    private(set) var times = 0

    private init() {
        NotificationCenter.default.addObserver(forName: UIApplication.didBecomeActiveNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { BackOnScreen.shared.times += 1 }
        }
    }

    var isOnScreen: Bool { UIApplication.shared.applicationState == .active }

    /// Whether the app was on the screen all along since `times` was `begun`.
    func stayed(since begun: Int) -> Bool { isOnScreen && times == begun }
}
