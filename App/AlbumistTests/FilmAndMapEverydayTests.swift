import Foundation
import Testing
import AlbumistCore
import AlbumistMap
@testable import Albumist

/// What the code check of 31.12.2026 found in the film's and the map's screens (BEFUNDE Z823, Z836). The film's own rules are tested on
/// Linux (`FilmEverydayTests`); here what only the app's classes do.
@Suite("Film and map: everyday finds of the code check", .serialized)
@MainActor
struct FilmAndMapEverydayTests {
    /// Counts what a starter did.
    final class Count {
        var asked = 0, played = 0
    }

    /// „Nochmal“ and then ✕ within the second it takes: the film stays closed, however far the gate was.
    @Test(arguments: [0, 1, 2]) func aFilmClosedMeanwhileStaysClosed(timesWanted: Int) async {
        let films = PurchasesFilmsTests(), purchases = films.purchases(films.freshDefaults()), starter = FilmStarter(), count = Count()
        let request = FilmRequest(title: "Rom", when: "Mai 2025", facts: FilmFacts(days: 3, places: 1, photos: 12), stops: [], home: nil,
                                  captions: [], given: [])
        await withCheckedContinuation { done in
            starter.start({ request }, purchases: purchases, isWanted: {
                count.asked += 1
                return count.asked <= timesWanted
            }, answered: { done.resume() }, play: { _ in count.played += 1 })
        }
        #expect(count.played == (timesWanted == 2 ? 1 : 0))
        #expect(!starter.starting && starter.unlock == nil && !starter.waitNote)
    }

    /// A film closed in mid-flight keeps its pictures packed: a memory warning unpacks none of them.
    @Test func aClosedFilmTakesNoMemoryBack() {
        let ground = FilmSnapshotGround.shared
        defer { ground.clear() }
        let camera = FilmCamera(center: GeoCoordinate(latitude: 41.9, longitude: 12.5), distance: 4_000, pitch: 0, heading: 0)
        let shots = [FilmGroundShot(camera: camera, lens: FilmLens(width: 402, height: 874), from: 1, until: 5)]
        ground.setForTesting(shots, pictures: [0: .init(data: Data([0]), isAside: true, zoom: 1, beside: .zero)])
        ground.follow(2)
        #expect(!ground.isComplete, "playing, it unpacks what it shows")
        ground.rest()
        ground.makeRoom()
        #expect(ground.isComplete && ground.images.isEmpty && ground.pictures.count == 1)
    }

    /// A place chosen on the globe shows its photos, the whole trip's pin all of them again.
    @Test func theWholeTripsPinShowsAllItsPhotos() {
        #expect(EarthTripSheet.place(of: 2, in: [.init(name: "Rom", main: 0, indices: [0, 1]), .init(name: "Neapel", main: 2, indices: [2])]) == 1)
        #expect(EarthTripSheet.place(of: nil, in: [.init(name: "Rom", main: 0, indices: [0, 1]), .init(name: "Neapel", main: 2, indices: [2])]) == nil)
        #expect(EarthTripSheet.place(of: 0, in: [.init(name: "Rom", main: 0, indices: [0])]) == nil)
    }

    /// A map left open while an analysis ends is made anew before a film starts from it, and only then.
    @Test func aMapKnowsWhenTheAnalysisWentOn() async throws {
        let library = AppModelUndoNoteTests(), folder = library.temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: folder) }
        let model = try library.makeModel(in: folder).model, map = WorldMapData()
        await map.load(model)
        #expect(await map.upToDate(model) === map)
        model.setFactsForTesting([])
        #expect(await map.upToDate(model) !== map)
    }
}
