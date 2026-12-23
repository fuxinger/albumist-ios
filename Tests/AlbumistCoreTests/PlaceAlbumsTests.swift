import Foundation
import Testing
@testable import AlbumistCore
import AlbumistTestSupport

/// `PlaceAlbums`: which albums are a place's, and which suggestions go on with one (E30-116, second checks of A178).
@Suite("Albums of places")
struct PlaceAlbumsTests {
    typealias Place = PlaceAlbums.Place
    static let rome = PlaceKey(level: .locality, path: "it/lazio/roma")

    /// Rome twice and once in passing, Florence once, five weekends at Lake Garda.
    static func analysis() -> AnalysisSnapshot {
        var lib = LibraryBuilder()
        let weekends = (1...5).map { (String(format: "2025-%02d-08", $0 + 3), String(format: "2025-%02d-10", $0 + 3)) }
        lib.daily(from: "2024-01-01", to: "2026-12-31", at: Fixture.Places.munichHome, perDay: 1, everyNthDay: 2, skipping: weekends)
        for w in weekends { lib.daily(from: w.0, to: w.1, at: Fixture.Places.gardaLake, perDay: 8, hour: 10) }
        lib.daily(from: "2024-05-12", to: "2024-05-19", at: Fixture.Places.rome, perDay: 6, hour: 10)
        lib.daily(from: "2025-10-03", to: "2025-10-08", at: Fixture.Places.rome, perDay: 6, hour: 10)
        lib.daily(from: "2026-06-10", to: "2026-06-10", at: Fixture.Places.rome, perDay: 3, hour: 10)
        lib.daily(from: "2026-04-02", to: "2026-04-06", at: Fixture.Places.florence, perDay: 6, hour: 10)
        return AnalysisSnapshot(facts: FixtureGeocoder.facts(for: lib.assets), trips: TripDetector(calendar: Fixture.calendar).detect(in: lib.assets))
    }

    /// Every album Albumist can make for a town, a region or the visits to one is known by its ID from the photos alone.
    @Test func everyPlaceAlbumIsKnownWhateverIsSwitchedOn() {
        let analysis = Self.analysis(), known = PlaceAlbums.places(in: analysis.facts)
        var levels = Set<PlaceLevel>(), visits = 0
        for (cities, further) in [(true, []), (false, []), (true, [.administrativeArea]), (false, [.administrativeArea])] as [(Bool, [PlaceLevel])] {
            var settings = OrganizationSettings()
            settings.titleLanguage = .german
            settings.places.includesCities = cities
            settings.places.levels = further
            let engine = ProposalEngine(settings: settings, calendar: Fixture.calendar), found = engine.suggestions(for: analysis)
            for place in found.open + found.withheld + engine.placeProposals(analysis.facts) {
                guard case .placeCollection(let level) = place.kind else { continue }
                guard level > .country || place.madeOfTrips == true else {
                    #expect(known[place.id] == nil, "a country's own album is the user's switch")
                    continue
                }
                #expect(known[place.id] == Place(name: place.title, level: level), "\(place.title) \(place.kind)")
                levels.insert(level)
                if place.madeOfTrips == true { visits += 1 }
            }
        }
        #expect(levels.isSuperset(of: [.administrativeArea, .locality]) && visits > 0, "the library has the cases")
    }

    /// One town whose photos carried two keys, each with an album (Z375). The album of the key that is gone stays the town's: no trip
    /// goes on with it, not even one of its name.
    @Test func bothAlbumsOfATownMadeOfTwoStayItsOwn() {
        let kept = "ch/basel-stadt/basel", gone = "ch/basel-landschaft/basel"
        let facts = ["Basel-Stadt", "Basel-Landschaft"].enumerated().map { offset, region in
            let place = PlaceComponents(isoCountryCode: "CH", country: "Schweiz", administrativeArea: region, locality: "Basel", localityKey: kept)
            return AssetFacts(asset: AssetSnapshot(id: AssetID("\(offset)")), place: place, placeSource: .gpsReverseGeocoded)
        }
        let ids = [kept, gone].map { PlaceAlbums.id(ofPlace: PlaceKey(level: .locality, path: $0)) }, found = PlaceAlbums.places(in: facts)
        #expect(ids.map { found[$0] } == Array(repeating: Place(name: "Basel", level: .locality), count: 2))
        let town = AlbumProposal(id: ids[0], kind: .placeCollection(.locality), title: "Basel", assetIDs: [])
        let trip = AlbumProposal(id: AlbumistID("trip"), kind: .trip, title: "Basel", assetIDs: [])
        let records = [("Basel 2", ids[0]), ("Basel", ids[1])].map { title, id in
            ManagedAlbumState(albumID: CollectionID(title), sourceID: id, lastKnownTitle: title, lastKnownParentID: nil, lastKnownMembers: [],
                              addedByAlbumist: [], createdByAlbumist: true)
        }
        let users = PlaceAlbums(records: records, found: found, proposals: [town, trip]).users(among: [town, trip])
        #expect(users == ["Basel 2": [town.id], "Basel": [town.id]])
    }

    /// A lake by its own name, a sight not at all, a place guessed from the picture neither.
    @Test func aLakeIsAPlaceAndASightIsNot() {
        let lake = PlaceComponents(isoCountryCode: "IT", country: "Italien", administrativeArea: "Venetien", areaOfInterest: "Hafen", inlandWater: "Gardasee")
        let sight = PlaceComponents(isoCountryCode: "IT", country: "Italien", areaOfInterest: "Turm")
        func names(_ place: PlaceComponents, _ source: PlaceSource = .gpsReverseGeocoded) -> Set<String> {
            Set(PlaceAlbums.places(in: [AssetFacts(asset: AssetSnapshot(id: "a"), place: place, placeSource: source)]).values.map(\.name))
        }
        #expect(names(lake) == ["Italien", "Venetien", "Gardasee"] && names(sight) == ["Italien"] && names(lake, .contentInferred).isEmpty)
    }

    /// Who goes on with the album "Rom" recorded for the town.
    @Test func onlyTheSamePlaceGoesOnWithAnAlbum() {
        let id = PlaceAlbums.id(ofPlace: Self.rome)
        func suggestion(_ title: String, _ kind: ProposalKind, _ keys: [PlaceKey] = []) -> AlbumProposal {
            AlbumProposal(id: AlbumistID(title), kind: kind, title: title, assetIDs: [], placeKeys: keys)
        }
        func goesOn(_ p: AlbumProposal, _ place: Place = Place(name: "Rom", level: .locality), recorded: AlbumistID = id) -> Bool {
            let record = ManagedAlbumState(albumID: "rom", sourceID: recorded, lastKnownTitle: "Rom", lastKnownParentID: nil, lastKnownMembers: [],
                                           addedByAlbumist: [], createdByAlbumist: true)
            return PlaceAlbums(records: [record], before: [recorded: place], proposals: [p]).users(among: [p]) == ["rom": [p.id]]
        }
        // The visits to it, also under another name; a place of its name; the user's own place there.
        #expect(goesOn(suggestion("Rom und Umgebung", .placeCollection(.locality), [Self.rome])))
        #expect(goesOn(suggestion("Rom", .placeCollection(.locality))))
        #expect(goesOn(suggestion("Zweites Zuhause", .frequentPlace, [Self.rome])))
        #expect(goesOn(suggestion("Rom", .frequentPlace)))
        // No trip, not even there or of its name; no other place; no larger one of its name.
        #expect(!goesOn(suggestion("Rom", .trip, [Self.rome])))
        #expect(!goesOn(suggestion("Häufiger Ort in Rom", .frequentPlace)) && !goesOn(suggestion("Wohnung in Rom", .frequentPlace)))
        #expect(!goesOn(suggestion("Rom-Hauptstadt", .placeCollection(.subAdministrativeArea))))
        #expect(!goesOn(suggestion("Rom", .placeCollection(.administrativeArea))) && !goesOn(suggestion("Rom", .placeCollection(.country))))
        // The other way round, every photo of the town lies in the region of its name.
        let region = Place(name: "Rom", level: .administrativeArea)
        #expect(goesOn(suggestion("Rom", .placeCollection(.locality)), region, recorded: AlbumistID("region")))
        // The suggestion it is recorded for, whatever it is.
        #expect(goesOn(suggestion("x", .trip), recorded: AlbumistID("x")))
    }

    /// What Albumist made an album for without knowing it now: not a suggestion's, a place's or a remembered trip's ID, nor the
    /// random one of an album made by hand, nor what it only added to an album of the user.
    @Test func whatIsUnknown() {
        func record(_ id: AlbumistID, made: Bool = true) -> ManagedAlbumState {
            ManagedAlbumState(albumID: CollectionID(id.rawValue), sourceID: id, lastKnownTitle: "x", lastKnownParentID: nil, lastKnownMembers: [],
                              addedByAlbumist: [], createdByAlbumist: made)
        }
        let town = PlaceAlbums.id(ofPlace: Self.rome), trip = AlbumistID.stable("trip", "a"), theme = AlbumistID.stable("theme", "b"), hand = AlbumistID()
        #expect(hand.isRandom && !town.isRandom && !trip.isRandom)
        let records = [record(town), record(trip), record(theme), record(hand), record(.stable("theirs"), made: false)]
        var albums = PlaceAlbums(records: records, proposals: [AlbumProposal(id: theme, kind: .imageCategory("b"), title: "b", assetIDs: [])])
        #expect(albums.unknown == [town, trip])
        albums.leaveOut(trips: [trip])
        #expect(albums.unknown == [town])
        #expect(PlaceAlbums(records: records, before: [town: Place(name: "Rom", level: .locality)]).unknown == [trip, theme])
        // A country's own album is no secret, with or without photos there; the visits to one are a place's.
        let country = PlaceKey(level: .country, path: "it")
        #expect(PlaceAlbums(records: [record(PlaceAlbums.id(ofPlace: country))]).unknown.isEmpty)
        #expect(PlaceAlbums(records: [record(PlaceAlbums.id(ofVisitsTo: country))]).unknown == [PlaceAlbums.id(ofVisitsTo: country)])
    }

    /// What an ID stood for once is kept, also when nothing tells it any more; what the photos say now goes first.
    @Test func whatWasKnownIsKept() {
        let town = PlaceAlbums.id(ofPlace: Self.rome)
        func record(_ id: AlbumistID) -> ManagedAlbumState {
            ManagedAlbumState(albumID: CollectionID(id.rawValue), sourceID: id, lastKnownTitle: "x", lastKnownParentID: nil, lastKnownMembers: [],
                              addedByAlbumist: [], createdByAlbumist: true)
        }
        let spot = AlbumProposal(id: AlbumistID("spot"), kind: .frequentPlace, title: "Garten", assetIDs: [])
        let first = PlaceAlbums(records: [record(town), record(spot.id), record(AlbumistID("trip"))], found: [town: Place(name: "Rom", level: .locality),
                                AlbumistID("other"): Place(name: "Bari", level: .locality)], proposals: [spot])
        #expect(first.places == [town: Place(name: "Rom", level: .locality), spot.id: Place(name: "Garten", level: .pointOfInterest)])
        let later = PlaceAlbums(records: [record(town)], before: first.places)
        #expect(later.places == first.places)
        #expect(PlaceAlbums(records: [record(town)], before: first.places, found: [town: Place(name: "Rome", level: .locality)]).places[town]?.name == "Rome")
        #expect(PlaceAlbums(found: [town: Place(name: "Rom", level: .locality)]).places.isEmpty, "nothing is kept without an album")
    }
}
