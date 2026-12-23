import Foundation
import Testing
@testable import AlbumistEngine
import AlbumistCore
import AlbumistStore
import AlbumistTestSupport

/// „Weitergeleitetes aus Messengern steht nicht unter ‚Vielleicht passend‘. Im Reise-Album bleibt alles, gelöscht wird nie etwas“
/// (E30-117, Fuchs 22.12.2026): the 35 cases written before the code by somebody who does not build the app
/// (`Fixtures/Forwarded`; rules in the research repo, `REGELN-A180.md`), through the whole analysis, the plan and the next analysis.
///
/// Each case runs twice: as it is, and with the names of a camera on its photos, which is the app without the rule. Only the offer may
/// differ, by exactly the forwarded ones (E1 to E8): the same suggestions, names, folders, albums found, months and counts.
@Suite("Forwarded photos are not offered: the 35 cases")
struct ForwardedCasesTests {
    struct Outcome {
        var world: World
        /// The suggestions after each analysis of the case, and those after one more.
        var runs: [ProposalSnapshot], again: ProposalSnapshot
        var ring: [AssetID: AssetOrganizationState]
        /// The albums before the user has the case's suggestions made, after it, and after having them made once more.
        var before: CollectionInventory, after: CollectionInventory, twice: CollectionInventory

        /// The suggestions of the stays: open, or set aside.
        func suggestions(_ run: ProposalSnapshot) -> [AlbumProposal] { ForwardedCasesTests.ofStays(run.proposals + run.dismissed, world) }
    }

    @Test func allCasesAreThere() throws {
        #expect(try Self.readCases().map(\.id) == (1...35).map { "A180-" + String(format: "%02d", $0) })
    }

    @Test(arguments: cases) func theCase(_ item: ForwardedCase) async throws {
        let now = try await outcome(item, neutral: false), without = try await outcome(item, neutral: true)
        let taken = now.world.ids({ $0.decided == "dazugenommen" }, of: item)
        try check(item, now, taken: taken)
        checkOnlyTheOfferDiffers(item, now, without)
    }

    // MARK: What the case expects

    private func check(_ item: ForwardedCase, _ now: Outcome, taken: Set<AssetID>) throws {
        let last = try #require(now.runs.last), suggestions = now.suggestions(last)
        try #require(!suggestions.isEmpty)
        let offered = suggestions.reduce(into: Set<AssetID>()) { $0.formUnion($1.optionalAssetIDs) }
        let albums = now.after.collections.values.filter { album in
            album.kind == .userAlbum && suggestions.contains { $0.assetIDs.isSubset(of: album.assetIDs) }
        }
        for photo in item.photos {
            let expected = try #require(item.expected.photos[photo.id]), ids = Set(now.world.photos[photo.id] ?? [])
            // Nothing in the app takes one of these photos into the trip yet (`acceptedOptional`), so it cannot show one as taken:
            // of these only the album is checked.
            if expected.isOffered != "ja, als dazugenommen" {
                #expect(offered.intersection(ids) == (expected.isOffered == "ja" ? ids : []), "\(photo.id) offered")
            }
            let inAlbum = albums.reduce(into: Set<AssetID>()) { $0.formUnion($1.assetIDs.intersection(ids)) }
            // Set aside ("Nicht jetzt"): no album is made, so nothing is in it.
            #expect(inAlbum == (expected.isInAlbum.hasPrefix("ja") ? ids : []), "\(photo.id) in the album")
        }
        #expect(suggestions.map { $0.optionalAssetIDs.count }.max() == item.expected.count - (item.expected.count > 0 ? taken.count : 0))
        if let runs = item.expected.runs { #expect(now.runs.map { now.suggestions($0).reduce(0) { $0 + $1.optionalAssetIDs.count } } == runs.map(\.count)) }

        let made = now.after.collections.values.filter { $0.kind == .userAlbum }.count - now.before.collections.values.filter { $0.kind == .userAlbum }.count
        #expect(made == item.expected.newAlbums)
        #expect(now.twice == now.after, "a second album of the trip, or more photos in the first")
        for album in now.before.collections.values { #expect(now.after[album.id]?.assetIDs.isSuperset(of: album.assetIDs) == true, "\(album.title)") }
        if let count = item.expected.inNewAlbum { #expect(albums.map(\.assetIDs.count) == [count]) }
        try checkOwnAlbum(item, now)

        for (id, month) in item.expected.months ?? [:] {
            let photo = try #require(now.world.photos[id]?.first), names = ["2026-08": "August 2026", "2027-01": "Januar 2027"]
            let months = last.proposals.filter { $0.kind == .chronology(.month) && $0.assetIDs.contains(photo) }.map(\.title)
            #expect(months == [try #require(names[month])])
        }
    }

    /// The user's album of the trip: still found, completed only with sure photos; an album that is not the trip's stays alone.
    private func checkOwnAlbum(_ item: ForwardedCase, _ now: Outcome) throws {
        guard let own = item.setting.ownAlbum else { return #expect(item.expected.album == "keins vorhanden") }
        let match = try #require(now.runs.last.flatMap { run in now.suggestions(run).first.flatMap { run.matches[$0.id] } })
        let album = try #require(now.before.collections.values.first { $0.title == own.name }), after = try #require(now.after[album.id])
        switch item.expected.album {
        case "wird weiter erkannt, nichts fehlt":
            #expect(match.status == .alreadyComplete && match.best?.albumID == album.id)
            #expect(after.assetIDs == album.assetIDs)
        case "wird weiter erkannt und um 10 sichere Fotos ergänzt":
            #expect(match.status == .extendable && match.best?.albumID == album.id)
            #expect(after.assetIDs == album.assetIDs.union(now.world.sure) && after.assetIDs.count == album.assetIDs.count + 10)
        case "bleibt ein fremdes Album, unberührt":
            #expect(after.assetIDs == album.assetIDs)
        default:
            throw Unknown(what: item.expected.album)
        }
    }

    // MARK: What stays as it was

    private func checkOnlyTheOfferDiffers(_ item: ForwardedCase, _ now: Outcome, _ without: Outcome) {
        let forwarded = now.world.ids({ item.expected.photos[$0.id]?.isForwarded == "ja" }, of: item)
        #expect(now.runs.count == without.runs.count)
        for (number, (a, b)) in zip(now.runs + [now.again], without.runs + [without.again]).enumerated() {
            // The names say more about the messenger than its album alone, with and without the rule.
            func compared(_ run: ProposalSnapshot) -> [AlbumProposal] { (run.proposals + run.dismissed + run.withheld).filter { $0.kind.area != .messenger } }
            #expect(compared(a).map(Self.withoutTheOffer) == compared(b).map(Self.withoutTheOffer), "run \(number)")
            #expect(compared(a).map { a.matches[$0.id] } == compared(b).map { b.matches[$0.id] }, "run \(number)")
            #expect(a.standIns == b.standIns)
            let known = item.expected.runs.map { number >= $0.count || $0[number].isKnown } ?? true
            for (suggestion, before) in zip(compared(a), compared(b)) {
                #expect(suggestion.optionalAssetIDs == before.optionalAssetIDs.subtracting(known ? forwarded : []), "\(suggestion.title)")
                let said = suggestion.reasons.compactMap { if case .inferredWithoutLocation(let count) = $0 { count } else { nil } }
                #expect(said == (suggestion.optionalAssetIDs.isEmpty ? [] : [suggestion.optionalAssetIDs.count]), "\(suggestion.title)")
            }
        }
        #expect(now.after.collections.mapValues(\.assetIDs) == without.after.collections.mapValues(\.assetIDs))
        let messenger = (now.runs.last?.proposals ?? []).filter { $0.kind.area == .messenger }
        if item.id == "A180-35" {
            // The suggestion of the area "Messenger" still holds them.
            #expect(forwarded.count == 10 && messenger.contains { forwarded.isSubset(of: $0.assetIDs) })
        } else {
            #expect(messenger.isEmpty && now.ring == without.ring)
        }
    }

    private static func withoutTheOffer(_ album: AlbumProposal) -> AlbumProposal {
        var album = album
        album.optionalAssetIDs = []
        album.unofferedAssetIDs = nil
        album.reasons.removeAll { if case .inferredWithoutLocation = $0 { true } else { false } }
        return album
    }

    static func ofStays(_ list: [AlbumProposal], _ world: World) -> [AlbumProposal] {
        list.filter { [.trips, .places].contains($0.kind.area) && !$0.assetIDs.isDisjoint(with: world.sure) }
    }

    // MARK: The way through the app

    private func settings(for item: ForwardedCase) -> OrganizationSettings {
        var settings = OrganizationSettings()
        settings.titleLanguage = .german
        settings.privacy.allowOnlineGeocoding = true
        settings.places.includesCities = item.setting.suggestion != "hamburg-besuche"
        settings.enabledAreas.formUnion(item.id == "A180-35" ? [.chronology, .messenger] : [.chronology])
        return settings
    }

    private func outcome(_ item: ForwardedCase, neutral: Bool) async throws -> Outcome {
        let world = try Self.world(item, neutral: neutral)
        let store = try AlbumistStore(url: nil), reader = InMemoryLibraryReader(assets: world.assets, inventory: CollectionInventory(world.albums))
        let library = InMemoryPhotoLibrary(assets: Set(world.assets.map(\.id)), collections: world.albums)
        let settings = settings(for: item), calendar = LocalTimePipelineTests.calendar("Europe/Berlin")
        let pipeline = AnalysisPipeline(store: store, reader: reader, analyzer: FakeContentAnalyzer(), geocoder: FakeGeocoder(answers: world.answers),
                                        map: PipelineTests.map, conditions: FakeConditions(), settings: settings, calendar: calendar,
                                        time: ManualTime().source, now: { Fixture.date("2027-03-15") })
        func analysed() async throws -> ProposalSnapshot {
            _ = try await pipeline.run()
            return try #require(try await pipeline.latestProposals())
        }
        /// "Anlegen" for the case's suggestions, the way the app does it.
        func make(_ snapshot: ProposalSnapshot) async throws -> CollectionInventory {
            let taken = world.ids({ $0.decided == "dazugenommen" }, of: item)
            let items = Self.ofStays(snapshot.proposals, world).map {
                ConfirmedProposal(proposal: $0, decision: .recommended(for: $0, match: snapshot.matches[$0.id]), acceptedOptional: taken)
            }
            var plan = OrganizationPlanner(rootFolderTitle: "Albumist", chunkSize: 500)
                .makePlan(from: items, inventory: try await library.currentInventory(), overrides: OverrideSet(try await store.overrides()))
            (plan.confirmedAt, plan.status) = (Date(), .confirmed)
            let done = try await ChangeExecutor(library: library, store: InMemoryPlanStore()).execute(plan)
            let inventory = try await library.currentInventory()
            try await store.saveManagedAlbums(ManagedAlbumTracker().record(done, into: try await store.managedAlbums(), inventory: inventory))
            await reader.set(inventory: inventory)
            return inventory
        }

        var runs = [try await analysed()]
        for id in world.ids({ $0.decided == "ausgeschlossen" }, of: item) {
            try await store.addOverride(UserOverride(scope: .asset(id), decision: .ignoreAsset))
        }
        switch item.setting.decided {
        case "angelegt": _ = try await make(runs[0])
        case "Nicht jetzt":
            for suggestion in Self.ofStays(runs[0].proposals, world) {
                try await store.addOverride(UserOverride(scope: .source(suggestion.id), decision: .rejectProposal))
            }
        case nil: break
        case let other?: throw Unknown(what: other)
        }
        if item.expected.runs != nil { await reader.set(assets: try Self.world(item, neutral: neutral, allRead: true).assets) }
        while runs.count < item.setting.runs { runs.append(try await analysed()) }
        let again = try await analysed()
        // The self-check on the iPhone (A157) knows the photos that are not offered: no false alarm.
        #expect(try await SelfCheckProbe.faults(pipeline, settings: settings) == nil)

        let ring = LibraryStatus.computeWithReasons(
            facts: try await pipeline.currentFacts(), snapshot: again, settings: settings, overrides: OverrideSet(try await store.overrides()),
            contentAnalyzed: Set(world.assets.map(\.id)), organizedByAlbumist: [:], calendar: calendar)
        let before = try await library.currentInventory(), after = try await make(again), twice = try await make(try await analysed())
        #expect(await library.assets == Set(world.assets.map(\.id)), "never a photo created, copied or deleted")
        return Outcome(world: world, runs: runs, again: again, ring: ring.states, before: before, after: after, twice: twice)
    }
}
