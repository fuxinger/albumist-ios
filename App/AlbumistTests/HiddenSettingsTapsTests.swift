import Testing
@testable import Albumist

/// Five taps in a row open the hidden sections of Fuchs' own builds; a pause of more than a second starts the count again.
///
/// Z233: on Fuchs' iPhone (build 72) holding the row „Version“ alone did not open the section (`HiddenSettingsHold`). The UI
/// test `ShowAndHandwritingUITests.test5_TheVersionRowOpensTheHiddenSettings` taps and holds the real row, this one the pauses.
@MainActor
@Suite("Film switch: taps in a row")
struct HiddenSettingsTapsTests {
    static let start = ContinuousClock.Instant.now

    /// The count after each tap, tapped at these milliseconds after the start.
    static func counts(_ milliseconds: [Int]) -> [Int] {
        var row = TapsInARow()
        return milliseconds.map { row.tap(at: start.advanced(by: .milliseconds($0)), within: HiddenSettingsHold.tapPause) }
    }

    @Test func fiveQuickTapsCountToFive() {
        #expect(Self.counts([0, 250, 500, 750, 1000]) == [1, 2, 3, 4, 5])
        #expect(HiddenSettingsHold.taps == 5)
    }

    /// A pause longer than a second starts again at one, so taps spread over minutes never open it.
    @Test func aLongerPauseStartsAgain() {
        #expect(Self.counts([0, 300, 1400, 1700, 2000, 2300, 2600]) == [1, 2, 1, 2, 3, 4, 5])
        #expect(Self.counts([0, 1001, 2002, 3003, 4004]) == [1, 1, 1, 1, 1])
    }

    /// A pause of exactly a second still counts on.
    @Test func aPauseOfASecondCountsOn() {
        #expect(Self.counts([0, 1000, 2000]) == [1, 2, 3])
    }
}
