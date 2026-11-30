/// Suggestions owed to a change of the settings that needs no run, only the suggestions made
/// again ("Städte als eigene Alben", "Album fürs Zuhause vorschlagen"; finding U-15). They are
/// made at once when nothing holds them back (no analysis, plan, rebuild or other remake busy);
/// otherwise they are owed and made as soon as the thing that held them back ends, whatever it
/// is (second check of U-15, rounds 1 and 2: a run past reading the settings, a plan, and a
/// second switch during a remake each left them out until the next run).
public struct OwedSuggestions: Sendable, Equatable {
    public private(set) var owed = false

    public init() {}

    /// A change was saved. `free`: nothing holds the suggestions back. True: make them now.
    public mutating func saved(free: Bool) -> Bool {
        owed = !free
        return free
    }

    /// Something that may have held them back ended (an analysis, a plan, a remake). True: make
    /// the owed suggestions now; they are no longer owed.
    public mutating func ended(free: Bool) -> Bool {
        guard owed, free else { return false }
        owed = false
        return true
    }
}
