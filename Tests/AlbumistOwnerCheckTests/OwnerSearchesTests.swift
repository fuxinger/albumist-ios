import Foundation
import Testing
import AlbumistCore
@testable import AlbumistEngine
@testable import AlbumistOwnerCheck
import AlbumistTestSupport

/// The big self-test searches for every country, town, month and year (A228): a sound search has no fault, a photo the search does not
/// know is one, and nothing in the lines says what was searched for.
struct OwnerSearchesTests {
    private static func facts() async throws -> [AssetFacts] { try await OwnerChecksTests.sound.value.facts() }

    @Test func everyCountryTownMonthAndYearIsSearchedFor() async throws {
        let facts = try await Self.facts()
        let searches = OwnerSearches(facts, calendar: .albumistDefault).searches
        func count(_ kind: OwnerSearches.Kind) -> Int { searches.count { $0.kind == kind } }
        #expect(count(.country) == 3 && count(.town) == 3 && count(.month) == 12 && count(.year) == 1)
        #expect(zip(searches, searches.dropFirst()).allSatisfy { $0.photos.count >= $1.photos.count })
        let year = try #require(searches.first { $0.kind == .year })
        #expect(year.words == "2025" && year.photos.count == facts.count { $0.asset.creationDate != nil })
    }

    @Test func aSoundSearchHasNoFault() async throws {
        let facts = try await Self.facts()
        let checks = OwnerSearches(facts, calendar: .albumistDefault).checks(in: SearchIndex(facts: facts))
        #expect(checks.count == 8 && checks.allSatisfy { $0.count == 0 && $0.why == nil && $0.how == nil }, "\(checks)")
        #expect(checks.map(\.isFault) == [true, false, true, false, true, true, true, true])
        #expect(checks.map(\.tried).prefix(3) == ["3 of 3 searches", "3 of 3 searches", "3 of 3 searches"])
    }

    /// The index knows one photo fewer than the library, or one from elsewhere: the lines say how many, not where.
    @Test func aPhotoTheSearchLacksOrHasTooManyIsFound() async throws {
        let facts = try await Self.facts()
        let rome = try #require(facts.firstIndex { $0.gpsPlace?.locality == "Rom" })
        var fewer = facts
        fewer.remove(at: rome)
        let lacks = OwnerSearches(facts, calendar: .albumistDefault).checks(in: SearchIndex(facts: fewer))
        #expect(lacks.filter { $0.count == 1 }.map(\.code) == OwnerSearches.Kind.allCases.map { $0.rawValue + " lacks photos" }, "\(lacks)")
        #expect(lacks.first?.how == ["1 not found, of 16"], "\(lacks)")
        let more = OwnerSearches(fewer, calendar: .albumistDefault).checks(in: SearchIndex(facts: facts))
        #expect(more.filter { $0.count == 1 }.map(\.code) == OwnerSearches.Kind.allCases.map { $0.rawValue + " finds others" }, "\(more)")
        let words = (lacks + more).flatMap { ($0.how ?? []) + [$0.code, $0.tried ?? ""] }.joined()
        #expect(!OwnerSearches(facts, calendar: .albumistDefault).searches.contains { words.contains($0.words) })
    }

    @Test func whatWasNotSearchedForSaysSo() async throws {
        let facts = try await Self.facts(), index = SearchIndex(facts: facts), searches = OwnerSearches(facts, calendar: .albumistDefault)
        let never = searches.checks(in: index, stoppingWhen: { true })
        #expect(never.count == 8 && never.allSatisfy { $0.count == nil && $0.why == SelfCheckKind.Skip.stopped.rawValue })
        let empty = OwnerSearches([], calendar: .albumistDefault).checks(in: SearchIndex(facts: []))
        #expect(empty.count == 8 && empty.allSatisfy { $0.count == 0 && $0.why == nil })
    }
}

/// The same photos of a trip on its page, in its album, on the map and in the count, over the whole library.
struct OwnerSameNumbersTests {
    @Test func aSoundLibraryShowsTheSameEverywhere() async throws {
        for decided in [false, true] {
            let report = try await OwnerCheckWorld(decided: decided).report()
            let same = report.checks.filter { $0.code.hasPrefix("T1") }
            #expect(same.count == 4 && same.allSatisfy { $0.count == 0 && $0.isFault }, "\(same)")
        }
    }

    /// The count of the trips lost a photo: only its line says so, by the number of the trip.
    @Test func aPhotoTheCountLacksIsFound() async throws {
        let world = try await OwnerChecksTests.sound.value
        let snapshot = try #require(try await world.pipeline.latestProposals())
        var library = try await world.pipeline.derivedLibrary(snapshot: snapshot, settings: world.settings, managed: [], scope: .all, ownAlbums: [])
        library.travelCount.trips[0].photoCount -= 1
        let numbers = OwnerNumbers(OwnerLibrary(facts: library.facts, snapshot: snapshot))
        let around = TakenOutCheck.Surroundings(albums: library.inventory, home: Fixture.Places.munichHome, calendar: Fixture.calendar)
        let checks = OwnerSameNumbers.checks(library, snapshot, with: around, numbers: numbers)
        let wrong = try #require(checks.first { $0.count != 0 })
        #expect(checks.count { $0.count != 0 } == 1 && wrong.code.hasSuffix("count") && wrong.count == 1)
        #expect(wrong.suggestions == [try #require(numbers.number(of: library.travelCount.trips[0].id))])
        #expect(wrong.how == ["\(wrong.suggestions[0]): 0 back, 1 missing"])
    }
}
