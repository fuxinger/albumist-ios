import Foundation
import Testing
import AlbumistCore
@testable import Albumist

/// The trips a reminder may be of and the choices about them, as the model has them (A158, E30-126; the rules are tested on Linux).
@MainActor
@Suite("The model's trips to remember", .serialized)
struct AppModelRemindersTests {
    /// 3 October 2025, a year after the fixture's trip to Rome began, at noon.
    private static func day(_ day: Int, _ year: Int = 2025) throws -> Date {
        try #require(Calendar(identifier: .gregorian).date(from: DateComponents(year: year, month: 10, day: day, hour: 12)))
    }

    private static func rome(_ model: AppModel) throws -> AlbumProposal {
        try #require(model.proposals.first { $0.title == ScreenFixture.trips[0].title })
    }

    @Test func theDayATripBeganIsOnTheStartPageAndOnItsPage() throws {
        let model = ScreenFixture.model(), trip = try Self.rome(model)
        #expect(model.startAnniversaries(on: try Self.day(3)) == [trip.id: 1])
        #expect(model.startAnniversaries(on: try Self.day(4)).isEmpty)
        #expect(model.reminderLine(for: trip, on: try Self.day(3)) == TripReminderWords.line(years: 1, isToday: true))
        #expect(model.reminderLine(for: trip, on: try Self.day(9)) == TripReminderWords.line(years: 1, isToday: false))
        #expect(model.reminderLine(for: trip, on: try Self.day(10)) == nil)
        #expect(model.reminderLine(for: trip, on: try Self.day(3, 2024)) == nil)
    }

    /// "Nicht an diese Reise erinnern" takes the trip from all of it, and its menu brings it back.
    @Test func aTripLeftOutIsNowhereAndComesBack() throws {
        let model = ScreenFixture.model(), trip = try Self.rome(model), today = try Self.day(3)
        #expect(model.reminderChoice(for: trip) == .mute)
        model.choose(.mute, for: trip)
        #expect(model.reminderChoice(for: trip) == .unmute && model.isLeftOut(trip.id))
        #expect(model.startAnniversaries(on: today).isEmpty && model.reminderLine(for: trip, on: today) == nil)
        model.choose(.unmute, for: trip)
        #expect(model.reminderChoice(for: trip) == .mute && model.startAnniversaries(on: today) == [trip.id: 1])
    }

    /// "Nicht jetzt" on the suggestion: no reminder of it either.
    @Test func aTripSetAsideIsNotBroughtUp() throws {
        let model = ScreenFixture.model(), trip = try Self.rome(model)
        model.decisions[trip.id] = .reject
        #expect(model.startAnniversaries(on: try Self.day(3)).isEmpty)
    }

    /// The tap finds the trip, also under a new id by its first day; one whose photos are gone is not found.
    @Test func aTapFindsTheTrip() throws {
        let model = ScreenFixture.model(), trip = try Self.rome(model)
        let first = try #require(model.factsByID.tripDays[trip.id]).lowerBound
        #expect(model.trip(of: TripReminderTarget(trip: trip.id, firstDay: first)) == trip.id)
        #expect(model.trip(of: TripReminderTarget(trip: AlbumistID("another-id"), firstDay: first)) == trip.id)
        #expect(model.trip(of: TripReminderTarget(trip: AlbumistID("another-id"), firstDay: first - 40)) == nil)
    }
}
