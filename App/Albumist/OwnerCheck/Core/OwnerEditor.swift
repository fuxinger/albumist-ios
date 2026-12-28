#if ALBUMIST_OWNER
import Foundation
import AlbumistCore
import AlbumistEngine
import AlbumistStore

/// The hand that makes the edits of `OwnerEdits`, each as the app brings it to its database (`AppModel.takeOut`, `putBack`, `splitTrip`,
/// `mergeTrips`, `undoTripChange`, `setDecision`, `ignore`), here to the copy; and its eye: what the app would show now.
struct OwnerEditor {
    typealias Act = OwnerEdits.Act
    typealias Fault = OwnerEdits.Fault
    typealias Dice = OwnerEdits.Dice

    private let copy: OwnerCopy
    private let stop: @Sendable () -> Bool
    private var app: OwnerCopy.Opened
    private let calendar: Calendar
    private let dates: [AssetID: Date]
    /// The user's own decisions, which stay as they are.
    private let ownCorrections: TripCorrections
    private var ownOut: Set<AssetID> = []
    /// The photos out of a trip by the last word on each, the ones ignored and the trips set aside here.
    private(set) var out: Set<AssetID> = []
    private var ignored: [AssetID] = []
    private var aside: [AlbumistID] = []

    /// What the edit was, in fixed words and numbers, whether an analysis came after it, and what was wrong in the middle of it.
    struct Did {
        var what: String
        var analysed = true
        var faults: [Fault] = []
    }

    struct NotEnded: Error {}

    static func word(for error: any Error) -> String { error is NotEnded ? "the analysis did not end" : "an edit failed: \(type(of: error))" }

    /// Opens the copy afresh, all of it or only the photos of `part`, and lets the app analyse it once.
    init(_ copy: OwnerCopy, part: Set<AssetID>? = nil, stoppingWhen stop: @escaping @Sendable () -> Bool) async throws {
        self.copy = copy
        self.stop = stop
        app = try await copy.opened(.init(stoppingWhen: stop), part: part)
        guard try await app.pipeline.run().isComplete else { throw NotEnded() }
        var calendar = copy.setting.calendar
        calendar.timeZone = try await app.pipeline.homeTimeZone()
        self.calendar = calendar
        ownCorrections = try await app.pipeline.tripCorrections()
        dates = DerivedLibrary.creationDates(of: try await app.store.allAssets().map { AssetFacts(asset: $0) })
        try await holdTheUsersWord()
    }

    /// The photos the user took out of trips themself. One without a place between two trips is offered in both: out of one, it is out of
    /// the other here too, or no rule could say where it belongs.
    private mutating func holdTheUsersWord() async throws {
        let library = try await derived(), snapshot = try await snapshot()
        let trips = (snapshot.proposals + snapshot.dismissed + snapshot.withheld).filter { $0.kind == .trip }
        ownOut = trips.reduce(into: []) { $0.formUnion((library.removed[$1.id] ?? []).intersection($1.assetIDs)) }
        out = ownOut
        for trip in trips {
            let inBoth = trip.assetIDs.intersection(out).subtracting(library.removed[trip.id] ?? [])
            if !inBoth.isEmpty { try await leaveOut(inBoth, of: trip) }
        }
    }

    // MARK: What the app would show

    private func snapshot() async throws -> ProposalSnapshot {
        guard let snapshot = try await app.pipeline.latestProposals() else { throw NotEnded() }
        return snapshot
    }

    private func derived() async throws -> DerivedLibrary {
        try await app.pipeline.derivedLibrary(snapshot: snapshot(), settings: copy.setting.settings, managed: copy.setting.managed,
                                              scope: snapshot().scope, ownAlbums: Set(copy.setting.managed.map(\.albumID)))
    }

    /// The trips the workshop takes, in the order of time (`AppModel.canReshape`).
    private func trips() async throws -> [AlbumProposal] {
        try await snapshot().proposals
            .filter { trip in trip.kind == .trip && trip.dateRange != nil && !copy.setting.managed.contains { $0.allSourceIDs.contains(trip.id) } }
            .sorted { ($0.dateRange?.start ?? .distantPast, $0.id.rawValue) < ($1.dateRange?.start ?? .distantPast, $1.id.rawValue) }
    }

    /// What an edit and its undoing must leave as it was.
    struct State: Equatable {
        /// The trips of the workshop with the photos they show, by name.
        var trips: [Set<AssetID>: String] = [:]
        var suggestions = 0, count: [Int] = []
        /// The rules of the self-test, by kind: how often each is broken.
        var broken: [SelfCheckKind: Int] = [:]

        func difference(from before: State) -> String {
            let gone = before.trips.filter { trips[$0.key] == nil }.count, new = trips.filter { before.trips[$0.key] == nil }.count
            let renamed = trips.filter { before.trips[$0.key].map { [$0] } != nil && before.trips[$0.key] != $0.value }.count
            return "\(gone) trips gone, \(new) new, \(renamed) renamed, suggestions \(before.suggestions) to \(suggestions), "
                + "numbers \(before.count) to \(count)"
        }
    }

    func state() async throws -> State {
        let library = try await derived(), snapshot = try await snapshot(), count = library.travelCount
        var state = State(suggestions: snapshot.proposals.count, count: [count.trips.count, count.countries.count, count.towns.count])
        for trip in try await trips() { state.trips[trip.assetIDs.subtracting(library.removed[trip.id] ?? [])] = trip.title }
        state.broken = broken(library, snapshot)
        return state
    }

    private func broken(_ library: DerivedLibrary, _ snapshot: ProposalSnapshot) -> [SelfCheckKind: Int] {
        let input = SelfCheckInput(library, snapshot: snapshot, settings: copy.setting.settings,
                                   kept: OwnerCheckWork.kept(snapshot, trips: library.trips), calendar: calendar)
        let found = SelfCheck.findings(in: input, stoppingWhen: stop)?.counts ?? [:]
        return found.filter { !$0.key.isSuspicion && $0.value > 0 }
    }

    /// The rules broken now. `analysed`: the last edit ended with an analysis; the self-test looks only after one.
    func faults(since before: State, analysed: Bool) async throws -> [Fault] {
        let library = try await derived(), snapshot = try await snapshot()
        var faults = Self.faults(try await differences(library, snapshot))
        if analysed {
            let more = broken(library, snapshot).filter { $0.value > before.broken[$0.key] ?? 0 }
            if !more.isEmpty {
                let words = more.map { "\($0.key.rawValue) \($0.value) instead of \(before.broken[$0.key] ?? 0)" }.sorted()
                faults.append(Fault(rule: .rules, story: words.joined(separator: ", ")))
            }
        }
        return faults
    }

    private func differences(_ library: DerivedLibrary, _ snapshot: ProposalSnapshot) async throws -> [TakenOutCheck.Difference] {
        let detected = try await app.pipeline.detectedHome()?.center
        let home = switch try await app.pipeline.homeSettings().home(at: Date()) {
        case .none: GeoCoordinate?.none
        case .chosen(let place): place.center
        case .detected: detected
        }
        let albums = try await app.store.loadInventory()
        return TakenOutCheck.differences(out: out, in: library, snapshot, with: .init(albums: albums, home: home, calendar: calendar))
    }

    private static func faults(_ differences: [TakenOutCheck.Difference]) -> [Fault] {
        guard !differences.isEmpty else { return [] }
        let words = differences.map { "\($0.place.rawValue): \($0.back) back, \($0.missing) missing" }
        return [Fault(rule: .takenOut, trips: Set(differences.map(\.trip)), story: words.sorted().joined(separator: ", "))]
    }

    // MARK: The edits

    /// Makes one edit; nil where there is nothing to make it with.
    mutating func play(_ act: Act, _ dice: inout Dice) async throws -> Did? {
        let trips = try await trips(), index = trips.indices.randomElement(using: &dice)
        switch act {
        case .takeOut, .takeOutDays: return try await takeOut(index, of: trips, days: act == .takeOutDays, &dice)
        case .putBack: return try await putBack(index, of: trips, &dice)
        case .split: return try await split(index, of: trips, &dice)
        case .merge: return try await merge(index, of: trips, &dice)
        case .undoOne, .undoAll: return try await undo(all: act == .undoAll, &dice)
        case .notNow, .ignore: return try await setAside(index, of: trips, photos: act == .ignore, &dice)
        case .analyse, .startAnew: return try await analyseAgain(anew: act == .startAnew)
        }
    }

    private mutating func analyse() async throws {
        guard try await app.pipeline.run().isComplete else { throw NotEnded() }
    }

    private mutating func startAnew(cutOffAfter checks: Int? = nil) throws {
        app = try copy.openedAgain(.init(cutOffAfter: checks, stoppingWhen: stop))
    }

    private func leaveOut(_ photos: Set<AssetID>, of trip: AlbumProposal) async throws {
        try await app.store.changeOverrides(adding: photos.sorted().map { UserOverride(scope: .assetInSource($0, trip.id), decision: .neverAdd) })
        _ = try await app.pipeline.rematch()
    }

    private mutating func takeOut(_ index: Int?, of trips: [AlbumProposal], days: Bool, _ dice: inout Dice) async throws -> Did? {
        guard let index else { return nil }
        let left = trips[index].assetIDs.subtracting(out).sorted { (dates[$0] ?? .distantPast, $0) < (dates[$1] ?? .distantPast, $1) }
        let photos: [AssetID] = if !days {
            left.filter { _ in Int.random(in: 0..<4, using: &dice) == 0 }
        } else if Bool.random(using: &dice) {
            Array(left.prefix(left.count / 2))
        } else {
            Array(left.suffix(left.count / 3))
        }
        guard !photos.isEmpty else { return nil }
        // Out of all that offer it, as a photo without a place between two trips is in both.
        for shown in trips where !shown.assetIDs.isDisjoint(with: photos) { try await leaveOut(shown.assetIDs.intersection(photos), of: shown) }
        out.formUnion(photos)
        return Did(what: "\(photos.count) out of trip \(index)", analysed: false)
    }

    private mutating func putBack(_ index: Int?, of trips: [AlbumProposal], _ dice: inout Dice) async throws -> Did? {
        guard let index else { return nil }
        // Not what the user took out themself: all of it can then be taken back at the end.
        let photos = trips[index].assetIDs.intersection(out).subtracting(ownOut).sorted().filter { _ in Bool.random(using: &dice) }
        guard !photos.isEmpty else { return nil }
        try await putBack(Set(photos), into: trips)
        return Did(what: "\(photos.count) back into trip \(index)", analysed: false)
    }

    private mutating func putBack(_ photos: Set<AssetID>, into trips: [AlbumProposal]) async throws {
        for shown in trips where !shown.assetIDs.isDisjoint(with: photos) {
            _ = try await app.pipeline.putBack(shown.assetIDs.intersection(photos), into: shown)
        }
        _ = try await app.pipeline.rematch()
        out.subtract(photos)
    }

    private mutating func split(_ index: Int?, of trips: [AlbumProposal], _ dice: inout Dice) async throws -> Did? {
        guard let index else { return nil }
        let days = TripWorkshop.days(of: trips[index].assetIDs.subtracting(out), dates: dates, calendar: calendar)
        guard days.count > 1 else { return nil }
        let day = Int.random(in: 1..<days.count, using: &dice), corrections = try await app.pipeline.tripCorrections()
        return try await change(corrections.splitting(at: TripWorkshop.splitInstant(before: days[day])), "split trip \(index) before day \(day)", &dice)
    }

    private mutating func merge(_ index: Int?, of trips: [AlbumProposal], _ dice: inout Dice) async throws -> Did? {
        guard let index, let span = trips[index].dateRange else { return nil }
        let around = TripWorkshop.neighbours(of: span, among: trips.compactMap(\.dateRange))
        guard let other = [around.before, around.after].compactMap({ $0 }).randomElement(using: &dice), let next = trips[other].dateRange else { return nil }
        let interval = TripWorkshop.mergeInterval(span, next, members: Array(trips[index].assetIDs) + Array(trips[other].assetIDs), dates: dates)
        let corrections = try await app.pipeline.tripCorrections()
        return try await change(corrections.merging(interval), "merge trips \(min(index, other)) and \(max(index, other))", &dice)
    }

    /// "Aufheben" of one split or merge made here, or of all of them.
    private mutating func undo(all: Bool, _ dice: inout Dice) async throws -> Did? {
        let corrections = try await app.pipeline.tripCorrections()
        let own = ownCorrections.forcedBreaks.map(TripChange.split) + ownCorrections.forcedJoins.map(TripChange.merge)
        let changes = (corrections.forcedBreaks.map(TripChange.split) + corrections.forcedJoins.map(TripChange.merge)).filter { !own.contains($0) }
        guard let one = changes.randomElement(using: &dice) else { return nil }
        let kind = if case .split = one { "split" } else { "merge" }
        return try await change(all ? ownCorrections : corrections.removing(one), all ? "all splits and merges taken back" : "a \(kind) taken back", &dice)
    }

    /// Stores a split, a merge or its end and lets the analysis apply it. In one of three the app ends before it or in the middle of it.
    private mutating func change(_ corrections: TripCorrections, _ what: String, _ dice: inout Dice) async throws -> Did {
        try await app.pipeline.setTripCorrections(corrections)
        var did = Did(what: what)
        if Int.random(in: 0..<3, using: &dice) == 0 {
            let checks = Int.random(in: 0..<6, using: &dice)
            try startAnew(cutOffAfter: checks)
            _ = try await app.pipeline.run()
            try startAnew()
            did.what += ", cut off after \(checks) checks"
            did.faults = Self.faults(try await differences(derived(), snapshot()))
        }
        try await analyse()
        return did
    }

    private mutating func setAside(_ index: Int?, of trips: [AlbumProposal], photos: Bool, _ dice: inout Dice) async throws -> Did? {
        guard let index else { return nil }
        if photos {
            let some = trips[index].assetIDs.sorted().filter { _ in Int.random(in: 0..<5, using: &dice) == 0 }
            let new = try await app.store.ignoreAssets(some)
            guard !new.isEmpty else { return nil }
            ignored += new
            try await analyse()
            return Did(what: "\(new.count) photos of trip \(index) ignored")
        }
        guard trips.count > 2 else { return nil }
        try await app.store.addOverride(UserOverride(scope: .source(trips[index].id), decision: .rejectProposal))
        aside.append(trips[index].id)
        try await analyse()
        return Did(what: "not now: trip \(index)")
    }

    private mutating func analyseAgain(anew: Bool) async throws -> Did {
        if anew { try startAnew() }
        try await analyse()
        let once = try await state()
        try await analyse()
        let twice = try await state()
        let faults = once == twice ? [] : [Fault(rule: .twice, story: twice.difference(from: once))]
        return Did(what: anew ? "started anew" : "analysed again", faults: faults)
    }

    /// Everything done here undone, the way the app offers it.
    mutating func takeAllBack() async throws {
        _ = try await app.store.unignoreAssets(ignored)
        let lifted = try await app.store.overrides().filter { override in
            guard override.decision == .rejectProposal, case .source(let source) = override.scope else { return false }
            return aside.contains(source)
        }
        try await app.store.changeOverrides(removing: lifted.map(\.id))
        try await app.pipeline.setTripCorrections(ownCorrections)
        try await analyse()
        try await putBack(out.subtracting(ownOut), into: trips())
        try await analyse()
    }
}
#endif
