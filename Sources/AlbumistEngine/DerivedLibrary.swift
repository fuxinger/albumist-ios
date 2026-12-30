import Foundation
import AlbumistCore
import AlbumistMap
import AlbumistStore

/// What `AppModel.refreshDerived` shows that is made from the whole library, read and worked out
/// in one call off the main actor (`AnalysisPipeline.derivedLibrary`); the app only assigns it.
///
/// Review P4-02: the app read the facts, and next to them the image results of every photo and
/// the album list a second time, and awaited each pass over all photos one after the other (the
/// preview ranks, the albums that overlap, the ring); the start of the app waits for all of it.
/// Now every input is read once and the passes run side by side once everything is read: the
/// ring does not wait for the albums that overlap (only the "Alben" tab shows them), nor for
/// the preview ranks or the caches of the first draw.
///
/// Review P4-09: what the first screens made from all photos on the main thread at their first
/// draw after each refresh (the capture dates of the previews) is made here too, with the same
/// functions the app's caches fall back on (after a memory warning, say). The facts by photo id
/// too (the photo view and the search hits; 97 ms at 50,000 photos, 267 ms at 100,000 on the main
/// thread at the first lookup after every refresh).
///
/// A159 point 4 (rule P4-R1, one source): the one count of trips, countries and towns
/// (`TravelCount`) comes with every refresh, made from the facts, the trips the last analysis
/// stored, the trips Albumist suggests and the home; a year of the passport is made from the
/// count when it is chosen (`Passport.overview(year:)`, no pass over the photos).
///
/// Not what only one screen needs (second review of P4-09, SHOULD-1): the places "Dein Zuhause"
/// offers and the name of the detected home (only "Dein Zuhause" and the settings; 299 and
/// 590 ms). At every refresh they would cost battery for nothing: the app makes each off the main
/// thread when its screen first asks, once for each value of the facts (`AppModel.homeCandidates`,
/// `AppModel.detectedHomePlace`).
public struct DerivedLibrary: Sendable {
    public var facts: [AssetFacts] = []
    public var previewRanks: [AssetID: PreviewRank] = [:]
    public var inventory = CollectionInventory()
    public var merges: [AlbumOverlapAnalyzer.MergeSuggestion] = []
    /// Photos the user took out of a suggestion ("Aus Vorschlag entfernen"), by suggestion.
    public var removed: [AlbumistID: Set<AssetID>] = [:]
    /// The countries answered with yes in the passport that `travelCount` was made with (`OrganizationSettings.countedTransfers`).
    public var answered: Set<String> = []
    /// The user's decisions about single photos (`OverrideSet`), so a card counts the photos the
    /// plan adds: one taken out of an album by hand stays out (second check of A101, N-1).
    public var overrides = OverrideSet()
    public var status = DerivedLibraryStatus()
    /// `creationDates(of: facts)`.
    public var creationDates: [AssetID: Date] = [:]
    /// The one count of trips, countries and towns (A159 point 4, `TravelCount.make`). Made at every refresh, for facts on
    /// screen too: the count follows the stored trips, the suggestions and the home as well as the facts.
    public var travelCount = TravelCount()
    /// The stored trips `travelCount` was made from: the map draws them with it (Fable B1-W1).
    public var trips: [Trip] = []
    /// The facts by photo id (`FactsByID`).
    public var factsByID = FactsByID()
    /// `facts` are the facts on screen (`derivedLibrary(shown:)`): what only they make (preview
    /// ranks, capture dates, facts by id) was not made again;
    /// the app keeps its own (follow-up review, NIT1).
    public var factsOnScreen = false

    public init() {}

    /// Capture date of every photo, for time-ordered previews (the first one of an id).
    public static func creationDates(of facts: [AssetFacts]) -> [AssetID: Date] {
        Dictionary(facts.compactMap { f in f.asset.creationDate.map { (f.id, $0) } }, uniquingKeysWith: { first, _ in first })
    }

    /// The detected home at `center` with its name from the user's photos around it (town, or
    /// offline the region; `HomeName.components`, a pass over all photos). Made when "Dein
    /// Zuhause" or the settings first ask (`AppModel.detectedHomePlace`), off the main thread,
    /// never at a refresh. `nil` once its task is cancelled (new facts, delta review N3): it
    /// stops early, and a home without the name it would have had is never handed out.
    public static func namedHome(at center: GeoCoordinate, facts: [AssetFacts]) -> HomePlace? {
        let components = HomeName.components(near: center, facts: facts, stoppingWhen: { Task.isCancelled })
        return Task.isCancelled ? nil : HomePlace(center: center, components: components)
    }

    /// The same facts, not only equal ones: the same storage (one O(1) look, cheap enough for the
    /// main thread). A refresh whose facts equal the ones on screen hands those back
    /// (`derivedLibrary(shown:)`), so the app sees at once that nothing made from them changed.
    public static func sameFacts(_ a: [AssetFacts], _ b: [AssetFacts]) -> Bool {
        guard a.count == b.count else { return false }
        if a.isEmpty { return true }
        return a.withUnsafeBufferPointer { pa in b.withUnsafeBufferPointer { pb in pa.baseAddress == pb.baseAddress } }
    }

    /// The photos the user took out of each suggestion, from the overrides.
    public static func removedFromProposals(_ overrides: [UserOverride]) -> [AlbumistID: Set<AssetID>] {
        var removed: [AlbumistID: Set<AssetID>] = [:]
        for o in overrides where o.decision == .neverAdd {
            if case .assetInSource(let asset, let source) = o.scope { removed[source, default: []].insert(asset) }
        }
        return removed
    }

    /// `removed`, for `assets` as it is stored now: what was said of other photos meanwhile stays.
    public static func removed(_ removed: [AlbumistID: Set<AssetID>], with assets: Set<AssetID>, as stored: [UserOverride])
        -> [AlbumistID: Set<AssetID>] {
        var result = removed.mapValues { $0.subtracting(assets) }.filter { !$0.value.isEmpty }
        for (source, photos) in removedFromProposals(stored) {
            let these = photos.intersection(assets)
            if !these.isEmpty { result[source, default: []].formUnion(these) }
        }
        return result
    }

    /// The overrides that took exactly `assets` out of the suggestion `source`: removed by "Rückgängig" after "Aus
    /// Vorschlag nehmen" (A159 point 7), so these photos are in it again; photos taken out of it before, the same photos
    /// in other suggestions and every other choice stay.
    public static func takenOut(_ assets: Set<AssetID>, of source: AlbumistID, in overrides: [UserOverride]) -> [AlbumistID] {
        overrides.compactMap { o in
            guard o.decision == .neverAdd, case .assetInSource(let asset, let s) = o.scope, s == source, assets.contains(asset) else { return nil }
            return o.id
        }
    }

    /// A pass over the whole library, for tests (`probe`: called as each starts and ends).
    enum Piece: String, Sendable { case previewRanks, merges, status, firstDraw, factsByID, sameFacts, travelCount }
    typealias Probe = @Sendable (Piece, _ ended: Bool) async -> Void
}

extension AnalysisPipeline {
    /// Everything the overview shows that is made from the whole library (`DerivedLibrary`).
    /// `snapshot`: the suggestions as `refreshMatchesIfOutdated` returned them; `managed`:
    /// Albumist's own albums as the app knows them; `ownAlbums`: their ids, left out of the
    /// albums that overlap (a country holds its trips on purpose).
    public nonisolated func derivedLibrary(snapshot: ProposalSnapshot?, settings: OrganizationSettings, managed: [ManagedAlbumState],
                                           scope: OrganizationScope, ownAlbums: Set<CollectionID>) async throws -> DerivedLibrary {
        try await derivedLibrary(snapshot: snapshot, settings: settings, managed: managed, scope: scope, ownAlbums: ownAlbums, probe: nil)
    }

    /// `shown`: the facts on screen. When the facts read equal them (compared off the main
    /// thread), they are handed back themselves (`DerivedLibrary.sameFacts`), and what only the
    /// facts make is not made again (`factsOnScreen`): the app keeps the facts and all it made
    /// from them
    /// (delta review of the second review, N2: every refresh assigned the facts anew, so the
    /// atlas of a year and "Dein Zuhause" were made again, with a spinner and VoiceOver's
    /// focus lost, at every early look of an analysis).
    nonisolated func derivedLibrary(snapshot: ProposalSnapshot?, settings: OrganizationSettings, managed: [ManagedAlbumState],
                                    scope: OrganizationScope, ownAlbums: Set<CollectionID>, shown: [AssetFacts] = [],
                                    probe: DerivedLibrary.Probe?) async throws -> DerivedLibrary {
        let store = self.store
        // Each input once (`factsForOverview`), and everything read before any pass starts: once
        // they run, nothing throws, so no pass is left running when a read fails.
        let read = try await factsForOverview()
        let inventory = read.inventory, contents = read.contents
        var chosen = read.facts
        if !shown.isEmpty, shown.count == chosen.count, !DerivedLibrary.sameFacts(shown, chosen) {
            let readFacts = read.facts
            if await Self.pass(.sameFacts, .userInitiated, probe, { shown == readFacts }).value { chosen = shown }
        }
        let facts = chosen
        let onScreen = !shown.isEmpty && DerivedLibrary.sameFacts(facts, shown)
        let stored = try await store.overrides()
        let overrides = OverrideSet(stored)
        // The analysed photos still without their image labels ("Themen" or "Dokumente" turned
        // on since): only while one of the two is on, and only those photos.
        let labels = try await AnalysisPipeline.photosWaitingForLabels(in: store, settings: settings)
        // The one count (A159 point 4): the trips the last analysis stored, those Albumist suggests
        // as trips, shown or set aside (T1-F1), the home the user set or Albumist found, the changes of planes a tap
        // counts (P4-R5), and the photos the user took out of a trip (Z350).
        let trips = try await AnalysisPipeline.storedTrips(in: store)
        let counted = MapInput.countedTrips(shown: snapshot?.proposals ?? [], dismissed: snapshot?.dismissed ?? [])
        let removed = DerivedLibrary.removedFromProposals(stored)
        let countInput = TravelCountInput(facts: facts, trips: trips, countedTrips: counted, homeSettings: try await homeSettings(),
                                          detectedHome: try await detectedHome(), countedTransfers: settings.countedTransfers, takenOut: removed,
                                          declinedCountries: settings.declinedCountries, offshore: countriesOffshore(facts))
        // Side by side, with the priorities they had in the app: what the overview shows at once
        // user-initiated, the albums that overlap (only the "Alben" tab) as utility work until
        // they are awaited last (awaiting a task raises its priority to the waiting one's).
        let status = Self.pass(.status, .userInitiated, probe) {
            DerivedLibraryStatus.derive(facts: facts, snapshot: snapshot, settings: settings, overrides: overrides,
                                        contents: contents, labelsMissing: labels.missing, labelsRetrying: labels.retrying,
                                        managed: managed, inventory: inventory, scope: scope)
        }
        // Not for the facts on screen: the app has them made already.
        let ranks = onScreen ? nil : Self.pass(.previewRanks, .userInitiated, probe) { PreviewRank.ranks(of: facts) }
        let firstDraw = onScreen ? nil : Self.pass(.firstDraw, .userInitiated, probe) { DerivedLibrary.creationDates(of: facts) }
        // For the facts on screen too, when the trips, the suggestions or the home changed; with nothing changed the last
        // count comes back (Fable B1-W3: about 0.6 s for 50,000 photos in a debug build, at every refresh after an undo).
        let kept = await countMadeBefore(from: countInput)
        let travel = kept.map { count in Task { count } } ?? Self.pass(.travelCount, .userInitiated, probe) { TravelCount.make(countInput) }
        let byID = onScreen ? nil : Self.pass(.factsByID, .userInitiated, probe) { FactsByID(facts) }
        let merges = Self.pass(.merges, .utility, probe) { AlbumOverlapAnalyzer().suggestions(in: inventory, excluding: ownAlbums) }
        var result = DerivedLibrary()
        result.facts = facts
        result.inventory = inventory
        result.removed = removed
        result.answered = settings.countedTransfers
        result.overrides = overrides
        result.status = await status.value
        result.factsOnScreen = onScreen
        if let ranks { result.previewRanks = await ranks.value }
        if let firstDraw { result.creationDates = await firstDraw.value }
        result.travelCount = await travel.value
        result.trips = trips
        if kept == nil { await keep(result.travelCount, madeFrom: countInput) }
        if let byID { result.factsByID = await byID.value }
        result.merges = await merges.value
        return result
    }

    /// The last count (`lastCount`), when `input` has the same facts (the same storage, `DerivedLibrary.sameFacts`) and
    /// counts alike otherwise (`TravelCountInput.countsAlike`).
    func countMadeBefore(from input: TravelCountInput) -> TravelCount? {
        guard let last = lastCount, DerivedLibrary.sameFacts(last.input.facts, input.facts), last.input.countsAlike(input) else { return nil }
        return last.count
    }

    /// Keeps `count` and its input as the last count.
    func keep(_ count: TravelCount, madeFrom input: TravelCountInput) { lastCount = (input, count) }

    /// One pass over the whole library, started off any actor with its own priority (`derivedLibrary`
    /// awaits each one).
    private nonisolated static func pass<T: Sendable>(_ piece: DerivedLibrary.Piece, _ priority: TaskPriority,
                                                      _ probe: DerivedLibrary.Probe?,
                                                      _ work: @escaping @Sendable () -> T) -> Task<T, Never> {
        Task.detached(priority: priority) {
            await probe?(piece, false)
            let value = work()
            await probe?(piece, true)
            return value
        }
    }
}

/// Everything one `AppModel.refreshDerived` call shows, read and worked out off the main actor in
/// one call (`AnalysisPipeline.derivedRefresh`), so the app assigns all of it together, and only
/// when the call is newer than the result on screen (`LatestCall.mayShow`). Reviews G4-03 and
/// P4-10: the suggestions, the facts, the inventory, the history and the rest were assigned as
/// each was read, and only the last assignment asked whether the call was the newest; two
/// overlapping calls that ended in swapped order left an older call's facts next to the newer
/// call's states.
public struct DerivedRefresh: Sendable {
    /// The suggestions with their matches (`refreshMatchesIfOutdated`).
    public var snapshot: ProposalSnapshot?
    /// Suggestions matched again under newer rules ("Neu geprüft").
    public var rechecked = 0
    public var recurringReport: RecurringPlaceReport?
    /// The detected home, without its name: "Dein Zuhause" and the settings have it made when
    /// they ask (`DerivedLibrary.namedHome`, a pass over all photos).
    public var detectedHome: DetectedHome?
    public var homeNotice: HomeChangeNotice?
    /// The trips among them that were split or merged since (`outdatedTrips(in:)`).
    public var outdatedTrips: Set<AlbumistID> = []
    /// The newest plans the history shows (no undo plans), and whether there are more than `historyLimit`.
    public var history: [ChangePlan] = []
    public var historyHasMore = false
    /// The plans taken back.
    public var undone: Set<AlbumistID> = []
    /// Everything made from the whole library (`DerivedLibrary`).
    public var library = DerivedLibrary()

    public init() {}

    /// What a call applies at once, whether or not it shows its result when it ends: the
    /// decisions opened again after a recheck (the store gives them out once) and the plans taken
    /// back (settled with the free albums before the library is read, so a read that fails there
    /// does not skip it).
    public struct Once: Sendable {
        public var reopened: @Sendable (Set<AlbumistID>) async -> Void
        public var undone: @Sendable (Set<AlbumistID>) async -> Void

        public init(reopened: @escaping @Sendable (Set<AlbumistID>) async -> Void,
                    undone: @escaping @Sendable (Set<AlbumistID>) async -> Void) {
            self.reopened = reopened
            self.undone = undone
        }

        public static let nothing = Once(reopened: { _ in }, undone: { _ in })
    }
}

extension AnalysisPipeline {
    /// Everything the overview shows (`DerivedRefresh`), in the order `AppModel.refreshDerived`
    /// read it: the matches first (results of an older matching version are matched again
    /// once), then the small values, the plans, and everything made from the whole library.
    /// `managed`: Albumist's own albums as the app knows them (after its album check); their ids
    /// are left out of the albums that overlap (a country holds its trips on purpose).
    public nonisolated func derivedRefresh(settings: OrganizationSettings, managed: [ManagedAlbumState], scope: OrganizationScope,
                                           historyLimit: Int, once: DerivedRefresh.Once, shown: [AssetFacts] = []) async throws -> DerivedRefresh {
        try await derivedRefresh(settings: settings, managed: managed, scope: scope, historyLimit: historyLimit, once: once, shown: shown, probe: nil)
    }

    /// `shown`: the facts on screen (`derivedLibrary(shown:)`).
    nonisolated func derivedRefresh(settings: OrganizationSettings, managed: [ManagedAlbumState], scope: OrganizationScope,
                                    historyLimit: Int, once: DerivedRefresh.Once, shown: [AssetFacts] = [],
                                    probe: DerivedLibrary.Probe?) async throws -> DerivedRefresh {
        let store = self.store
        var result = DerivedRefresh()
        let refresh = try await refreshMatchesIfOutdated()
        await once.reopened(refresh.reopened)
        result.snapshot = refresh.snapshot
        result.rechecked = try await store.value(Int.self, forKey: AnalysisPipeline.recheckedSuggestionsKey) ?? 0
        result.recurringReport = try await recurringPlaceReport()
        result.detectedHome = try await detectedHome()
        result.homeNotice = try await homeChangeNotice()
        result.outdatedTrips = try await outdatedTrips(in: refresh.snapshot)
        let plans = try await store.planHistory(limit: historyLimit + 1)
        result.historyHasMore = plans.count > historyLimit
        result.history = plans.prefix(historyLimit).filter { $0.reverts == nil }
        result.undone = try await store.undoneTargets()
        await once.undone(result.undone)
        result.library = try await derivedLibrary(snapshot: refresh.snapshot, settings: settings, managed: managed, scope: scope,
                                                  ownAlbums: Set(managed.map(\.albumID)), shown: shown, probe: probe)
        return result
    }
}
