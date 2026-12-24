import Foundation
import Testing
@testable import AlbumistEngine
@testable import AlbumistCore
import AlbumistStore
import AlbumistTestSupport

/// What the check of 23.12.2026 found beside the decisions (Z508, M1, M2, K2, K4).
extension TownCatchUpTests {
    /// Chosen by its region while the towns of the photos there were known all along (a home chosen before this build): named at the
    /// end of the next look, although nothing is left to ask (check of Z508, M1).
    @Test(arguments: ["run", "quiet", "page"]) func aHomeIsCalledByATownKnownBefore(_ way: String) async throws {
        let (s, towns) = try await afterTheFirstRun()
        #expect(await !TownCatchUp(s.pipeline).run(control: AnalysisRunControl()) { true })
        let region = PlaceComponents(isoCountryCode: "IT", country: "Italien", administrativeArea: "Latium"), calls = towns.cells.count
        try await s.pipeline.setHomeSettings(HomeSettings(mode: .confirmed, confirmed: HomePlace(center: Sooner.home, components: region)))
        switch way {
        case "run": _ = try await s.pipeline.run()
        case "page": _ = try await s.pipeline.askForTowns(near: [Sooner.home])
        default:
            // The library may have changed since the last look, as after a run.
            try await s.store.removeValue(forKey: AnalysisPipeline.Key.townLookups)
            _ = try await s.pipeline.askForOpenTowns()
        }
        #expect(HomeName(try await s.pipeline.homeSettings().confirmed?.components).town == "Rom")
        #expect(towns.cells.count == calls)
    }

    /// Apple is silent, as in a bad network: a run and a change in "Dein Zuhause" do not wait for its answer (check of Z508, M2). It
    /// answers only once they are through: who waited for it would wait until the time limit.
    @Test(.timeLimit(.minutes(10))) func nothingWaitsForASilentGeocoder() async throws {
        let (s, towns) = try await afterTheFirstRun()
        s.time.now.withLock { $0 += .seconds(60) }
        let asked = Locked(false), answers = Locked(false), pipeline = s.pipeline
        defer { answers.withLock { $0 = true } }
        // It does not notice that nobody waits for it any more, like Apple's.
        towns.onCall.withLock { call in
            call = { n in
                guard n == 45 else { return }
                asked.withLock { $0 = true }
                // At most five minutes, so that a failure ends too.
                await Task.detached { for _ in 0..<15_000 where !answers.withLock({ $0 }) { try? await Task.sleep(for: .milliseconds(20)) } }.value
            }
        }
        let control = AnalysisRunControl()
        let quiet = Task { await TownCatchUp(pipeline).run(control: control) { true } }
        while !asked.withLock({ $0 }) { try await Task.sleep(for: .milliseconds(5)) }
        // Without a Pause: whoever waits for it is enough. It goes on afterwards by itself.
        _ = try await pipeline.resuggest(always: true, onlyTowns: true)
        towns.onCall.withLock { $0 = { _ in } }
        #expect(await !quiet.value)
        #expect(try await open(s) == 0)
    }

    /// It made way for something short: a second later it goes on, not after the wait of a refusal.
    @Test func goesOnSoonAfterItMadeWay() async throws {
        let (s, towns) = try await afterTheFirstRun()
        s.time.now.withLock { $0 += .seconds(60) }
        let start = s.time.now.withLock { $0 }, pipeline = s.pipeline, change = Locked<Task<Void, Never>?>(nil)
        towns.onCall.withLock { call in
            call = { n in
                guard n == 45 else { return }
                change.withLock { $0 = Task { _ = try? await pipeline.resuggest(always: true) } }
                // Until it waits for its turn.
                while await !pipeline.someoneWaits { await Task.yield() }
            }
        }
        #expect(await !TownCatchUp(pipeline).run(control: AnalysisRunControl()) { true })
        await change.withLock { $0 }?.value
        #expect(try await open(s) == 0)
        #expect(s.time.now.withLock { $0 } - start < .seconds(30), "\(s.time.now.withLock { $0 } - start)")
    }

    /// The choice of a place shows ten places around the photos: each look asks for one that is still only a region.
    @Test func eachLookAtAPageAsksForWhatIsStillOpen() async throws {
        let (s, towns) = try await afterTheFirstRun()
        let calls = towns.cells.count, spot = try #require(try await openSpots(s).first)
        var library = LibraryBuilder()
        // More photos beside it, in a field of its own.
        let beside = GeoCoordinate(latitude: spot.latitude + 0.03, longitude: spot.longitude)
        for n in 0..<40 { _ = library.photo(at: Fixture.date("2024-02-01 12:00").addingTimeInterval(Double(n) * 60), beside) }
        let more = library.assets.map { asset -> AssetSnapshot in
            AssetSnapshot(id: AssetID("beside-" + asset.id.rawValue), kind: .image, creationDate: asset.creationDate, location: asset.location,
                          pixelWidth: 4032, pixelHeight: 3024)
        }
        await s.reader.set(assets: Sooner.library() + more)
        towns.onCall.withLock { $0 = { _ in throw GeocodingError.offline } }
        _ = try await s.pipeline.run()
        towns.onCall.withLock { $0 = { _ in } }
        s.time.now.withLock { $0 += .seconds(60) }
        for look in 1...2 {
            #expect(try await s.pipeline.askForTowns(near: [spot]).answered == 1, "look \(look)")
        }
        #expect(try await s.pipeline.askForTowns(near: [spot]).answered == 0)
        #expect(towns.cells.count == calls + 2)
    }
}
