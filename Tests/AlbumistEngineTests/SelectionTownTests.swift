import Foundation
import Testing
@testable import AlbumistEngine
import AlbumistCore
import AlbumistStore
import AlbumistTestSupport

/// The town of a raster cell asked for while Albumist saw only "Ausgewählte Fotos" (Z455).
///
/// Seed 510310120 of the random libraries: a trip lies where two towns meet, in one raster cell. The cell is asked for once,
/// for the photo nearest the middle of the photos looked up, and the answer is kept. With some of the photos that was
/// another photo than with all of them, so the trip was named after the other town („Basel“ instead of „München“) and lay
/// in the other country's folder, although all photos were there in the end.
@Suite("Towns asked for with a selection, then with all photos (Z455)")
struct SelectionTownTests {
    /// Two made-up towns 2 km apart in one 5 km cell, both sure to lie in Italy.
    static let middle = GeoCell(Fixture.Places.romeEast, sizeMeters: 5_000).center
    static let west = RandomLibraryTests.offset(middle, km: 1, bearing: 270)
    static let east = RandomLibraryTests.offset(middle, km: 1, bearing: 90)

    static func town(_ name: String) -> PlaceComponents {
        PlaceComponents(isoCountryCode: "IT", country: "Italy", administrativeArea: "Lazio", locality: name)
    }

    /// Everyday photos in Hamburg and one trip: three photos in the western town, twelve in the eastern one.
    static func library() -> (all: [AssetSnapshot], western: Set<AssetID>) {
        var library = LibraryBuilder()
        library.daily(from: "2025-01-01", to: "2025-06-30", at: RandomLibraryTests.homes[1], perDay: 1, everyNthDay: 2, hour: 18,
                      skipping: [("2025-04-10", "2025-04-13")])
        let western = library.daily(from: "2025-04-10", to: "2025-04-10", at: west, perDay: 3, hour: 10)
        library.daily(from: "2025-04-11", to: "2025-04-13", at: east, perDay: 4, hour: 10)
        return (library.assets, Set(western))
    }

    /// The trips' titles after the last run, and how often the geocoder was asked for the towns' cell in each run.
    /// `album`: after the first run Albumist made an album with these photos.
    static func trips(_ steps: [(LibraryAccess, [AssetSnapshot])], album: Set<AssetID> = []) async throws -> (titles: [String], asked: [Int]) {
        let geocoder = FakeGeocoder(answers: FakeGeocoder.defaultAnswers.filter { $0.1.locality == "München" }
            + [(west, town("Westdorf")), (east, town("Ostdorf"))])
        let store = try AlbumistStore(url: nil)
        let analysis = LibraryPropertyTests.Analysis(
            reader: InMemoryLibraryReader(assets: []), store: store, conditions: FakeConditions(pauseAfterChecks: nil),
            time: ManualTime(), clock: LibraryPropertyTests.Clock(Fixture.date("2025-07-15")), calendar: Fixture.calendar, geocoder: geocoder
        )
        var asked: [Int] = []
        for (access, assets) in steps {
            await analysis.reader.set(access: access)
            await analysis.reader.set(assets: assets)
            let before = geocoder.calls.count
            #expect(try await analysis.pipeline.run().isComplete)
            asked.append(geocoder.calls[before...].filter { GeoMath.distance($0, middle) < 5_000 }.count)
            if !album.isEmpty, asked.count == 1 {
                try await store.saveManagedAlbums([ManagedAlbumState(
                    albumID: CollectionID("made"), sourceID: AlbumistID("made"), lastKnownTitle: "Westdorf", lastKnownParentID: nil,
                    lastKnownMembers: album, addedByAlbumist: album, createdByAlbumist: true
                )])
            }
        }
        let proposals = try await analysis.outcome().map { Array($0.proposals.values) } ?? []
        return (proposals.filter { $0.kind == .trip }.map(\.title).sorted(), asked)
    }

    /// Both towns lie in one raster cell, so one of them names all photos of the trip.
    @Test func theTownsShareACell() {
        let cells = Set(Self.library().all.compactMap(\.location).filter { GeoMath.distance($0, Self.middle) < 5_000 }
            .map { GeoCell($0, sizeMeters: 5_000) })
        #expect(cells.count == 1)
    }

    @Test func aSelectionFirstNamesTheTripAsAllPhotosDo() async throws {
        let (all, western) = Self.library()
        let once = try await Self.trips([(.full, all)])
        #expect(once.titles == ["Ostdorf, April 2025"], "in one run \(once.titles)")
        let selection = all.filter { western.contains($0.id) }
        let stepwise = try await Self.trips([(.limited, selection), (.full, all), (.full, all)])
        #expect(stepwise.titles == once.titles)
        // Asked anew once, not in every run after it.
        #expect(stepwise.asked == [1, 1, 0])
    }

    /// A library that grows with full access keeps the answer it has: the names of its trips stay.
    @Test func aGrowingLibraryKeepsItsTowns() async throws {
        let (all, western) = Self.library()
        let grown = try await Self.trips([(.full, all.filter { western.contains($0.id) }), (.full, all)])
        #expect(grown.titles == ["Westdorf, April 2025"])
        #expect(grown.asked == [1, 0])
    }

    /// Photos in an album Albumist made keep their town: another one would suggest the album a second time.
    @Test func theTownOfAnAlbumStays() async throws {
        let (all, western) = Self.library()
        let kept = try await Self.trips([(.limited, all.filter { western.contains($0.id) }), (.full, all)], album: western)
        #expect(kept.titles == ["Westdorf, April 2025"])
        #expect(kept.asked == [1, 0])
    }
}
