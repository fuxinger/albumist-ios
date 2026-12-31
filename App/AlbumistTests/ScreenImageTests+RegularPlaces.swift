#if ALBUMIST_OWNER
import Foundation
import SwiftUI
import Testing
import AlbumistCore
import AlbumistEngine
import AlbumistTestSupport
@testable import Albumist

/// A place Albumist found by itself (`RegularPlace`, A274): its row in „Dein Zuhause“ with the way back, and the card on the start page that names
/// it. In the suite "Screen images" (serialized: one window drawn at a time).
extension ScreenImageTests {
    /// Two places, one the user still goes to and one that is over, on the whole page: no word cut, no button narrower than its words.
    @Test(arguments: ScreenVariant.forThisRun)
    func aPlaceFoundByItselfIsShownWithItsWayBack(_ variant: ScreenVariant) async throws {
        let model = ScreenFixture.model(), places = Self.regularPlaces
        var report = RecurringPlaceReport()
        report.regular = places
        model.setRecurringPlacesForTesting(report)
        for (place, name) in zip(places, ["Mönchengladbach Rheindahlen", "Bremerhaven"]) { HomeQuestionStore.shared.named(place.id, name) }

        try await check("home-regular", variant, model, expecting: ["home.regularPlace.trips"]) {
            NavigationStack { HomeSettingsView() }
        }
        var notice = HomeChangeNotice(before: ProposalSnapshot(generatedAt: .now, scope: .all, proposals: model.proposals, matches: [:]),
                                      after: ProposalSnapshot(generatedAt: .now, scope: .all, proposals: [], matches: [:]), held: [], date: .now)
        notice.foundPlaces = places.map(\.id)
        try await check("home-regular-card", variant, model, expecting: ["overview.homeChange.show", "overview.homeChange.ok"]) {
            ScreenTabs(selected: 0) {
                ScrollView { HomeChangeCard(notice: notice).padding(Theme.Spacing.l) }
                    .background(Theme.background)
            }
        }
    }

    private static var regularPlaces: [RegularPlace] {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC") ?? .current
        func day(_ year: Int, _ month: Int) -> Date { calendar.date(from: DateComponents(year: year, month: month, day: 4)) ?? .now }
        return [
            RegularPlace(id: AlbumistID("screen-regular-open"), center: GeoCoordinate(latitude: 51.15, longitude: 6.37),
                         times: [DateInterval(start: day(2024, 9), end: .distantFuture)]),
            RegularPlace(id: AlbumistID("screen-regular-over"), center: GeoCoordinate(latitude: 53.55, longitude: 9.99),
                         times: [DateInterval(start: day(2021, 2), end: day(2022, 11))]),
        ]
    }

    /// The whole page, for the pictures of the PR and checked as every screen.
    private func check(_ name: String, _ variant: ScreenVariant, _ model: AppModel, expecting expected: [String],
                       @ViewBuilder _ page: () -> some View) async throws {
        let whole = try await ScreenRendering.render(page(), variant, height: Self.pageHeight, model: model, expecting: expected)
        defer { whole.close() }
        ScreenRendering.emit("screen-\(name)-\(variant.name)", whole)
        let elements = whole.elements()
        #expect(ScreenTree.shows(elements, expected), "\(name) \(variant.name): not drawn")
        let findings = ScreenChecks.findings(in: elements, screen: whole.bounds, english: variant.english,
                                             shelves: whole.shelves(), bars: whole.bars(), fonts: ScreenRendering.lineFonts(variant),
                                             pinnedFonts: ScreenRendering.lineFonts(variant, upTo: .accessibilityMedium))
        for finding in findings {
            print("SCREEN_FAIL \(name) \(variant.name) | \(finding)")
            Issue.record("\(name) \(variant.name): \(finding)")
        }
        if findings.isEmpty { print("SCREEN_OK \(name) \(variant.name)") }
    }
}
#endif
