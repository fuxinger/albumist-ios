import Foundation

/// One lookup that ends in time (Z508). Apple's geocoder has no limit of its own and may stay silent for a long while in a bad
/// network, and it cannot be told to hurry: a Pause, a run or a change in "Dein Zuhause" that came meanwhile waited for it.
struct LookupInTime: Sendable {
    /// Silent for so long counts as offline: the next lookup would only be silent as well.
    static let limit: Duration = .seconds(20)
    /// How often `shouldStop` is asked meanwhile.
    static let look: Duration = .milliseconds(250)

    enum End: Sendable {
        case answered(Result<PlaceComponents?, any Error>)
        case stopped
        case silent
    }

    var limit = Self.limit

    /// Whichever comes first. A lookup nobody waits for any more is cancelled; Apple does not notice, and an answer that still comes is
    /// dropped: its cell is asked again later. By the real clock: what is waited for is the network.
    func ask(_ geocoder: any ReverseGeocoding, _ coordinate: GeoCoordinate, in language: TitleLanguage,
             shouldStop: (@Sendable () async -> Bool)?) async -> End {
        let (ends, first) = AsyncStream.makeStream(of: End.self, bufferingPolicy: .bufferingOldest(1))
        let lookup = Task {
            do {
                first.yield(.answered(.success(try await geocoder.reverseGeocode(coordinate, in: language))))
            } catch {
                first.yield(.answered(.failure(error)))
            }
        }
        let limit = limit
        let watch = Task {
            let start = ContinuousClock.now
            while ContinuousClock.now - start < limit {
                do { try await Task.sleep(for: Self.look) } catch { return }
                if let shouldStop, await shouldStop() { first.yield(.stopped); return }
            }
            first.yield(.silent)
        }
        defer {
            lookup.cancel()
            watch.cancel()
            first.finish()
        }
        // Without an end only when this task is cancelled itself.
        for await end in ends { return end }
        return .stopped
    }
}
