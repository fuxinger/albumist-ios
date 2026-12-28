import Foundation
import AlbumistCore
import AlbumistStore

/// Keeps the memory of Albumist's albums outside the app up to date, and brings it back into a new database (A173, E30-108).
///
/// `sync` writes what the database says now: at launch, after every change, after the album check, and before the app goes to
/// the background. `remember` writes during a change, before Photos is asked for the next step, so an app that ends half way
/// and is deleted then still knows what it did. `recall` runs once in a new database, as soon as all photos may be read, and
/// again only for albums Photos did not show then. Nothing here ever changes the photo library, and nothing that fails here
/// stops a change: the next `sync` makes up for it.
public actor AlbumMemoryKeeper {
    /// The last answer of the memory, for the diagnostic report.
    public struct Report: Hashable, Sendable {
        public var entries = 0
        public var bytes = 0
        public var written = 0
        public var removed = 0
        public var failed = 0
        /// The memory could not be asked (the iPhone was not unlocked since it started, or it refused).
        public var isUnreachable = false
        public var recalledChanges = 0
        public var recalledAlbums = 0
        public var waiting = 0

        public init() {}
    }

    private let store: AlbumistStore
    private let library: any PhotoLibraryWriting
    private let memory: any AlbumMemoryStoring
    private let pause: Duration
    public private(set) var report = Report()
    /// The change being carried out.
    private struct Running {
        /// As `remember` last wrote it.
        var plan: ChangePlan
        /// The album records of its start.
        var records: [ManagedAlbumState]
        /// What the memory is worked out from, read once the change took photos out of an album.
        var source: AlbumistStore.MemorySource?
    }

    private var running: Running?
    /// Entries read since the app started that this version cannot make out: looked at again at the next start only.
    private var unreadable: Set<String> = []
    private var isBusy = false
    private var queue: [CheckedContinuation<Void, Never>] = []

    /// - Parameter pause: before the album list is read a second time, when it lacks every remembered album.
    public init(store: AlbumistStore, library: any PhotoLibraryWriting, memory: any AlbumMemoryStoring, pause: Duration = .milliseconds(300)) {
        self.store = store
        self.library = library
        self.memory = memory
        self.pause = pause
    }

    // MARK: Writing

    /// Makes the memory hold exactly what the database says; an unchanged entry is not written again.
    public func sync() async {
        await enter()
        defer { leave() }
        await bringUpToDate()
    }

    private func bringUpToDate() async {
        if let running, running.plan.status != .running && running.plan.status != .confirmed { self.running = nil }
        guard let content = try? await store.memoryContent() else { return }
        await write(content)
    }

    /// - Parameter only: `content` holds just the entries of these albums. The `sync` after the change does the rest, and the report.
    private func write(_ content: AlbumistStore.MemoryContent, only: Set<CollectionID>? = nil) async {
        guard let stored = await memory.list() else {
            report.isUnreachable = true
            return
        }
        var report = Report()
        (report.recalledChanges, report.recalledAlbums) = (self.report.recalledChanges, self.report.recalledAlbums)
        report.waiting = content.state.waiting.count
        var current = Set<String>()
        for entry in content.entries {
            let account = entry.account
            guard current.insert(account).inserted, let data = try? entry.stored() else { continue }
            report.bytes += data.count
            let digest = AlbumMemoryEntry.digest(data)
            guard stored[account] != digest else { continue }
            if await memory.write(data, digest: digest, account: account) { report.written += 1 } else { report.failed += 1 }
        }
        report.entries = current.count
        if content.state.isSettled { await removeTheRest(content, of: stored.keys.sorted(), only: only, but: current, report: &report) }
        if only == nil { self.report = report }
    }

    /// Removed is only what this database answers for. Before it has taken back what it met, nothing is; what turns up later (the
    /// memory gave a wrong answer then) waits, and the next `recall` looks for it.
    private func removeTheRest(_ content: AlbumistStore.MemoryContent, of stored: [String], only: Set<CollectionID>?, but current: Set<String>,
                               report: inout Report) async {
        let kept = current.union(content.untouched).union(content.state.waiting)
        var state = content.state
        for account in stored where !kept.contains(account) {
            let collection = AlbumMemoryEntry.parts(of: account)?.collection
            if let only, collection.map({ !only.contains($0) }) ?? true { continue }
            if collection.map(content.missing.contains) == true { continue }
            guard content.answers(for: account) else {
                state.waiting.insert(account)
                continue
            }
            if await memory.remove(account) { report.removed += 1 } else { report.failed += 1 }
        }
        if state != content.state { try? await store.saveMemoryState(state) }
        report.waiting = state.waiting.count
    }

    /// Writes what `plan`, being carried out, did or is about to do since the last call. `made`: Photos just gave a new album
    /// or folder this id, inside the change that makes it.
    func remember(_ plan: ChangePlan, made: (id: CollectionID, key: String)? = nil) async {
        await enter()
        defer { leave() }
        var plan = plan
        if let made {
            if plan.record == nil { plan.record = ExecutionRecord() }
            plan.record?.noteRequested(made.id, key: made.key)
        }
        let changed = AlbumMemory.changed(from: running?.plan, to: plan)
        let before = running?.plan.id == plan.id ? running : nil
        let records: [ManagedAlbumState]
        if let before { records = before.records } else { records = (try? await store.managedAlbums()) ?? [] }
        running = Running(plan: plan, records: records, source: before?.source)
        await letGoOfWhatIsTakenOut(since: before?.plan)
        guard plan.reverts == nil, !changed.isEmpty else { return }
        // The results of a change being carried out are not in the records yet.
        for entry in AlbumMemory(plans: [], records: records, undone: [], awaiting: [plan.id]).part(of: plan, only: changed).entries {
            guard let data = try? entry.stored() else { continue }
            if await !memory.write(data, digest: AlbumMemoryEntry.digest(data), account: entry.account) { report.failed += 1 }
        }
    }

    /// "Album entfernen" or "Rückgängig" took photos out: the changes that put them in have to forget them at once, in case the app
    /// ends here and is deleted without having been opened again. So does a change once its undo is through.
    private func letGoOfWhatIsTakenOut(since before: ChangePlan?) async {
        guard let plan = running?.plan else { return }
        if plan.reverts != nil && plan.status == .completed { return await bringUpToDate() }
        let known = before?.takenOut ?? [:]
        let emptied = Set(plan.takenOut.filter { $0.value != known[$0.key] }.keys)
        guard !emptied.isEmpty else { return }
        if running?.source == nil { running?.source = try? await store.memorySource() }
        if let content = running?.source?.content(only: emptied, running: plan) { await write(content, only: emptied) }
    }

    // MARK: Bringing back

    /// Whether `recall` has something to look for: this database has not met the memory yet, or an album was missing and
    /// `visible` (the albums and folders Photos shows) has it now. Nil `visible`: it is looked for in any case.
    public func mayRecall(visible: CollectionInventory? = nil) async -> Bool {
        guard let state = try? await store.memoryState() else { return false }
        guard state.isSettled else { return true }
        return state.waiting.contains { account in
            guard !unreadable.contains(account), let id = AlbumMemoryEntry.parts(of: account)?.collection else { return false }
            return visible.map { $0[id] != nil } ?? true
        }
    }

    /// Takes back what the memory holds and the database does not. Returns whether something came back: the app reads its
    /// albums and its history again then. Never while a change is carried out. Without full access to the photos, without an
    /// answer of the memory or of Photos nothing is concluded, and the next call tries again.
    @discardableResult
    public func recall(access: LibraryAccess) async -> Bool {
        await enter()
        defer { leave() }
        do {
            // The records may change once while Photos is read (a change that finished): then from the fresh state.
            for _ in 0..<2 {
                if let changed = try await attempt(access: access) { return changed }
            }
        } catch {
            // Not readable now: tried again at the next call.
        }
        return false
    }

    /// Nil when the album records changed meanwhile.
    private func attempt(access: LibraryAccess) async throws -> Bool? {
        var state = try await store.memoryState()
        guard !state.isSettled || !state.waiting.isEmpty else { return false }
        guard let stored = await memory.list() else {
            report.isUnreachable = true
            return false
        }
        let records = try await store.managedAlbums()
        let accounts = Dictionary(uniqueKeysWithValues: stored.keys.compactMap { account in
            AlbumMemoryEntry.parts(of: account).map { (account, $0) }
        })
        let undone = try await store.undoneTargets()
        let changes = Set(accounts.values.compactMap(\.change))
        let known = try await store.plans(changes.union(changes.map { AlbumMemoryRecall.openChange($0, undone: undone) }))
        let knownIDs = Set(known.map(\.id))
        // A change the database holds is up to date there (its safety copy came back): only what was missing then is new.
        let wanted = accounts.filter { account, parts in
            state.waiting.contains(account) || !state.isSettled && parts.change.map { !knownIDs.contains($0) } ?? true
        }
        guard !wanted.isEmpty else {
            state.isSettled = true
            state.waiting = []
            try await store.saveMemoryState(state)
            return false
        }
        guard access == .full else { return false }
        let ids = Set(wanted.values.map(\.collection))
        // Asked for one by one only the first time: a library may hold many albums the user deleted long ago.
        let inventory = try await listed(ids, eachOnItsOwn: !state.isSettled)
        let data = await memory.read(wanted.keys.sorted())
        guard !data.isEmpty else {
            // Listed, but not readable just now: like a memory that does not answer.
            report.isUnreachable = true
            return false
        }
        let entries = wanted.keys.sorted().compactMap { data[$0].flatMap(AlbumMemoryEntry.read) }
        let recall = AlbumMemoryRecall(entries: entries, inventory: inventory, records: records, known: known, undone: undone)
        state.isSettled = true
        // What cannot be read (damaged, or written by a later version) waits like a missing album: it is never removed.
        unreadable = Set(data.keys).subtracting(entries.map(\.account))
        state.waiting = recall.waiting.union(Set(wanted.keys).subtracting(entries.map(\.account)))
        guard try await store.takeBack(recall, expected: records, state: state) else { return nil }
        report.recalledChanges += recall.plans.count
        report.recalledAlbums += max(0, recall.records.count - records.count)
        report.waiting = state.waiting.count
        return !recall.plans.isEmpty || recall.records != records
    }

    /// The album list with every remembered album it lacks asked for on its own (W3: the list can lack some for a while). When
    /// it lacks all of them, it is read once more after a pause.
    private func listed(_ ids: Set<CollectionID>, eachOnItsOwn: Bool) async throws -> CollectionInventory {
        var inventory = try await library.currentInventory()
        guard eachOnItsOwn else { return inventory }
        if ids.allSatisfy({ inventory[$0] == nil }) {
            try? await Task.sleep(for: pause)
            inventory = try await library.currentInventory()
        }
        return try await ManagedAlbumTracker.completed(inventory, with: ids.sorted(), in: library)
    }

    // MARK: One at a time

    /// Every call runs alone, in the order they came: a `sync` never writes an older state over a `remember`.
    private func enter() async {
        if !isBusy {
            isBusy = true
            return
        }
        await withCheckedContinuation { queue.append($0) }
    }

    private func leave() {
        if queue.isEmpty { isBusy = false } else { queue.removeFirst().resume() }
    }
}

/// The plan journal of a change that is carried out: the database first, then the memory outside the app, and only then goes
/// the change on (`AlbumMemoryKeeper.remember`).
public struct RememberingPlanStore: ChangePlanStoring {
    let store: AlbumistStore
    let keeper: AlbumMemoryKeeper

    public init(store: AlbumistStore, keeper: AlbumMemoryKeeper) {
        self.store = store
        self.keeper = keeper
    }

    public func save(_ plan: ChangePlan) async throws {
        try await store.save(plan)
        await keeper.remember(plan)
    }

    public func noteCreated(_ id: CollectionID, key: String, in plan: ChangePlan) async throws {
        try await store.noteCreated(id, key: key, in: plan)
        await keeper.remember(plan, made: (id, key))
    }

    public func withNotedIDs(_ plan: ChangePlan) async throws -> ChangePlan { try await store.withNotedIDs(plan) }
}
