import Foundation
import Testing
@testable import AlbumistCore
import AlbumistTestSupport

/// Which trip a slot of the free films frees (E30-21, Fable B1–B4, 2.12.2026): by the trip's id,
/// or by at least half of the slot's anchors still there. Across a new analysis, a new install,
/// a split, a merge and deleted photos a played trip stays free; slots are never given back; a new
/// iPhone gets three free films again. The count itself: `FreeFilmsTests`.
@Suite("Which trip a free film frees (B1–B4)")
struct FreeFilmRecognitionTests: FilmFixtures {
    // MARK: What a slot keeps (B1, B2)

    /// A slot keeps nothing of the content: the trip's id (a hash) and hashes of photo ids.
    @Test func aSlotKeepsOnlyHashes() throws {
        let rome = Self.trip("rom", 30)
        let ledger = Self.played([rome])
        let slot = try #require(ledger.slots.first)
        #expect(slot.trip == FreeFilmLedger.tripKey(rome.id))
        #expect(slot.anchors.count == FreeFilmLedger.anchorCount)
        #expect((slot.anchors + [slot.trip]).allSatisfy { $0.count == 16 && $0.allSatisfy(\.isHexDigit) })
        let stored = try #require(String(bytes: try ledger.stored(), encoding: .utf8))
        #expect(!stored.contains("rom-"), "no photo id in the stored value: \(stored)")
        #expect(!stored.contains(rome.id.rawValue), "nor the trip's id as it is (K4)")
        #expect(slot.device == Self.here)
    }

    /// The anchors are spread evenly over the trip, first and last photo included.
    @Test func theAnchorsAreSpreadOverTheTrip() {
        let photos = (0..<20).map { AssetID("p-\($0)") }
        let picked = FreeFilmLedger.anchors(of: photos)
        #expect(picked == [0, 3, 5, 8, 11, 14, 16, 19].map { FreeFilmLedger.anchor(photos[$0]) })
        #expect(FreeFilmLedger.anchors(of: Array(photos.prefix(3))) == photos.prefix(3).map(FreeFilmLedger.anchor))
        #expect(FreeFilmLedger.anchors(of: [photos[0]]) == [FreeFilmLedger.anchor(photos[0])])
        #expect(FreeFilmLedger.anchors(of: []).isEmpty)
        #expect(Set(FreeFilmLedger.anchors(of: Array(photos.prefix(9)))).count == 8)
    }

    // MARK: The same trip after changes

    /// A new analysis gives the trip another id (a photo before its first one came in, its first
    /// photo was deleted): the anchors find it, no second film is used.
    @Test func aNewIdAfterANewAnalysisStillPlays() {
        let rome = Self.trip("rom")
        var ledger = Self.played([rome])
        let later = Self.trip("rom", photos: ["rom-early"] + rome.assets.map(\.rawValue))
        let firstGone = Self.trip("rom", photos: rome.assets.dropFirst().map(\.rawValue))
        #expect(later.id != rome.id)
        #expect(firstGone.id != rome.id)
        let decisions = ledger.tapsAlone([later, firstGone])
        #expect(decisions == Self.each(.play(claims: false), 2))
        let missing = ledger.taps([later], in: FilmTrips([]))
        #expect(missing == [.play(claims: false)], "a trip missing from the analysis brings its own photos")
        #expect(ledger.used(on: Self.here) == 1)
    }

    /// A new install: only the keychain copy is left, the analysis starts from nothing and gives
    /// every trip the id of its first photo again, also one that carried an older id.
    @Test func aNewInstallFindsThePlayedTripsAgain() throws {
        let lisbon = (0..<12).map { "lis-\($0)" }
        let carried = Self.trip("lissabon", photos: lisbon, id: AlbumistID("carried-over"))
        let played = Self.played([Self.trip("rom"), carried])
        var copy = try #require(FreeFilmLedger.read(try played.stored()).value)
        let again = [Self.trip("rom"), Self.trip("lissabon", photos: lisbon)]
        #expect(again[1].id != carried.id)
        let decisions = copy.taps(again, in: FilmTrips(again))
        #expect(decisions == Self.each(.play(claims: false), 2))
        #expect(copy.remaining(on: Self.here) == 1)
    }

    /// Split in two halves: both keep half of the anchors and stay free. A small piece that lost
    /// the id and most anchors is a trip of its own.
    @Test func aSplitTripKeepsItsHalvesFree() {
        let trip = Self.trip("reise")
        let names = trip.assets.map(\.rawValue)
        var ledger = Self.played([trip])
        let halves = [Self.trip("x", photos: Array(names[..<10]), id: trip.id), Self.trip("x", photos: Array(names[10...]))]
        let split = ledger.taps(halves, in: FilmTrips(halves))
        #expect(split == Self.each(.play(claims: false), 2))
        let pieces = [Self.trip("x", photos: Array(names[..<15]), id: trip.id), Self.trip("x", photos: Array(names[15...]))]
        let cut = ledger.taps(pieces, in: FilmTrips(pieces))
        #expect(cut == [.play(claims: false), .play(claims: true)])
        #expect(ledger.used(on: Self.here) == 2)
    }

    /// Two trips merged: the new trip holds the played one's anchors and plays, no second film.
    @Test func aMergedTripStaysFreeWithoutASecondFilm() {
        let rome = Self.trip("rom")
        let florence = Self.trip("florenz")
        var ledger = Self.played([rome], among: [rome, florence])
        let merged = Self.trip("x", photos: (rome.assets + florence.assets).map(\.rawValue), id: florence.id)
        let decisions = ledger.tapsAlone([merged])
        #expect(decisions == [.play(claims: false)])
        #expect(ledger.used(on: Self.here) == 1)
    }

    /// Deleted photos: only the anchors still there count. With every anchor photo deleted the
    /// trip is found by its id alone (a known limit: a new id then makes it a new trip).
    @Test func deletedPhotosCountOnlyTheAnchorsStillThere() {
        let trip = Self.trip("reise")
        let names = trip.assets.map(\.rawValue)
        var ledger = Self.played([trip])
        let rest = Self.trip("x", photos: Array(names[10...]))
        #expect(rest.id != trip.id)
        let anchorPhotos: Set = [0, 3, 5, 8, 11, 14, 16, 19]
        let noAnchors = names.indices.filter { !anchorPhotos.contains($0) }.map { names[$0] }
        let sameID = Self.trip("x", photos: noAnchors, id: trip.id)
        let newID = Self.trip("x", photos: noAnchors)
        let decisions = ledger.tapsAlone([rest, sameID, newID])
        #expect(decisions == [.play(claims: false), .play(claims: false), .play(claims: true)])
    }

    /// The id frees a trip only while it holds one of the slot's anchors or none is left (Fable K4):
    /// after a merge and a split the id can sit on a part with none of the played photos, beside
    /// the two halves the anchors free. That part takes a slot of its own, and it counts.
    @Test func theIdAloneFreesNoTripBesideItsAnchors() {
        let trip = Self.trip("reise")
        let names = trip.assets.map(\.rawValue)
        var ledger = Self.played([trip])
        let halves = [Self.trip("x", photos: Array(names[..<10]), id: AlbumistID("half-1")),
                      Self.trip("x", photos: Array(names[10...]), id: AlbumistID("half-2"))]
        let other = Self.trip("x", photos: (0..<12).map { "nachbar-\($0)" }, id: trip.id)
        let decisions = ledger.taps(halves + [other], in: FilmTrips(halves + [other]))
        #expect(decisions == [.play(claims: false), .play(claims: false), .play(claims: true)])
        #expect(ledger.used(on: Self.here) == 2)
        let again = ledger.taps(halves + [other, trip], in: FilmTrips(halves + [other]))
        #expect(again == Self.each(.play(claims: false), 4))
        #expect(Set(ledger.slots.map(\.trip)).count == 2, "one key per trip")
    }

    /// A trip without a photo shows nothing and takes no free film; a trip handed over by its id
    /// alone counts with its photos in the analysis, so its slot keeps their anchors (Fable K5).
    @Test func aTripWithoutPhotosTakesNothingAndOneByItsIdAloneKeepsItsAnchors() throws {
        var ledger = FreeFilmLedger()
        let empty = FilmTrip(id: AlbumistID("leer"), assets: [])
        let first = ledger.taps([empty], in: FilmTrips([empty]))
        #expect(first == [.play(claims: false)])
        #expect(ledger.slots.isEmpty)
        #expect(FilmGate.offer([empty], in: FilmTrips([empty]), ledger: ledger, device: Self.here, purchase: .locked) == nil)
        let rome = Self.trip("rom")
        let byID = FilmTrip(id: rome.id, assets: [])
        let played = ledger.taps([byID], in: FilmTrips([rome]))
        #expect(played == [.play(claims: true)])
        let slot = try #require(ledger.slots.first)
        #expect(slot.anchors.count == FreeFilmLedger.anchorCount)
        let later = Self.trip("rom", photos: ["rom-early"] + rome.assets.map(\.rawValue))
        let again = ledger.tapsAlone([later])
        #expect(again == [.play(claims: false)], "a new id: the anchors find it")
    }

    /// A known limit (`docs/KNOWN_LIMITATIONS.md` with the app): a part of a played trip with
    /// none of its anchors and a new id (only some photos to be seen, iCloud offline) counts as a
    /// trip of its own; the whole trip, back again, is free.
    @Test func aPartWithoutAnchorsCountsAsATripOfItsOwn() {
        let trip = Self.trip("reise", 40)
        var ledger = Self.played([trip])
        let anchors = Set(FreeFilmLedger.anchors(of: trip.assets))
        let part = Self.trip("x", photos: trip.assets.map(\.rawValue).filter { !anchors.contains(FreeFilmLedger.anchor(AssetID($0))) })
        let decisions = ledger.tapsAlone([part, trip])
        #expect(decisions == [.play(claims: true), .play(claims: false)])
        #expect(ledger.used(on: Self.here) == 2)
    }

    // MARK: Slots are never given back (B3)

    /// A trip that is gone for a while (another selection of photos, day trips off, access taken
    /// away, an analysis that stopped) keeps its slot used, and plays again when it is back.
    @Test func aTripThatIsGoneForAWhileKeepsItsSlotAndPlaysWhenBack() {
        let trips = ["a", "b", "c", "d"].map { Self.trip($0) }
        var ledger = Self.played([trips[0]], among: trips)
        #expect(ledger.remaining(on: Self.here) == 2)
        let gone = ledger.taps(Array(trips.dropFirst()), in: FilmTrips(Array(trips.dropFirst())))
        #expect(gone == [.play(claims: true), .play(claims: true), .unlock])
        let back = ledger.taps([trips[0]], in: FilmTrips(trips))
        #expect(back == [.play(claims: false)])
        ledger.admit(trips[0], in: FilmTrips([]), device: Self.here, purchase: .locked)
        #expect(ledger.remaining(on: Self.here) == 0, "an empty analysis frees nothing")
    }

    // MARK: A new iPhone (B4)

    /// Set up from a backup, the new iPhone has the count but none of the photo ids: three free
    /// films again. Should the photos keep their ids, the trips played before stay free.
    @Test func aNewIPhoneGetsThreeFreeFilmsAgain() {
        let old = ["a", "b", "c"].map { Self.trip($0) }
        var ledger = Self.played(old)
        #expect(ledger.remaining(on: Self.newPhone) == 3)
        let new = ["x", "y", "z", "w"].map { Self.trip($0) }
        let shelf = FilmTrips(new + old)
        let onTheNewPhone = ledger.taps(new + [old[0]], in: shelf, device: Self.newPhone)
        #expect(onTheNewPhone == Self.each(.play(claims: true), 3) + [.unlock, .play(claims: false)])
        #expect(ledger.remaining(on: Self.here) == 0, "the old iPhone's count is unchanged")
        // Its mark unreadable for a moment: every slot counts, nothing is won by it.
        #expect(ledger.used(on: nil) == 6)
        var unmarked = FreeFilmLedger()
        unmarked.admit(new[0], in: shelf, device: nil, purchase: .locked)
        #expect(unmarked.used(on: Self.here) == 1)
        #expect(unmarked.used(on: Self.newPhone) == 1)
    }
}

/// B5: what makes a trip a sample trip.
@Suite("Sample trips never use a free film (B5)")
struct SampleTripTests {
    static let specs = SampleLibrary.specs()

    @Test func aTripOfSamplePhotosIsASampleTripWithoutTheWrittenDownList() throws {
        let rome = Self.specs.prefix(14).map { SampleLibrary.Seen(filename: $0.filename, created: $0.date) }
        #expect(SampleLibrary.isSampleTrip(rome))
        #expect(!SampleLibrary.isSampleTrip([]))
    }

    @Test func oneOwnPhotoMakesItTheUsersTrip() throws {
        let spec = try #require(Self.specs.first)
        let sample = SampleLibrary.Seen(filename: spec.filename, created: spec.date)
        let own = SampleLibrary.Seen(filename: "IMG_0001.HEIC", created: spec.date)
        #expect(!SampleLibrary.isSampleTrip([sample, own]))
        let similarName = SampleLibrary.Seen(filename: spec.filename.replacingOccurrences(of: ".jpg", with: " 2.jpg"), created: spec.date)
        #expect(!SampleLibrary.isSampleTrip([sample, similarName]))
        let otherDate = SampleLibrary.Seen(filename: spec.filename, created: spec.date.addingTimeInterval(60))
        #expect(!SampleLibrary.isSampleTrip([otherDate]))
        #expect(!SampleLibrary.isSampleTrip([SampleLibrary.Seen(filename: nil, created: spec.date)]))
    }

    /// The quick test by date: a sample photo's date within the second passes, anything else not.
    @Test func theQuickTestByDate() throws {
        for spec in Self.specs {
            #expect(SampleLibrary.mayBeSample(created: spec.date))
            #expect(SampleLibrary.mayBeSample(created: spec.date.addingTimeInterval(0.6)))
            #expect(SampleLibrary.mayBeSample(created: spec.date.addingTimeInterval(-0.6)))
        }
        let spec = try #require(Self.specs.first)
        #expect(!SampleLibrary.mayBeSample(created: nil))
        #expect(!SampleLibrary.mayBeSample(created: Date(timeIntervalSince1970: 0)))
        let times = Set(Self.specs.map { $0.date.timeIntervalSinceReferenceDate })
        let off = spec.date.addingTimeInterval(1.5)
        #expect(SampleLibrary.mayBeSample(created: off) == times.contains { abs($0 - off.timeIntervalSinceReferenceDate) < 1 })
        // Every sample photo passes the quick test; a photo that fails it is never a sample photo.
        for spec in Self.specs {
            let seen = SampleLibrary.Seen(filename: spec.filename, created: spec.date)
            #expect(!SampleLibrary.isSample(seen) || SampleLibrary.mayBeSample(created: seen.created))
        }
    }
}
