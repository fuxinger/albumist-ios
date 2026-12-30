import Foundation
import Testing
@testable import AlbumistEngine
@testable import AlbumistCore
import AlbumistStore
import AlbumistTestSupport

/// BEFUNDE Z630: places stored before Albumist asked for each side of a border on its own are asked for once more, and only those.
@Suite("Places at a border from an earlier version (Z630)")
struct BorderPlacesRunTests {
    typealias Setup = AnalysisReliabilityTests.Setup

    static let square = GeoCoordinate(latitude: 41.9022, longitude: 12.4567), museums = GeoCoordinate(latitude: 41.9062, longitude: 12.4538)
    static let castle = GeoCoordinate(latitude: 41.9031, longitude: 12.4663), colosseum = GeoCoordinate(latitude: 41.8902, longitude: 12.4922)
    static let vatican = PlaceComponents(isoCountryCode: "VA", country: "Vatican City", locality: "Vatikanstadt")
    static let rome = PlaceComponents(isoCountryCode: "IT", country: "Italy", administrativeArea: "Lazio", locality: "Rom")
    /// One place each: no jitter, so four places at the border are four small cells at most.
    static let answers = [(square, vatican), (museums, vatican), (castle, rome), (colosseum, rome),
                          (Fixture.Places.munichHome, FakeGeocoder.defaultAnswers[0].1)]

    struct Phone {
        let s: Setup, geocoder: FakeGeocoder
        let assets: [AssetSnapshot], inTheVatican: Set<AssetID>, atTheCastle: Set<AssetID>

        /// Half a year at home and four days in Rome.
        init(budget: Int? = nil) async throws {
            var library = LibraryBuilder()
            library.daily(from: "2025-01-01", to: "2025-06-30", at: Fixture.Places.munichHome, perDay: 1, hour: 18, skipping: [("2025-04-10", "2025-04-13")])
            library.daily(from: "2025-04-10", to: "2025-04-13", at: colosseum, perDay: 4, hour: 9)
            atTheCastle = Set(library.daily(from: "2025-04-11", to: "2025-04-11", at: castle, perDay: 5, hour: 14))
            inTheVatican = Set(library.daily(from: "2025-04-12", to: "2025-04-12", at: square, perDay: 5, hour: 14)
                + library.daily(from: "2025-04-12", to: "2025-04-12", at: museums, perDay: 4, hour: 17))
            assets = library.assets
            geocoder = FakeGeocoder(answers: answers)
            s = try AnalysisReliabilityTests().setup(photos: 1, geocoder: geocoder, foregroundOnlineBudget: budget)
            await s.reader.set(assets: assets)
        }

        /// As the version before left them: one answer for 5 km, given for a photo on one side.
        func asBefore(_ answer: PlaceComponents = rome) async throws {
            geocoder.failures = Array(repeating: .offline, count: 1)
            _ = try await s.pipeline.run()
            geocoder.failures = []
            var places: [AssetID: ResolvedPlace] = [:]
            for asset in assets {
                guard let at = asset.usableLocation else { continue }
                let home = GeoMath.distance(at, Fixture.Places.munichHome) < 50_000
                places[asset.id] = ResolvedPlace(components: home ? .init(isoCountryCode: "DE", country: "Deutschland", locality: "München") : answer,
                                                 source: .gpsReverseGeocoded, resolvedAt: Fixture.date("2025-07-01"), precisionMeters: 5_000)
            }
            try await s.store.setPlaces(places)
            try await s.store.removeValue(forKey: AnalysisPipeline.Key.borderCells)
            geocoder.lock.withLock { $0 = [] }
        }

        func country(of photos: Set<AssetID>) async throws -> Set<String> {
            let places = try await s.store.places()
            return Set(photos.map { places[$0]?.components.isoCountryCode ?? "-" })
        }

        func cellsLeft() async throws -> Int? { try await s.store.value(Set<GeoCell>.self, forKey: AnalysisPipeline.Key.borderCells)?.count }
    }

    @Test(arguments: [rome, vatican]) func wrongAnswersAreAskedForOnceMore(_ before: PlaceComponents) async throws {
        let phone = try await Phone()
        try await phone.asBefore(before)
        #expect(try await phone.s.pipeline.run().isComplete)
        #expect(try await phone.country(of: phone.inTheVatican) == ["VA"])
        #expect(try await phone.country(of: phone.atTheCastle) == ["IT"])
        // The places at the border, not the 16 photos at the Colosseum and none at home.
        let asked = phone.geocoder.calls
        #expect((3...8).contains(asked.count), "\(asked.count) lookups")
        #expect(asked.allSatisfy { GeoMath.distance($0, Self.colosseum) > 1_000 && GeoMath.distance($0, Fixture.Places.munichHome) > 50_000 })
        #expect(try await phone.cellsLeft() == 0)
        // Never again, neither in the next run nor at night.
        _ = try await phone.s.pipeline.run()
        #expect(phone.geocoder.calls.count == asked.count)
        _ = try await phone.s.pipeline.run(mode: .refinement)
        #expect(phone.geocoder.calls.dropFirst(asked.count).allSatisfy { GeoMath.distance($0, Self.square) > 1_500 })
        #expect(try await phone.country(of: phone.inTheVatican) == ["VA"])
    }

    /// A run asks for few places and says that no photo waits for its town, while photos beside the border still have the country from
    /// before: the report says of how many cells (BEFUNDE Z713).
    @Test func theReportSaysHowManyStillWait() async throws {
        let phone = try await Phone(budget: 2)
        try await phone.asBefore()
        _ = try await phone.s.pipeline.run()
        let left = try #require(try await phone.cellsLeft()), asked = phone.geocoder.calls.count
        #expect(left > 0 && asked == 2)
        #expect(try await phone.s.pipeline.townLookups().reportLine.hasSuffix(", border cells open \(left), asked 2"))
        _ = try await phone.s.pipeline.run(mode: .refinement)
        #expect(try await phone.s.pipeline.townLookups().reportLine.hasSuffix(", border cells open 0, asked \(left + 2)"))
    }

    /// In the right country already, a photo keeps its town until the night: no album the user has gets a second one beside it.
    @Test func theTownStaysWhereTheCountryWasRight() async throws {
        let phone = try await Phone()
        try await phone.asBefore(PlaceComponents(isoCountryCode: "IT", country: "Italien", locality: "Nachbarort"))
        _ = try await phone.s.pipeline.run()
        let places = try await phone.s.store.places()
        #expect(phone.atTheCastle.allSatisfy { places[$0]?.components.locality == "Nachbarort" })
        #expect(phone.inTheVatican.allSatisfy { places[$0]?.components.locality == "Vatikanstadt" })
        _ = try await phone.s.pipeline.run(mode: .refinement)
        let refined = try await phone.s.store.places()
        #expect(phone.atTheCastle.allSatisfy { refined[$0]?.components.locality == "Rom" })
    }

    /// Two countries, one trip, named as before.
    @Test func theTripStaysOne() async throws {
        let phone = try await Phone()
        _ = try await phone.s.pipeline.run()
        let trips = (try await phone.s.pipeline.latestProposals()?.proposals ?? []).filter { $0.kind == .trip }
        #expect(trips.count == 1)
        #expect(trips.first?.title.hasPrefix("Rom") == true, "\(trips.map(\.title))")
        #expect(trips.first.map { Set($0.assetIDs).isSuperset(of: phone.inTheVatican.union(phone.atTheCastle)) } == true)
    }

    /// Offline, over the run's limit or paused: they keep their place, and the next run asks for the rest.
    @Test func whatWasNotAnsweredIsAskedForLater() async throws {
        let phone = try await Phone(budget: 1)
        try await phone.asBefore()
        phone.geocoder.failures = [.offline]
        _ = try await phone.s.pipeline.run()
        #expect(try await phone.country(of: phone.inTheVatican) == ["IT"])
        let all = try #require(try await phone.cellsLeft())
        #expect(all >= 3)
        for run in 1...all {
            phone.s.clock.advance(2 * 3_600)
            _ = try await phone.s.pipeline.run()
            #expect(try await phone.cellsLeft() == all - run)
        }
        #expect(try await phone.country(of: phone.inTheVatican) == ["VA"])
        #expect(phone.geocoder.calls.count == all + 1)
    }

    /// The one look over the whole library takes seconds with 50,000 photos: a Pause ends it at once, and the next run begins it anew.
    @Test func aPauseEndsTheLookForThem() async throws {
        let phone = try await Phone()
        try await phone.asBefore()
        #expect(phone.assets.count > 200)
        let pipeline = phone.s.pipeline, places = try await phone.s.store.places(), map = DeviceConditionRunTests.map
        let policy = PlaceResolutionPolicy(deepestLevel: .locality, onlineAllowed: true, language: .german)
        let look = Task {
            while !Task.isCancelled { await Task.yield() }
            var raster = PlaceRaster(map: map, policy: policy, refining: false)
            return try await pipeline.borderCellsToAsk(places, raster: &raster)
        }
        look.cancel()
        #expect(try await look.value.isEmpty)
        #expect(try await phone.cellsLeft() == nil, "nothing is noted as looked for")
        #expect(try await phone.s.pipeline.run().isComplete)
        #expect(try await phone.country(of: phone.inTheVatican) == ["VA"])
    }

    /// BEFUNDE Z695: that look is counted on the card, never back, and what a Pause in the middle puts off the next run does.
    @Test(arguments: [false, true]) func theLookIsCounted(_ paused: Bool) async throws {
        let phone = try await Phone(), control = AnalysisRunControl(), all = phone.assets.count
        try await phone.asBefore()
        let seen = Locked<[AnalysisPipeline.MapPass]>([])
        _ = try await phone.s.pipeline.run(control: control) { step in
            guard let pass = step.mapPass else { return }
            seen.withLock { $0.append(pass) }
            if paused { control.pause() }
        }
        let passes = seen.withLock { $0 }, counts = passes.map(\.checked)
        #expect(counts.first.map { (1..<all).contains($0) } == true, "\(counts)")
        #expect(counts == counts.sorted() && passes.allSatisfy { $0.of == all })
        if paused {
            #expect(phone.geocoder.calls.isEmpty)
            #expect(try await phone.cellsLeft() == nil, "nothing is noted as looked for")
            #expect(try await phone.s.pipeline.run().isComplete)
        } else {
            #expect(counts.last == all)
        }
        #expect(try await phone.country(of: phone.inTheVatican) == ["VA"])
        #expect(try await phone.country(of: phone.atTheCastle) == ["IT"])
    }

    /// Switched off, nothing is sent and every place stays; switched on again, they are asked for.
    @Test func switchedOffNothingIsAsked() async throws {
        let phone = try await Phone()
        try await phone.asBefore()
        var settings = await phone.s.pipeline.settings
        settings.privacy.allowOnlineGeocoding = false
        _ = await phone.s.pipeline.update(settings: settings)
        _ = try await phone.s.pipeline.run()
        #expect(phone.geocoder.calls.isEmpty)
        #expect(try await phone.country(of: phone.inTheVatican) == ["IT"])
        settings.privacy.allowOnlineGeocoding = true
        _ = await phone.s.pipeline.update(settings: settings)
        _ = try await phone.s.pipeline.run()
        #expect(try await phone.country(of: phone.inTheVatican) == ["VA"])
    }

    /// The photos count as located all the while: no "0 von …" for places that are there.
    @Test func theCountOfPlacesDoesNotFall() async throws {
        let phone = try await Phone()
        try await phone.asBefore()
        let lowest = Locked(Int.max), total = phone.assets.count
        _ = try await phone.s.pipeline.run { progress in
            if progress.stage == .places, progress.total > 0 { lowest.withLock { $0 = min($0, progress.completed) } }
        }
        #expect(lowest.withLock { $0 } == total)
    }

    /// Two visits to the square, in 2024 and in 2025, both stored as Italy by the version before.
    struct TwoVisits {
        let s: Setup, assets: [AssetSnapshot], old: Set<AssetID>, new: Set<AssetID>

        init(precision: Double) async throws {
            var library = LibraryBuilder()
            library.daily(from: "2024-01-01", to: "2025-06-30", at: Fixture.Places.munichHome, perDay: 1, hour: 18,
                          skipping: [("2024-04-10", "2024-04-13"), ("2025-04-10", "2025-04-13")])
            var visits: [Set<AssetID>] = []
            for year in [2024, 2025] {
                library.daily(from: "\(year)-04-10", to: "\(year)-04-13", at: colosseum, perDay: 4, hour: 9)
                visits.append(Set(library.daily(from: "\(year)-04-12", to: "\(year)-04-12", at: square, perDay: 5, hour: 14)))
            }
            (old, new, assets) = (visits[0], visits[1], library.assets)
            let geocoder = FakeGeocoder(answers: answers)
            s = try AnalysisReliabilityTests().setup(photos: 1, geocoder: geocoder, progressEvery: 5)
            await s.reader.set(assets: assets)
            geocoder.failures = [.offline]
            _ = try await s.pipeline.run()
            geocoder.failures = []
            let home = PlaceComponents(isoCountryCode: "DE", country: "Deutschland", locality: "München")
            try await s.store.setPlaces(Dictionary(uniqueKeysWithValues: assets.compactMap { asset in
                asset.usableLocation.map { at in
                    (asset.id, ResolvedPlace(components: GeoMath.distance(at, Fixture.Places.munichHome) < 50_000 ? home : rome,
                                             source: .gpsReverseGeocoded, resolvedAt: Fixture.date("2025-07-01"), precisionMeters: precision))
                }
            }))
            try await s.store.removeValue(forKey: AnalysisPipeline.Key.borderCells)
        }

        func countries(of photos: Set<AssetID>) async throws -> Set<String> {
            let places = try await s.store.places()
            return Set(photos.map { places[$0]?.components.isoCountryCode ?? "-" })
        }
    }

    /// The first run after the update looks at one year only ("Jahr ausprobieren"): the photos of the other years at the same place follow
    /// with it or with the next run, and do not keep the wrong country for good.
    @Test(arguments: [1_000.0, 5_000.0]) func aTrialYearFirstLeavesNoOtherYearWrong(_ precision: Double) async throws {
        let phone = try await TwoVisits(precision: precision)
        _ = try await phone.s.pipeline.run(scope: .year(2025))
        #expect(try await phone.countries(of: phone.new) == ["VA"])
        _ = try await phone.s.pipeline.run(scope: .all)
        #expect(try await phone.countries(of: phone.old) == ["VA"])
    }

    /// At the first run after the update Albumist sees only a selection; then all photos again.
    @Test(arguments: [1_000.0, 5_000.0]) func photosOutsideTheSelectionFollowWhenTheyAreBack(_ precision: Double) async throws {
        let phone = try await TwoVisits(precision: precision)
        await phone.s.reader.set(access: .limited)
        await phone.s.reader.set(selection: Set(phone.assets.map(\.id)).subtracting(phone.old))
        _ = try await phone.s.pipeline.run()
        #expect(try await phone.countries(of: phone.new) == ["VA"])
        await phone.s.reader.set(selection: nil)
        await phone.s.reader.set(access: .full)
        _ = try await phone.s.pipeline.run()
        #expect(try await phone.countries(of: phone.old) == ["VA"])
    }

    /// The same when the user pauses the read they come back in: for the next run they are back already (BEFUNDE Z673).
    @Test func photosBackInAPausedReadFollowToo() async throws {
        let phone = try await TwoVisits(precision: 1_000), nearlyAll = phone.assets.count - 10
        await phone.s.reader.set(access: .limited)
        await phone.s.reader.set(selection: Set(phone.assets.map(\.id)).subtracting(phone.old))
        _ = try await phone.s.pipeline.run()
        await phone.s.reader.set(selection: nil)
        await phone.s.reader.set(access: .full)
        let control = AnalysisRunControl()
        await phone.s.reader.set(onWholeReadProgress: { if $0 >= nearlyAll { control.pause() } })
        #expect(try await phone.s.pipeline.run(control: control).pausedBecause == .userPaused)
        #expect(try await phone.countries(of: phone.old) == ["IT"])
        await phone.s.reader.set(onWholeReadProgress: nil)
        _ = try await phone.s.pipeline.run()
        #expect(try await phone.countries(of: phone.old) == ["VA"])
    }
}

extension BorderPlacesRunTests {
    /// BEFUNDE Z737: a build with Z630 has looked over the library already and noted nothing beside tiny countries and in areas without a
    /// code. The next build looks once more, also where a night had asked for 1 km.
    @Test(arguments: [5_000.0, 1_000]) func aBuildThatKnewFewerBordersIsCaughtUp(_ precision: Double) async throws {
        let capDail = GeoCoordinate(latitude: 43.7213, longitude: 7.4056), base = GeoCoordinate(latitude: 34.9918, longitude: 33.7772)
        var library = LibraryBuilder()
        let inFrance = Set(library.daily(from: "2025-04-10", to: "2025-04-12", at: capDail, perDay: 3, hour: 9))
        let onCyprus = Set(library.daily(from: "2025-05-10", to: "2025-05-12", at: base, perDay: 3, hour: 9))
        let geocoder = FakeGeocoder(answers: [(capDail, PlaceComponents(isoCountryCode: "FR", country: "France", locality: "Cap-d'Ail")),
                                              (base, PlaceComponents(isoCountryCode: "CY", country: "Cyprus", locality: "Xylotymbou"))])
        let s = try AnalysisReliabilityTests().setup(photos: 1, geocoder: geocoder)
        await s.reader.set(assets: library.assets)
        geocoder.failures = [.offline]
        _ = try await s.pipeline.run()
        geocoder.failures = []
        var empty = PlaceComponents(country: "Dekelia")
        empty.isoCountryCode = ""   // as that build stored it
        try await s.store.setPlaces(Dictionary(uniqueKeysWithValues: library.assets.map { asset in
            (asset.id, ResolvedPlace(components: onCyprus.contains(asset.id) ? empty : .init(isoCountryCode: "MC", country: "Monaco", locality: "Monaco"),
                                     source: .gpsReverseGeocoded, resolvedAt: Fixture.date("2025-07-01"), precisionMeters: precision))
        }))
        try await s.store.removeValue(forKey: AnalysisPipeline.Key.borderCells)
        try await s.store.setValue(Set<GeoCell>(), forKey: AnalysisPipeline.Key.earlierBorderCells)
        geocoder.lock.withLock { $0 = [] }
        _ = try await s.pipeline.run()
        let places = try await s.store.places(), asked = geocoder.calls.count
        #expect(inFrance.allSatisfy { places[$0]?.components.isoCountryCode == "FR" })
        #expect(onCyprus.allSatisfy { places[$0]?.components.isoCountryCode == "CY" })
        #expect(try await s.store.value(Set<GeoCell>.self, forKey: AnalysisPipeline.Key.earlierBorderCells) == nil)
        _ = try await s.pipeline.run()
        #expect(asked > 0 && geocoder.calls.count == asked, "\(asked), then \(geocoder.calls.count)")
    }
}
