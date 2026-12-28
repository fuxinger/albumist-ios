import Foundation
import Testing
@testable import AlbumistCore
@testable import AlbumistEngine
import AlbumistTestSupport

/// A157: the rules S1 to S4 one by one, on results made by hand: what each of them asks at its edge. A library with a year of
/// photos (`SelfCheckTests`) meets few of these edges, so 17 damaged versions of the rules went unnoticed there.
struct SelfCheckRuleTests {
    static let start = Fixture.date("2025-05-03 10:00")
    static let settings = OrganizationSettings.default.trips

    /// A photo an hour after the one before, in Rome.
    static func photos(_ count: Int, bursts: [String?] = []) -> [AssetFacts] {
        (0..<count).map { n in
            var asset = AssetSnapshot(id: AssetID("p\(n)"), creationDate: start.addingTimeInterval(Double(n) * 3_600), location: Fixture.Places.rome)
            asset.burstIdentifier = bursts.indices.contains(n) ? bursts[n] : nil
            return AssetFacts(asset: asset)
        }
    }

    static func trip(_ photos: [AssetFacts], kind: TripKind = .weekendTrip) -> Trip {
        Trip(id: AlbumistID("trip"), start: photos.first?.asset.creationDate ?? start, end: photos.last?.asset.creationDate ?? start,
             geotaggedAssetIDs: photos.map(\.id), inferredAssetIDs: [], centroid: Fixture.Places.rome,
             maxDistanceFromHomeMeters: 700_000, distinctStops: 1, kind: kind)
    }

    static func album(_ id: String, _ photos: Set<AssetID>, optional: Set<AssetID> = []) -> AlbumProposal {
        var album = AlbumProposal(id: AlbumistID(id), kind: .trip, title: "Rom", folderPath: ["Reisen", "Italien"], assetIDs: photos)
        album.optionalAssetIDs = optional
        return album
    }

    static func snapshot(_ proposals: [AlbumProposal] = [], standIns: [StandIn] = []) -> ProposalSnapshot {
        var snapshot = ProposalSnapshot(generatedAt: start, scope: .all, proposals: proposals, matches: [:])
        snapshot.standIns = standIns
        return snapshot
    }

    static func gaps(_ photos: [AssetFacts], in snapshot: ProposalSnapshot = snapshot(), kind: TripKind = .weekendTrip, settings: TripSettings = settings,
                     kept: [String] = []) -> [SelfCheckRules.TripGap] {
        SelfCheckRules.tripsWithoutAlbum(snapshot, trips: [trip(photos, kind: kind)], facts: photos, settings: settings,
                                         kept: Set(kept.map { AlbumistID($0) }))
    }

    // MARK: S1

    /// As many shots as an album needs, no fewer; a burst is one shot.
    @Test func aTripIsBigEnoughFromTheSmallestAlbumOn() {
        let enough = Self.settings.minShots
        #expect(Self.gaps(Self.photos(enough)).map(\.held) == [0])
        #expect(Self.gaps(Self.photos(enough - 1)).isEmpty)
        #expect(Self.gaps(Self.photos(enough, bursts: ["b", "b"])).isEmpty)
        #expect(Self.gaps(Self.photos(enough + 1, bursts: ["b", "b"])).count == 1)
    }

    @Test func aDayTripCountsOnlyWhenTheyAreOn() {
        var off = Self.settings
        off.includeDayTrips = false
        let photos = Self.photos(10)
        #expect(Self.gaps(photos, kind: .dayTrip).count == 1 && Self.gaps(photos, kind: .dayTrip, settings: off).isEmpty)
        #expect(Self.gaps(photos, settings: off).count == 1)
    }

    @Test func whatTheUserKeptIsNotAsked() {
        #expect(Self.gaps(Self.photos(10), kept: ["trip"]).isEmpty && Self.gaps(Self.photos(10), kept: ["another"]).count == 1)
    }

    /// The albums that stand for a trip hold its photos together; what they claim does not count, only what they hold.
    @Test func whatStandsForATripHoldsItsPhotos() {
        let photos = Self.photos(10), all = Set(photos.map(\.id)), nine = all.subtracting(["p9"])
        func standing(_ id: String) -> StandIn {
            StandIn(area: .places, suggestion: AlbumistID(id), dropped: AlbumistID("trip"), assetIDs: all, reason: .routineVisit)
        }
        #expect(Self.gaps(photos, in: Self.snapshot([Self.album("town", all)], standIns: [standing("town")])).isEmpty)
        let lacking = Self.gaps(photos, in: Self.snapshot([Self.album("town", nine)], standIns: [standing("town")]))
        #expect(lacking.map(\.held) == [9] && lacking.first?.album == AlbumistID("town") && lacking.first?.isSuggestion == false)
        let two = Self.snapshot([Self.album("town", nine), Self.album("village", ["p9"])], standIns: [standing("town"), standing("village")])
        #expect(Self.gaps(photos, in: two).isEmpty)
        #expect(Self.gaps(photos, in: Self.snapshot(standIns: [standing("gone")])).map(\.held) == [0])
        // The town's album stays as the user chose it: it may lack a photo on purpose (Z650).
        let town = Self.snapshot([Self.album("town", nine)], standIns: [standing("town")])
        #expect(Self.gaps(photos, in: town, kept: ["town"]).isEmpty && Self.gaps(photos, in: town, kept: ["another"]).count == 1)
    }

    /// The town's album takes none of the photos the user ignored or excluded, so it lacks none of them: one weekend in Rome of
    /// which one was ignored said „Fehler in Albumist“ after every analysis (second check of 22.12.2026). The others count.
    @Test func whatTheUserLeftOutIsNotLacking() {
        let photos = Self.photos(10), nine = Set(photos.map(\.id)).subtracting(["p9"])
        let decisions = [UserOverride.Decision.ignoreAsset, .excludeFromAnalysis].map { UserOverride(scope: .asset("p9"), decision: $0) }
        func gaps(_ album: Set<AssetID>, _ decisions: [UserOverride]) -> [Int] {
            let standIn = StandIn(area: .places, suggestion: AlbumistID("town"), dropped: AlbumistID("trip"), assetIDs: nine, reason: .routineVisit)
            return SelfCheckRules.tripsWithoutAlbum(Self.snapshot([Self.album("town", album)], standIns: [standIn]), trips: [Self.trip(photos)], facts: photos,
                                                    settings: Self.settings, overrides: OverrideSet(decisions)).map { $0.photos - $0.held }
        }
        #expect(gaps(nine, []) == [1])
        for decision in decisions { #expect(gaps(nine, [decision]).isEmpty && gaps(nine.subtracting(["p8"]), [decision]) == [1]) }
    }

    // MARK: S2, S3

    /// Photos without a place are photos of a suggestion as well: it is not empty, and they must be in the library.
    @Test func photosWithoutAPlaceCount() {
        let only = Self.album("a", [], optional: ["p0"])
        #expect(SelfCheckRules.suggestionsWithoutPhotos(Self.snapshot([only, Self.album("b", [])])).map(\.rawValue) == ["b"])
        #expect(SelfCheckRules.suggestionsWithUnknownPhotos(Self.snapshot([only]), library: ["p0"]).isEmpty)
        #expect(SelfCheckRules.suggestionsWithUnknownPhotos(Self.snapshot([only]), library: ["p1"]).map(\.rawValue) == ["a"])
        #expect(SelfCheckRules.suggestionsWithUnknownPhotos(Self.snapshot([Self.album("a", ["p0", "p1"])]), library: ["p1"]).map(\.rawValue) == ["a"])
    }

    /// A match names an album; a folder is none.
    @Test func aFolderIsNoAlbum() {
        let inventory = CollectionInventory([CollectionSnapshot(id: "album", title: "Rom"), CollectionSnapshot(id: "folder", title: "Rom", kind: .folder)])
        func found(_ named: CollectionID) -> [String] {
            var snapshot = Self.snapshot([Self.album("a", ["p0"])])
            let id = AlbumistID("a")
            snapshot.matches[id] = MatchResult(proposalID: id, status: .newAlbumRequired, best: nil, alternatives: [], sameNameAlbums: [named], reasons: [])
            return SelfCheckRules.matchesWithUnknownAlbums(snapshot, inventory: inventory).map(\.rawValue)
        }
        #expect(found("album").isEmpty && found("folder") == ["a"] && found("gone") == ["a"])
    }

    /// What stands for photos exists, and holds them, those without a place included.
    @Test func whatStandsForPhotosExists() {
        func found(_ albums: [AlbumProposal]) -> [Int] {
            let standIn = StandIn(area: .places, suggestion: AlbumistID("town"), dropped: nil, assetIDs: ["p0", "p1", "p2"], reason: .placeOfTrip)
            return SelfCheckRules.standInsLackingPhotos(Self.snapshot(albums, standIns: [standIn])).map(\.missing)
        }
        #expect(found([]) == [3] && found([Self.album("town", ["p0"])]) == [2])
        #expect(found([Self.album("town", ["p0", "p1"], optional: ["p2"])]).isEmpty)
        // One that came through a messenger is not offered, and still the album's (E30-117): no false alarm.
        var forwarded = Self.album("town", ["p0"], optional: ["p1"])
        #expect(found([forwarded]) == [1])
        forwarded.unofferedAssetIDs = ["p2"]
        #expect(found([forwarded]).isEmpty)
    }

    /// An album kept as the user chose it, before home changed, stands for the photos of then: today's `StandIn` asks for
    /// others (second check of 22.12.2026). Any other album is still asked.
    @Test func whatTheUserChoseStandsForThePhotosOfThen() {
        let standIns = ["town", "village"].map {
            StandIn(area: .places, suggestion: AlbumistID($0), dropped: nil, assetIDs: ["p0", "p1", "p2"], reason: .placeOfTrip)
        }
        let snapshot = Self.snapshot([Self.album("town", ["p0"]), Self.album("village", ["p1"])], standIns: standIns)
        #expect(SelfCheckRules.standInsLackingPhotos(snapshot).count == 2)
        #expect(SelfCheckRules.standInsLackingPhotos(snapshot, kept: [AlbumistID("town")]).map(\.standIn.suggestion.rawValue) == ["village"])
        var input = SelfCheckInput(DerivedLibrary(), snapshot: snapshot, settings: .default)
        for (kept, count) in [([], 2), (["town"], 1), (["town", "village"], 0)] {
            input.kept = Set(kept.map { AlbumistID($0) })
            #expect(SelfCheck.findings(in: input)?.counts[.standInLacksPhotos] == count)
        }
    }

    // MARK: S4

    /// Two suggestions of one name are enough, in one folder only.
    @Test func twoOfOneNameAreEnough() {
        var elsewhere = Self.album("b", ["p1"])
        #expect(SelfCheckRules.sameNames(Self.snapshot([Self.album("a", ["p0"]), elsewhere])).map(\.count) == [2])
        elsewhere.folderPath = ["Reisen", "Schweiz"]
        #expect(SelfCheckRules.sameNames(Self.snapshot([Self.album("a", ["p0"]), elsewhere])).isEmpty)
    }

    static func misfits(namesCountry: Bool = true, _ change: (inout AlbumProposal) -> Void) -> [SelfCheckKind] {
        let photos = photos(10), end = start.addingTimeInterval(9 * 3_600)
        var trip = album("a", Set(photos.map(\.id)), optional: ["x", "y"])
        trip.dateRange = DateInterval(start: start, end: end)
        trip.coverAssetID = "p3"
        trip.reasons = [.photosInPlaceDuringPeriod(count: 10, place: "Rom", start: start, end: end), .inferredWithoutLocation(count: 2)]
        change(&trip)
        let dates = Dictionary(uniqueKeysWithValues: photos.map { ($0.id, $0.asset.creationDate ?? .distantPast) })
        return SelfCheckRules.misfits(trip, dates: dates, namesCountry: namesCountry, tripsFolder: "Reisen").map(\.kind)
    }

    @Test func aSoundTripFits() {
        #expect(Self.misfits { _ in }.isEmpty)
        #expect(Self.misfits(namesCountry: false) { $0.folderPath = ["Reisen"] }.isEmpty)
        #expect(Self.misfits { $0.coverAssetID = nil }.isEmpty)
        // A date read back from the database may differ in its last bit.
        #expect(Self.misfits { $0.dateRange = DateInterval(start: Self.start + 0.000_1, end: Self.start + 9 * 3_600) }.isEmpty)
    }

    @Test(arguments: [["Reisen"], ["Reisen", "Italien", "Rom"], ["Reisen", ""], ["Orte", "Italien"], []])
    func aTripLiesInTheFolderOfItsCountry(_ path: [String]) {
        #expect(Self.misfits { $0.folderPath = path } == [.folderDoesNotFit])
        #expect(Self.misfits(namesCountry: false) { $0.folderPath = ["Reisen", "Italien", "Rom"] } == [.folderDoesNotFit])
    }

    /// The folder of a country is made from the photos of the trip away from home: one at home, at the airport on the way out
    /// (E30-91 R4), names none, and the trip lies in „Reisen“ itself.
    @Test func aPhotoAtHomeNamesNoCountry() throws {
        func misfits(atHome: Bool) throws -> Int? {
            var photos = Self.photos(10)
            photos[0].place = PlaceComponents(isoCountryCode: "DE", country: "Deutschland", locality: "München")
            photos[0].placeSource = .gpsReverseGeocoded
            photos[0].atHome = atHome
            var album = Self.album("trip", Set(photos.map(\.id)))
            album.folderPath = [Labels(OrganizationSettings.default.titleLanguage).folder(for: .trips)]
            var input = SelfCheckInput(DerivedLibrary(), snapshot: Self.snapshot([album]), settings: .default)
            input.facts = photos
            return try #require(SelfCheck.findings(in: input)).counts[.folderDoesNotFit]
        }
        #expect(try misfits(atHome: false) == 1)
        #expect(try misfits(atHome: true) == 0)
    }

    /// Both ends of the dates and both numbers count, each alone.
    @Test func everyDateAndNumberCounts() {
        let (start, end, hour) = (Self.start, Self.start.addingTimeInterval(9 * 3_600), 3_600.0)
        #expect(Self.misfits { $0.dateRange = DateInterval(start: start - hour, end: end) } == [.datesDoNotFit])
        #expect(Self.misfits { $0.dateRange = DateInterval(start: start, end: end + hour) } == [.datesDoNotFit])
        #expect(Self.misfits { $0.dateRange = nil } == [.datesDoNotFit])
        func reason(_ count: Int, _ start: Date, _ end: Date) -> [SelfCheckKind] {
            Self.misfits { $0.reasons = [.photosInPlaceDuringPeriod(count: count, place: "Rom", start: start, end: end)] }
        }
        #expect(reason(10, start, end).isEmpty)
        #expect([reason(11, start, end), reason(10, start - hour, end), reason(10, start, end + hour)].allSatisfy { $0 == [.numbersDoNotFit] })
        #expect(Self.misfits { $0.reasons = [.inferredWithoutLocation(count: 1)] } == [.numbersDoNotFit])
    }

    // MARK: S5, S6

    /// A list and the ring may differ either way, the search and its list too.
    @Test func moreAndFewerBothCount() {
        #expect(SelfCheckViews.apart(searched: ["a", "b"], listed: ["b", "c", "d"]) == 3)
        let input = SelfCheckInput(DerivedLibrary(), snapshot: Self.snapshot(), settings: .default)
        func counts(_ views: SelfCheckViews, fully: Int = 0, total: Int = 0, ignored: Int = 0) -> [SelfCheckKind: Int] {
            var found = SelfCheckFindings(), input = input
            input.progress.fully = fully
            input.progress.total = total
            input.progress.ignored = ignored
            input.photos = total + ignored
            SelfCheck.compare(views, with: input, &found)
            return found.counts.filter { $0.value > 0 }
        }
        let views = SelfCheckViews(sorted: 3, unsorted: 4, ignored: 2)
        #expect(counts(views, fully: 3, total: 7, ignored: 2).isEmpty)
        #expect(counts(views, fully: 2, total: 6, ignored: 2) == [.sortedListDiffers: 1])
        #expect(counts(views, fully: 5, total: 9, ignored: 2) == [.sortedListDiffers: 2])
        #expect(counts(views, fully: 3, total: 6, ignored: 2) == [.unsortedListDiffers: 1])
        #expect(counts(views, fully: 3, total: 9, ignored: 2) == [.unsortedListDiffers: 2])
        #expect(counts(views, fully: 3, total: 7, ignored: 1) == [.ignoredListDiffers: 1])
        #expect(counts(views, fully: 3, total: 7, ignored: 4) == [.ignoredListDiffers: 2])
    }

    /// A second analysis that lacks a suggestion, has one more, or one with another photo, title or day differs; another cover
    /// Albumist picked by itself is no difference, and neither is another id for the same.
    @Test func whatASecondAnalysisMadeOtherwise() throws {
        func run(_ albums: [AlbumProposal], user: UInt64 = 1) -> SelfCheckRun {
            SelfCheckRun(SelfCheckInput(DerivedLibrary(), snapshot: Self.snapshot(albums), settings: .default), user: user, build: "1")
        }
        let rome = Self.album("rome", ["p0", "p1"]), other = Self.album("other", ["p2"])
        let before = run([rome, other])
        func found(_ albums: [AlbumProposal]) throws -> [String] {
            let differences = try #require(run(albums).differences(from: before))
            return [String(differences.count)] + differences.now.map(\.rawValue)
        }
        #expect(try found([other, rome]) == ["0"])
        #expect(try found([rome]) == ["1"] && found([]) == ["2"])
        #expect(try found([rome, other, Self.album("more", ["p3"])]) == ["1", "more"])
        var changed = rome
        changed.coverAssetID = rome.coverAssetID == "p1" ? "p0" : "p1"
        #expect(try found([changed, other]) == ["0"])
        changed.unofferedAssetIDs = ["p7"]
        #expect(try found([changed, other]) == ["1", "rome"], "not offered any more")
        changed.unofferedAssetIDs = nil
        changed.assetIDs = ["p0"]
        #expect(try found([changed, other]) == ["1", "rome"])
        changed = rome
        changed.optionalAssetIDs = ["p4"]
        #expect(try found([changed, other]) == ["1", "rome"])
        changed = rome
        changed.title = "Rom, Mai 2025"
        #expect(try found([changed, other]) == ["1", "rome"])
        // The same trip under another id: one, not two.
        #expect(try found([Self.album("anew", ["p0", "p1"]), other]) == ["1", "anew"])
        #expect(run([rome, other], user: 2).differences(from: before) == nil)
    }
}
