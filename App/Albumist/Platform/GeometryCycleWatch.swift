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
///
/// The transforms too (`noteTransform`): in many app processes SwiftUI logged the cycle while no
/// action showed A, B, A or a repeat (UI run 46179044148), so it may see the swing in the transform
/// already (back and forth within a frame) and then not call the action. Each transform passes its
/// value through `noteTransform` unchanged, with the site and instance of its action; a change back
/// after one other change is logged as GEOMETRY_TRANSFORM_CYCLE at the same counts. The same value
/// again is normal there (a transform runs at each layout) and not logged. Transforms run off the
/// main actor, so this part is nonisolated and its state is behind a lock (`GeometryTransformCycles`);
/// an instance is a `Sendable` copy taken in the body (a `@State` token, an id), never the view's
/// own property, which is the main actor's.
@MainActor
enum GeometryCycleWatch {
    private struct SiteKey: Hashable {
        let site: String
        let instance: AnyHashable
    }

    private static var sequences: [SiteKey: GeometryCycleCounter] = [:]
    private static var cycles: [String: Int] = [:]
    private static var repeats: [String: Int] = [:]
    nonisolated private static let transforms = GeometryTransformCycles()
    nonisolated private static let logger = Logger(subsystem: "app.albumist.ios", category: "geometry")

    static func note(_ site: StaticString, _ value: some Equatable) {
        note(site, of: 0, value)
    }

    static func note(_ site: StaticString, of instance: some Hashable, _ value: some Equatable) {
        guard UITestSupport.isRunning else { return }
        let name = "\(site)"
        let key = SiteKey(site: name, instance: AnyHashable(instance))
        var counter = sequences[key] ?? GeometryCycleCounter()
        let repeatsBefore = counter.repeats
        let cycled = counter.note(String(describing: value))
        sequences[key] = counter
        if counter.repeats > repeatsBefore { noteRepeat(name, value: counter.last ?? "") }
        guard cycled else { return }
        let count = (cycles[name] ?? 0) + 1
        cycles[name] = count
        guard GeometryCycleCounter.isReported(count) else { return }
        let last = counter.last ?? ""
        let before = counter.beforeLast ?? ""
        logger.fault("GEOMETRY_CYCLE \(name, privacy: .public) \(count) cycles, last values \(before, privacy: .public) / \(last, privacy: .public)")
    }

    /// A transform's value, returned unchanged; in UI runs noted first (`GeometryTransformCycles`).
    nonisolated static func noteTransform<Value: Equatable>(_ site: StaticString, _ value: Value) -> Value {
        noteTransform(site, of: 0, value)
    }

    /// As `noteTransform(_:_:)`, counted apart per `instance` (the one its action passes).
    nonisolated static func noteTransform<Value: Equatable>(_ site: StaticString, of instance: some Hashable & Sendable,
                                                            _ value: Value) -> Value {
        guard UITestSupport.isRunning else { return value }
        let name = "\(site)"
        guard let report = transforms.note(name, of: instance, String(describing: value)) else { return value }
        let (count, before, last) = (report.cycles, report.beforeLast, report.last)
        logger.fault("GEOMETRY_TRANSFORM_CYCLE \(name, privacy: .public) \(count) cycles, last values \(before, privacy: .public) / \(last, privacy: .public)")
        return value
    }

    /// The action came again with the value it had (`GeometryCycleCounter.repeats`): logged at the
    /// same few counts per site, as GEOMETRY_REPEAT.
    private static func noteRepeat(_ name: String, value: String) {
        let count = (repeats[name] ?? 0) + 1
        repeats[name] = count
        guard GeometryCycleCounter.isReported(count) else { return }
        logger.fault("GEOMETRY_REPEAT \(name, privacy: .public) \(count) times, value \(value, privacy: .public)")
    }
}
