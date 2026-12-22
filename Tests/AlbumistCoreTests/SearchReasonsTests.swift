import Foundation
import Testing
@testable import AlbumistCore
import AlbumistTestSupport

/// Fuchs' iPhone, 17.12.2026: "Mehr Infos wenn ich ein Foto nach einer Suche aufrufe". The photo view opened from the search
/// says why the photo was found (`SearchResult.reasons`) and in which album it is (`FoundPhotoNote`). Test gap: no test asked
/// what the photo view says after a search.
@Suite("Why a photo was found")
struct SearchReasonsTests {
    static let index = SearchCountWordTests.library.index

    static func labels(_ query: String) -> [String] {
        SearchEngine().run(index.parse(query), in: index).reasons.map(\.label)
    }

    /// Every understood term, in the order typed, and each of them true for every hit.
    @Test func everyHitMatchesEachReason() throws {
        let result = SearchEngine().run(Self.index.parse("Videos München 2026"), in: Self.index)
        #expect(result.ids.count == 5)
        #expect(result.reasons.map(\.label) == ["Videos", "München", "2026"])
        for reason in result.reasons {
            let alone = Set(SearchEngine().run(Self.index.parse(reason.label), in: Self.index).ids)
            #expect(alone.isSuperset(of: result.ids), "\(reason.label) is no reason for every hit")
        }
    }

    /// Not a term left out because nothing matched them all, not a word that was not understood, not what is excluded.
    @Test func onlyWhatThePhotoShows() {
        let relaxed = SearchEngine().run(Self.index.parse("Rom 2019"), in: Self.index)
        #expect(relaxed.isRelaxed && !relaxed.ids.isEmpty, "the library no longer has this case")
        #expect(relaxed.reasons.map(\.label) == ["Rom"])
        let unknown = SearchEngine().run(Self.index.parse("Rom xqzzy"), in: Self.index)
        #expect(unknown.tokens.contains { $0.kind == .ignored }, "the word was understood")
        #expect(unknown.reasons.map(\.label) == ["Rom"])
        let without = SearchEngine().run(Self.index.parse("München ohne Videos"), in: Self.index)
        #expect(without.tokens.contains(where: \.negated) && without.reasons.map(\.label) == ["München"], "\(without.tokens)")
        #expect(SearchResult().reasons.isEmpty)
    }

    /// The search hands them to the photo view with the photos, fixed as those are; the note goes with the bars, and other
    /// places that open a photo show none.
    @Test func thePhotoViewShowsThemAfterASearchOnly() throws {
        let search = AppSource.code(try AppSource.read("App/Albumist/Views/SearchView.swift"), keepStrings: true)
        #expect(search.contains("viewing = PhotoViewer.Start(id: id, ids: ids, reasons: result.reasons, source: key)"))
        #expect(search.contains("PhotoViewer(ids: start.ids, current: start.id, showsInfo: true, found: start.reasons)"))
        let pages = AppSource.code(try AppSource.read("App/Albumist/Views/PhotoViewer+Pages.swift"), keepStrings: true)
        let notes = try #require(AppSource.body(of: "private var notes: some View", in: pages))
        #expect(notes.contains("if chrome.isShown, let found {"), "\(notes)")
        #expect(notes.contains("FoundPhotoNote(reasons: found, albums: model.albumTitles(of: current))"), "\(notes)")
        var others: [String] = []
        for path in AppSource.swiftFiles(under: "App/Albumist") where !path.hasSuffix("SearchView.swift") {
            others += AppSource.calls(of: "PhotoViewer(", in: try AppSource.read(path)).filter { $0.contains("found:") }
        }
        #expect(others.isEmpty, "\(others)")
        // The details say the same albums (`AssetDetailView`).
        let details = AppSource.code(try AppSource.read("App/Albumist/Views/LibraryView.swift"))
        #expect(details.contains("model.albumTitles(of: facts.id)"))
    }
}
