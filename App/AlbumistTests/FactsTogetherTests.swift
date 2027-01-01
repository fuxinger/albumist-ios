import AlbumistCore
import AlbumistEngine
import Observation
import Testing
@testable import Albumist

/// New facts and what is made from them come in one step for whoever draws at the very change (Z869: the app ended in UI run 53079817253, when a
/// photo was taken out of a suggestion and its page was drawn while `factsVersion` was counted up).
@MainActor
struct FactsTogetherTests {
    private final class Seen: @unchecked Sendable { var photos: [String: Int] = [:] }

    @Test func whoDrawsAtTheChangeFindsThemWhole() {
        let model = ScreenFixture.model(), all = model.facts, fewer = Array(all.dropLast(3)), gone = all.suffix(3).map(\.id)
        #expect(fewer.count > 3)
        let seen = Seen()
        withObservationTracking { _ = model.factsVersion } onChange: {
            MainActor.assumeIsolated {
                // Before, reading it here ended the test host.
                let known = model.factsByID
                seen.photos["version"] = known.facts.count
                seen.photos["gone"] = gone.filter { known[$0] != nil }.count
                seen.photos["dates"] = model.creationDates.count
            }
        }
        withObservationTracking { _ = model.facts } onChange: {
            MainActor.assumeIsolated { seen.photos["facts"] = model.factsByID.facts.count }
        }
        model.setFactsForTesting(fewer)
        // Told before the facts change: still the old ones, whole. Told of their new number: the new ones, whole.
        #expect(seen.photos["facts"] == all.count && seen.photos["version"] == fewer.count && seen.photos["gone"] == 0, "\(seen.photos)")
        #expect((seen.photos["dates"] ?? 0) <= fewer.count)
        #expect(model.factsByID.facts.count == fewer.count)
    }
}
