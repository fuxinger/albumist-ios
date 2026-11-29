/// The swings of the geometry transforms (finding Z7, UI runs only): SwiftUI logged "Geometry
/// action is cycling between duplicate values" in app processes where no action of
/// `GeometryCycleWatch` saw a value come back. SwiftUI may see the swing in the transform already
/// (its value goes back and forth within a frame) and then not call the action, so the app notes
/// each transform's value here too. A transform runs at each layout, off the main actor and on
/// several threads at once: the state is behind a lock, and the same value again is no change
/// and not noted (in an action it is a repeat, `GeometryCycleCounter.repeats`). Each change goes to
/// a `GeometryCycleCounter` of its site and instance (A, B, A is a cycle); a site's cycles over all
/// its instances are reported at the counts of `GeometryCycleCounter.isReported`. Pure, so tested on
/// Linux (`GeometryTransformCyclesTests`).
public final class GeometryTransformCycles: Sendable {
    /// A cycle count to log for a site, with the last two values.
    public struct Report: Sendable, Equatable {
        public let site: String
        public let cycles: Int
        public let beforeLast: String
        public let last: String
    }

    /// A site and one of its instances. `AnyHashable` is not `Sendable`; the instance it holds is
    /// one (`note` takes only a `Sendable` instance), so the key is.
    private struct Key: Hashable, @unchecked Sendable {
        let site: String
        let instance: AnyHashable
    }

    private struct State: Sendable {
        var sequences: [Key: GeometryCycleCounter] = [:]
        var cycles: [String: Int] = [:]
    }

    private let state = Locked(State())

    public init() {}

    /// Notes a transform's value (as printed) for `site` and `instance` (0 where the site has
    /// none); the report when it closes a cycle at a count to log, otherwise nil.
    public func note(_ site: String, of instance: some Hashable & Sendable, _ value: String) -> Report? {
        let key = Key(site: site, instance: AnyHashable(instance))
        return state.withLock { state -> Report? in
            var counter = state.sequences[key] ?? GeometryCycleCounter()
            guard counter.last != value else { return nil }
            let cycled = counter.note(value)
            state.sequences[key] = counter
            guard cycled else { return nil }
            let count = (state.cycles[site] ?? 0) + 1
            state.cycles[site] = count
            guard GeometryCycleCounter.isReported(count) else { return nil }
            return Report(site: site, cycles: count, beforeLast: counter.beforeLast ?? "", last: counter.last ?? "")
        }
    }

    /// The cycles noted for `site` so far, over all its instances.
    public func cycles(at site: String) -> Int {
        state.withLock { $0.cycles[site] ?? 0 }
    }
}
