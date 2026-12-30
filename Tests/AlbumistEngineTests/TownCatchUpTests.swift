import Foundation
import Synchronization
import Testing
@testable import AlbumistEngine
@testable import AlbumistCore
import AlbumistStore
import AlbumistTestSupport

/// Z508 B: the towns a run could not ask for come while the app is open, without a card, a new run or an hour of rest.
@Suite("Z508: the open towns come beside the app")
struct TownCatchUpTests {
    typealias Sooner = TownsSoonerTests
    typealias Setup = AnalysisReliabilityTests.Setup

    /// Every raster cell of the library is one lookup.
    static let all = Set(Sooner.library().compactMap(\.usableLocation).map { GeoCell($0, sizeMeters: 5_000) }).count

    /// Every place of the trips is a town of its own, or both of a trip one. `onCall`: called with the number of the lookup before it is answered.
    final class Towns: ReverseGeocoding, @unchecked Sendable {
        let answers: FakeGeocoder
        init(oneATrip: Bool = false) {
            answers = FakeGeocoder(answers: [(Sooner.home, PlaceComponents(isoCountryCode: "IT", country: "Italy", locality: "Rom"))]
                + (0..<35).flatMap { n in
                    (0..<2).map { part in
                        let town = "Ort \(n)" + (oneATrip ? "" : part == 0 ? "a" : "b")
                        return (Sooner.trip(n, part), PlaceComponents(isoCountryCode: "DE", country: "Germany", locality: town))
                    }
                })
        }
        let onCall = Hook<@Sendable (Int) async throws -> Void>({ _ in })
        let times = Locked<[Duration]>([])
        let time = Locked<ManualTime?>(nil)

        func reverseGeocode(_ coordinate: GeoCoordinate, in language: TitleLanguage) async throws -> PlaceComponents? {
            if let time = time.withLock({ $0 }) { times.withLock { $0.append(time.now.withLock { $0 }) } }
            let call = onCall.now
            try await call(answers.calls.count + 1)
            return try await answers.reverseGeocode(coordinate, in: language)
        }

        /// The raster cells asked for, one entry for each lookup answered.
        var cells: [GeoCell] { answers.calls.map { GeoCell($0, sizeMeters: 5_000) } }
        /// The most lookups within any minute.
        var mostInAMinute: Int {
            let times = times.withLock { $0 }
            return times.map { start in times.count { $0 >= start && $0 - start < .seconds(60) } }.max() ?? 0
        }
    }

    /// After the first run in the app: 40 towns are known, the others open.
    func afterTheFirstRun(_ towns: Towns = Towns()) async throws -> (Setup, Towns) {
        let s = try await Sooner().setup(geocoder: towns)
        towns.time.withLock { $0 = s.time }
        let report = try await s.pipeline.run()
        #expect(report.isComplete && report.placesPendingOnline > 0)
        return (s, towns)
    }

    func open(_ s: Setup) async throws -> Int {
        let places = try await s.store.places()
        return try await s.store.allAssets().count { $0.usableLocation != nil && places[$0.id]?.precisionMeters == nil }
    }

    func titles(_ s: Setup) async throws -> [String] {
        try #require(try await s.pipeline.latestProposals()).proposals.map { "\($0.id.rawValue) \($0.title) \($0.assetIDs.count)" }.sorted()
    }

    @Test func everyTownComesWithoutANewRun() async throws {
        let (s, towns) = try await afterTheFirstRun()
        let told = Locked(0), counts = Locked<[Int]>([])
        let pipeline = s.pipeline
        let untold = await TownCatchUp(pipeline).run(control: AnalysisRunControl(), counted: { asked in
            counts.withLock { $0.append(asked.pending ?? -1) }
        }, tell: {
            told.withLock { $0 += 1 }
            return (try? await pipeline.resuggest(always: true, onlyTowns: true)) != nil || true
        })
        #expect(!untold)
        #expect(try await open(s) == 0)
        #expect(Set(towns.cells).count == towns.cells.count, "no field twice")
        #expect(towns.mostInAMinute <= RequestThrottle.apple.maxRequests, "\(towns.mostInAMinute)")
        // 72 towns, 40 a minute: two minutes at most, and the suggestions were made once.
        #expect(towns.cells.count == Self.all && Self.all > 60)
        #expect(s.time.now.withLock { $0 } <= .seconds(120))
        #expect(told.withLock { $0 } == 1)
        // What the summary says of the photos without a town only goes down, to none.
        #expect(counts.withLock { $0 } == counts.withLock { $0.sorted(by: >) } && counts.withLock { $0.last } == 0, "\(counts.withLock { $0 })")
        // The same suggestions as after runs that asked for every town themselves. One asks for 40: compared with it alone, this only showed that
        // both named their trips after the region (seen with E30-223, where a town and its suburb name the trip).
        let whole = try AnalysisReliabilityTests().setup(photos: 0, geocoder: Towns(), batchSize: 50)
        await whole.reader.set(assets: Sooner.library())
        for _ in 0..<4 {
            _ = try await whole.pipeline.run()
            whole.clock.advance(AnalysisPipeline.foregroundOnlineCooldown)
            whole.time.now.withLock { $0 += .seconds(60) }
        }
        #expect(try await open(whole) == 0)
        #expect(try await titles(s) == titles(whole))
        // The report says how, and since when none is open.
        let line = try await pipeline.townLookups().reportLine
        #expect(line.hasPrefix("town lookups: run 40, quiet \(Self.all - 40), night 0, page 0, none open since "), "\(line)")
        #expect(line.hasSuffix(", border cells open 0, asked 0"), "\(line)")
        // The next run has nothing left to ask.
        let calls = towns.cells.count
        #expect(try await pipeline.run().placesPendingOnline == 0)
        #expect(towns.cells.count == calls)
    }

    /// A run starts, or the app leaves the screen: not one more lookup, what came stays, and it is said that it waits to be told.
    @Test func stopsBeforeTheNextLookupAndGoesOnLater() async throws {
        let (s, towns) = try await afterTheFirstRun()
        s.time.now.withLock { $0 += .seconds(60) }
        let control = AnalysisRunControl()
        towns.onCall.set { if $0 == 50 { control.pause() } }
        let untold = await TownCatchUp(s.pipeline).run(control: control) { Issue.record("told while stopping"); return true }
        #expect(untold)
        #expect(towns.cells.count == 50)
        let left = try await open(s)
        #expect(left > 0)
        // A run right after it does not wait for anything, and asks nothing within its hour.
        let report = try await s.pipeline.run()
        #expect(report.isComplete && report.onlineRequests == 0)
        let told = Locked(0)
        #expect(await !TownCatchUp(s.pipeline).run(control: AnalysisRunControl(), untold: untold) { told.withLock { $0 += 1 }; return true })
        #expect(told.withLock { $0 } == 1)
        #expect(try await open(s) == 0)
        #expect(Set(towns.cells).count == towns.cells.count)
    }

    /// A run that starts in the middle of a look ends it (as the app does) and gets its turn at once.
    @Test func aRunInTheMiddleGoesFirst() async throws {
        let (s, towns) = try await afterTheFirstRun()
        s.time.now.withLock { $0 += .seconds(60) }
        let control = AnalysisRunControl(), pipeline = s.pipeline
        let run = Locked<Task<AnalysisPipeline.Report, any Error>?>(nil)
        towns.onCall.set { n in
            guard n == 45 else { return }
            control.pause()
            run.withLock { $0 = Task { try await pipeline.run() } }
        }
        _ = await TownCatchUp(pipeline).run(control: control) { true }
        #expect(try await #require(run.withLock { $0 }).value.isComplete)
        #expect(towns.cells.count == 45)
    }

    @Test func theSwitchEndsIt() async throws {
        let (s, towns) = try await afterTheFirstRun()
        s.time.now.withLock { $0 += .seconds(60) }
        var off = OrganizationSettings()
        off.titleLanguage = .german
        off.privacy.allowOnlineGeocoding = false
        let settings = off, pipeline = s.pipeline
        towns.onCall.set { n in if n == 45 { _ = await pipeline.update(settings: settings) } }
        #expect(await !TownCatchUp(pipeline).run(control: AnalysisRunControl()) { true })
        #expect(towns.cells.count == 45)
        // Off from the start: nothing at all is sent.
        let calls = towns.cells.count
        #expect(await !TownCatchUp(pipeline).run(control: AnalysisRunControl()) { true })
        #expect(towns.cells.count == calls)
    }

    /// Offline, or refused by Apple: it asks once, waits 30 s, then twice as long each time, and goes on when it may.
    @Test(arguments: [GeocodingError.offline, .rateLimited(retryAfter: nil), .failed])
    func waitsWhenApplesAnswerDoesNotCome(error: GeocodingError) async throws {
        let (s, towns) = try await afterTheFirstRun()
        s.time.now.withLock { $0 += .seconds(60) }
        let start = s.time.now.withLock { $0 }, tried = Locked<[Duration]>([]), time = s.time
        towns.onCall.set { _ in
            let since = time.now.withLock { $0 } - start
            guard since < .seconds(200) else { return }
            tried.withLock { $0.append(since) }
            throw error
        }
        #expect(await !TownCatchUp(s.pipeline).run(control: AnalysisRunControl()) { true })
        #expect(try await open(s) == 0)
        // Tries at 0, 30 and 90 s; the one at 210 s goes through.
        #expect(Set(tried.withLock { $0 }) == [.zero, .seconds(30), .seconds(90)], "\(tried.withLock { $0 })")
        #expect(s.time.now.withLock { $0 } - start < .seconds(300))
        #expect(Set(towns.cells).count == towns.cells.count)
    }

    /// Hot, Low Power Mode or a low battery: nothing is asked for meanwhile.
    @Test func waitsForTheDevice() async throws {
        let towns = Towns(), conditions = FakeConditions(), time = ManualTime()
        var settings = OrganizationSettings()
        settings.titleLanguage = .german
        let store = try AlbumistStore(url: nil)
        let pipeline = AnalysisPipeline(store: store, reader: InMemoryLibraryReader(assets: Sooner.library()), analyzer: FakeContentAnalyzer(),
                                        geocoder: towns, map: AnalysisReliabilityTests.map, conditions: conditions, settings: settings,
                                        calendar: Fixture.calendar, time: time.source, batchSize: 50, foregroundOnlineBudget: 60)
        _ = try await pipeline.run()
        let calls = towns.cells.count
        time.now.withLock { $0 += .seconds(60) }
        conditions.set(pauseAfterChecks: 0)
        let control = AnalysisRunControl()
        async let ended = TownCatchUp(pipeline).run(control: control) { true }
        while time.now.withLock({ $0 }) < .seconds(200) { await Task.yield() }
        #expect(towns.cells.count == calls)
        conditions.set(pauseAfterChecks: nil)
        #expect(await !ended)
        #expect(towns.cells.count == Self.all)
    }

    /// The user looks at a suggestion or makes an album: the towns come, the suggestions wait and are owed.
    @Test func theSuggestionsWaitForTheUser() async throws {
        let (s, _) = try await afterTheFirstRun()
        let before = try await titles(s)
        #expect(await TownCatchUp(s.pipeline).run(control: AnalysisRunControl()) { false })
        #expect(try await open(s) == 0)
        #expect(try await titles(s) == before)
    }

    /// What the user decided stays when a name goes from the region to the town: turned down stays turned down, chosen keeps its
    /// content, under the same id.
    @Test func whatTheUserDecidedStays() async throws {
        let (s, _) = try await afterTheFirstRun(Towns(oneATrip: true))
        let first = try #require(try await s.pipeline.latestProposals()).proposals.filter { $0.kind == .trip }
        let places = try await s.store.places()
        let unnamed = first.filter { $0.assetIDs.allSatisfy { places[$0]?.precisionMeters == nil } }
        try #require(unnamed.count >= 2)
        let (rejected, chosen) = (unnamed[0], unnamed[1])
        try await s.store.addOverride(UserOverride(scope: .source(rejected.id), decision: .rejectProposal))
        try await s.store.setValue([chosen.id: ProposalDecision.createNew(title: nil, folderPath: nil)], forKey: AnalysisPipeline.Key.decisions)
        let pipeline = s.pipeline
        #expect(await !TownCatchUp(pipeline).run(control: AnalysisRunControl()) {
            (try? await pipeline.resuggest(always: true, onlyTowns: true)) != nil || true
        })
        let after = try #require(try await pipeline.latestProposals())
        #expect(!after.proposals.contains { $0.id == rejected.id || $0.assetIDs == rejected.assetIDs })
        #expect(after.proposals.first { $0.id == chosen.id }?.assetIDs == chosen.assetIDs)
        let named = try #require(after.proposals.first { $0.id == unnamed.last?.id })
        #expect(named.title != unnamed.last?.title && named.title.contains("Ort"), "\(named.title)")
    }

    /// A place of the trips whose photos have no town yet.
    func openSpots(_ s: Setup) async throws -> [GeoCoordinate] {
        let places = try await s.store.places(), all = try await s.store.allAssets()
        return (0..<35).map { Sooner.trip($0, 0) }.filter { spot in
            all.contains { $0.usableLocation.map { GeoMath.distance($0, spot) < 500 } == true && places[$0.id]?.precisionMeters == nil }
        }
    }

    /// "Dein Zuhause" asks for its own places only, one lookup each.
    @Test func onePageAsksForItsPlacesOnly() async throws {
        let (s, towns) = try await afterTheFirstRun()
        let spot = try #require(try await openSpots(s).first), calls = towns.cells.count, before = try await open(s)
        let asked = try await s.pipeline.askForTowns(near: [Sooner.home, spot])
        #expect(towns.cells.count == calls + 1)
        #expect(asked.answered == 1 && asked.end == .all)
        #expect(try await open(s) < before)
        #expect(HomeName.components(near: spot, facts: try await s.pipeline.factsForOverview().facts)?.locality?.hasPrefix("Ort ") == true)
        // Asked again: the other place of that trip, 9 km away; then all around is known and nothing is sent. The rest of the library
        // stays open for the catch-up.
        #expect(try await s.pipeline.askForTowns(near: [Sooner.home, spot]).answered == 1)
        #expect(try await s.pipeline.askForTowns(near: [Sooner.home, spot]).answered == 0)
        #expect(towns.cells.count == calls + 2)
        let lookups = try await s.pipeline.townLookups()
        #expect(lookups.page.asked == 2 && lookups.open > 0 && lookups.noneOpenSince == nil)
    }

    /// A home the user chose while only its region was known gets its town when the photos there do; a town it has stays.
    @Test func aChosenHomeIsCalledByItsTownOnceItIsKnown() async throws {
        let (s, _) = try await afterTheFirstRun()
        // Two places still open, and one whose town is known.
        let open = try await openSpots(s)
        try #require(open.count >= 2)
        let region = PlaceComponents(isoCountryCode: "DE", country: "Deutschland", administrativeArea: "Bayern")
        let old = PlaceComponents(isoCountryCode: "DE", country: "Deutschland", administrativeArea: "Bayern", locality: "Mein Ort")
        let since = Fixture.date("2025-01-01 00:00")
        let chosen = HomeSettings(mode: .confirmed, confirmed: HomePlace(center: open[0], components: region), confirmedFrom: since,
                                  former: [FormerHome(place: HomePlace(center: open[1], components: nil), until: since),
                                           FormerHome(place: HomePlace(center: Sooner.home, components: old), until: since)], changedAt: since)
        try await s.pipeline.setHomeSettings(chosen)
        #expect(await !TownCatchUp(s.pipeline).run(control: AnalysisRunControl()) { true })
        let now = try await s.pipeline.homeSettings()
        #expect(HomeName(now.confirmed?.components).town?.hasPrefix("Ort ") == true, "\(String(describing: now.confirmed))")
        #expect(HomeName(now.former[0].place.components).town?.hasPrefix("Ort ") == true)
        #expect(now.former[1] == chosen.former[1])
        #expect(now.confirmed?.id == chosen.confirmed?.id && now.confirmed?.center == open[0])
        #expect((now.confirmedFrom, now.changedAt) == (since, since))
    }
}

extension TownCatchUpTests {
    /// 400 places on trips: at Apple's pace to the end, and the suggestions made again every few minutes only. With 10,000 photos:
    /// LoadTests+Towns.
    @Test func aLibraryOfManyPlaces() async throws { try await Self.manyPlaces(photosAtHome: 2, onATrip: 3) }

    static func manyPlaces(photosAtHome: Int, onATrip: Int) async throws {
        var lib = LibraryBuilder()
        let start = Fixture.date("2016-01-01 12:00")
        let spots = (0..<400).map { GeoCoordinate(latitude: 48.2 + Double($0 % 20) * 0.1, longitude: 8.6 + Double($0 / 20) * 0.15) }
        for (n, spot) in spots.enumerated() {
            let day = start.addingTimeInterval(Double(n * 9) * 86_400)
            for k in 0..<photosAtHome { _ = lib.photo(at: day.addingTimeInterval(Double(k % 5) * 86_400 + Double(k) * 600), Sooner.home) }
            for k in 0..<onATrip { _ = lib.photo(at: day.addingTimeInterval(Double(6 + k % 3) * 86_400 + Double(k) * 600), spot) }
        }
        #expect(lib.assets.count == 400 * (photosAtHome + onATrip))
        let geocoder = FakeGeocoder(answers: [(Sooner.home, PlaceComponents(isoCountryCode: "IT", country: "Italy", locality: "Rom"))]
            + spots.enumerated().map { ($1, PlaceComponents(isoCountryCode: "DE", country: "Germany", locality: "Ort \($0)")) })
        let s = try await Sooner().setup(geocoder: geocoder, assets: lib.assets)
        _ = try await s.pipeline.run()
        let began = s.time.now.withLock { $0 }
        let told = Locked(0), looks = Locked(0)
        #expect(await !TownCatchUp(s.pipeline).run(control: AnalysisRunControl(), counted: { _ in looks.withLock { $0 += 1 } }, tell: {
            told.withLock { $0 += 1 }
            return true
        }))
        let minutes = Double((s.time.now.withLock { $0 } - began).components.seconds) / 60
        #expect(try await TownCatchUpTests().open(s) == 0)
        #expect(geocoder.calls.count > 350 && minutes <= Double(geocoder.calls.count) / 40 + 1)
        #expect(told.withLock { $0 } <= Int(minutes / 3) + 1)
        #expect(looks.withLock { $0 } <= geocoder.calls.count / 20 + 2)
    }

    /// The time until lookups are free again, from the ones sent within the minute.
    @Test func theWaitForAFreeLookup() {
        let log = RequestLog(), throttle = RequestThrottle(maxRequests: 4, window: .seconds(60))
        #expect(log.wait(for: 2, at: .zero, throttle) == .zero)
        for second in [0, 10, 20, 30] { #expect(log.take(at: .seconds(second), throttle) == nil) }
        #expect(log.wait(for: 1, at: .seconds(30), throttle) == .seconds(30))
        #expect(log.wait(for: 2, at: .seconds(30), throttle) == .seconds(40))
        #expect(log.wait(for: 4, at: .seconds(30), throttle) == .seconds(60))
        #expect(log.wait(for: 2, at: .seconds(75), throttle) == .zero)
    }
}
