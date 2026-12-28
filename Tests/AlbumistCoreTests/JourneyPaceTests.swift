import Foundation
import Testing
@testable import AlbumistCore

/// The journey's line in the diagnostic report (A195): Fuchs asked on 24.12.2026 whether it runs with 60 pictures a second, and only his
/// iPhone can say.
@Suite("Journey: how evenly it was drawn")
struct JourneyPaceTests {
    @Test func sixtyASecond() {
        var pace = JourneyPace()
        for _ in 0..<600 { pace.count(1 / 60, flying: true) }
        #expect(pace.line == "60 pictures a second, 0 of 600 late, 0 stops, longest 17 ms, 0 photos in their own light, memory at most not measured")
    }

    /// A late picture, a stop the eye sees and one of more than a second: each is in the numbers.
    @Test func lateOnesAndStops() {
        var pace = JourneyPace()
        for _ in 0..<57 { pace.count(1 / 60, flying: true) }
        for passed in [0.05, 0.2, 1.4] { pace.count(passed, flying: true) }
        #expect(pace.pictures == 60 && pace.late == 3 && pace.stalls == 2 && pace.longest == 1.4)
        #expect(pace.line.hasPrefix("23 pictures a second, 3 of 60 late, 2 stops, longest 1400 ms, "))
    }

    /// While the library is read the lights circle: their pictures are no part of the flight.
    @Test func onlyTheFlightCounts() {
        var pace = JourneyPace()
        pace.count(0.5, flying: false)
        for nonsense in [0, -1, Double.nan, .infinity] { pace.count(nonsense, flying: true) }
        #expect(pace == JourneyPace())
        #expect(pace.line.hasPrefix("0 pictures a second, 0 of 0 late, 0 stops, longest 0 ms, "))
    }

    /// A year seen twice is one photo; the memory is the most there was.
    @Test func photosInTheirOwnLightAndMemory() {
        var pace = JourneyPace()
        for stop in [0, 1, 1, 0, 4] { pace.shone(stop) }
        for megabytes in [420, 512, nil, 380] { pace.holds(megabytes: megabytes) }
        #expect(pace.line.hasSuffix(", 3 photos in their own light, memory at most 512 MB"))
    }
}
