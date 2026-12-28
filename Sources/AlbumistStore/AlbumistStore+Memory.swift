import Foundation
import AlbumistCore

/// The database's side of the memory outside the app (A173, E30-108): what the memory has to hold, and what came back from it.
extension AlbumistStore {
    /// How far this database is with the memory. Not part of the safety copy, and kept by a reset: it says something about
    /// this database only.
    public struct MemoryState: Hashable, Sendable, Codable {
        /// What the memory held when this database met it is in: whatever else is there now is this database's own.
        public var isSettled = false
        /// Remembered albums and folders Photos did not show (`AlbumMemoryRecall.waiting`).
        public var waiting: Set<String> = []

        public init() {}
    }

    static let memoryStateKey = "identity.albumMemory"

    public func memoryState() throws -> MemoryState { try value(MemoryState.self, forKey: Self.memoryStateKey) ?? MemoryState() }

    public func saveMemoryState(_ state: MemoryState) throws { try setValue(state, forKey: Self.memoryStateKey) }

    /// What the memory has to hold now.
    public struct MemoryContent: Sendable {
        public var entries: [AlbumMemoryEntry] = []
        /// Entries that stay as they are (`AlbumMemory.Part.untouched`).
        public var untouched: Set<String> = []
        /// The changes this database holds, and the albums it speaks for without one (`AlbumMemory.spokenFor`).
        var changes: Set<AlbumistID> = []
        var albums: Set<CollectionID> = []
        /// Albums Photos does not show (`MissingAlbum`): also the entry of a change that was taken back meanwhile is still needed for one.
        public var missing: Set<CollectionID> = []
        public var state = MemoryState()

        /// Whether this database knows better than the entry stored at `account`: only then is it its to remove.
        public func answers(for account: String) -> Bool {
            guard let parts = AlbumMemoryEntry.parts(of: account) else { return false }
            return parts.change.map(changes.contains) ?? albums.contains(parts.collection)
        }
    }

    /// What the memory is worked out from, read in one go, so the plans and the records belong together.
    public struct MemorySource: Sendable {
        var plans: [ChangePlan]
        var records: [ManagedAlbumState]
        var undone: Set<AlbumistID>
        var awaiting: Set<AlbumistID>
        var missing: Set<CollectionID>
        var state: MemoryState

        /// - Parameters:
        ///   - only: just the entries of these albums and folders (`AlbumMemory.part`).
        ///   - running: the change being carried out, as it is now. Nothing else here changes meanwhile, so what was read once
        ///     serves the whole change: a history of 10,000 photos takes too long to read again for each of its albums.
        public func content(only: Set<CollectionID>? = nil, running: ChangePlan? = nil) -> MemoryContent {
            var plans = plans, awaiting = awaiting
            if let running {
                plans = plans.map { $0.id == running.id ? running : $0 }
                awaiting.insert(running.id)
            }
            let memory = AlbumMemory(plans: plans, records: records, undone: undone, awaiting: awaiting)
            var content = MemoryContent(changes: Set(plans.map(\.id)), albums: memory.spokenFor, missing: missing, state: state)
            for plan in plans {
                let part = memory.part(of: plan, only: only)
                content.entries += part.entries
                content.untouched.formUnion(part.untouched)
            }
            content.entries += memory.unnamed(besides: plans, only: only)
            return content
        }
    }

    public func memorySource() throws -> MemorySource {
        MemorySource(plans: try db.query("SELECT payload FROM plans ORDER BY created_at").compactMap { try loadPlan($0["payload"]) },
                     records: try managedAlbums(), undone: try undoneTargets(), awaiting: Set(try plansAwaitingFinalization().map(\.id)),
                     missing: try missingAlbums(), state: try memoryState())
    }

    public func memoryContent() throws -> MemoryContent { try memorySource().content() }

    /// Albums and folders of changes that were taken back or dropped and that landed in Photos after all (audit N-02): the
    /// album records with them, and the changes to store for them, so the history names them and "Rückgängig" takes them back.
    public func landedLate(in inventory: CollectionInventory, records: [ManagedAlbumState]) throws -> AlbumMemoryRecall {
        let plans = try db.query("SELECT payload FROM plans ORDER BY created_at").compactMap { try loadPlan($0["payload"]) }
        let undone = try undoneTargets()
        let memory = AlbumMemory(plans: plans, records: records, undone: undone)
        let landed = plans.flatMap { memory.late(of: $0) }.filter { inventory[$0.collection] != nil }
        let stood = Set(landed.compactMap(\.change))
        return AlbumMemoryRecall(entries: landed, inventory: inventory, records: records, known: plans.filter { stood.contains($0.id) },
                                 undone: undone)
    }

    /// The changes among `ids` this database holds.
    public func plans(_ ids: Set<AlbumistID>) throws -> [ChangePlan] {
        try ids.sorted { $0.rawValue < $1.rawValue }.compactMap { try plan($0) }
    }

    /// Stores what came back in one transaction. Refused (false) when the album records changed since `expected` was read:
    /// a change that finished meanwhile stored its own, and they are never written over.
    public func takeBack(_ recall: AlbumMemoryRecall, expected: [ManagedAlbumState], state: MemoryState) throws -> Bool {
        try journaling(recall.plans.map(\.id)) {
            try db.durably {
                try db.transaction {
                    guard try managedAlbums() == expected else { return false }
                    for plan in recall.plans { try insertPlan(plan) }
                    if recall.records != expected { try replaceManagedAlbums(recall.records) }
                    try saveMemoryState(state)
                    return true
                }
            }
        }
    }
}
