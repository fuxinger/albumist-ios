import Foundation
import Testing
@testable import AlbumistCore
import AlbumistTestSupport

/// Fuchs' iPhone, 2.12.2026 (I-12): the search tile "Videos" said "2.425 Fotos". The count word
/// fits what is counted: a tile, a chip, a completion and a term of nothing but videos say
/// "Videos" (`SearchSuggestion.videos`, `SearchToken.videos`); photos and videos together stay
/// "Fotos", the app's word for both, as everywhere else. Test gap: the tests checked the tile's
/// text only as written in the source ("Fotos" for every tile).
@Suite("The search's count word fits what it counts (I-12)")
struct SearchCountWordTests {
    typealias Library = SearchStartingPointsTests.Library

    /// Photos and videos at home, videos without a place, a trip of nothing but videos and an
    /// album of nothing but videos.
    static let library: Library = {
        var library = Library()
        for d in 1...9 { library.add("2026-03-0\(d) 12:00", SearchStartingPointsTests.munich) }
        for d in 1...5 { library.add("2026-04-0\(d) 18:00", SearchStartingPointsTests.munich, kind: .video) }
        for d in 1...4 { library.add("2026-05-0\(d) 18:00", kind: .video) }
        for d in 1...3 { library.add("2026-06-0\(d) 18:00", SearchStartingPointsTests.rome, kind: .video) }
        return library
    }()

    @Test func theVideosTileSaysVideos() throws {
        let starts = Self.library.starts(limit: 8)
        let videos = try #require(starts.first { $0.suggestion.label == "Videos" })
        #expect(videos.suggestion.count == 12)
        #expect(videos.suggestion.videos)
        let munich = try #require(starts.first { $0.suggestion.label == "München" })
        #expect(munich.suggestion.count == 14)
        #expect(!munich.suggestion.videos, "photos and videos together are \"Fotos\", as everywhere in the app")
        let year = try #require(starts.first { $0.suggestion.label == "2026" })
        #expect(!year.suggestion.videos)
    }

    @Test func inEnglishToo() throws {
        let starts = Self.library.starts(english: true, limit: 8)
        let videos = try #require(starts.first { $0.suggestion.label == "Videos" })
        #expect(videos.suggestion.videos)
        #expect(starts.filter(\.suggestion.videos).map(\.suggestion.label).allSatisfy { ["Videos", "Rom"].contains($0) })
    }

    @Test func completionsAndChipsSayVideosForNothingButVideos() throws {
        let index = Self.library.index
        let typed = try #require(index.suggestions(for: "Vid").first { $0.label == "Videos" })
        #expect(typed.videos)
        #expect(typed.count == 12)
        // A town where only videos were taken.
        let rome = try #require(index.suggestions(for: "Ro").first { $0.label == "Rom" })
        #expect(rome.videos)
        let munich = try #require(index.suggestions(for: "Mün").first { $0.label == "München" })
        #expect(!munich.videos)
        // The chips of the empty field before any tile ("Bayern" holds photos and videos).
        let featured = index.featuredSuggestions()
        #expect(featured.first { $0.label == "Videos" }?.videos == true)
        #expect(featured.first { $0.label == "Bayern" }?.videos == false)
        #expect(featured.first { $0.kind == .year }?.videos == false)
    }

    @Test func aTermsCountSaysVideosForNothingButVideos() throws {
        let index = Self.library.index
        let now = SearchStartingPointsTests.now
        #expect(index.search("Videos", now: now).tokens.first?.videos == true)
        #expect(index.search("München", now: now).tokens.first?.videos == false)
        // "ohne Videos" counts the photos.
        let without = try #require(index.search("ohne Videos", now: now).tokens.first)
        #expect(without.negated)
        #expect(without.count == 9)
        #expect(!without.videos)
        // Nothing found is no "0 Videos".
        #expect(index.search("Videos 2019", now: now).tokens.allSatisfy { !$0.videos || $0.count ?? 0 > 0 })
    }

    @Test func anAlbumOfNothingButVideosSaysVideos() throws {
        var library = Self.library
        let clips = CollectionID("album-clips")
        for i in library.facts.indices where library.facts[i].asset.kind == .video { library.facts[i].albumIDs.insert(clips) }
        let first = library.facts.indices.first { library.facts[$0].asset.kind == .image }!
        let mixed = CollectionID("album-mixed")
        library.facts[first].albumIDs.insert(mixed)
        library.facts[library.facts.count - 1].albumIDs.insert(mixed)
        let inventory = CollectionInventory([CollectionSnapshot(id: clips, title: "Clips"), CollectionSnapshot(id: mixed, title: "Gemischt")])
        let index = SearchIndex(facts: library.facts, inventory: inventory, calendar: Fixture.calendar)
        #expect(index.suggestions(for: "Cli").first { $0.label == "Clips" }?.videos == true)
        #expect(index.suggestions(for: "Gem").first { $0.label == "Gemischt" }?.videos == false)
    }

    /// The tile, the chips, the completions and the terms' chips all take the word from one place,
    /// read from the app's source (Linux does not build the app).
    @Test func theViewsTakeTheWordFromOnePlace() throws {
        let search = try SearchStartingPointsSourceTests.code(SearchStartingPointsSourceTests.search)
        let squeezed = SearchStartingPointsSourceTests.squeezed(search)
        #expect(squeezed.contains("staticfunccount(_count:Int,videos:Bool)->Text{videos?Text(\"\\(count)\\(count.formatted())Videos\")"
                                  + ":Text(\"\\(count)\\(count.formatted())Fotos\")}"))
        #expect(!squeezed.contains("formatted())Fotos\"))"), "no count of the search says \"Fotos\" on its own")
        #expect(squeezed.contains(".accessibilityValue(Self.count(suggestion.count,videos:suggestion.videos))"))
        #expect(squeezed.contains(".accessibilityValue(token.count.map{SearchView.count($0,videos:token.videos)}??Text(verbatim:\"\"))"))
        let tiles = SearchStartingPointsSourceTests.squeezed(try SearchStartingPointsSourceTests.code(SearchStartingPointsSourceTests.tiles))
        #expect(tiles.contains("SearchView.count(suggestion.count,videos:suggestion.videos).font(.footnote)"))
        #expect(tiles.contains(".accessibilityValue(SearchView.count(suggestion.count,videos:suggestion.videos))"))
        #expect(!tiles.contains("Fotos\")"))
    }
}
