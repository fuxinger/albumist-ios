import Foundation
import Testing
import AlbumistTestSupport

/// U-01 in the App (decision Fuchs 29.11.2026): the model hands the open suggestions to
/// `SortedCountCard`, which then has no ring at "0 %" (until Entwurf A, E30-100, it said "N Vorschläge bereit" there). The
/// rule is tested in `NothingSortedYetCardTests`; the App does not build on Linux, so this reads its code.
@Suite("Overview before the first album (U-01)")
struct NothingSortedYetSourceTests {
    @Test func theCardGetsTheOpenSuggestions() throws {
        let start = AppSource.code(try AppSource.read("App/Albumist/Model/AppModel+Start.swift"))
        // The card's facts, in one place for the card and the analysis line below it (D-19).
        let make = try #require(AppSource.calls(of: "SortedCountCard.Input(", in: start).first)
        #expect(make.contains("openSuggestions: startOpenCount"), "\(make)")
        #expect(make.contains("recounted: recountNote != nil"), "\(make)")
        // The start page's count, from the same open suggestions and areas as its cards.
        let count = try #require(AppSource.body(of: "var startOpenCount: Int", in: start))
        #expect(count.contains("StartPage.openCount(proposals: proposals, open: startOpenIDs, areas: startAreas)"), "\(count)")
        let page = try #require(AppSource.body(of: "func startPage(_ page: StartPageState) -> StartPage", in: start))
        #expect(page.contains("open: startOpenIDs"), "\(page)")
        #expect(page.contains("areas: startAreas"), "\(page)")
    }

    /// The start page has no ring at all (E30-134, `StatusRowsSourceTests`); in the settings the row stays away while nothing
    /// the ring counts is sorted yet, neither "0 %" nor "N Vorschläge bereit" (`StatusRowsTests`).
    @Test func theSettingsHaveNoSuchRowMeanwhile() throws {
        let code = AppSource.code(try AppSource.read("App/Albumist/Views/LibraryStatusSection.swift"), keepStrings: true)
        let rows = try #require(AppSource.body(of: "private func countRow(", in: code))
        let row = try #require(rows.range(of: "case .nothingSortedYet:\n"))
        let next = try #require(rows.range(of: "case .", range: row.upperBound..<rows.endIndex))
        #expect(rows[row.upperBound..<next.lowerBound].trimmingCharacters(in: .whitespacesAndNewlines) == "EmptyView()")
        #expect(!code.contains("Vorschläge bereit"))
    }
}
