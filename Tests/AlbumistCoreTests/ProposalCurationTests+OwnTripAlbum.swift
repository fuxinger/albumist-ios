import Foundation
import Testing
@testable import AlbumistCore
import AlbumistTestSupport

/// An own album for a trip from five shots with a place on (Z232, R2; Fuchs 15.12.2026, E30-58: „eigene
/// Reisealbumvorschläge ab 5 eigenständigen georeferenzierten Aufnahmen, andere Schwellen unverändert“). A burst is one
/// shot; photos without a place, excluded or ignored ones do not count. Trip detection, routine visits and the albums of
/// places keep their limits. Sollwerte: Research `kampagnen/linux/referenz-v1/A137-R1-R2-SOLL.md` @240bf93.
extension ProposalCurationRuleTests {
    /// Three days in Marrakesh (away from home), `independent` photos spread over them, then `burst` frames of one burst
    /// and `withoutPlace` photos without a place.
    func marrakesh(independent: Int, burst: Int = 0, withoutPlace: Int = 0) -> (assets: [AssetSnapshot], independent: [AssetID]) {
        var lib = everydayLibrary(away: [("2025-05-03", "2025-05-05")])
        let first = Fixture.date("2025-05-03 09:00")
        let ids = (0..<independent).map { i in
            lib.photo(at: first.addingTimeInterval(Double(i % 3) * 86_400 + Double(i / 3) * 3_600), Self.marrakeshSpot)
        }
        let frames = Set((0..<burst).map { i in
            lib.photo(at: first.addingTimeInterval(86_400 + 30 * 60 + Double(i) * 0.3), Self.marrakeshSpot)
        })
        for i in 0..<withoutPlace { _ = lib.photo(at: first.addingTimeInterval(Double(i) * 3_600 + 1_800), nil) }
        let assets = lib.assets.map { a -> AssetSnapshot in
            var a = a
            if frames.contains(a.id) { a.burstIdentifier = "burst"; a.subtypes.insert(.burst) }
            return a
        }
        return (assets, ids)
    }

    /// `analysis(_:places:)` for assets the builder cannot make (bursts).
    func analysis(_ assets: [AssetSnapshot]) -> AnalysisSnapshot {
        let trips = TripDetector(calendar: Fixture.calendar).detect(in: assets)
        let facts = assets.map { a -> AssetFacts in
            guard let c = a.usableLocation else { return AssetFacts(asset: a) }
            let nearest = places.min { GeoMath.distance(c, $0.0) < GeoMath.distance(c, $1.0) }!
            return AssetFacts(asset: a, place: nearest.1, placeSource: .gpsReverseGeocoded)
        }
        return AnalysisSnapshot(facts: facts, trips: trips)
    }

    func tripAlbums(_ assets: [AssetSnapshot], overrides: OverrideSet = OverrideSet(),
                    configure: (inout OrganizationSettings) -> Void = { _ in }) -> [AlbumProposal] {
        germanEngine(configure).proposals(for: analysis(assets), overrides: overrides).filter { $0.kind == .trip }
    }

    /// The table of R2: 4, 5, 6, 9, 10, 11 independent shots with a place → no, yes, yes, yes, yes, yes.
    @Test(arguments: [4, 5, 6, 9, 10, 11])
    func aTripGetsItsOwnAlbumFromFiveShotsWithAPlace(shots: Int) {
        let (assets, ids) = marrakesh(independent: shots)
        let albums = tripAlbums(assets)
        if shots >= 5 {
            #expect(albums.count == 1)
            #expect(albums.first?.assetIDs == Set(ids))
        } else {
            #expect(albums.isEmpty)
        }
    }

    /// Ten frames of one burst are one shot; four shots and a burst are five.
    @Test func aBurstCountsOnce() {
        #expect(tripAlbums(marrakesh(independent: 0, burst: 10).assets).isEmpty)
        #expect(tripAlbums(marrakesh(independent: 3, burst: 10).assets).isEmpty)
        let album = tripAlbums(marrakesh(independent: 4, burst: 10).assets)
        #expect(album.count == 1)
        #expect(album.first?.assetIDs.count == 14)
    }

    /// A photo without a place, an excluded or an ignored photo does not count; five shots with a place and one without
    /// make the album, which takes the one without a place by the usual rules (optional, by its time).
    @Test func onlyUsableShotsWithAPlaceCount() throws {
        #expect(tripAlbums(marrakesh(independent: 4, withoutPlace: 1).assets).isEmpty)
        let (five, ids) = marrakesh(independent: 5)
        for decision in [UserOverride.Decision.excludeFromAnalysis, .ignoreAsset] {
            let overrides = OverrideSet([UserOverride(scope: .asset(ids[0]), decision: decision)])
            #expect(tripAlbums(five, overrides: overrides).isEmpty, "\(decision)")
        }
        let (withOne, located) = marrakesh(independent: 5, withoutPlace: 1)
        let album = try #require(tripAlbums(withOne).first)
        #expect(album.assetIDs == Set(located))
        #expect(album.optionalAssetIDs.count == 1)
    }

    /// A day trip with five shots is a trip of its own while day trips are on; the trips area off makes none.
    @Test func aSmallDayTripFollowsTheSwitches() {
        var lib = everydayLibrary()
        _ = trip(&lib, Self.innsbruckSpot, from: "2025-05-04", to: "2025-05-04", perDay: 5)
        #expect(tripAlbums(lib.assets).count == 1)
        #expect(tripAlbums(lib.assets) { $0.trips.includeDayTrips = false }.isEmpty)
        #expect(tripAlbums(lib.assets) { $0.enabledAreas.remove(.trips) }.isEmpty)
    }

    /// Routine visits keep the limit of ten for the album of their place (E30-50): three day trips of five shots are one
    /// album of the place with all fifteen; three of one shot and a burst of four (two shots each, six in all) make no
    /// album and stay trips too small for one; two day trips of five shots are two trips of their own.
    @Test func routineVisitsKeepTheirLimit() throws {
        let days = ["2025-05-04", "2025-06-08", "2025-07-13"]
        func visits(_ days: [String], bursts: Bool) -> [AlbumProposal] {
            var lib = everydayLibrary()
            var frames: Set<AssetID> = []
            for day in days {
                let ids = trip(&lib, Self.lakeVillageSpot, from: day, to: day, perDay: 5)
                if bursts { frames.formUnion(ids.dropFirst()) }
            }
            let assets = lib.assets.map { a -> AssetSnapshot in
                var a = a
                if frames.contains(a.id) { a.burstIdentifier = "burst-\(Fixture.calendar.startOfDay(for: a.creationDate!))" }
                return a
            }
            return germanEngine().proposals(for: analysis(assets))
        }
        let routine = visits(days, bursts: false)
        #expect(!routine.contains { $0.kind == .trip })
        #expect(try #require(routine.first { $0.title == "Mustersee" }).assetIDs.count == 15)
        let small = visits(days, bursts: true)
        #expect(!small.contains { $0.kind == .trip || $0.title == "Mustersee" }, "\(small.map(\.title))")
        #expect(visits(Array(days.prefix(2)), bursts: false).filter { $0.kind == .trip }.count == 2)
    }

    /// The album of a place visited on several trips keeps its limit of ten shots a trip (E30-58: „andere Schwellen
    /// unverändert“): two trips of six shots are two trip albums and no album of the place (the town has too few photos
    /// for one of its own too); of twelve, the place's too, kept back since E30-116 because its trips hold all its photos.
    @Test func thePlaceAlbumOfRepeatedTripsKeepsItsLimit() {
        func suggestions(perDay: Int) -> Suggestions {
            let stays = [("2025-03-07", "2025-03-09"), ("2025-10-10", "2025-10-12")]
            var lib = everydayLibrary(away: stays)
            for (from, to) in stays { _ = trip(&lib, Self.marrakeshSpot, from: from, to: to, perDay: perDay) }
            return germanEngine { $0.places.includesCities = false }.suggestions(for: analysis(lib, places: places))
        }
        func ofThePlace(_ list: [AlbumProposal]) -> [Int] { list.filter { $0.kind == .placeCollection(.locality) }.map(\.assetIDs.count) }
        let small = suggestions(perDay: 2)
        #expect(small.open.filter { $0.kind == .trip }.map(\.assetIDs.count) == [6, 6])
        #expect(ofThePlace(small.open + small.withheld).isEmpty, "\(small.withheld.map(\.title))")
        let big = suggestions(perDay: 4)
        #expect(big.open.filter { $0.kind == .trip }.map(\.assetIDs.count) == [12, 12])
        #expect(ofThePlace(big.open).isEmpty, "\(big.open.map(\.title))")
        #expect(ofThePlace(big.withheld) == [24], "\(big.withheld.map(\.title))")
    }

    /// The limit of the place album counts a trip's shots as before E30-58, ignored ones too (Fable K1 on e5a54d4): with
    /// town albums off, trips of ten and fourteen shots make the album of the place, also after one photo of the smaller
    /// one is ignored.
    @Test func anIgnoredPhotoKeepsThePlaceAlbumOfRepeatedTrips() throws {
        let stays = [("2025-03-07", "2025-03-11"), ("2025-10-10", "2025-10-16")]
        var lib = everydayLibrary(away: stays)
        let ten = trip(&lib, Self.marrakeshSpot, from: stays[0].0, to: stays[0].1, perDay: 2)
        _ = trip(&lib, Self.marrakeshSpot, from: stays[1].0, to: stays[1].1, perDay: 2)
        let ignored = OverrideSet([UserOverride(scope: .asset(try #require(ten.first)), decision: .ignoreAsset)])
        for overrides in [OverrideSet(), ignored] {
            let suggestions = germanEngine { $0.places.includesCities = false }.suggestions(for: analysis(lib, places: places), overrides: overrides)
            #expect(suggestions.open.filter { $0.kind == .trip }.count == 2)
            // Kept back since E30-116: its two trips hold all its photos.
            #expect(suggestions.withheld.contains { $0.kind == .placeCollection(.locality) }, "\(suggestions.withheld.map(\.title))")
        }
    }

    /// In the trial year a trip over New Year comes whole while the facts are only the year's (`AnalysisPipeline`): its
    /// shots count whole (Fable M2 on e5a54d4). Fourteen photos from 27 December to 2 January, four in the new year.
    @Test func aTripOverNewYearCountsWholeInTheTrialYear() throws {
        var lib = everydayLibrary(away: [("2025-12-27", "2026-01-02")])
        _ = trip(&lib, Self.marrakeshSpot, from: "2025-12-27", to: "2026-01-02", perDay: 2)
        let whole = analysis(lib, places: places)
        let year = try #require(Fixture.calendar.dateInterval(of: .year, for: Fixture.date("2026-06-01")))
        let facts = whole.facts.filter { $0.asset.creationDate.map(year.contains) ?? false }
        let inYear = Set(facts.map(\.id))
        let trips = whole.trips.filter { !inYear.isDisjoint(with: $0.geotaggedAssetIDs) }
        let all = germanEngine().proposals(for: whole).filter { $0.kind == .trip }
        #expect(all.map(\.assetIDs.count) == [14])
        let trial = germanEngine().proposals(for: AnalysisSnapshot(facts: facts, trips: trips)).filter { $0.kind == .trip }
        #expect(trial.map(\.assetIDs) == all.map(\.assetIDs))
    }

    /// A trip split by hand: each part with five shots or more is a trip of its own.
    @Test func eachPartOfASplitTripFromFiveShotsIsATrip() throws {
        var lib = everydayLibrary(away: [("2025-05-03", "2025-05-08")])
        _ = trip(&lib, Self.marrakeshSpot, from: "2025-05-03", to: "2025-05-08", perDay: 2)
        let detector = TripDetector(calendar: Fixture.calendar)
        func albums(splitBefore day: String) -> [AlbumProposal] {
            let corrections = TripCorrections().splitting(at: Fixture.date(day))
            let base = analysis(lib, places: places)
            let snapshot = AnalysisSnapshot(facts: base.facts, trips: detector.detect(in: lib.assets, corrections: corrections))
            return germanEngine().proposals(for: snapshot).filter { $0.kind == .trip }
        }
        #expect(albums(splitBefore: "2025-05-06").map(\.assetIDs.count).sorted() == [6, 6])
        #expect(albums(splitBefore: "2025-05-07").map(\.assetIDs.count) == [8])
    }
}
