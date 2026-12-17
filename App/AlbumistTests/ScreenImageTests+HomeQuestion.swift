import Foundation
import SwiftUI
import Testing
import UIKit
import AlbumistCore
import AlbumistTestSupport
@testable import Albumist

/// „Bist du öfter in …?“, the question about a place after the home (A154), in the suite "Screen images" (serialized: one
/// window drawn at a time), in a file of its own for the length of `ScreenImageTests.swift`. On Fuchs' iPhone its right
/// answer read „Nein, das sind Reis…“ (17.12.2026): no screen test drew the card (the UI test of the home question only
/// says whether a place question followed), so no check saw the cut. That its answers stand under each other:
/// `HomeQuestionSourceTests` (Linux).
extension ScreenImageTests {
    /// The card as the start page shows it, drawn in every variant of the run for the pictures of the PR
    /// (`PREVIEW_JPEG screen-home-place-…`) and checked on the whole page as every screen: no word cut, no answer
    /// narrower than its words. A long town's name without a word the English pass counts as German (the first proof
    /// failed on „Neustadt an der Weinstraße“: „der“, run 50138812498; the answers themselves passed).
    @Test(arguments: ScreenVariant.forThisRun)
    func thePlaceQuestionKeepsItsAnswersWhole(_ variant: ScreenVariant) async throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC") ?? .current
        let first = calendar.date(from: DateComponents(year: 2023, month: 3, day: 4)) ?? .now
        let last = calendar.date(from: DateComponents(year: 2026, month: 1, day: 10)) ?? .now
        let candidate = RecurringPlaceCandidate(id: AlbumistID("screen-home-place"), center: GeoCoordinate(latitude: 48.37, longitude: 10.9),
                                                stayCount: 8, firstVisit: first, lastVisit: last, tripIDs: [])
        HomeQuestionStore.shared.named(candidate.id, "Castelnuovo Berardenga")
        let model = ScreenFixture.model()
        let expected = ["homeQuestion.oftenHere.no"]
        func page() -> some View {
            ScreenTabs(selected: 0) {
                ScrollView {
                    HomeQuestionCard(step: .place(candidate))
                        .padding(.horizontal, Theme.Spacing.l)
                        .padding(.vertical, Theme.Spacing.m)
                }
                .background(Theme.background)
            }
        }
        let shown = try await ScreenRendering.render(page(), variant, model: model, expecting: expected)
        ScreenRendering.emit("screen-home-place-\(variant.name)", shown)
        shown.close()

        let whole = try await ScreenRendering.render(page(), variant, height: Self.pageHeight, model: model, expecting: expected)
        defer { whole.close() }
        let elements = whole.elements()
        #expect(ScreenTree.shows(elements, expected), "home-place \(variant.name): the card did not draw")
        let findings = ScreenChecks.findings(in: elements, screen: whole.bounds, english: variant.english,
                                             shelves: whole.shelves(), bars: whole.bars(), fonts: ScreenRendering.lineFonts(variant),
                                             pinnedFonts: ScreenRendering.lineFonts(variant, upTo: .accessibilityMedium))
        for finding in findings {
            print("SCREEN_FAIL home-place \(variant.name) | \(finding)")
            Issue.record("home-place \(variant.name): \(finding)")
        }
        if findings.isEmpty { print("SCREEN_OK home-place \(variant.name)") }
    }
}
