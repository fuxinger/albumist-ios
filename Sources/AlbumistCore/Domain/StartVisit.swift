import Foundation

/// What the start page keeps while it is on screen, so nothing moves under the user's finger:
/// begun afresh each time the page is back on top (back from a list once the swipe has ended,
/// another tab, the app opened again from the background).
public struct StartVisit: Equatable, Sendable {
    /// Cards whose "Anlegen" was tapped in this visit: they keep their place, say "Angelegt"
    /// once made, and "Anlegen" again after "Widerrufen".
    public var created: [AlbumistID]
    /// Made from a card in this visit, and not yet seen done by the page: the run clears the
    /// pick before the suggestions are matched again, and a run with gaps leaves the album
    /// short of photos. Their cards say "Angelegt" meanwhile, never "Anlegen" again, until the
    /// plan that made them is taken back (`undone`).
    public var awaitingDone: Set<AlbumistID>
    /// The plan that made each card of `awaitingDone`, where it is known.
    public var madeBy: [AlbumistID: AlbumistID]
    /// The shelf's trips as shown in this visit: they keep their order while they exist, a trip found meanwhile comes
    /// at the end.
    public var shelf: [AlbumistID]
    /// The big trip shown in this visit: it stays while it exists, as long as the offer neither begins nor ends.
    public var hero: TravelHero?
    /// "Deine ersten Alben" as first shown in this visit: they stay, with what is left of them, when
    /// a trip's "Anlegen" makes one of them or the first album, and go the next time
    /// the page appears.
    public var shownStarterSet: [AlbumistID]?

    public init() {
        self.created = []
        self.awaitingDone = []
        self.madeBy = [:]
        self.shelf = []
        self.hero = nil
        self.shownStarterSet = nil
    }

    /// "Anlegen" on a card: it keeps its place from now on.
    public mutating func create(_ id: AlbumistID) {
        if !created.contains(id) { created.append(id) }
    }

    /// The album of a card's "Anlegen" is in Photos, made by `plan` (nil when unknown).
    public mutating func made(_ id: AlbumistID, by plan: AlbumistID?) {
        create(id)
        awaitingDone.insert(id)
        madeBy[id] = plan
    }

    /// The banner "„Name“ angelegt" for suggestion `id`, made by `plan`: a card whose "Anlegen"
    /// was tapped in this visit says "Angelegt", also when its album was made only after the
    /// purchase sheet (`AppModel.continueQuickCreate`, review A of design wave 1). A banner for a
    /// suggestion made elsewhere changes nothing.
    public mutating func announced(_ id: AlbumistID, by plan: AlbumistID) {
        guard created.contains(id) else { return }
        made(id, by: plan)
    }

    /// Plans taken back ("Widerrufen", the history): their cards say "Anlegen" again.
    public mutating func undone(_ plans: Set<AlbumistID>) {
        let taken = madeBy.filter { plans.contains($0.value) }.keys
        for id in taken {
            awaitingDone.remove(id)
            madeBy[id] = nil
        }
    }

    /// "Nicht an diese Reise erinnern" for the big trip of this day: its place goes to another at once, though nothing else moves in a visit.
    public mutating func remindsNoMore(of trip: AlbumistID) {
        if hero?.trip == trip, case .anniversary? = hero?.reason { hero = nil }
    }

    /// Remembers what the page shows now (after it is drawn).
    public mutating func saw(_ page: StartPage) {
        if let shelf = page.shelf { self.shelf = shelf.trips }
        if let hero = page.hero { self.hero = hero }
        if shownStarterSet == nil, let set = page.starterSet { shownStarterSet = set }
        for id in page.seenDone {
            awaitingDone.remove(id)
            madeBy[id] = nil
        }
    }
}
