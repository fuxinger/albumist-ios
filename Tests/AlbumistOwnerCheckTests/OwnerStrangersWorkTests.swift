import Foundation
import Testing
import AlbumistCore
@testable import AlbumistEngine
@testable import AlbumistOwnerCheck
import AlbumistStore
import AlbumistTestSupport
import AlbumistWorldMap

/// The strangers' libraries worked out as the app does with its own (A243), and what of them goes into the result.
struct OwnerStrangersWorkTests {
    let world: OwnerStrangersWorld
    init() throws { world = try OwnerStrangersWorld() }

    private func work(_ answers: [OwnerStrangers.Photo: OwnerStrangersAnswer]? = nil) throws -> OwnerStrangersWork {
        OwnerStrangersWork(strangers: try world.strangers(), answers: try answers ?? world.answers(), map: try WorldMapResource.load(),
                           app: OwnerCheckWorld.app)
    }

    @Test func eachLibraryIsWorkedOutByItself() async throws {
        let told = Locked<[Double]>([]), begun = Locked<[Int]>([])
        let stretch = OwnerStrangersStretch(place: .front, began: OwnerStrangersWorld.before, seconds: 60, photos: 100)
        var work = try work()
        // Each is a part of its own in the log of the memory, by its number only.
        work.begins = { number in begun.withLock { $0.append(number) } }
        let result = try await work.run(made: OwnerCheckWorld.made, stretches: [stretch]) { part in told.withLock { $0.append(part) } }
        #expect(result.schema == "albumist-strangers-result/1" && result.id == "made-up" && result.stretches == [stretch])
        #expect(result.libraries.map(\.id) == ["m01", "m02"] && begun.withLock { $0 } == [1, 2])
        #expect(told.withLock { $0 == $0.sorted() && ($0.last ?? 0) > 0.9 && $0.allSatisfy { (0...1).contains($0) } })
        for (library, own) in zip(result.libraries, [OwnerStrangersWorld.traveller(), OwnerStrangersWorld.neighbour()]) {
            #expect(library.photos == own.map(\.id.rawValue) && library.looks.count == own.count - 1)
            #expect(library.report.library.assets.count == own.count && library.report.made == Fixture.date("2026-01-05 12:00"))
            // Its suggestions hold only its own photos: the other one's have the same names, but no trip.
            #expect(library.suggestions.flatMap(\.photos).allSatisfy(Set(library.photos).contains))
        }
        let trips = result.libraries.map { $0.suggestions.filter { $0.kind == "trip" } }
        #expect(trips[0].count == 1 && trips[1].isEmpty, "\(trips.map { $0.map(\.title) })")
        let rome = try #require(trips[0].first)
        let inRome = OwnerStrangersWorld.traveller().filter { GeoMath.distance($0.location ?? Fixture.Places.sydney, Fixture.Places.rome) < 50_000 }
        #expect(rome.title.contains("Rom") && rome.photos == inRome.map(\.id.rawValue).sorted())
        #expect((1...5).contains(rome.covers.count) && rome.covers.allSatisfy(rome.photos.contains))
        let film = try #require(rome.film)
        #expect(film.places >= 1 && film.shown.allSatisfy(rome.photos.contains))
    }

    /// The same as the analysis of the same photos with the test's own stand-ins for Photos, Vision and the map service.
    @Test func itSuggestsWhatTheAppWouldSuggest() async throws {
        let result = try await work().run(made: OwnerCheckWorld.made), answers = try world.answers(), store = try AlbumistStore(url: nil)
        let library = try world.strangers().libraries[0]
        var settings = OrganizationSettings()
        settings.titleLanguage = .german
        settings.enabledAreas.formUnion([.trips, .places])
        settings.enabledAreas.remove(.chronology)
        settings.places.includesCities = true
        settings.frequentPlaces.suggestHome = false
        settings.primaryAreas = [.trips, .places]
        let clock = Fixture.date("2026-01-05 12:00")
        let pipeline = AnalysisPipeline(
            store: store, reader: InMemoryLibraryReader(assets: OwnerStrangersWork.assets(library.library, [:])),
            analyzer: FakeContentAnalyzer(labels: { asset in
                answers[.init(library: "m01", id: asset.id.rawValue)]?.labels.map { LabelScore($0.name, $0.confidence, isPrecise: $0.isPrecise) } ?? []
            }, text: { _ in OwnerStrangersWorld.words }),
            geocoder: OwnerStrangersGeocoder(library.library), map: try WorldMapResource.load(), conditions: FakeConditions(), settings: settings,
            calendar: Fixture.calendar, time: ManualTime().source, batchSize: 200, now: { clock }
        )
        #expect(try await pipeline.run().isComplete)
        let own = try await pipeline.latestProposals()?.proposals ?? []
        let mine = Set(own.map { "\($0.kind) \($0.title) \($0.assetIDs.map(\.rawValue).sorted())" })
        #expect(mine == Set(result.libraries[0].suggestions.map { "\($0.kind) \($0.title) \($0.photos)" }) && mine.count > 1)
    }

    /// What stands on a picture stays on the iPhone, also where the app would show it in its search.
    @Test func noWordThatStandsOnAPictureIsInTheResult() async throws {
        let result = try await work().run(made: OwnerCheckWorld.made)
        let text = try #require(String(bytes: result.encoded(), encoding: .utf8))
        for word in ["GEHEIM", "Kontoauszug", "Schwiegermutter", "4711", "DE89", "12,50", "Rechnung"] { #expect(!text.contains(word), "\(word)") }
        let read = result.libraries.flatMap(\.looks).compactMap(\.t)
        #expect(!read.isEmpty && read.allSatisfy { $0.lines == 1 && $0.letters == OwnerStrangersWorld.words.count && $0.codes == 1 && $0.sensitive })
        #expect(read.allSatisfy { $0.document == "invoice" })
        #expect(!text.contains("https://") && !text.contains("example.org"), "nor where the pictures lie")
    }

    /// Pictures without an answer count as unreadable, as in the app; the library is worked out all the same.
    @Test func picturesWithoutAnAnswerDoNotStopIt() async throws {
        var answers = try world.answers()
        for photo in answers.keys where photo.id.hasSuffix("1") { answers[photo] = .init(photo: photo, problem: .unreadable) }
        for photo in answers.keys where photo.id.hasSuffix("2") { answers[photo] = nil }
        let result = try await work(answers).run(made: OwnerCheckWorld.made)
        #expect(result.libraries[0].suggestions.count { $0.kind == "trip" } == 1)
        #expect(result.libraries[0].looks.count { $0.e == "unreadable" } > 5)
    }

    /// Wherever „Pause“ comes, it is a pause and no failure. „Soon“ is told by how far it still goes, not by the clock: beside the other suites
    /// the task alone waited more than five seconds for its turn (28.12.2026).
    @Test(arguments: [0, 0.05, 0.2, 0.3, 0.5, 0.7, 0.9]) func stoppedItEndsSoon(_ at: Double) async throws {
        let told = Locked(0.0), work = try work(), (parts, tell) = AsyncStream.makeStream(of: Double.self)
        let run = Task {
            defer { tell.finish() }
            return try await work.run(made: OwnerCheckWorld.made) { part in
                told.withLock { $0 = max($0, part) }
                tell.yield(part)
            }
        }
        if at > 0 { _ = await parts.first { $0 >= at } }
        run.cancel()
        let stopped = told.withLock { $0 }
        do { _ = try await run.value } catch { #expect(error is CancellationError, "\(error)") }
        let ended = told.withLock { $0 }
        #expect(ended - stopped < 0.2, "stopped at \(stopped), it went on to \(ended)")
    }

    /// Something in it is no number: the result can still be handed on.
    @Test func aResultWithoutANumberIsStillOne() async throws {
        var result = try await work().run(made: OwnerCheckWorld.made)
        result.libraries[0].looks[0].s = .nan
        result.libraries[0].analysisSeconds = .infinity
        #expect(try !result.encoded().isEmpty)
    }

    @Test func aPlaceIsNamedAsInTheListAndNoOtherIsAskedFor() async throws {
        let library = try world.strangers().libraries[0].library, geocoder = OwnerStrangersGeocoder(library)
        let rome = try #require(library.assets.first { $0.location?.city == "Rom" }?.location)
        let answer = try await geocoder.reverseGeocode(GeoCoordinate(latitude: rome.lat + 0.001, longitude: rome.lon), in: .german)
        #expect(answer?.isoCountryCode == "IT" && answer?.locality == "Rom" && answer?.timeZoneIdentifier == "Europe/Rome" && answer?.country == nil)
        #expect(try await geocoder.reverseGeocode(GeoCoordinate(latitude: rome.lat + 0.03, longitude: rome.lon), in: .german) == nil)
    }
}
