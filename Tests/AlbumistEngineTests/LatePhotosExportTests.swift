import Foundation
import Testing
@testable import AlbumistEngine
import AlbumistCore
import AlbumistStore
import AlbumistTestSupport

/// A148 F11: photos that arrive later for a trip whose album is already made, written down for ChatGPT's independent
/// comparison (Research `kampagnen/referenz-v2/late_photos_compare.py`, contract in `OUTCOME-COMPARE.md`). Runs only with
/// `ALBUMIST_LATE_OUT` (a folder), `ALBUMIST_LATE_PHASE`, `ALBUMIST_LATE_SEEDS` (e.g. `1,2,3`) and
/// `ALBUMIST_LATE_APP_COMMIT` set; it adds no rule of its own. Synthetic data only.
///
/// Two phases, so the plan is pinned before the photos arrive. `plan`: the random library of a seed
/// (`RandomLibraryTests.library(seed:)`) is analysed, the first clean trip of the generator's plan (`cleanTrip`) gets its
/// album as "Übernehmen" makes it (`makeAlbum`), and the test writes the photos (`fixture/<seed>.json`) and
/// `picks/<seed>.json`: the generator's trips, the choice, the album, the trip suggestions and Photos as it is then. The
/// harness checks the choice, plans three photos (before, between and after the trip's photos), writes them with all
/// others to `after/<seed>.json`, writes the plan and pins all three files. `run`: the same steps again (the same bytes
/// and the same album, or the test stops); then exactly the pinned photos arrive, the library is analysed again, the
/// trip's suggestion gets the decision "Übernehmen" gives it (`takeLate`), and that decision is carried out. Written:
/// `trace/<seed>.json` for the comparison and `evidence/<seed>.json`, from which the harness sets the flags.
@Suite("Late photos export (A148 F11)")
struct LatePhotosExportTests {
    typealias Lifecycle = LifecycleExportTests

    static let environment = ProcessInfo.processInfo.environment
    static let output = environment["ALBUMIST_LATE_OUT"].map { URL(fileURLWithPath: $0) }
    static let phase = environment["ALBUMIST_LATE_PHASE"]
    static let seeds = (environment["ALBUMIST_LATE_SEEDS"] ?? "").split(separator: ",").compactMap { Int($0) }
    /// No other photo this close to the trip's first and last photo (12 hours), so the photos that arrive stand alone.
    static let window: TimeInterval = 43_200
    /// No photo of another trip of the generator this close (7 days): two trips with no time at home between them are one
    /// journey for the app (seed 22: Australia and Italy in one suggestion), not an isolated trip.
    static let tripGap: TimeInterval = 604_800
    /// The first and the last photo at least 15 hours from the start of a month (UTC). The photos that arrive an hour
    /// before the first and after the last then fall in the trip's months in every time zone (UTC−12 to UTC+14), so its
    /// title has no reason to change (seed 136: a photo at 00:20 in Prague turned „März 2025“ into „März–April 2025“).
    static let monthMargin: TimeInterval = 54_000

    @Test(.enabled(if: output != nil && ["plan", "run"].contains(phase ?? "")), arguments: seeds.isEmpty ? [0] : seeds)
    func export(seed: Int) async throws {
        let out = try #require(Self.output)
        let commit = Self.environment["ALBUMIST_LATE_APP_COMMIT"] ?? "unknown"
        if Self.phase == "plan" {
            try await Self.planPhase(seed: seed, out: out, commit: commit)
        } else {
            try await Self.runPhase(seed: seed, out: out, commit: commit)
        }
    }

    /// The world of the lifecycle export, with Photos also knowing the photos that arrive later (an in-memory library
    /// only adds photos it knows); nothing else in the world sees them before they arrive.
    static func world(seed: Int, arriving: Set<AssetID> = []) throws -> Lifecycle.World {
        let w = try Lifecycle.world(seed: seed)
        let photos = InMemoryPhotoLibrary(assets: Set(w.library.assets.map(\.id)).union(arriving), collections: w.library.albums)
        return Lifecycle.World(library: w.library, settings: w.settings, store: w.store, reader: w.reader, photos: photos,
                               pipeline: w.pipeline)
    }

    /// The first trip of the generator's plan, by its first photo, that suits F11 (the harness checks the same rule on
    /// the fixture): at least as many photos as a trip suggestion needs, each with a date and a place, in no album of the
    /// user; no other photo from 12 hours before its first to 12 hours after its last, no photo of another trip within
    /// 7 days, and its first and last photo at least 15 hours from the start of a month.
    static func cleanTrip(_ library: RandomLibraryTests.Library, minPhotos: Int) -> Int? {
        let byID = Dictionary(library.assets.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        func start(_ index: Int) -> Date { library.trips[index].photos.compactMap { byID[$0]?.creationDate }.min() ?? .distantFuture }
        let order = library.trips.indices.sorted { (start($0), $0) < (start($1), $1) }
        return order.first { index in
            let others = Set(library.trips.indices.filter { $0 != index }.flatMap { library.trips[$0].photos })
            return clean(library.trips[index].photos, others: others, library: library, byID: byID, minPhotos: minPhotos)
        }
    }

    static func clean(_ photos: [AssetID], others: Set<AssetID>, library: RandomLibraryTests.Library, byID: [AssetID: AssetSnapshot],
                      minPhotos: Int) -> Bool {
        let members = Set(photos)
        let assets = photos.compactMap { byID[$0] }
        let dates = assets.compactMap(\.creationDate)
        guard members.count >= minPhotos, assets.count == photos.count, dates.count == assets.count,
              assets.allSatisfy({ $0.location != nil }), let first = dates.min(), let last = dates.max(),
              farFromMonthStart(first), farFromMonthStart(last) else { return false }
        let near = library.assets.contains { asset in
            guard !members.contains(asset.id), let date = asset.creationDate else { return false }
            let gap = others.contains(asset.id) ? tripGap : window
            return date >= first.addingTimeInterval(-gap) && date <= last.addingTimeInterval(gap)
        }
        return !near && library.albums.allSatisfy { $0.assetIDs.isDisjoint(with: members) }
    }

    /// Whether a moment is at least `monthMargin` from the start of its month and of the next one (UTC).
    static func farFromMonthStart(_ date: Date) -> Bool {
        guard let month = Fixture.calendar.dateInterval(of: .month, for: date) else { return false }
        return date.timeIntervalSince(month.start) >= monthMargin && month.end.timeIntervalSince(date) >= monthMargin
    }

    /// What one step of the app did: the suggestion, its decision, the plan carried out, and why not, if not.
    struct Step {
        var proposal: AlbumProposal?
        var decision: ProposalDecision?
        var plan: ChangePlan?
        var foundChanges = false
        var why: [String] = []
    }

    /// "Übernehmen" on the trip's suggestion, as the app does it: the recommended decision (it must make a new album), the
    /// album check, the plan, run and finalized (`LifecycleExportTests.carryOut`).
    static func makeAlbum(for photos: [AssetID], in w: Lifecycle.World, snapshot: ProposalSnapshot) async throws -> Step {
        let members = Set(photos)
        let holders = snapshot.proposals.filter { $0.kind == .trip && !$0.assetIDs.isDisjoint(with: members) }
        guard holders.count == 1 else { return Step(why: ["the trip is in \(holders.count) trip suggestions"]) }
        let decision = ProposalDecision.recommended(for: holders[0], match: snapshot.matches[holders[0].id])
        guard case .createNew = decision else { return Step(proposal: holders[0], decision: decision, why: ["recommended \(decision)"]) }
        return try await carryOut(holders[0], decision, in: w)
    }

    /// The photos arrived and the library was analysed again: the trip suggestion holding most of them (the comparison
    /// checks that there is exactly one) gets the decision "Übernehmen" gives it, and that decision is carried out.
    static func takeLate(_ late: Set<AssetID>, of photos: [AssetID], in w: Lifecycle.World, snapshot: ProposalSnapshot) async throws -> Step {
        let wanted = late.union(photos)
        let holder = snapshot.proposals.filter { $0.kind == .trip && !$0.assetIDs.isDisjoint(with: wanted) }.max {
            ($0.assetIDs.intersection(late).count, $1.id.rawValue) < ($1.assetIDs.intersection(late).count, $0.id.rawValue)
        }
        guard let holder else { return Step(why: ["no trip suggestion holds the trip"]) }
        let decision = ProposalDecision.recommended(for: holder, match: snapshot.matches[holder.id])
        guard decision.isAccepted, !decision.isKeepExisting else {
            return Step(proposal: holder, decision: decision, why: ["nothing to carry out: \(decision)"])
        }
        return try await carryOut(holder, decision, in: w)
    }

    static func carryOut(_ proposal: AlbumProposal, _ decision: ProposalDecision, in w: Lifecycle.World) async throws -> Step {
        let check = try await ManagedAlbumCheck(store: w.store, library: w.photos).run(access: .full)
        let plan = OrganizationPlanner(rootFolderTitle: w.settings.rootFolderTitle).makePlan(
            from: [ConfirmedProposal(proposal: proposal, decision: decision)], inventory: check.inventory,
            overrides: OverrideSet(try await w.store.overrides()))
        let blocking = plan.conflicts.filter(\.isBlocking)
        guard blocking.isEmpty else {
            return Step(proposal: proposal, decision: decision, foundChanges: check.foundChanges, why: ["blocking conflicts: \(blocking)"])
        }
        let done = try await Lifecycle.carryOut(plan, in: w)
        return Step(proposal: proposal, decision: decision, plan: done, foundChanges: check.foundChanges)
    }

    /// The album Albumist remembers for a suggestion.
    static func album(of step: Step, in w: Lifecycle.World) async throws -> CollectionID? {
        guard let id = step.proposal?.id, step.plan != nil else { return nil }
        return try await w.store.managedAlbums().first { $0.allSourceIDs.contains(id) }?.albumID
    }

    /// Phase `plan`: the photos before, and the album made for the clean trip.
    static func planPhase(seed: Int, out: URL, commit: String) async throws {
        let w = try world(seed: seed)
        let complete = try await w.pipeline.run().isComplete
        let snapshot = try await w.pipeline.latestProposals()
        let chosen = cleanTrip(w.library, minPhotos: w.settings.trips.minPhotos)
        var step = Step()
        if complete, let chosen, let snapshot {
            step = try await makeAlbum(for: w.library.trips[chosen].photos, in: w, snapshot: snapshot)
        }
        let picks = Picks(seed: seed, commit: commit, world: w, complete: complete, chosen: chosen, step: step,
                          album: try await album(of: step, in: w), snapshot: snapshot,
                          inventory: try await w.photos.currentInventory())
        try Lifecycle.write(try fixture(w, seed: seed), to: out, "fixture", seed)
        try Lifecycle.write(try picks.json(), to: out, "picks", seed)
    }

    /// Phase `run`: only for a seed the harness pinned. The same album again, then the pinned photos arrive.
    static func runPhase(seed: Int, out: URL, commit: String) async throws {
        let folder = { (name: String) in out.appendingPathComponent("\(name)/\(seed).json") }
        guard FileManager.default.fileExists(atPath: folder("pins").path) else { return }
        let pins = try LatePins(Data(contentsOf: folder("pins")))
        let plan = try LatePlan(Data(contentsOf: folder("plan")))
        let w = try world(seed: seed, arriving: plan.late)
        let arriving = try Arrivals(Data(contentsOf: folder("after")), plan: plan, before: w.library.assets)
        var complete = [try await w.pipeline.run().isComplete]
        let first = try #require(try await w.pipeline.latestProposals())
        let chosen = try confirmInput(w, seed: seed, commit: commit, pinned: (plan, pins), fixture: Data(contentsOf: folder("fixture")))
        let photos = w.library.trips[chosen].photos
        let made = try await makeAlbum(for: photos, in: w, snapshot: first)
        guard try await album(of: made, in: w)?.rawValue == plan.albumID else {
            throw Lifecycle.ExportError.stopped("seed \(seed): the album made now is not the pinned one (\(made.why))")
        }
        let before = try await w.photos.currentInventory()
        await w.reader.set(assets: w.library.assets + arriving.late)
        complete.append(try await w.pipeline.run().isComplete)
        let second = try #require(try await w.pipeline.latestProposals())
        let taken = try await takeLate(plan.late, of: photos, in: w, snapshot: second)
        let after = taken.plan == nil ? nil : try await w.photos.currentInventory()
        let trace = Trace(commit: commit, pins: pins, first: first, second: second, taken: taken, before: before, after: after)
        try Lifecycle.write(try trace.json(), to: out, "trace", seed)
        let evidence = Evidence(seed: seed, commit: commit, world: w, complete: complete, made: made, taken: taken, arriving: arriving,
                                wanted: plan.late.union(photos))
        try Lifecycle.write(try await evidence.json(first: first, second: second), to: out, "evidence", seed)
    }

    /// The input of the run is the pinned one: the same photos to the byte, the same app, the same trip with the same
    /// times. Returns the trip's index.
    static func confirmInput(_ w: Lifecycle.World, seed: Int, commit: String, pinned: (plan: LatePlan, pins: LatePins),
                             fixture: Data) throws -> Int {
        let (plan, pins) = pinned
        guard try Self.fixture(w, seed: seed) == fixture, plan.baseline == w.library.assets.map(\.id.rawValue).sorted(),
              plan.appCommit == commit, plan.before == pins.before, plan.after == pins.after else {
            throw Lifecycle.ExportError.stopped("seed \(seed): the synthetic input or the app is not the one pinned")
        }
        guard let chosen = cleanTrip(w.library, minPhotos: w.settings.trips.minPhotos),
              plan.original == micros(w.library.trips[chosen].photos, in: w.library) else {
            throw Lifecycle.ExportError.stopped("seed \(seed): the pinned trip is not the clean trip of this library")
        }
        return chosen
    }

    /// The photos' times in whole microseconds since 1970 (UTC), as the contract has them.
    static func micros(_ photos: [AssetID], in library: RandomLibraryTests.Library) -> [String: Int] {
        let byID = Dictionary(library.assets.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        return Dictionary(photos.compactMap { id in
            byID[id]?.creationDate.map { (id.rawValue, Int(($0.timeIntervalSince1970 * 1_000_000).rounded())) }
        }, uniquingKeysWith: { first, _ in first })
    }
}
