import Foundation
import Testing
@testable import AlbumistEngine
@testable import AlbumistCore
import AlbumistStore
import AlbumistTestSupport

/// An album Albumist made for a town before trips held all its photos stays as it is (Fuchs 22.12.2026, E30-116: „Bestehende
/// Alben bleiben unberührt“): no trip is added to it, and a trip with most of its photos still gets an album of its own
/// (second check of A178, B1 and B2).
@Suite("Old albums of places inside trips")
struct PlaceAlbumsStayTests {
    static let town = AlbumistID("town")

    static func ids(_ name: String, _ count: Int) -> Set<AssetID> { Set((0..<count).map { AssetID("\(name)\($0)") }) }

    static func trip(_ name: String, _ photos: Set<AssetID>) -> AlbumProposal {
        AlbumProposal(id: AlbumistID(name), kind: .trip, title: "Rom, \(name)", folderPath: ["Reisen", "Italien"], assetIDs: photos, reliability: .likely)
    }

    /// The trips matched beside the album "Rom" with `album`, recorded for `record`.
    static func matched(_ trips: [AlbumProposal], album: Set<AssetID>, record: AlbumistID = town, dismissed: [AlbumProposal] = [],
                        places: [AlbumistID: String] = [town: "Rom"]) -> [MatchStatus?] {
        let inventory = CollectionInventory([CollectionSnapshot(id: "rom", title: "Rom", assetIDs: album)])
        let matches = AnalysisPipeline.match(trips, dismissed: dismissed, against: inventory, overrides: OverrideSet(), assignments: [record: "rom"],
                                             placesInTrips: places, trips: trips.map(\.assetIDs))
        return trips.map { matches[$0.id]?.status }
    }

    /// The town is left out as part of one trip (rule 2, nothing kept back) or with several (kept back): the same. `counts`: the
    /// photos of the big trip in the album, all of it, and the small trip, which the album holds whole.
    @Test(arguments: [[60, 100, 10], [40, 40, 5], [45, 45, 10], [25, 25, 20], [30, 48, 0]], [true, false])
    func noTripIsAddedAndEachHasItsOwnAlbum(counts: [Int], keptBack: Bool) {
        let inAlbum = counts[0], big = counts[1], small = counts[2]
        let trips = [Self.trip("Mai", Self.ids("a", big)), Self.trip("Oktober", Self.ids("b", small))].filter { !$0.assetIDs.isEmpty }
        let all = trips.reduce(into: Set<AssetID>()) { $0.formUnion($1.assetIDs) }
        let place = AlbumProposal(id: Self.town, kind: .placeCollection(.locality), title: "Rom", assetIDs: all)
        let album = Self.ids("a", inAlbum).union(Self.ids("b", small))
        #expect(Self.matched(trips, album: album, dismissed: keptBack ? [place] : []).allSatisfy { $0 == .newAlbumRequired })
    }

    /// An album with exactly a trip's photos is that trip's too: the same photos never get a second one.
    @Test func anAlbumWithExactlyTheTripsPhotosIsItsAlbum() {
        #expect(Self.matched([Self.trip("Mai", Self.ids("a", 40))], album: Self.ids("a", 40)) == [.alreadyComplete])
    }

    /// Recorded for an ID no suggestion has today: a place's album when it has a place's name and photos of several trips. With
    /// photos of one trip only it may be that trip's own album, which the user named „Rom“.
    @Test func anAlbumOfAnUnknownRecord() {
        let trips = [Self.trip("Mai", Self.ids("a", 60)), Self.trip("Oktober", Self.ids("b", 10))]
        let old = AlbumistID("before")
        #expect(Self.matched(trips, album: Self.ids("a", 50).union(Self.ids("b", 5)), record: old) == [.newAlbumRequired, .newAlbumRequired])
        #expect(Self.matched(trips, album: Self.ids("a", 50), record: old) == [.extendable, .newAlbumRequired])
        #expect(Self.matched(trips, album: Self.ids("a", 50), record: old, places: [:]) == [.extendable, .newAlbumRequired])
        // A trip's own record stays its album.
        #expect(Self.matched(trips, album: Self.ids("a", 50), record: trips[0].id) == [.extendable, .newAlbumRequired])
    }

    /// Random old albums of towns with two to four trips, the last one still running when the album was made.
    @Test func randomOldAlbumsStayAsTheyAre() {
        var random = RandomLibraryTests.Seeded(state: 178)
        for _ in 0..<1000 {
            let trips = (0..<Int.random(in: 2...4, using: &random)).map { Self.trip("T\($0)", Self.ids("t\($0)-", Int.random(in: 10...80, using: &random))) }
            let last = trips[trips.count - 1].assetIDs.sorted { $0.rawValue < $1.rawValue }
            var album = Set(last.prefix(Int.random(in: 1...last.count, using: &random)))
            for trip in trips.dropLast() { album.formUnion(trip.assetIDs) }
            for (trip, status) in zip(trips, Self.matched(trips, album: album)) {
                // Complete in it only where the few photos of the others hardly count (the matcher's "same content").
                let same = Double(trip.assetIDs.intersection(album).count) / Double(trip.assetIDs.union(album).count)
                #expect(status == .newAlbumRequired || status == .alreadyComplete && same >= 0.9, "\(String(describing: status)) at \(same)")
            }
        }
    }

    /// The whole pipeline: which records count is worked out with the suggestions, stored with them, and read again when the
    /// albums are matched anew. The album "Rom" holds 30 of the 48 photos of a trip, made for the town or for the visits to it
    /// (towns off, or before E30-23).
    @Test(arguments: [true, false]) func theRecordOfTheTownOrOfTheVisitsProtectsTheAlbum(madeForTheTown: Bool) async throws {
        let rome = CountryFolderPipelineTests.romePhotos()
        let part = Set(rome.first.sorted { $0.rawValue < $1.rawValue }.prefix(30))
        let before = try HomePipelineTests().setup(HomePipelineTests.munichAndRome)
        var settings = before.settings
        settings.places.includesCities = madeForTheTown
        await before.pipeline.update(settings: settings)
        _ = try await before.pipeline.run()
        let id = try #require(try await before.pipeline.latestProposals()?.withheld.first { $0.title == "Rom" }?.id)

        let album = CollectionSnapshot(id: "album-rom", title: "Rom", assetIDs: part)
        let s = try HomePipelineTests().setup(HomePipelineTests.munichAndRome, inventory: CollectionInventory([album]))
        try await s.store.saveManagedAlbums([ManagedAlbumState(albumID: "album-rom", sourceID: id, lastKnownTitle: "Rom", lastKnownParentID: nil,
                                                               lastKnownMembers: part, addedByAlbumist: part, createdByAlbumist: true)])
        _ = try await s.pipeline.run()
        let run = try #require(try await s.pipeline.latestProposals()), rematched = try #require(try await s.pipeline.rematch())
        for snapshot in [run, rematched] {
            #expect(snapshot.placesInTrips[id] == "Rom")
            let trips = snapshot.proposals.filter { $0.kind == .trip }
            #expect(trips.count == 2 && trips.allSatisfy { snapshot.matches[$0.id]?.status == .newAlbumRequired })
            // The old album's photos still count as sorted.
            let place = try #require(snapshot.withheld.first { $0.title == "Rom" })
            #expect(snapshot.matches[place.id]?.best?.albumID == "album-rom")
        }
    }

    /// Suggestions stored by the version before have no such list.
    @Test func suggestionsStoredBeforeAreRead() throws {
        var snapshot = ProposalSnapshot(generatedAt: Date(timeIntervalSince1970: 0), scope: .all, proposals: [], matches: [:])
        snapshot.placesInTrips = [Self.town: "Rom"]
        let data = try JSONEncoder().encode(snapshot)
        #expect(try JSONDecoder().decode(ProposalSnapshot.self, from: data) == snapshot)
        var stored = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        stored["placesInTrips"] = nil
        let read = try JSONDecoder().decode(ProposalSnapshot.self, from: JSONSerialization.data(withJSONObject: stored))
        #expect(read.placesInTrips.isEmpty && read.generatedAt == snapshot.generatedAt)
    }
}
