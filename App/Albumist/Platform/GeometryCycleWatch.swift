import AlbumistCore
import os

/// Which geometry action cycles (finding Z7, UI runs only). SwiftUI logs "Geometry action is
/// cycling between duplicate values" and "<OnScrollGeometryChange Modifier> tried to update
/// multiple times per frame" without the site, so every `onGeometryChange` and
/// `onScrollGeometryChange` action of the app calls `note` first with its site ("File.purpose")
/// and new value. A value back after one other value (A, B, A; `GeometryCycleCounter`) is counted
/// per site and logged as a fault at 1, 10, 100 and 1000 cycles: `ui_tests.py` reads the app's
/// faults from the log stream and prints them as UI_RUNTIME_WARNING. Outside UI runs a check of
/// one flag.
///
/// A site drawn many times at once (a cover, a grid cell) passes its `instance`, so the values of
/// two covers of different sizes do not count as a swing; the count stays the site's. A site
/// without one can count such a false cycle; the logged values tell.
@MainActor
enum GeometryCycleWatch {
    private struct SiteKey: Hashable {
        let site: String
        let instance: AnyHashable
    }

    private static var sequences: [SiteKey: GeometryCycleCounter] = [:]
    private static var cycles: [String: Int] = [:]
    private static let logger = Logger(subsystem: "app.albumist.ios", category: "geometry")

    static func note(_ site: StaticString, _ value: some Equatable) {
        note(site, of: 0, value)
    }

    static func note(_ site: StaticString, of instance: some Hashable, _ value: some Equatable) {
        guard UITestSupport.isRunning else { return }
        let name = "\(site)"
        let key = SiteKey(site: name, instance: AnyHashable(instance))
        var counter = sequences[key] ?? GeometryCycleCounter()
        let cycled = counter.note(String(describing: value))
        sequences[key] = counter
        guard cycled else { return }
        let count = (cycles[name] ?? 0) + 1
        cycles[name] = count
        guard GeometryCycleCounter.isReported(count) else { return }
        let last = counter.last ?? ""
        let before = counter.beforeLast ?? ""
        logger.fault("GEOMETRY_CYCLE \(name, privacy: .public) \(count) cycles, last values \(before, privacy: .public) / \(last, privacy: .public)")
    }
}
