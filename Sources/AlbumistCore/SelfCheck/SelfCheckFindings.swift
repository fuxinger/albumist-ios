import Foundation

/// What one pass of the self-check found (A157): a number for every kind it looked at, the suggestions concerned, and why
/// it did not look at the others.
///
/// The suggestions stay in the app's database, for the list in the settings; the diagnostic report is made from the
/// numbers alone (`SelfCheckRecord.reportLines`).
public struct SelfCheckFindings: Hashable, Sendable {
    /// How often each kind occurs; a kind that was not checked is not in here (never 0).
    public private(set) var counts: [SelfCheckKind: Int] = [:]
    /// The suggestions (trips have the id of their suggestion) a kind names, in the order they were found.
    public private(set) var subjects: [SelfCheckKind: [AlbumistID]] = [:]
    public private(set) var skipped: [SelfCheckKind: SelfCheckKind.Skip] = [:]

    public init() {}

    /// Looked at, and found at these suggestions; each counts once.
    public mutating func note(_ kind: SelfCheckKind, at ids: [AlbumistID]) {
        var seen = Set<AlbumistID>()
        let unique = ids.filter { seen.insert($0).inserted }
        subjects[kind] = unique.isEmpty ? nil : unique
        counts[kind] = unique.count
        skipped[kind] = nil
    }

    /// Looked at, and found `count` times, at no suggestion of its own.
    public mutating func note(_ kind: SelfCheckKind, count: Int) {
        subjects[kind] = nil
        counts[kind] = max(0, count)
        skipped[kind] = nil
    }

    /// Looked at, and found `count` times, some of them at suggestions there no longer are.
    public mutating func note(_ kind: SelfCheckKind, at ids: [AlbumistID], count: Int) {
        note(kind, at: ids)
        counts[kind] = max(counts[kind] ?? 0, count)
    }

    /// Not looked at.
    public mutating func skip(_ kinds: some Sequence<SelfCheckKind>, _ why: SelfCheckKind.Skip) {
        for kind in kinds {
            counts[kind] = nil
            subjects[kind] = nil
            skipped[kind] = why
        }
    }

    public mutating func merge(_ other: SelfCheckFindings) {
        for kind in SelfCheckKind.allCases {
            if let why = other.skipped[kind] {
                skip([kind], why)
            } else if let ids = other.subjects[kind] {
                note(kind, at: ids, count: other.counts[kind] ?? 0)
            } else if let count = other.counts[kind] {
                note(kind, count: count)
            }
        }
    }
}
