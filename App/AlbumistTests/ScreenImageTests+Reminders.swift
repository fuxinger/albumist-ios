import Foundation
import SwiftUI
import Testing
import UIKit
import AlbumistCore
import AlbumistTestSupport
@testable import Albumist

/// The screens of the reminders of trips (A158, draft 2, Fuchs 23.12.2026: „Ja, so bauen“, E30-126), in the suite "Screen images"
/// (serialized: one window drawn at a time), for the pictures of the PR (`PREVIEW_JPEG screen-reminders-…`) and checked as every screen.
extension ScreenImageTests {
    /// The question on the start page, and what the card says after "Ja, erinnern", with and without iOS's permission.
    @Test(arguments: ScreenVariant.forThisRun)
    func theQuestionAboutRemindersIsWhole(_ variant: ScreenVariant) async throws {
        for (name, card, expected) in [("question", AppModel.ReminderCard.question, ["reminders.yes", "reminders.no"]),
                                       ("promised", .answered(.promised), ["reminders.card"]),
                                       ("denied", .answered(.denied), ["reminders.openSettings"])] {
            try await drawReminders("screen-reminders-\(name)", variant, expected) {
                TripReminderCard(card: card)
                    .padding(.horizontal, Theme.Spacing.l)
                    .padding(.vertical, Theme.Spacing.m)
            }
        }
    }

    private func drawReminders(_ name: String, _ variant: ScreenVariant, _ expected: [String], @ViewBuilder _ card: () -> some View) async throws {
        let page = ScreenTabs(selected: 0) { ScrollView { card() }.background(Theme.background) }
        let model = ScreenFixture.model()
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
