import Foundation
import Testing
@testable import AlbumistCore

/// The trips as the free films see them, made from the analysis' facts (`FilmTrips.analysed`, round 2 N2, B5): all of a
/// trip's photos in the order they were taken, sample trips by their photos' names and dates, the names read from Photos
/// only where they may matter; and when the film offer may show (`FilmGate.mayOffer`).
@Suite("Free films: trips from the analysis")
struct FilmTripsFromFactsTests {
    static let specs = SampleLibrary.specs()

    static func fact(_ id: String, _ date: Date?, trip: String?, name: String? = nil) -> AssetFacts {
        var snapshot = AssetSnapshot(id: AssetID(id), creationDate: date)
        snapshot.originalFilename = name
        return AssetFacts(asset: snapshot, tripID: trip.map(AlbumistID.init))
    }

    @Test func everyTripHasAllItsPhotosInTheOrderTheyWereTaken() {
        let day = Date(timeIntervalSinceReferenceDate: 800_000_000)
        let facts = [
            Self.fact("c", day.addingTimeInterval(300), trip: "rome"),
            Self.fact("a", day.addingTimeInterval(100), trip: "rome"),
            Self.fact("undated", nil, trip: "rome"),
            Self.fact("b", day.addingTimeInterval(100), trip: "rome"),
            Self.fact("home", day, trip: nil),
            Self.fact("x", day, trip: "oslo"),
        ]
        let trips = FilmTrips.analysed(facts)
        #expect(trips.trips.map(\.id.rawValue) == ["oslo", "rome"])
        #expect(trips.trip(AlbumistID("rome"))?.assets.map(\.rawValue) == ["a", "b", "c", "undated"])
        #expect(trips.trip(AlbumistID("oslo"))?.isSample == false)
        #expect(trips.trip(AlbumistID("home")) == nil, "a photo without a trip is in none")
    }

    @Test func aSampleTripIsKnownByItsPhotosNamesAndDates() {
        let sample = Self.specs.prefix(5).enumerated().map { index, spec in
            Self.fact("s\(index)", spec.date, trip: "sample", name: spec.filename)
        }
        let spec = Self.specs[0]
        let mixed = [Self.fact("m0", spec.date, trip: "mixed", name: spec.filename),
                     Self.fact("m1", spec.date.addingTimeInterval(3_600), trip: "mixed", name: "IMG_0001.HEIC")]
        let lookalike = [Self.fact("l0", spec.date, trip: "lookalike", name: "IMG_0002.HEIC")]
        let trips = FilmTrips.analysed(sample + mixed + lookalike)
        #expect(trips.trip(AlbumistID("sample"))?.isSample == true)
        #expect(trips.trip(AlbumistID("mixed"))?.isSample == false, "one photo of the user's makes it the user's trip")
        #expect(trips.trip(AlbumistID("lookalike"))?.isSample == false, "a sample's date with another name is the user's")
    }

    @Test func namesAreReadFromPhotosOnlyWhereTheyMayMatter() {
        // A sample trip whose facts lost the names (written before names were kept) is still a sample trip: the names
        // come from Photos. The user's trips, with dates that are no sample's, ask Photos for nothing.
        let sample = Self.specs.prefix(3).enumerated().map { index, spec in Self.fact("s\(index)", spec.date, trip: "sample") }
        let own = (0..<50).map { Self.fact("o\($0)", Date(timeIntervalSinceReferenceDate: 700_000_000 + Double($0) * 60), trip: "own") }
        var asked: [String] = []
        let names = Dictionary(uniqueKeysWithValues: zip(sample.map(\.asset.id), Self.specs.prefix(3).map(\.filename)))
        let trips = FilmTrips.analysed(sample + own) { id in
            asked.append(id.rawValue)
            return names[id]
        }
        #expect(trips.trip(AlbumistID("sample"))?.isSample == true)
        #expect(trips.trip(AlbumistID("own"))?.isSample == false)
        #expect(asked.sorted() == ["s0", "s1", "s2"])
        let unnamed = FilmTrips.analysed(sample)
        #expect(unnamed.trip(AlbumistID("sample"))?.isSample == false, "no name found: the user's trip, it may use a free film")
    }

    @Test func aTripFromTheFactsCountsAsTheSameTripAcrossAnalyses() throws {
        // The free film taken with the facts of one analysis frees the trip in the next one (anchors from all photos).
        let day = Date(timeIntervalSinceReferenceDate: 800_000_000)
        let first = (0..<40).map { Self.fact("p\($0)", day.addingTimeInterval(Double($0) * 600), trip: "old-id") }
        let before = FilmTrips.analysed(first)
        var ledger = FreeFilmLedger()
        let rome = try #require(before.trip(AlbumistID("old-id")))
        #expect(ledger.admit(rome, in: before, device: "here", purchase: .locked) == .play(claims: true))
        let again = first.map { fact in
            var moved = fact
            moved.tripID = AlbumistID("new-id")
            return moved
        }
        let after = FilmTrips.analysed(again)
        let same = try #require(after.trip(AlbumistID("new-id")))
        #expect(ledger.frees(same, in: after))
        #expect(ledger.admit(same, in: after, device: "here", purchase: .locked) == .play(claims: false))
        #expect(ledger.used(on: "here") == 1)
    }

    @Test func theOfferShowsOnlyWhileAFilmIsFreeOrBought() {
        let none = FreeFilmLedger()
        let used = FreeFilmLedger(startingWithUsed: 3)
        #expect(FilmGate.mayOffer(ledger: none, device: "here", purchase: .locked))
        #expect(FilmGate.mayOffer(ledger: none, device: "here", purchase: .unknown))
        #expect(!FilmGate.mayOffer(ledger: used, device: "here", purchase: .locked))
        #expect(!FilmGate.mayOffer(ledger: used, device: "here", purchase: .unknown), "never an offer that may be locked")
        #expect(FilmGate.mayOffer(ledger: used, device: "here", purchase: .unlocked))
        #expect(FilmGate.mayOffer(ledger: FreeFilmLedger(startingWithUsed: 2), device: nil, purchase: .locked))
    }
}
