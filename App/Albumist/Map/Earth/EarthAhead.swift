import UIKit

/// What the globe is drawn with on its way out of the start page's tile, made ready while that tile is in sight (A197): the shader and the
/// smaller pictures of the earth, about 25 MB (`EarthBrush`). Read only at the tap they came when the tile's own picture had already grown
/// over the screen, blurred, and gave way to an earth that stood elsewhere by then (Mac run 51505465372). Given away at the tap, and let go
/// of when the app is left or memory is short.
@MainActor
final class EarthAhead {
    static let shared = EarthAhead()

    private var making: Task<EarthBrush?, Never>?
    private var warning: (any NSObjectProtocol)?

    /// Reads them now, unless they are there or on their way.
    func prepare() {
        guard making == nil else { return }
        making = Task(priority: .utility) { await Self.made() }
        guard warning == nil else { return }
        warning = NotificationCenter.default.addObserver(forName: UIApplication.didReceiveMemoryWarningNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { EarthAhead.shared.letGo() }
        }
    }

    /// For the page that opens; read now if nobody did before. Only once: the next page gets its own.
    func given() async -> EarthBrush? {
        prepare()
        let made = making
        making = nil
        return await made?.value
    }

    func letGo() {
        making?.cancel()
        making = nil
    }

    @concurrent
    nonisolated private static func made() async -> EarthBrush? { try? EarthBrush.make().get() }
}
