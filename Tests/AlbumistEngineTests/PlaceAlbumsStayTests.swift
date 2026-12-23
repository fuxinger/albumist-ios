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

    static func record(_ id: AlbumistID, _ members: Set<AssetID>, album: CollectionID = "rom", made: Bool = true) -> ManagedAlbumState {
        ManagedAlbumState(albumID: album, sourceID: id, lastKnownTitle: "Rom", lastKnownParentID: nil, lastKnownMembers: members,
                          addedByAlbumist: members, createdByAlbumist: made)
    }

    /// The suggestions matched beside the album "Rom" with `album`, recorded for `record`.
    static func matched(_ open: [AlbumProposal], album: Set<AssetID>, record id: AlbumistID = town, made: Bool = true, dismissed: [AlbumProposal] = [],
                        places: [AlbumistID: PlaceAlbums.Place] = [town: .init(name: "Rom", level: .locality)]) -> [MatchStatus?] {
        let inventory = CollectionInventory([CollectionSnapshot(id: "rom", title: "Rom", assetIDs: album)]), records = [record(id, album, made: made)]
        let trips = open.filter { $0.kind == .trip }.map(\.assetIDs), all = open + dismissed
        let matches = AnalysisPipeline.match(open, dismissed: dismissed, against: inventory, overrides: OverrideSet(),
                                             assignments: AnalysisPipeline.assignments(records, proposals: all, inventory: inventory),
                                             places: PlaceAlbums(records: records, found: places, proposals: all, inventory: inventory),
                                             trips: trips)
        return open.map { matches[$0.id]?.status }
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

    /// Recorded for an ID nothing has today, an album Albumist made is some other suggestion's: only one of its name goes on with
    /// it. The towns may just not be looked up yet (after a rebuild, or from an old safety copy on a new iPhone).
    @Test func anAlbumOfAnUnknownRecord() {
        let trips = [Self.trip("Mai", Self.ids("a", 60)), Self.trip("Oktober", Self.ids("b", 10))]
        let old = AlbumistID("before"), ofBoth = Self.ids("a", 50).union(Self.ids("b", 5)), ofOne = Self.ids("a", 50)
        for places in [[:], [Self.town: PlaceAlbums.Place(name: "Rom", level: .locality)]] {
            #expect(Self.matched(trips, album: ofBoth, record: old, places: places) == [.newAlbumRequired, .newAlbumRequired])
            #expect(Self.matched(trips, album: ofOne, record: old, places: places) == [.newAlbumRequired, .newAlbumRequired])
            // The user's own album, only extended by Albumist once, is matched like any.
            #expect(Self.matched(trips, album: ofBoth, record: old, made: false, places: places) == [.extendable, .newAlbumRequired])
            // A trip's own record stays its album.
            #expect(Self.matched(trips, album: ofOne, record: trips[0].id, places: places) == [.extendable, .newAlbumRequired])
        }
        // The suggestion of its name: the town again, or a trip whose album lost its ID.
        for kind in [ProposalKind.placeCollection(.locality), .trip] {
            let same = AlbumProposal(id: AlbumistID("now"), kind: kind, title: "Rom", assetIDs: Self.ids("a", 60), reliability: .likely)
            #expect(Self.matched([same], album: ofOne, record: old, places: [:]) == [.extendable])
        }
    }

    /// The album of a trip that became part of another one is the bigger trip's to go on with, as before. One recorded for a trip
    /// and for something unknown is only the trip's.
    @Test func theAlbumOfARememberedTripIsMatchedLikeAny() {
        let both = Self.trip("Mai bis Juni", Self.ids("a", 60)), part = AlbumistID("part"), album = Self.ids("a", 50)
        let inventory = CollectionInventory([CollectionSnapshot(id: "rom", title: "Rom, Mai", assetIDs: album)])
        func status(_ p: AlbumProposal, _ record: ManagedAlbumState, remembered: [AlbumistID], dismissed: [AlbumProposal] = []) -> MatchStatus? {
            var places = PlaceAlbums(records: [record], proposals: [p] + dismissed, inventory: inventory)
            places.leaveOut(trips: remembered)
            let matches = AnalysisPipeline.match([p], dismissed: dismissed, against: inventory, overrides: OverrideSet(), assignments: [:], places: places)
            return matches[p.id]?.status
        }
        #expect(status(both, Self.record(part, album), remembered: []) == .newAlbumRequired)
        #expect(status(both, Self.record(part, album), remembered: [part, both.id]) == .extendable)
        var two = Self.record(part, album)
        two.otherSourceIDs = [AlbumistID("unknown town")]
        let later = AlbumProposal(id: part, kind: .trip, title: "Rom, Mai", assetIDs: Self.ids("a", 55), reliability: .likely)
        #expect(status(later, two, remembered: [part]) == .extendable)
        #expect(status(both, two, remembered: [part, both.id], dismissed: [later]) == .newAlbumRequired)
    }

    /// Two albums recorded for one town: no trip is added to either (second check, round 2).
    @Test func bothAlbumsOfOneTownStayAsTheyAre() {
        let trips = [Self.trip("Mai", Self.ids("a", 100)), Self.trip("Oktober", Self.ids("b", 10))]
        let small = Self.ids("b", 10), large = Self.ids("a", 60).union(small)
        let inventory = CollectionInventory([CollectionSnapshot(id: "rom", title: "Rom", assetIDs: small),
                                             CollectionSnapshot(id: "rom2", title: "Rom", assetIDs: large)])
        let records = [Self.record(Self.town, small), Self.record(Self.town, large, album: "rom2")]
        let matches = AnalysisPipeline.match(trips, dismissed: [], against: inventory, overrides: OverrideSet(),
                                             assignments: AnalysisPipeline.assignments(records, proposals: trips, inventory: inventory),
                                             places: PlaceAlbums(records: records, before: [Self.town: .init(name: "Rom", level: .locality)]),
                                             trips: trips.map(\.assetIDs))
        #expect(matches[trips[0].id]?.status == .newAlbumRequired)
        // Exactly the small trip's photos: that album is the trip's too.
        #expect(matches[trips[1].id]?.status == .alreadyComplete && matches[trips[1].id]?.best?.albumID == "rom")
    }

    /// The place's own suggestion goes on with the album under another ID (the visits for the town). Its trip does not, nor does
    /// any other place: a spot in it (named by the user or not), the region around it, the country of its name.
    @Test func onlyThePlacesOwnSuggestionGoesOnWithItsAlbum() {
        let album = Self.ids("a", 60), trip = Self.trip("Mai", Self.ids("b", 700))
        func place(_ title: String, _ kind: ProposalKind, _ photos: Set<AssetID>) -> AlbumProposal {
            AlbumProposal(id: AlbumistID("now"), kind: kind, title: title, assetIDs: photos, reliability: .likely)
        }
        let rome = place("Rom", .placeCollection(.locality), album.union(trip.assetIDs))
        #expect(Self.matched([trip, rome], album: album) == [.newAlbumRequired, .extendable])
        // Before the trips held all its photos, or with towns on again: recorded for the suggestion itself.
        #expect(Self.matched([trip, rome], album: album, record: rome.id) == [.newAlbumRequired, .extendable])
        let others: [(String, ProposalKind)] = [("Häufiger Ort in Rom", .frequentPlace), ("Wohnung in Rom", .frequentPlace),
                                                ("Latium", .placeCollection(.administrativeArea)), ("Italien", .placeCollection(.country)),
                                                ("Hauptstadt Rom", .placeCollection(.subAdministrativeArea))]
        for (title, kind) in others {
            for photos in [45, 70, 90] {
                let status = Self.matched([place(title, kind, Self.ids("a", photos))], album: album)
                #expect(status == [.newAlbumRequired], "\(title) \(photos)")
            }
        }
        #expect(Self.matched([place("Rom", .placeCollection(.country), Self.ids("a", 90))], album: album) == [.nameConflict])
    }

    /// Suggestions stored by the version before have no list of the places: what they are about names its places.
    @Test func aTripsOwnPlaceIsKnownWithoutTheList() {
        let key = PlaceKey(level: .locality, path: "it/lazio/roma")
        var trip = Self.trip("Mai", Self.ids("a", 48))
        trip.placeKeys = [key]
        for id in [PlaceAlbums.id(ofPlace: key), PlaceAlbums.id(ofVisitsTo: key)] {
            #expect(Self.matched([trip], album: Self.ids("a", 30), record: id, places: [:]) == [.newAlbumRequired])
        }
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

    /// Any mix of suggestions beside an old album of the town: whatever is not for the town leaves it alone.
    @Test func randomSuggestionsLeaveTheTownsAlbumAlone() {
        var random = RandomLibraryTests.Seeded(state: 1178)
        let kinds: [(String, ProposalKind)] = [("Rom, Mai", .trip), ("Wohnung in Rom", .frequentPlace), ("Rom", .placeCollection(.locality)),
                                               ("Latium", .placeCollection(.administrativeArea)), ("Rom", .placeCollection(.country)),
                                               ("Italien", .placeCollection(.country))]
        var extended = 0
        for _ in 0..<1500 {
            let album = Self.ids("p", Int.random(in: 5...120, using: &random))
            let open = kinds.shuffled(using: &random).prefix(Int.random(in: 1...4, using: &random)).enumerated().map { index, one in
                let start = Int.random(in: 0...60, using: &random), end = start + Int.random(in: 5...120, using: &random)
                return AlbumProposal(id: AlbumistID("s\(index)"), kind: one.1, title: one.0, assetIDs: Set((start..<end).map { AssetID("p\($0)") }),
                                     reliability: .certain)
            }
            for (p, status) in zip(open, Self.matched(open, album: album)) {
                if p.title == "Rom", p.kind == .placeCollection(.locality) { extended += status == .extendable ? 1 : 0; continue }
                // Complete in it with the same photos, or with all of them in the album of its own name (A160 F16): nothing is added.
                let same = Double(p.assetIDs.intersection(album).count) / Double(p.assetIDs.union(album).count)
                let complete = same >= 0.9 || p.title == "Rom" && p.assetIDs.isSubset(of: album)
                #expect(status != .extendable && (status != .alreadyComplete || complete), "\(p.kind) \(p.title): \(String(describing: status)) at \(same)")
            }
        }
        #expect(extended > 100, "the town goes on with it")
    }

    /// Three days in Rome with few photos and the holiday with most of them; `day`: four photos of a day there that is no trip.
    static func rome(_ lib: inout LibraryBuilder) {
        lib.daily(from: "2025-01-01", to: "2026-06-30", at: Fixture.Places.munichHome, perDay: 1, everyNthDay: 2, hour: 19,
                  skipping: [("2025-05-11", "2025-05-20"), ("2025-02-08", "2025-02-12")])
        lib.daily(from: "2025-02-09", to: "2025-02-11", at: Fixture.Places.rome, perDay: 2, hour: 10)
        lib.daily(from: "2025-05-12", to: "2025-05-19", at: Fixture.Places.rome, perDay: 6, hour: 10)
    }

    /// The whole pipeline: an album "Rom" made for the town or for the visits to it, matched in a run and again afterwards, with
    /// "Städte als eigene Alben" on, or switched off since (second check, round 2: only on was safe). It holds a part of one
    /// trip, or all photos of both, as when it was made.
    @Test(arguments: [true, false], [30, 60]) func noTripFillsTheOldAlbumWhateverIsSwitchedOn(towns: Bool, photos: Int) async throws {
        for build in [HomePipelineTests.munichAndRome, Self.rome] as [@Sendable (inout LibraryBuilder) -> Void] {
            var lib = LibraryBuilder()
            build(&lib)
            let there = lib.assets.filter { $0.usableLocation.map { GeoMath.distance($0, Fixture.Places.rome) < 10_000 } == true }
            let part = Set(there.sorted { ($0.creationDate ?? .distantPast) < ($1.creationDate ?? .distantPast) }.prefix(photos).map(\.id))
            let before = try HomePipelineTests().setup(build)
            _ = try await before.pipeline.run()
            let ids = PlaceAlbums.places(in: try await before.pipeline.currentFacts()).filter { $0.value.name == "Rom" }.map(\.key)
            #expect(ids.count == 2)
            for id in ids {
                let album = CollectionSnapshot(id: "album-rom", title: "Rom", assetIDs: part)
                let s = try HomePipelineTests().setup(build, inventory: CollectionInventory([album]))
                try await s.store.saveManagedAlbums([Self.record(id, part, album: "album-rom")])
                var settings = s.settings
                settings.places.includesCities = towns
                await s.pipeline.update(settings: settings)
                _ = try await s.pipeline.run()
                for snapshot in [try await s.pipeline.latestProposals(), try await s.pipeline.rematch()] {
                    let now = try #require(snapshot), trips = now.proposals.filter { $0.kind == .trip }
                    #expect(!trips.isEmpty && trips.allSatisfy { now.matches[$0.id]?.status == .newAlbumRequired }, "\(towns) \(photos)")
                    // Where the place is kept back, the old album's photos still count as sorted.
                    for place in now.withheld where place.title == "Rom" { #expect(now.matches[place.id]?.best?.albumID == "album-rom") }
                    #expect(!now.proposals.contains { $0.kind == .frequentPlace }, "no album of the town by another name")
                }
            }
        }
    }

    /// Five outings to a lake town and, with `holiday`, ten days there with more than nine tenths of the photos: the town goes with
    /// that trip (rule 2), the album of the visits stays open.
    static func outings(_ lib: inout LibraryBuilder, holiday: Bool) {
        let days = ["2025-05-04", "2025-06-08", "2025-07-13", "2025-08-17", "2025-09-14"]
        lib.daily(from: "2025-01-01", to: "2026-10-31", at: Fixture.Places.munichHome, perDay: 2, hour: 19,
                  skipping: days.map { ($0, $0) } + [("2026-04-01", "2026-04-10")])
        for day in days { lib.daily(from: day, to: day, at: Fixture.Places.gardaLake, perDay: 12, hour: 10) }
        if holiday { lib.daily(from: "2026-04-01", to: "2026-04-10", at: Fixture.Places.gardaLake, perDay: 70, hour: 8) }
    }

    /// The visits go on with the album made for the town (second check, round 2: they got a second one), the holiday does not.
    @Test func theVisitsKeepTheAlbumMadeForTheirTown() async throws {
        let before = try HomePipelineTests().setup { Self.outings(&$0, holiday: false) }
        _ = try await before.pipeline.run()
        let place = { (s: ProposalSnapshot) in s.proposals.first { if case .placeCollection = $0.kind { true } else { false } } }
        let first = try #require(try await before.pipeline.latestProposals().flatMap(place))
        let album = CollectionSnapshot(id: "album-old", title: first.title, assetIDs: first.assetIDs)
        let s = try HomePipelineTests().setup({ Self.outings(&$0, holiday: true) }, inventory: CollectionInventory([album]))
        try await s.store.saveManagedAlbums([Self.record(first.id, first.assetIDs, album: "album-old")])
        _ = try await s.pipeline.run()
        for snapshot in [try await s.pipeline.latestProposals(), try await s.pipeline.rematch()] {
            let now = try #require(snapshot), visits = try #require(place(now)), holiday = try #require(now.proposals.first { $0.kind == .trip })
            #expect(visits.id != first.id, "the case is about another ID")
            #expect(now.matches[visits.id]?.status == .extendable && now.matches[visits.id]?.best?.albumID == "album-old")
            #expect(now.matches[holiday.id]?.status == .newAlbumRequired)
        }
    }
}

// The whole pipeline: built anew, albums made by hand, the first launch after the update.
extension PlaceAlbumsStayTests {
    /// Built anew while the photos name only regions and countries: looking places up is off, or does not answer yet. The album
    /// stays the town's, whether what it was made for was kept with the records before (third check) or not (fourth check: the
    /// first thing after the update, or an old safety copy).
    @Test(arguments: [true, false], [true, false])
    func theAlbumStaysTheTownsWhenItsNameIsNoLongerKnown(kept: Bool, lookupOff: Bool) async throws {
        let part = Set(CountryFolderPipelineTests.romePhotos().first.sorted { $0.rawValue < $1.rawValue }.prefix(30))
        let album = CollectionSnapshot(id: "album-rom", title: "Rom", assetIDs: part)
        let s = try HomePipelineTests().setup(HomePipelineTests.munichAndRome, inventory: CollectionInventory([album]))
        _ = try await s.pipeline.run()
        let id = try #require(try await s.pipeline.latestProposals()?.withheld.first { $0.title == "Rom" }?.id)
        try await s.store.saveManagedAlbums([Self.record(id, part, album: "album-rom")])
        if kept { _ = try await s.pipeline.run() }
        #expect(try await s.store.value([AlbumistID: PlaceAlbums.Place].self, forKey: AnalysisPipeline.Key.placeAlbums)?.isEmpty != kept)
        try await Self.withoutTownNames(s, lookupOff: lookupOff)
        let now = try #require(try await s.pipeline.latestProposals()), trips = now.proposals.filter { $0.kind == .trip }
        #expect(!PlaceAlbums.places(in: try await s.pipeline.currentFacts()).values.contains { $0.name == "Rom" }, "the case: the town is not known")
        #expect(trips.count == 2 && trips.allSatisfy { now.matches[$0.id]?.status == .newAlbumRequired })
    }

    static func withoutTownNames(_ s: HomePipelineTests.Setup, lookupOff: Bool) async throws {
        if lookupOff {
            var settings = s.settings
            settings.privacy.allowOnlineGeocoding = false
            await s.pipeline.update(settings: settings)
        } else {
            s.geocoder.failures = Array(repeating: .offline, count: 5_000)
        }
        try await s.pipeline.resetAnalysis()
        _ = try await s.pipeline.run()
    }

    /// An album the user made by hand in Albumist ("Zu Album hinzufügen …", "Neues Album") is matched like any: the trip goes on
    /// with it or is complete in it, whatever it is called, and gets no second album (fifth check). After the update a trip
    /// accepted for it stays accepted.
    @Test(arguments: [("Urlaub Rom", 48, 8), ("Urlaub Rom", 30, 0), ("Unsere Woche in Rom", 40, 0)])
    func anAlbumMadeByHandIsMatchedLikeAny(title: String, ofTrip: Int, others: Int) async throws {
        let rome = CountryFolderPipelineTests.romePhotos(), trip = rome.first.sorted { $0.rawValue < $1.rawValue }
        let home = try HomePipelineTests().setup(HomePipelineTests.munichAndRome).lib.assets.map(\.id).filter { !rome.first.union(rome.second).contains($0) }
        let members = Set(trip.prefix(ofTrip) + home.sorted { $0.rawValue < $1.rawValue }.prefix(others))
        // As the app does it: the album's plan, carried out and recorded.
        let hand = AlbumProposal(id: AlbumistID(), kind: .rule, title: title, assetIDs: members, reliability: .certain)
        let confirmed = ConfirmedProposal(proposal: hand, decision: .createNew(title: title, folderPath: nil))
        var plan = OrganizationPlanner(rootFolderTitle: "").makePlan(from: [confirmed], inventory: CollectionInventory())
        for i in plan.steps.indices {
            var made: CollectionID?
            if case .createAlbum(let key, _, _) = plan.steps[i].operation { (made, plan.resolvedKeys[key]) = ("hand", "hand") }
            plan.steps[i].state = .succeeded(createdID: made, verifiedAt: Fixture.date("2026-11-01"))
        }
        plan.status = .completed
        let inventory = CollectionInventory([CollectionSnapshot(id: "hand", title: title, assetIDs: members)])
        let records = ManagedAlbumTracker().record(plan, into: [], inventory: inventory)
        #expect(records.map(\.sourceID) == [hand.id] && records.allSatisfy(\.createdByAlbumist), "the case")
        let s = try HomePipelineTests().setup(HomePipelineTests.munichAndRome, inventory: inventory)
        try await s.store.saveManagedAlbums(records)
        _ = try await s.pipeline.run()
        var now = try #require(try await s.pipeline.latestProposals())
        let place = try #require(now.proposals.first { $0.kind == .trip && $0.assetIDs == rome.first })
        #expect(now.matches[place.id]?.status == (ofTrip == 48 ? .alreadyComplete : .extendable) && now.matches[place.id]?.best?.albumID == "hand")
        now.matcherVersion = 7
        try await s.store.setValue(now, forKey: AnalysisPipeline.Key.proposals)
        try await s.store.setValue([place.id: ProposalDecision.extendExisting("hand")], forKey: AnalysisPipeline.Key.decisions)
        #expect(try await s.pipeline.refreshMatchesIfOutdated().reopened.isEmpty)
    }

    /// The album "Italien" Albumist made for the country while countries were on, and only one trip is there: the country is no
    /// suggestion then, and the trip goes on with its album as before (sixth check, F1). At the first launch after the update too.
    @Test(arguments: [(48, 0, MatchStatus.alreadyComplete), (40, 0, .extendable), (48, 8, .alreadyComplete)])
    func theAlbumOfACountryWithOneTripIsMatchedLikeAny(ofTrip: Int, others: Int, expected: MatchStatus) async throws {
        func oneTrip(_ lib: inout LibraryBuilder) {
            lib.daily(from: "2025-01-01", to: "2026-06-30", at: Fixture.Places.munichHome, perDay: 1, everyNthDay: 2, hour: 19,
                      skipping: [("2025-05-11", "2025-05-20")])
            lib.daily(from: "2025-05-12", to: "2025-05-19", at: Fixture.Places.rome, perDay: 6, hour: 10)
        }
        let photos = try HomePipelineTests().setup(oneTrip).lib.assets
        let inRome = photos.filter { $0.usableLocation.map { GeoMath.distance($0, Fixture.Places.rome) < 10_000 } ?? false }.map(\.id)
        let members = Set(inRome.prefix(ofTrip) + photos.map(\.id).filter { !inRome.contains($0) }.prefix(others))
        let inventory = CollectionInventory([CollectionSnapshot(id: "italy", title: "Italien", assetIDs: members)])
        let s = try HomePipelineTests().setup(oneTrip, inventory: inventory), italy = PlaceAlbums.id(ofPlace: PlaceKey(level: .country, path: "it"))
        try await s.store.saveManagedAlbums([Self.record(italy, members, album: "italy")])
        _ = try await s.pipeline.run()
        var now = try #require(try await s.pipeline.latestProposals())
        #expect(!(now.proposals + now.unshown).contains { $0.id == italy }, "the case")
        let trip = try #require(now.proposals.first { $0.kind == .trip })
        #expect(trip.assetIDs.count == 48 && now.matches[trip.id]?.status == expected && now.matches[trip.id]?.best?.albumID == "italy")
        now.matcherVersion = 7
        try await s.store.setValue(now, forKey: AnalysisPipeline.Key.proposals)
        try await s.store.setValue([trip.id: ProposalDecision.extendExisting("italy")], forKey: AnalysisPipeline.Key.decisions)
        let refresh = try await s.pipeline.refreshMatchesIfOutdated()
        #expect(refresh.reopened.isEmpty && refresh.snapshot?.matches[trip.id]?.status == expected)
    }

    /// At the first launch after the update: a trip accepted for the town's old album under the rules before is open again, before
    /// any new analysis, with towns off too.
    @Test func anAcceptedTripIsOpenAgainAfterTheUpdate() async throws {
        let part = Set(CountryFolderPipelineTests.romePhotos().first.sorted { $0.rawValue < $1.rawValue }.prefix(30))
        let album = CollectionSnapshot(id: "album-rom", title: "Rom", assetIDs: part)
        let s = try HomePipelineTests().setup(HomePipelineTests.munichAndRome, inventory: CollectionInventory([album]))
        var settings = s.settings
        settings.places.includesCities = false
        await s.pipeline.update(settings: settings)
        _ = try await s.pipeline.run()
        let town = try #require(PlaceAlbums.places(in: try await s.pipeline.currentFacts()).first { $0.value.name == "Rom" }?.key)
        try await s.store.saveManagedAlbums([Self.record(town, part, album: "album-rom")])
        var stored = try #require(try await s.pipeline.latestProposals())
        let trip = try #require(stored.proposals.first { $0.kind == .trip && !$0.assetIDs.isDisjoint(with: part) })
        stored.matches[trip.id] = AlbumMatcher().match([trip], against: CollectionInventory([album]))[trip.id]
        #expect(stored.matches[trip.id]?.status == .extendable, "the case: as matched before")
        stored.matcherVersion = 7
        try await s.store.setValue(stored, forKey: AnalysisPipeline.Key.proposals)
        try await s.store.setValue([trip.id: ProposalDecision.extendExisting("album-rom")], forKey: AnalysisPipeline.Key.decisions)
        let refresh = try await s.pipeline.refreshMatchesIfOutdated()
        #expect(refresh.reopened == [trip.id] && refresh.snapshot?.matches[trip.id]?.status == .newAlbumRequired)
    }
}
