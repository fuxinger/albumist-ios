import Foundation
import Testing
import AlbumistCore
@testable import AlbumistEngine
import AlbumistMap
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

    /// A scan dated 1880, a clock that was never set: nobody can type that year, so that the search does not find it is no fault. The last
    /// year it knows counts still.
    @Test func aYearNobodyCanTypeIsNoFault() async throws {
        let facts = try await Self.facts(), calendar = Calendar.albumistDefault
        func dated(_ years: [Int]) -> [AssetFacts] {
            var facts = facts
            for (index, year) in years.enumerated() {
                facts[index].asset.creationDate = calendar.date(from: DateComponents(year: year, month: 6, day: 15, hour: 12))
            }
            return facts
        }
        for (years, left) in [([1880, 1, 2101], 3), ([1900, 2100, 1899], 1)] {
            let facts = dated(years), searches = OwnerSearches(facts, calendar: calendar)
            let checks = searches.checks(in: SearchIndex(facts: facts))
            #expect(checks.allSatisfy { $0.count == 0 }, "\(years): \(checks)")
            #expect(searches.left == [.month: left, .year: left] && searches.searches.count { $0.kind == .year } == 1 + 3 - left, "\(years)")
            let lines = checks.filter { $0.tried?.hasSuffix(", \(left) not a year the search knows") == true }.map(\.code)
            #expect(lines.count == 4 && lines.allSatisfy { $0.hasPrefix("Q3") || $0.hasPrefix("Q4") }, "\(checks)")
        }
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

    /// Two views say different things of a trip: only that line says so, with the trip's number and never with its name.
    @Test func aTripCalledDifferentlyInTwoViewsIsFound() async throws {
        let world = try await OwnerChecksTests.sound.value, snapshot = try #require(try await world.pipeline.latestProposals())
        let numbers = OwnerNumbers(OwnerLibrary(facts: [], snapshot: snapshot))
        let trips = snapshot.proposals.filter { $0.kind == .trip }.map(\.id)
        func said(_ trip: AlbumistID, siri: Int = 5, map: String = "GEHEIM, Mai 2024") -> [TripFigures] {
            [TripFigures(.card, name: "GEHEIM, Mai 2024", days: 5, places: 3, photos: 40), TripFigures(.map, name: map, days: 5, photos: 40),
             TripFigures(.siri, name: "GEHEIM, Mai 2024", days: siri, photos: 40)]
        }
        try #require(trips.count > 1)
        var views = Dictionary(uniqueKeysWithValues: trips.map { ($0, said($0)) })
        let sound = OwnerSameNumbers.views(views, numbers: numbers)
        #expect(sound.count == TripFigures.What.allCases.count && sound.allSatisfy { $0.count == 0 && $0.isFault && $0.how == nil }, "\(sound)")
        #expect(sound[0].tried == "\(trips.count) trips: card \(trips.count), map \(trips.count), film 0, passport 0, siri \(trips.count)")

        views[trips[0]] = said(trips[0], siri: 4, map: "GEHEIM")
        let wrong = OwnerSameNumbers.views(views, numbers: numbers).filter { $0.count != 0 }, number = try #require(numbers.number(of: trips[0]))
        #expect(wrong.map(\.code) == ["T2 a trip in two views, name", "T2 a trip in two views, days"])
        #expect(wrong.map(\.how) == [["\(number): name: card, siri | map"], ["\(number): days: card, map 5 | siri 4"]])
        #expect(wrong.allSatisfy { $0.suggestions == [number] } && !"\(wrong)".contains("GEHEIM"))

        // Only the cards are there: nothing was compared, and that is said.
        let alone = OwnerSameNumbers.views([trips[0]: [said(trips[0])[0]]], numbers: numbers)
        #expect(alone.allSatisfy { $0.count == nil && $0.why != nil } && OwnerSameNumbers.views(nil, numbers: numbers).isEmpty)
        #expect(OwnerSameNumbers.views([:], numbers: numbers).allSatisfy { $0.count == 0 })
    }
}
