import Foundation
import SwiftUI
import Testing
import UIKit
import AlbumistCore
import AlbumistEngine
import AlbumistTestSupport
@testable import Albumist

/// The screens of the reminders of trips (A158, draft 2, Fuchs 23.12.2026: „Ja, so bauen“, E30-126), in the suite "Screen images"
/// (serialized: one window drawn at a time), for the pictures of the PR (`PREVIEW_JPEG screen-reminders-…`) and checked as every screen.
extension ScreenImageTests {
    /// The question on the start page, and what the card says after "Ja, erinnern", with and without iOS's permission.
    @Test(arguments: ScreenVariant.forThisRun)
    func theQuestionAboutRemindersIsWhole(_ variant: ScreenVariant) async throws {
        // Without its full stop: what ends in one is read as the beginning of an identifier (`ScreenTree.shows`).
        let promise = String(String(localized: "Albumist erinnert dich an deine Reisen.").dropLast())
        for (name, card, expected) in [("question", AppModel.ReminderCard.question, ["reminders.yes", "reminders.no"]),
                                       ("promised", .answered(.promised), [promise]),
                                       ("denied", .answered(.denied), ["reminders.openSettings"])] {
            try await drawReminders("screen-reminders-\(name)", variant, expected, ScreenFixture.model()) {
                ScrollView {
                    TripReminderCard(card: card)
                        .padding(.horizontal, Theme.Spacing.l)
                        .padding(.vertical, Theme.Spacing.m)
                }
                .background(Theme.background)
            }
        }
    }

    /// The day itself: the start page's big photo says it, and so does the trip's page over the name.
    @Test(arguments: ScreenVariant.forThisRun)
    func theDayOfATripIsWhole(_ variant: ScreenVariant) async throws {
        let model = try Self.modelOnTheDay(), trip = try #require(model.proposals.first)
        #expect(model.startAnniversaries(on: .now) == [trip.id: 1])
        Self.keepStagePhoto(try #require(model.proposalCoverIDs(for: trip).first), width: variant.width)
        try await drawReminders("screen-reminders-start", variant, [TripReminderWords.title(years: 1)], model) { OverviewView() }
        try await drawReminders("screen-reminders-trip", variant, ["proposal.anniversary"], model) { ProposalDetailView(proposal: trip) }
        // The settings are one of the main screens, checked at every run; here only their picture down to the switch, for a pull request.
        guard FilmProofGate.isOn else { return }
        let settings = try await ScreenRendering.render(NavigationRoot { SettingsView() }, variant, height: variant.largest ? 6_000 : 2_600, model: model,
                                                        expecting: ["settings.tripReminders"])
        ScreenRendering.emit("screen-reminders-settings-\(variant.name)", settings)
        settings.close()
    }

    /// The fixture's trip to Rome, begun a year ago today.
    private static func modelOnTheDay() throws -> AppModel {
        let model = ScreenFixture.model(), rome = try #require(model.proposals.first)
        let began = try #require(model.factsByID.tripDays[rome.id]).lowerBound
        let yearAgo = try #require(Calendar(identifier: .gregorian).date(byAdding: .year, value: -1, to: .now))
        let later = TimeInterval(LocalTime.day(LocalTime.wallClock(yearAgo, in: .current)) - began) * 86_400
        model.setFactsForTesting(model.facts.map { photo in
            var moved = photo
            if photo.tripID == rome.id { moved.asset.creationDate = photo.asset.creationDate?.addingTimeInterval(later) }
            return moved
        })
        let trips = model.proposals.map { proposal in
            var moved = proposal
            if proposal.id == rome.id {
                moved.title = ScreenFixture.trips[0].city
                moved.dateRange = proposal.dateRange.map { DateInterval(start: $0.start.addingTimeInterval(later), duration: $0.duration) }
            }
            return moved
        }
        model.snapshot = ProposalSnapshot(generatedAt: .now, scope: .all, proposals: trips, matches: [:])
        return model
    }

    private func drawReminders(_ name: String, _ variant: ScreenVariant, _ expected: [String], _ model: AppModel,
                               @ViewBuilder _ content: () -> some View) async throws {
        let page = ScreenTabs(selected: 0) { content() }
        let picture = try await ScreenRendering.render(page, variant, model: model, expecting: expected)
        ScreenRendering.emit("\(name)-\(variant.name)", picture)
        picture.close()

        let shown = try await ScreenRendering.render(page, variant, height: Self.pageHeight, model: model, expecting: expected)
        defer { shown.close() }
        let elements = shown.elements()
        #expect(ScreenTree.shows(elements, expected), "\(name) \(variant.name): the card did not draw")
        let findings = ScreenChecks.findings(in: elements, screen: shown.bounds, english: variant.english,
                                             shelves: shown.shelves(), bars: shown.bars(), fonts: ScreenRendering.lineFonts(variant),
                                             pinnedFonts: ScreenRendering.lineFonts(variant, upTo: .accessibilityMedium))
        for finding in findings {
            print("SCREEN_FAIL \(name) \(variant.name) | \(finding)")
            Issue.record("\(name) \(variant.name): \(finding)")
        }
        if findings.isEmpty { print("SCREEN_OK \(name) \(variant.name)") }
    }
}
