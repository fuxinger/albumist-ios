import Foundation
import Testing
@testable import AlbumistEngine
@testable import AlbumistCore
import AlbumistStore
import AlbumistTestSupport

/// The user turned down a trip, and photos that come later (from another device, taken at home on a day between) make two of it: one part
/// kept the id and stayed away, the other was suggested, though it holds nothing but photos they had turned down (second check of bug
/// package 3, K2). Split by hand, the other part is suggested as before.
@Suite("Z703: a trip the user did not want stays away as a whole when it falls apart")
struct DeclinedTripPartsTests {
    typealias Base = DeclinedTripTests

    /// Twelve days in Rome without a photo on the sixth: one trip of 220 photos, and at home in Munich on that day: 100 and 120.
    struct Fall {
        var w: Base.World
        var whole: [AssetSnapshot]
        var apart: [AssetSnapshot]
    }

    static func fall() async throws -> Fall {
        let w = try Base.world(), split = DeclinedPhotosTests.split(w), day = Fixture.date("2026-05-17 00:00")
        let whole = split.home + split.trip.filter { !DateInterval(start: day, duration: 86_400).contains($0.creationDate!) }
        #expect(whole.count == split.home.count + 220)
        let atHome = [8, 12, 16, 20].map { hour in
            AssetSnapshot(id: AssetID("home\(hour)"), kind: .image, creationDate: day.addingTimeInterval(Double(hour) * 3_600),
                          location: Fixture.Places.munichHome)
        }
        await w.reader.set(assets: whole)
        return Fall(w: w, whole: whole, apart: whole + atHome)
    }

    /// One trip on screen, which the user does not want.
    static func declined(_ f: Fall) async throws -> AlbumProposal {
        let trip = try #require(try await Base.trips(f.w).open.first)
        #expect(trip.assetIDs.count == 220)
        try await f.w.store.addOverride(.notNow(trip))
        return trip
    }

    static func trips(_ w: Base.World, runs: Int = 1) async throws -> (open: [Int], dismissed: [Int]) {
        for _ in 0..<runs { _ = try await w.pipeline.run() }
        return try await DeclinedPhotosTests.trips(w)
    }

    @Test func bothPartsStayAway() async throws {
        let f = try await Self.fall(), trip = try await Self.declined(f)
        await f.w.reader.set(assets: f.apart)
        for _ in 1...3 { #expect(try await Self.trips(f.w) == ([], [100, 120])) }
        // Said once, of the part's own photos.
        let words = try await f.w.store.overrides()
        #expect(words.count == 2 && words.compactMap(\.photos?.count).sorted() == [100, 220] && words.allSatisfy { $0.decision == .rejectProposal })
        // One trip again when the photos at home go, and two once more.
        await f.w.reader.set(assets: f.whole)
        #expect(try await Base.trips(f.w).dismissed.map(\.id) == [trip.id])
        await f.w.reader.set(assets: f.apart)
        #expect(try await Self.trips(f.w) == ([], [100, 120]))
        #expect(try await f.w.store.overrides().count == 2)
    }

    /// The other part is taken back by itself, and stays when the analysis runs again.
    @Test func theOtherPartTakenBack() async throws {
        let f = try await Self.fall()
        _ = try await Self.declined(f)
        await f.w.reader.set(assets: f.apart)
        let part = try #require(try await Base.trips(f.w).dismissed.first { $0.assetIDs.count == 100 })
        try await f.w.store.takeBackNotNow([part.id])
        for _ in 1...3 { #expect(try await Self.trips(f.w) == ([100], [120])) }
        // One trip for a while, and two again: the user still wants it.
        await f.w.reader.set(assets: f.whole)
        _ = try await f.w.pipeline.run()
        await f.w.reader.set(assets: f.apart)
        #expect(try await Self.trips(f.w, runs: 2) == ([100], [120]))
    }

    /// „Rückgängig“ to the whole trip after the run has found and stored two (second check, M1): both are suggested again. What
    /// the user said was said of the whole.
    @Test func theWholeTripTakenBack() async throws {
        let f = try await Self.fall(), trip = try await Self.declined(f)
        await f.w.reader.set(assets: f.apart)
        #expect(try await Self.trips(f.w) == ([], [100, 120]))
        try await f.w.store.takeBackNotNow([trip.id])
        #expect(try await f.w.store.overrides().isEmpty)
        #expect(try await Self.trips(f.w, runs: 2) == ([100, 120], []))
    }

    /// Photos of a second device split the trip the user does not want and close the gap to the next one, which was open or chosen: that one
    /// is as they left it, however many photos it gets of the other (second check, S2).
    @Test(arguments: [false, true]) func theNextTripIsStillSuggested(_ chosen: Bool) async throws {
        let w = try Base.world(), split = DeclinedPhotosTests.split(w), rome = Fixture.Places.rome
        let day = { (text: String) in Fixture.date("\(text) 00:00") }
        func photos(_ name: String, _ date: String, _ count: Int, at place: GeoCoordinate) -> [AssetSnapshot] {
            (0..<count).map { AssetSnapshot(id: AssetID("\(name)-\(date)-\($0)"), kind: .image,
                                            creationDate: day(date).addingTimeInterval(28_800 + Double($0) * 1_800), location: place) }
        }
        let home = split.home.filter { !(day("2026-05-12")...day("2026-06-05")).contains($0.creationDate!) }
        let declined = split.trip.filter { $0.creationDate! < day("2026-05-20") }
        let next = photos("b", "2026-06-01", 12, at: rome) + photos("b", "2026-06-02", 12, at: rome)
        await w.reader.set(assets: home + declined + next)
        let first = try await Base.trips(w).open
        #expect(first.map(\.assetIDs.count).sorted() == [24, 160])
        let trip = try #require(first.first { $0.assetIDs.count == 160 }), other = try #require(first.first { $0.assetIDs.count == 24 })
        try await w.store.addOverride(.notNow(trip))
        if chosen {
            let decision = ProposalDecision.createNew(title: "Rom", folderPath: other.folderPath)
            try await w.store.setValue([other.id: decision], forKey: AnalysisPipeline.Key.decisions)
        }
        _ = try await w.pipeline.run()
        let without17 = declined.filter { !DateInterval(start: day("2026-05-17"), duration: 86_400).contains($0.creationDate!) }
        let between = ["2026-05-22", "2026-05-25", "2026-05-28"].flatMap { photos("n", $0, 2, at: rome) }
        await w.reader.set(assets: home + without17 + photos("home", "2026-05-17", 24, at: Fixture.Places.munichHome) + between + next)
        for _ in 1...2 {
            let now = try await Base.trips(w)
            #expect(now.open.map(\.id) == [other.id] && now.open[0].assetIDs.count == 70 && now.dismissed.map(\.id) == [trip.id])
        }
        #expect(try await w.store.overrides().count == 1)
    }

    /// „In Rom bin ich öfter“ makes two of a trip the user does not want, without any new photo: they did it, as in the workshop.
    @Test func aChangeOfTheirPlaces() async throws {
        let w = try Base.world(), split = DeclinedPhotosTests.split(w)
        let naples = GeoCoordinate(latitude: 40.8518, longitude: 14.2681), florence = GeoCoordinate(latitude: 43.7696, longitude: 11.2558)
        let photos = (12...23).flatMap { number in
            (0..<15).map { AssetSnapshot(id: AssetID("t\(number)-\($0)"), kind: .image, creationDate:
                                            Fixture.date("2026-05-\(number) 08:00").addingTimeInterval(Double($0) * 1_800),
                                         location: number < 15 ? naples : number < 20 ? Fixture.Places.rome : florence) }
        }
        await w.reader.set(assets: split.home + photos)
        let trip = try #require(try await Base.trips(w).open.first)
        #expect(trip.assetIDs.count == 180)
        try await w.store.addOverride(.notNow(trip))
        _ = try await w.pipeline.run()
        let often = RecurringPlaceAnswers().answering(true, at: Fixture.Places.rome, name: "Rom", date: Fixture.date("2026-06-30 12:00"))
        try await w.pipeline.setRecurringPlaceAnswers(often)
        _ = try await w.pipeline.resuggest()
        #expect(try await DeclinedPhotosTests.trips(w) == ([45], [60]))
        #expect(try await Self.trips(w, runs: 2) == ([45], [60]))
    }

    /// The user split it by hand: the other part is suggested, now and later, as before.
    @Test func splitByHand() async throws {
        let f = try await Self.fall()
        _ = try await Self.declined(f)
        try await f.w.pipeline.setTripCorrections(TripCorrections().splitting(at: Fixture.date("2026-05-18 00:00")))
        for _ in 1...3 { #expect(try await Self.trips(f.w) == ([100], [120])) }
        // Photos at home between them change nothing of it.
        await f.w.reader.set(assets: f.apart)
        #expect(try await Self.trips(f.w, runs: 2) == ([100], [120]))
    }

    /// The run stored two trips and was paused before the suggestions: the user turns down the one still on screen.
    @Test func notNowOnTheWholeTripAfterAPausedRun() async throws {
        let f = try await Self.fall(), w = f.w
        let trip = try #require(try await Base.trips(w).open.first)
        await w.reader.set(assets: f.apart)
        let control = AnalysisRunControl()
        await w.pipeline.setStopPointProbe { if $0 == .suggestionsBeforeSaving { control.pause() } }
        #expect(try await w.pipeline.run(control: control).pausedBecause == .userPaused)
        await w.pipeline.setStopPointProbe(nil)
        #expect(try await DeclinedPhotosTests.trips(w) == ([220], []))
        try await w.store.addOverride(.notNow(trip))
        #expect(try await Self.trips(w, runs: 2) == ([], [100, 120]))
    }

    /// The same while the run that found two trips looks at the pictures.
    @Test func notNowOnTheWholeTripWhileTheRunLooksAtPhotos() async throws {
        let f = try await Self.fall(), store = f.w.store
        let trip = try #require(try await Base.trips(f.w).open.first)
        await f.w.reader.set(assets: f.apart)
        let tapped = Locked<Task<Void, any Error>?>(nil)
        _ = try await f.w.pipeline.run(onProgress: { progress in
            guard progress.stage == .content else { return }
            tapped.withLock { task in if task == nil { task = Task { try await store.addOverride(.notNow(trip)) } } }
        })
        try await tapped.withLock { $0 }?.value
        #expect(try await DeclinedPhotosTests.trips(f.w) == ([], [100, 120]))
    }

    /// „Rückgängig“ just before the suggestions are stored: nothing is kept of the word for the other part, and the next run suggests both.
    @Test func takenBackWhileTheSuggestionsAreMade() async throws {
        let f = try await Self.fall()
        _ = try await Self.declined(f)
        await f.w.reader.set(assets: f.apart)
        let word = try #require(try await f.w.store.overrides().first), store = f.w.store
        let taken = Locked(false)
        await f.w.pipeline.setStopPointProbe { point in
            guard point == .suggestionsBeforeSaving, taken.withLock({ defer { $0 = true }; return !$0 }) else { return }
            let done = DispatchSemaphore(value: 0)
            Task.detached { try? await store.changeOverrides(removing: [word.id]); done.signal() }
            done.wait()
        }
        _ = try await f.w.pipeline.run()
        #expect(taken.withLock { $0 })
        #expect(try await store.overrides().isEmpty)
        #expect(try await Self.trips(f.w) == ([100, 120], []))
    }

    /// The album was deleted in Photos: the other part is „Nicht jetzt“, which the user can take back („Abgelehnte Vorschläge wieder zeigen“),
    /// also when the photos that made two of it are out of sight for a while (second check, M2). The same where an older build noticed it,
    /// whose word names no photos (K3 of its second round).
    @Test(arguments: [false, true]) func anAlbumDeletedInPhotos(_ olderBuild: Bool) async throws {
        let f = try await Self.fall(), w = f.w
        let trip = try #require(try await Base.trips(w).open.first)
        try await w.store.saveManagedAlbums([DeclinedPhotosTests.album(of: trip)])
        try await DeclinedPhotosTests.checkAlbums(w)
        #expect(try await w.store.overrides().map(\.decision) == [.doNotRecreateAlbum])
        if olderBuild {
            var word = try #require(try await w.store.overrides().first)
            word.photos = nil
            try await w.store.addOverride(word)
        }
        await w.reader.set(assets: f.apart)
        #expect(try await Self.trips(w, runs: 2) == ([], [100, 120]))
        let words = try await w.store.overrides()
        #expect(words.count == 2 && Set(words.map(\.decision)) == [.doNotRecreateAlbum, .rejectProposal])
        #expect(words.first { $0.partOf == nil }?.photos?.count == 220)
        try await w.store.takeBackNotNow(nil)
        #expect(try await Self.trips(w).open.count == 1)
        let open = try await DeclinedPhotosTests.trips(w)
        await w.reader.set(access: .limited)
        await w.reader.set(assets: f.whole)
        _ = try await w.pipeline.run()
        await w.reader.set(access: .full)
        await w.reader.set(assets: f.apart)
        #expect(try await Self.trips(w, runs: 2) == open)
    }

    /// What goes and what changes when the user takes „Nicht jetzt“ back.
    @Test func takingBack() {
        func word(_ id: String, _ photos: [AssetID]?, partOf: String? = nil, albumDeleted: Bool = false) -> UserOverride {
            UserOverride(id: AlbumistID(id), scope: .source(AlbumistID("s" + id)), decision: albumDeleted ? .doNotRecreateAlbum : .rejectProposal,
                         createdAt: Date(timeIntervalSince1970: 7), photos: photos, partOf: partOf.map { AlbumistID($0) })
        }
        func back(_ sources: [String]?, _ words: [UserOverride]) -> (changed: [String: [AssetID]?], removed: Set<String>) {
            let change = UserOverride.takingBackNotNow(sources.map { Set($0.map { AlbumistID("s" + $0) }) }, in: words)
            return (Dictionary(uniqueKeysWithValues: change.changed.map { ($0.id.rawValue, $0.photos) }), Set(change.removed.map(\.rawValue)))
        }
        // A trip, a part of it, and a part of that; and another trip.
        let whole = word("a", ["1", "2", "3", "4"]), part = word("b", ["3", "4"], partOf: "a"), piece = word("c", ["4"], partOf: "b")
        let other = word("d", ["9"])
        let all = [piece, other, part, whole]
        #expect(back(["a"], all) == ([:], ["a", "b", "c"]))
        #expect(back(["b"], all) == (["a": ["1", "2"]], ["b", "c"]))
        #expect(back(["c"], all) == (["a": ["1", "2", "3"], "b": ["3"]], ["c"]))
        #expect(back(["d"], all) == ([:], ["d"]) && back(["x"], all) == ([:], []))
        #expect(back(nil, all) == ([:], ["a", "b", "c", "d"]))
        // An album deleted in Photos is not taken back, but its part is; and a word of an older build names no photos.
        #expect(back(nil, [word("a", ["1", "3"], albumDeleted: true), part]) == (["a": ["1"]], ["b"]))
        #expect(back(["b"], [word("a", nil), part]) == ([:], ["b"]))
    }

    /// Without a word, or with an album, nothing is said of a part.
    @Test func aTripTheUserDidNotTurnDown() async throws {
        let f = try await Self.fall()
        _ = try await f.w.pipeline.run()
        await f.w.reader.set(assets: f.apart)
        #expect(try await Self.trips(f.w, runs: 2) == ([100, 120], []))
        #expect(try await f.w.store.overrides().isEmpty)
    }

    /// Which trips count as a part: at least half photos of a trip on screen that is not wanted.
    @Test func whatIsAPart() {
        typealias Reference = TripIdentityReferenceTests
        let whole = Reference.trip(Array(1..<101)), other = Reference.trip(Array(200..<220))
        let first = Reference.trip(Array(1..<61)), second = Reference.trip(Array(61..<101))
        let word = UserOverride(id: AlbumistID("word"), scope: .source(whole.id), decision: .rejectProposal, createdAt: Date(timeIntervalSince1970: 7),
                                photos: whole.geotaggedAssetIDs)
        func proposal(_ trip: Trip) -> AlbumProposal {
            AlbumProposal(id: trip.id, kind: .trip, title: "Reise", assetIDs: Set(trip.geotaggedAssetIDs))
        }
        func parts(_ trips: [Trip], shown: [Trip] = [whole, other], overrides: [UserOverride] = [word],
                   albums: Set<AlbumistID> = []) -> [UserOverride] {
            TripIdentity.otherPartsDeclined(trips, shown: shown.map(proposal), known: [whole, other].map { TripIdentity($0) }, overrides, albums: albums)
        }
        // `first` begins with the photo the whole trip began with: it has its id.
        #expect(first.id == whole.id)
        let found = parts([first, second, other])
        #expect(found.map(\.partOf) == [word.id] && found.map(\.scope) == [.source(second.id)])
        #expect(found[0].photos == second.geotaggedAssetIDs.sorted() && found[0].createdAt == word.createdAt)
        // The word of an older build gets the photos it was said of, else the part could not be taken back by itself.
        var older = word
        older.photos = nil
        let both = parts([first, second, other], overrides: [older])
        #expect(both.map(\.id).first == word.id && both.map(\.photos) == [whole.geotaggedAssetIDs.sorted(), found[0].photos])
        #expect(both.map(\.partOf) == [nil, word.id])
        // As many photos the user never saw are still that trip, more are another one.
        #expect(parts([first, Reference.trip(Array(61..<141))]).first?.photos == second.geotaggedAssetIDs.sorted())
        #expect(parts([first, Reference.trip(Array(61..<142))]).isEmpty)
        #expect(parts([first, second], overrides: []).isEmpty)
        // An album of the part, or of the whole trip, which then is not unwanted whatever was said.
        #expect(parts([first, second], albums: [second.id]).isEmpty && parts([first, second], albums: [whole.id]).isEmpty)
        // The user saw the part by itself, and took it back.
        #expect(parts([first, second], shown: [first, second]).isEmpty)
        #expect(parts([first, second], shown: []).isEmpty)
    }
}
