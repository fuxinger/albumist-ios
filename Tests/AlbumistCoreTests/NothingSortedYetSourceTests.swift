import Foundation
import Testing
import AlbumistTestSupport

/// U-01 in the App (decision Fuchs 29.11.2026): the overview hands the open suggestions to
/// `SortedCountCard`, which then has no ring at "0 %" (until Entwurf A, E30-100, it said "N Vorschläge bereit" there). The
/// rule is tested in `NothingSortedYetCardTests`; the App does not build on Linux, so this reads its code.
@Suite("Overview before the first album (U-01)")
struct NothingSortedYetSourceTests {
    static let file = "App/Albumist/Views/OverviewView.swift"

    @Test func theCardGetsTheOpenSuggestions() throws {
        let code = AppSource.code(try AppSource.read(Self.file))
        // The card's facts, in one place for the card and the analysis line below it (D-19).
        let make = try #require(AppSource.calls(of: "SortedCountCard.Input(", in: code).first)
        #expect(make.contains("openSuggestions: model.startOpenCount"), "\(make)")
        #expect(make.contains("recounted: model.recountNote != nil"), "\(make)")
        // The start page's count, from the same open suggestions and areas as its cards.
        let start = AppSource.code(try AppSource.read("App/Albumist/Model/AppModel+Start.swift"))
        let count = try #require(AppSource.body(of: "var startOpenCount: Int", in: start))
        #expect(count.contains("StartPage.openCount(proposals: proposals, open: startOpenIDs, areas: startAreas)"), "\(count)")
        let page = try #require(AppSource.body(of: "func startPage(_ page: StartPageState) -> StartPage", in: start))
        #expect(page.contains("open: startOpenIDs"), "\(page)")
        #expect(page.contains("areas: startAreas"), "\(page)")
    }

    /// While nothing the ring counts is sorted yet the ring card has no such row, neither "0 %" nor "N Vorschläge bereit":
    /// the page itself shows what to do next, right under the trips ("Deine ersten Alben"; A159, point 1). No "Noch
    /// nichts sortiert" at the end of the page either while the analysis on top says what it does.
    @Test func theRingCardStaysAwayMeanwhile() throws {
        let code = AppSource.code(try AppSource.read(Self.file), keepStrings: true)
        let shows = try #require(AppSource.body(of: "private var statusShows: Bool", in: code))
        #expect(shows.contains("case .nothingSortedYet: false"), "\(shows)")
        #expect(shows.contains("case .counting, .notCountedYet: !analysisOnTop"), "\(shows)")
        #expect(shows.contains("default: true"), "\(shows)")
        #expect(code.contains("if statusShows { statusCard }"))
        // The ring card is there only with a row to show, so "Alben in Fotos" never stands alone (`StartSections`).
        let ring = try #require(AppSource.body(of: "private var ringShows: Bool", in: code))
        #expect(ring.contains("statusShows || (!analysisOnTop && analysisShows) || trialNoteShows(empty: nil)"), "\(ring)")
        #expect(code.contains("showsRing: ringShows, ring: {"))
        let card = try #require(code.range(of: "private var statusCard"))
        let row = try #require(code.range(of: "case .nothingSortedYet:\n", range: card.upperBound..<code.endIndex))
        let next = try #require(code.range(of: "case .", range: row.upperBound..<code.endIndex))
        #expect(code[row.upperBound..<next.lowerBound].trimmingCharacters(in: .whitespacesAndNewlines) == "EmptyView()")
    }
}
