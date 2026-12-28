#if ALBUMIST_OWNER
import Foundation
import Testing
import AlbumistCore
import AlbumistStore
import AlbumistTestSupport
@testable import Albumist

/// The parts of the big self-test that need Fuchs (A228), in the app: real albums after his tap, here in a made-up library, and the short
/// questions. What the trial may do and what it finds is tested on Linux (`OwnerAlbumTrialTests`, `OwnerQuestionsTests`).
@MainActor @Suite("Owner asks", .serialized)
struct OwnerAsksTests {
    /// Defaults and a folder only for one test.
    private struct Place {
        let name = "OwnerAsksTests-\(UUID().uuidString)"
        let defaults: UserDefaults
        let folder: URL

        init() throws {
            defaults = try #require(UserDefaults(suiteName: name))
            folder = FileManager.default.temporaryDirectory.appendingPathComponent(name, isDirectory: true)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        }

        @MainActor func albums() -> OwnerAlbums {
            let journal = folder.appendingPathComponent("journal.sqlite")
            return OwnerAlbums(defaults: defaults) { try AlbumistStore(url: journal) }
        }

        func close() {
            defaults.removePersistentDomain(forName: name)
            try? FileManager.default.removeItem(at: folder)
        }
    }

    @Test func theTestAlbumsAreGoneAgain() async throws {
        let place = try Place(), model = ScreenFixture.model()
        defer { place.close() }
        let photos = model.openProposals.reduce(into: Set<AssetID>()) { $0.formUnion($1.assetIDs) }
        let own = CollectionSnapshot(id: "own", title: "Meins", assetIDs: Set(photos.sorted().prefix(3)))
        let library = InMemoryPhotoLibrary(assets: photos, collections: [own]), before = try await library.currentInventory()
        let albums = place.albums()
        #expect(albums.last == nil && albums.canStart(model))
        await albums.run(model, on: library)
        let last = try #require(albums.last)
        #expect(last.isSound && last.albums == 3 && last.photos > 20 && albums.state == .resting, "\(last)")
        #expect(try await library.currentInventory() == before)
        #expect(place.albums().last == last && OwnerAsksText.result(last) == "alles in Ordnung")

        // iOS is told not to delete: the page knows that they are there, also after a new start, and takes them away at a tap.
        await library.setDeletionBehavior(.declined, times: 1)
        await albums.run(model, on: library)
        #expect(albums.last?.isLeft == true && albums.last?.isSound == false)
        #expect(try await library.currentInventory() != before)
        let next = place.albums()
        #expect(next.last?.isLeft == true)
        await next.tidyUp(model, on: library)
        #expect(next.last?.isLeft == false && next.state == .resting)
        #expect(try await library.currentInventory() == before)
    }

    /// The app ends in the middle: until it is known how it went, the test albums count as left.
    @Test func cutOffCountsAsLeft() async throws {
        let place = try Place(), model = ScreenFixture.model()
        defer { place.close() }
        let photos = model.openProposals.reduce(into: Set<AssetID>()) { $0.formUnion($1.assetIDs) }
        let library = InMemoryPhotoLibrary(assets: photos), albums = place.albums()
        let run = Task { await albums.run(model, on: library) }
        while albums.state == .resting { await Task.yield() }
        #expect(!albums.canStart(model), "not twice")
        let other = place.albums()
        #expect(other.last?.isLeft == true && other.last?.isSound == false)
        await run.value
        #expect(albums.last?.isSound == true && place.albums().last?.isLeft == false)
    }

    @Test func anAnswerIsKeptAndTheNextQuestionComes() throws {
        let place = try Place(), model = ScreenFixture.model()
        defer { place.close() }
        let store = OwnerCheckStore(folder: place.folder, defaults: place.defaults), questions = store.questions(model)
        #expect(questions.count == 4 && questions.allSatisfy { $0.kind == .trip }, "without a film nothing about films: \(questions)")
        let first = try #require(questions.first), trip = try #require(model.openProposals.first { $0.id.rawValue == first.trip })
        let words = OwnerAsksText.words(first, of: trip)
        #expect(words.hasPrefix("„\(trip.title)“ (") && words.hasSuffix(") war wirklich eine Reise."), "\(words)")
        store.answer(first, false, model)
        #expect(store.questions(model) == Array(questions.dropFirst()))
        let next = OwnerCheckStore(folder: place.folder, defaults: place.defaults)
        #expect(next.answers == store.answers && next.questions(model).count == 3)
    }
}
#endif
