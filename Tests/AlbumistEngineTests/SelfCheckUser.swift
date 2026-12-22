import Foundation
@testable import AlbumistCore
@testable import AlbumistEngine
import AlbumistStore
import AlbumistTestSupport

/// Someone who uses the app between two analyses, for the self-check (`SelfCheckDecisionTests`): each decision reaches the
/// store and the photo library the way the app's own code brings it there.
struct SelfCheckUser {
    typealias Analysis = LibraryPropertyTests.Analysis
    typealias Seeded = RandomLibraryTests.Seeded

    enum Act: String, CaseIterable {
        case ignoreOne, ignoreSome, ignoreTrip, exclude, takeOut
        case reject, choose, create, title
        case split, join, places, home, noHome
        case deletePhotos, deleteAlbum, renameAlbum, newAlbum, selection, scope
        case trips, cities, countries, primary, language, repeatedTrips, dayTrips, transfer
    }

    let analysis: Analysis
    var assets: [AssetSnapshot]
    var settings = Analysis.settings
    var scope = OrganizationScope.all
    private let photos: InMemoryPhotoLibrary

    init(_ analysis: Analysis, _ assets: [AssetSnapshot], albums: [CollectionSnapshot]) {
        self.analysis = analysis
        self.assets = assets
        photos = InMemoryPhotoLibrary(assets: Set(assets.map(\.id)), collections: albums)
    }

    /// Makes one decision and says which; nil where there is nothing to decide on.
    mutating func decide(_ act: Act, _ chance: inout Seeded) async throws -> String? {
        let trips = try await analysis.store.value([Trip].self, forKey: AnalysisPipeline.Key.trips) ?? []
        guard let snapshot = try await analysis.pipeline.latestProposals() else { return nil }
        var what: String?
        switch act {
        case .ignoreOne, .ignoreSome, .ignoreTrip, .exclude: what = try await leaveOut(act, of: trips, &chance)
        case .takeOut, .reject, .choose, .create, .title: what = try await answer(act, of: snapshot, &chance)
        case .split, .join: what = try await correct(act, trips, &chance)
        case .places, .home, .noHome: what = try await sayHome(act, trips, &chance)
        case .deletePhotos, .deleteAlbum, .renameAlbum, .newAlbum, .selection:
            what = try await changeLibrary(act, trips, titles: snapshot.proposals.map(\.title), &chance)
        case .scope, .trips, .cities, .countries, .primary, .language, .repeatedTrips, .dayTrips, .transfer: what = try await set(act, &chance)
        }
        return what.map { $0.isEmpty ? act.rawValue : "\(act.rawValue) \($0)" }
    }

    // MARK: Photos of a trip

    private func leaveOut(_ act: Act, of trips: [Trip], _ chance: inout Seeded) async throws -> String? {
        guard let trip = Seeded.one(of: trips, &chance) else { return nil }
        let share = act == .exclude ? 3 : 5, some = trip.geotaggedAssetIDs.filter { _ in Int.random(in: 0..<10, using: &chance) < share }
        switch act {
        case .ignoreOne: _ = try await analysis.store.ignoreAssets(Seeded.one(of: trip.geotaggedAssetIDs, &chance).map { [$0] } ?? [])
        case .ignoreSome: _ = try await analysis.store.ignoreAssets(some)
        case .ignoreTrip: _ = try await analysis.store.ignoreAssets(trip.geotaggedAssetIDs)
        default:
            var corrections = try await analysis.pipeline.tripCorrections()
            corrections.excludedAssets.formUnion(some)
            try await analysis.pipeline.setTripCorrections(corrections)
        }
        return ""
    }

    // MARK: Suggestions

    private func answer(_ act: Act, of snapshot: ProposalSnapshot, _ chance: inout Seeded) async throws -> String? {
        let store = analysis.store, named = act == .choose || act == .create
        guard let chosen = Seeded.one(of: snapshot.proposals.filter { !named || !$0.requiresUserName }, &chance) else { return nil }
        let decision = ProposalDecision.recommended(for: chosen, match: snapshot.matches[chosen.id])
        switch act {
        case .takeOut:
            for id in chosen.assetIDs.sorted() where Int.random(in: 0..<10, using: &chance) < 3 {
                try await store.addOverride(UserOverride(scope: .assetInSource(id, chosen.id), decision: .neverAdd))
            }
            _ = try await analysis.pipeline.rematch()
        case .reject: try await store.addOverride(UserOverride(scope: .source(chosen.id), decision: .rejectProposal))
        case .choose:
            var decisions = try await store.value([AlbumistID: ProposalDecision].self, forKey: AnalysisPipeline.Key.decisions) ?? [:]
            decisions[chosen.id] = decision
            try await store.setValue(decisions, forKey: AnalysisPipeline.Key.decisions)
        case .title:
            var titles = try await store.value([AlbumistID: String].self, forKey: AnalysisPipeline.Key.titles) ?? [:]
            titles[chosen.id] = Seeded.one(of: ["Mein Album", "Rom", "Urlaub", chosen.title], &chance)
            try await store.setValue(titles, forKey: AnalysisPipeline.Key.titles)
        default: try await create(chosen, decision)
        }
        return "\(chosen.kind) \(chosen.title)"
    }

    /// The album in the photo library, as after a tap on „Anlegen“.
    private func create(_ chosen: AlbumProposal, _ decision: ProposalDecision) async throws {
        var plan = OrganizationPlanner(rootFolderTitle: settings.rootFolderTitle)
            .makePlan(from: [ConfirmedProposal(proposal: chosen, decision: decision)], inventory: try await photos.currentInventory(),
                      overrides: OverrideSet(try await analysis.store.overrides()))
        plan.confirmedAt = Date()
        plan.status = .confirmed
        let executed = try await ChangeExecutor(library: photos, store: InMemoryPlanStore()).execute(plan), after = try await photos.currentInventory()
        try await analysis.store.saveInventory(after)
        try await analysis.store.saveManagedAlbums(ManagedAlbumTracker().record(executed, into: try await analysis.store.managedAlbums(), inventory: after))
        await analysis.reader.set(inventory: after)
        _ = try await analysis.pipeline.rematch()
    }

    // MARK: Trips and home

    private func correct(_ act: Act, _ trips: [Trip], _ chance: inout Seeded) async throws -> String? {
        let trips = trips.sorted { $0.start < $1.start }, corrections = try await analysis.pipeline.tripCorrections()
        if act == .split {
            guard let trip = Seeded.one(of: trips.filter { $0.end > $0.start }, &chance) else { return nil }
            let part = trip.end.timeIntervalSince(trip.start) * Double.random(in: 0.2...0.8, using: &chance)
            try await analysis.pipeline.setTripCorrections(corrections.splitting(at: trip.start.addingTimeInterval(part)))
        } else {
            guard let (one, next) = Seeded.one(of: zip(trips, trips.dropFirst()).filter({ $1.end > $0.start }), &chance) else { return nil }
            try await analysis.pipeline.setTripCorrections(corrections.merging(DateInterval(start: one.start, end: next.end)))
        }
        return ""
    }

    private func sayHome(_ act: Act, _ trips: [Trip], _ chance: inout Seeded) async throws -> String? {
        let pipeline = analysis.pipeline
        switch act {
        case .places:
            guard let trip = Seeded.one(of: trips, &chance) else { return nil }
            let isPlace = Bool.random(using: &chance)
            try await pipeline.setHomeChange(places: try await pipeline.recurringPlaceAnswers().answering(isPlace, at: trip.centroid, name: nil, date: Date()))
        case .home:
            guard let center = Seeded.one(of: assets.compactMap(\.usableLocation), &chance) else { return nil }
            try await pipeline.setHomeChange(home: HomeSettings(
                mode: .confirmed, confirmed: HomePlace(id: AlbumistID("home"), center: center, components: nil),
                confirmedFrom: Seeded.one(of: assets.compactMap(\.creationDate), &chance)))
        default: try await pipeline.setHomeChange(home: HomeSettings(mode: Bool.random(using: &chance) ? .none : .automatic))
        }
        _ = try await pipeline.resuggest()
        return ""
    }

    // MARK: The photo library

    /// `titles`: those of the suggestions; an own album may be called like one of them.
    private mutating func changeLibrary(_ act: Act, _ trips: [Trip], titles: [String], _ chance: inout Seeded) async throws -> String? {
        let photosOfATrip = Seeded.one(of: trips, &chance)?.geotaggedAssetIDs ?? []
        switch act {
        case .deletePhotos:
            // Four of ten of one trip, two of a hundred of the rest.
            let trip = Set(photosOfATrip)
            let gone = Set(assets.map(\.id).filter { Int.random(in: 0..<100, using: &chance) < (trip.contains($0) ? 40 : 2) })
            assets.removeAll { gone.contains($0.id) }
            await analysis.reader.set(assets: assets)
            await edit { albums in
                albums.map { album in
                    var album = album
                    album.assetIDs.subtract(gone)
                    return album
                }
            }
        case .selection:
            // Access to some of the photos only, or to all of them again.
            let share = Int.random(in: 3...12, using: &chance), some = assets.map(\.id).filter { _ in Int.random(in: 0..<10, using: &chance) < share }
            await analysis.reader.set(access: share < 10 ? .limited : .full)
            await analysis.reader.set(selection: share < 10 ? Set(some) : nil)
        default:
            let number = Int.random(in: 0..<1_000_000, using: &chance), title = Seeded.one(of: titles + ["Album"], &chance) ?? "Album"
            let held = Set(photosOfATrip.prefix(Int.random(in: 1...40, using: &chance)))
            await edit { before in
                var all = before
                let albums = all.indices.filter { all[$0].kind != .folder }
                if act == .newAlbum {
                    all.append(CollectionSnapshot(id: CollectionID("own-\(number)"), title: title, assetIDs: held))
                } else if !albums.isEmpty, act == .renameAlbum {
                    all[albums[number % albums.count]].title = title
                } else if !albums.isEmpty {
                    all.remove(at: albums[number % albums.count])
                }
                return all
            }
        }
        // What the user changed in Apple Photos becomes a decision, as in the app (`ManagedAlbumTracker`).
        let store = analysis.store, current = try await photos.currentInventory()
        await analysis.reader.set(inventory: current)
        let seen = ManagedAlbumTracker().reconcile(try await store.managedAlbums(), with: current)
        for override in seen.newOverrides { try await store.addOverride(override) }
        try await store.saveManagedAlbums(seen.updatedStates)
        return ""
    }

    private func edit(_ change: @Sendable ([CollectionSnapshot]) -> [CollectionSnapshot]) async {
        await photos.userEdit { $0 = CollectionInventory(change($0.collections.values.sorted { $0.id.rawValue < $1.id.rawValue })) }
    }

    // MARK: Settings

    private mutating func set(_ act: Act, _ chance: inout Seeded) async throws -> String? {
        let pipeline = analysis.pipeline
        switch act {
        case .scope:
            let albums = try await photos.currentInventory().collections.values.filter { $0.kind != .folder }.map(\.id).sorted { $0.rawValue < $1.rawValue }
            let years = assets.compactMap(\.creationDate).map { Calendar.albumistDefault.component(.year, from: $0) }
            scope = [.all, Seeded.one(of: years, &chance).map { .year($0) }, Seeded.one(of: albums, &chance).map { .album($0) }]
                .compactMap { $0 }.randomElement(using: &chance) ?? .all
            try await pipeline.setScope(scope)
        case .primary: settings.primaryAreas = Seeded.one(of: [[.trips], [.places], [.trips, .places], [], [.screenshots, .trips]], &chance) ?? []
        case .transfer:
            guard let country = Seeded.one(of: try await changesOfPlanes(), &chance) else { return nil }
            settings.countedTransfers.formSymmetricDifference([country])
        default: turn(act)
        }
        await pipeline.update(settings: settings)
        if act == .cities || act == .countries { _ = try await pipeline.resuggest(always: true) }
        return act == .scope ? "\(scope)" : ""
    }

    private mutating func turn(_ act: Act) {
        switch act {
        case .trips: settings.enabledAreas.formSymmetricDifference([.trips])
        case .cities: settings.places.includesCities.toggle()
        case .countries: settings.places.includesCountries.toggle()
        case .language: settings.titleLanguage = settings.titleLanguage == .german ? .english : .german
        case .repeatedTrips: settings.trips.placeCollectionForRepeatedTrips.toggle()
        default: settings.trips.includeDayTrips.toggle()
        }
    }

    /// The countries the user only changed planes in: a tap in the passport counts one all the same.
    private func changesOfPlanes() async throws -> [String] {
        let snapshot = try await analysis.pipeline.latestProposals()
        return try await analysis.pipeline.derivedLibrary(snapshot: snapshot, settings: settings, managed: [], scope: scope, ownAlbums: [])
            .travelCount.trips.flatMap(\.transfers).sorted()
    }
}

extension RandomLibraryTests.Seeded {
    static func one<T>(of all: [T], _ chance: inout Self) -> T? { all.isEmpty ? nil : all[Int.random(in: all.indices, using: &chance)] }
}
