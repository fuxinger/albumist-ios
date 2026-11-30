import Testing
import AlbumistCore

/// The rule behind `AppModel.remakeSuggestionsForSettings` (finding U-15 and its second check).
@Suite("Suggestions owed to a change of the settings")
struct OwedSuggestionsTests {
    enum Event { case saved(free: Bool), ended(free: Bool) }

    /// Each event's answer (true: make the suggestions now) and what is owed after it.
    static func play(_ events: [Event]) -> [(makeNow: Bool, owed: Bool)] {
        var owed = OwedSuggestions()
        return events.map { event in
            let now = switch event {
            case .saved(let free): owed.saved(free: free)
            case .ended(let free): owed.ended(free: free)
            }
            return (now, owed.owed)
        }
    }

    @Test func madeAtOnceWhenNothingHoldsThemBack() {
        let steps = Self.play([.saved(free: true), .ended(free: true)])
        #expect(steps.map(\.makeNow) == [true, false], "nothing owed: no second remake")
        #expect(steps.map(\.owed) == [false, false])
    }

    /// Saved while an analysis, a plan or a remake was busy: made once it ends, exactly once;
    /// a run that started at once keeps them owed until its own end.
    @Test func owedUntilWhatHeldThemBackEnds() {
        let steps = Self.play([.saved(free: false), .ended(free: false), .ended(free: true), .ended(free: true)])
        #expect(steps.map(\.makeNow) == [false, false, true, false])
        #expect(steps.map(\.owed) == [true, true, false, false])
    }

    /// Two switches in a row (round 2): the second, saved during the remake of the first, is
    /// owed and made when that remake ends; one saved while free clears what was owed.
    @Test func aSecondSwitchDuringARemakeIsMadeAfterIt() {
        let steps = Self.play([.saved(free: true), .saved(free: false), .ended(free: true), .saved(free: false), .saved(free: true)])
        #expect(steps.map(\.makeNow) == [true, false, true, false, true])
        #expect(steps.map(\.owed) == [false, true, false, true, false])
    }
}
