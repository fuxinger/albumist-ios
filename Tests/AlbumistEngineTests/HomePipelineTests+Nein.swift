import Testing
@testable import AlbumistEngine
import AlbumistCore
import AlbumistTestSupport

extension HomePipelineTests {
    /// Munich every second day for a year, then three days every 30 days in Munich and in Hamburg, with more photos in Hamburg, two years long.
    static func munichAndHamburgAlike(_ lib: inout LibraryBuilder) {
        lib.daily(from: "2023-01-01", to: "2023-12-31", at: Fixture.Places.munichHome, perDay: 3, everyNthDay: 2, hour: 18)
        for (first, town, perDay) in [("2024-01-05", Fixture.Places.munichHome, 3), ("2024-01-20", hamburg, 8)] {
            for day in stride(from: 0, through: 700, by: 30) {
                let from = RecurringHolidayReferenceTests.day(first, plus: day)
                guard from <= "2025-12-20" else { break }
                lib.daily(from: from, to: RecurringHolidayReferenceTests.day(from, plus: 2), at: town, perDay: perDay, hour: 9)
            }
        }
    }

    /// „Nein, das sind Reisen“ to Hamburg: half the visits counted as time at home and were no trips. They come at once, not only with the
    /// next analysis (Z829). To a place whose visits all were trips it makes nothing again.
    @Test func aNeinBringsTheMissingTripsAtOnce() async throws {
        let s = try setup { Self.munichAndHamburgAlike(&$0) }
        _ = try await s.pipeline.run()
        // A town of so many visits has one album; its trips stand in the list „Reisen“.
        func trips() async throws -> Int { try #require(try await s.store.value([Trip].self, forKey: "analysis.trips")).count }
        let before = try await trips()
        let nothing = RecurringPlaceAnswers().answering(false, at: Fixture.Places.rome, name: "Rom", date: now)
        try await s.pipeline.setRecurringPlaceAnswers(nothing)
        #expect(try await s.pipeline.pendingHomeChange() == nil)
        try await s.pipeline.setRecurringPlaceAnswers(nothing.answering(false, at: Self.hamburg, name: "Hamburg", date: now))
        #expect(try await s.pipeline.pendingHomeChange() != nil)
        try #require(try await s.pipeline.resuggest() != nil)
        let after = try await trips()
        #expect(after > before)
        #expect(try await s.pipeline.pendingHomeChange() == nil)
        // The next analysis finds the same, and the same answer again changes nothing.
        _ = try await s.pipeline.run()
        #expect(try await trips() == after)
        try await s.pipeline.setRecurringPlaceAnswers(s.pipeline.recurringPlaceAnswers())
        #expect(try await s.pipeline.pendingHomeChange() == nil)
    }
}
