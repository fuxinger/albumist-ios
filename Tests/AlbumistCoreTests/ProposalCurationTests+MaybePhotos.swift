import Foundation
import Testing
@testable import AlbumistCore
import AlbumistTestSupport

/// Photos without a location from the days of routine visits (a camera without GPS, a picture from a chat): the album that
/// stands for the visits offers them („Vielleicht passend“), as a trip's album offers its own (BEFUNDE Z367).
extension ProposalCurationRuleTests {
    /// Three weekends in Regensburg with two photos without a location on each Sunday, one of them excluded by the user.
    /// The town's own album takes the visits over (`cities`), else the album of the visits stands for them: either offers
    /// the five others and says so; none is in the album by itself, and one from a day at home is not offered.
    @Test(arguments: [true, false], [UserOverride.Decision.excludeFromAnalysis, .ignoreAsset])
    func theAlbumOfTheVisitsOffersTheirPhotosWithoutALocation(cities: Bool, decision: UserOverride.Decision) throws {
        var lib = library()
        var visits = Set<AssetID>(), without: [AssetID] = []
        for saturday in Self.saturdays {
            let sunday = Self.sunday(after: saturday)
            visits.formUnion(trip(&lib, Self.regensburgSpot, from: saturday, to: sunday, perDay: 6))
            without += lib.daily(from: sunday, to: sunday, at: nil, perDay: 2, hour: 12)
        }
        let atHome = lib.daily(from: "2025-04-16", to: "2025-04-16", at: nil, perDay: 2, hour: 12)
        let overrides = OverrideSet([UserOverride(scope: .asset(without[0]), decision: decision)])
        let suggestions = germanEngine { $0.places.includesCities = cities }.suggestions(for: analysis(lib, places: visitPlaces), overrides: overrides)
        #expect(!suggestions.open.contains { $0.kind == .trip }, "\(suggestions.open.map(\.title))")
        let albums = suggestions.open.filter { $0.title == "Regensburg" }
        try #require(albums.count == 1)
        #expect(albums[0].assetIDs == visits)
        #expect(albums[0].optionalAssetIDs == Set(without.dropFirst()))
        #expect(albums[0].reasons.filter { $0 == .inferredWithoutLocation(count: 5) }.count == 1, "\(albums[0].reasons)")
        #expect(suggestions.open.allSatisfy { $0.optionalAssetIDs.isDisjoint(with: atHome) })
        #expect(standInsBeyondTheirAlbum(suggestions).isEmpty)
    }

    /// The same weekends, two of the six sent by somebody (E30-117): the album offers the three others and says three. The two are
    /// known, so an album that has them is not one with other photos; all six sent: nothing is offered and nothing is said.
    @Test(arguments: [true, false]) func theAlbumOfTheVisitsDoesNotOfferForwardedOnes(cities: Bool) throws {
        var lib = library()
        var visits = Set<AssetID>(), without: [AssetID] = []
        for saturday in Self.saturdays {
            let sunday = Self.sunday(after: saturday)
            visits.formUnion(trip(&lib, Self.regensburgSpot, from: saturday, to: sunday, perDay: 6))
            without += lib.daily(from: sunday, to: sunday, at: nil, perDay: 2, hour: 12)
        }
        for sent in [Set(without.prefix(2)), Set(without)] {
            var a = analysis(lib, places: visitPlaces)
            for i in a.facts.indices { a.facts[i].isForwarded = sent.contains(a.facts[i].id) }
            let albums = germanEngine { $0.places.includesCities = cities }.suggestions(for: a).open.filter { $0.title == "Regensburg" }
            try #require(albums.count == 1)
            #expect(albums[0].assetIDs == visits)
            #expect(albums[0].optionalAssetIDs == Set(without).subtracting(sent))
            #expect(albums[0].unofferedAssetIDs == sent)
            let said = albums[0].reasons.compactMap { if case .inferredWithoutLocation(let count) = $0 { count } else { nil } }
            #expect(said == (sent.count == 6 ? [] : [4]))
        }
    }

    /// Without such a photo the album offers none and says nothing about them.
    @Test func withoutSuchPhotosNothingIsOffered() throws {
        var lib = library()
        for saturday in Self.saturdays { _ = trip(&lib, Self.regensburgSpot, from: saturday, to: Self.sunday(after: saturday), perDay: 6) }
        let album = try #require(germanEngine().suggestions(for: analysis(lib, places: visitPlaces)).open.first { $0.title == "Regensburg" })
        #expect(album.optionalAssetIDs.isEmpty)
        #expect(!album.reasons.contains { if case .inferredWithoutLocation = $0 { true } else { false } })
    }

    /// Offered twice, or a photo already in the album: each counts once.
    @Test func theNumberSaysWhatIsOffered() {
        func ids(_ range: Range<Int>) -> Set<AssetID> { Set(range.map { AssetID("maybe-\($0)") }) }
        let album = AlbumProposal(id: .stable("place", "town"), kind: .placeCollection(.locality), title: "Regensburg", assetIDs: ids(0..<10),
                                  reasons: [.photosInPlace(count: 10, place: "Regensburg")])
        let once = album.offering(ids(8..<13))
        #expect(once.optionalAssetIDs == ids(10..<13))
        #expect(once.reasons == [.photosInPlace(count: 10, place: "Regensburg"), .inferredWithoutLocation(count: 3)])
        let twice = once.offering(ids(11..<15))
        #expect(twice.optionalAssetIDs == ids(10..<15))
        #expect(twice.reasons == [.photosInPlace(count: 10, place: "Regensburg"), .inferredWithoutLocation(count: 5)])
        #expect(album.offering(ids(0..<10)) == album)
        #expect(twice.assetIDs == album.assetIDs)
    }

    /// A place the user named, visited each time for most of the outing, takes the visits over and offers their photos too.
    @Test func aNamedPlaceThatTakesTheVisitsOverOffersThem() throws {
        var lib = library()
        var atHouse: [AssetID] = [], without = Set<AssetID>()
        for saturday in Self.saturdays {
            let sunday = Self.sunday(after: saturday)
            atHouse += trip(&lib, Self.regensburgSpot, from: saturday, to: saturday, perDay: 19)
            _ = trip(&lib, Self.upriverSpot, from: sunday, to: sunday, perDay: 1)
            without.formUnion(lib.daily(from: saturday, to: saturday, at: nil, perDay: 3, hour: 12))
        }
        let a = analysis(lib, places: visitPlaces)
        let dates = lib.assets.filter { atHouse.contains($0.id) }.compactMap(\.creationDate).sorted()
        let house = FrequentPlace(id: .stable("fp", "house"), centroid: Self.regensburgSpot, radiusMeters: 100, assetIDs: atHouse.sorted(),
                                  distinctDays: 3, firstDate: try #require(dates.first), lastDate: try #require(dates.last), userName: "Bei Anna")
        let open = germanEngine().suggestions(for: AnalysisSnapshot(facts: a.facts, trips: a.trips, frequentPlaces: [house])).open
        #expect(open.map(\.title) == ["Bei Anna"])
        #expect(open.first?.optionalAssetIDs == without)
        #expect(open.first?.reasons == [.recurringPlace(count: 60, days: 6), .inferredWithoutLocation(count: 9)])
    }

    /// Two towns visited on the same weekends. On the fourth one two photos on the way, whose middle lies at the first town,
    /// and the Sunday in the second: only the second town's album stands for that weekend, so only it offers the three photos
    /// without a location (second check of Z367).
    @Test(arguments: [true, false]) func onlyTheAlbumThatStandsForTheVisitOffersItsPhotos(cities: Bool) throws {
        let first = GeoCoordinate(latitude: 47.30, longitude: 11.50), second = GeoCoordinate(latitude: 47.05, longitude: 11.10)
        let way = [GeoCoordinate(latitude: 47.00, longitude: 11.50), GeoCoordinate(latitude: 47.30, longitude: 11.00)]
        let saturdays = ["2025-03-08", "2025-05-10", "2025-07-12", "2025-09-06"]
        var lib = library(awayOn: saturdays)
        for saturday in saturdays {
            if saturday == saturdays[3] {
                for (i, spot) in way.enumerated() { _ = lib.photo(at: Fixture.date(saturday).addingTimeInterval(Double(10 + 2 * i) * 3_600), spot) }
            } else {
                _ = trip(&lib, first, from: saturday, to: saturday, perDay: 6)
            }
            _ = trip(&lib, second, from: Self.sunday(after: saturday), to: Self.sunday(after: saturday), perDay: 6)
        }
        let without = Set(lib.daily(from: "2025-09-07", to: "2025-09-07", at: nil, perDay: 3, hour: 11))
        let spots = visitPlaces + zip([first, second] + way, ["Adorf", "Bedorf", "Unterwegs", "Rastplatz"]).map { ($0, place("AT", "Österreich", "Tirol", $1)) }
        let suggestions = germanEngine { $0.places.includesCities = cities }.suggestions(for: analysis(lib, places: spots))
        let offers = Dictionary(uniqueKeysWithValues: suggestions.open.map { ($0.title, $0.optionalAssetIDs) })
        #expect(offers == ["Adorf": [], "Bedorf": without])
    }

    /// Whatever the outings: the albums that are no trips offer exactly the photos without a location of the visits they stand
    /// for, and nothing else about the suggestions changes with them (the same analysis with none found gives the rest).
    @Test(arguments: 0..<20) func nothingButTheOfferChanges(seed: Int) {
        var random = SeededRandom(seed: UInt64(seed) &* 7_919 &+ 17)
        let (a, overrides) = randomOutings(&random), engine = engine(seed: seed)
        var none = a
        for i in none.trips.indices { none.trips[i].inferredAssetIDs = [] }
        let now = engine.suggestions(for: a, overrides: overrides), rest = engine.suggestions(for: none, overrides: overrides)
        #expect(now.open.map { bare($0) } == rest.open.map { bare($0) })
        #expect(now.dismissed.map { bare($0) } == rest.dismissed.map { bare($0) })
        #expect(now.standIns == rest.standIns)
        let trips = Dictionary(uniqueKeysWithValues: a.trips.map { ($0.id, $0) })
        for album in now.open where album.kind != .trip {
            let visits = Set(now.standIns.filter { $0.reason == .routineVisit && $0.suggestion == album.id }.compactMap(\.dropped))
            let theirs = Set(visits.flatMap { trips[$0]?.inferredAssetIDs ?? [] }).filter { !overrides.isExcluded($0) && !overrides.isIgnored($0) }
            #expect(album.optionalAssetIDs == theirs, "\(album.title)")
        }
    }

    /// Whatever the outings, and whichever of their photos without a location came through a messenger (E30-117): every album offers
    /// what it offered before without exactly those, says how many it still offers, and knows the others; nothing else changes.
    @Test(arguments: 0..<20) func onlyTheForwardedOnesLeaveTheOffer(seed: Int) {
        var random = SeededRandom(seed: UInt64(seed) &* 104_729 &+ 5)
        let (before, overrides) = randomOutings(&random), engine = engine(seed: seed)
        var now = before
        let share = [0, 0.3, 0.7, 1][seed % 4]
        for i in now.facts.indices where now.facts[i].asset.usableLocation == nil {
            now.facts[i].isForwarded = Double.random(in: 0..<1, using: &random) < share
        }
        let forwarded = Set(now.facts.filter(\.isForwarded).map(\.id))
        let with = engine.suggestions(for: now, overrides: overrides), without = engine.suggestions(for: before, overrides: overrides)
        #expect(with.open.map { bare($0) } == without.open.map { bare($0) })
        #expect(with.dismissed.map { bare($0) } == without.dismissed.map { bare($0) })
        #expect(with.withheld.map { bare($0) } == without.withheld.map { bare($0) })
        #expect(with.standIns == without.standIns)
        for (album, was) in zip(with.open + with.dismissed, without.open + without.dismissed) {
            #expect(album.optionalAssetIDs == was.optionalAssetIDs.subtracting(forwarded), "\(album.title)")
            let unoffered = was.optionalAssetIDs.intersection(forwarded).union(was.unofferedAssetIDs ?? [])
            #expect(album.unofferedAssetIDs ?? [] == unoffered, "\(album.title)")
            #expect(album.optionalAssetIDs.allSatisfy { !overrides.isExcluded($0) && !overrides.isIgnored($0) }, "\(album.title)")
            #expect(album.unofferedAssetIDs != [], "none is nil")
            let said = album.reasons.compactMap { if case .inferredWithoutLocation(let count) = $0 { count } else { nil } }
            #expect(said == (album.optionalAssetIDs.isEmpty ? [] : [album.optionalAssetIDs.count]), "\(album.title)")
        }
    }

    /// Outings of all lengths to four places over almost two years, on some of their days photos without a location, and a few of all
    /// photos excluded or ignored.
    private func randomOutings(_ random: inout SeededRandom) -> (AnalysisSnapshot, OverrideSet) {
        var lib = LibraryBuilder(), away: [(String, String)] = [], next = 0
        func date(_ day: Int) -> String { String(Fixture.date("2025-01-04").addingTimeInterval(Double(day) * 86_400 + 43_200).ISO8601Format().prefix(10)) }
        let spots = [Self.regensburgSpot, Self.upriverSpot, Self.baselSpot, Self.freiburgSpot]
        while next < 600 {
            let length = [0, 1, 1, 1, 2, 6].randomElement(using: &random)!, from = date(next), to = date(next + length)
            away.append((from, to))
            for day in Set([from, to]).sorted() {
                _ = trip(&lib, spots.randomElement(using: &random)!, from: day, to: day, perDay: .random(in: 2...9, using: &random))
            }
            let blind = Int.random(in: 0...4, using: &random)
            if blind > 0 { lib.daily(from: from, to: to, at: nil, perDay: blind, hour: .random(in: 7...20, using: &random)) }
            next += length + .random(in: 3...45, using: &random)
        }
        lib.daily(from: "2025-01-01", to: "2026-10-31", at: Fixture.Places.munichHome, perDay: 2, hour: 18, skipping: away)
        // Not in the very second of one with a location: it would be taken for a copy of that one (`SameShot`, Z711).
        for index in lib.assets.indices where lib.assets[index].location == nil { lib.assets[index].creationDate?.addTimeInterval(0.5) }
        let overrides = OverrideSet(lib.assets.filter { _ in Int.random(in: 0..<25, using: &random) == 0 }.map {
            UserOverride(scope: .asset($0.id), decision: Bool.random(using: &random) ? .excludeFromAnalysis : .ignoreAsset)
        })
        return (analysis(lib, places: visitPlaces), overrides)
    }

    /// With the settings that change which album stands for a visit.
    private func engine(seed: Int) -> ProposalEngine {
        germanEngine {
            $0.places.includesCities = seed % 3 != 0
            $0.places.includesCountries = seed % 4 == 0
            $0.trips.includeDayTrips = seed % 5 != 0
        }
    }

    /// `album` without what it offers beside its own photos.
    private func bare(_ album: AlbumProposal) -> AlbumProposal {
        var album = album
        album.optionalAssetIDs = []
        album.unofferedAssetIDs = nil
        album.reasons.removeAll { if case .inferredWithoutLocation = $0 { true } else { false } }
        return album
    }
}
