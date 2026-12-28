import Foundation

/// What a trip's "Film abspielen" on the start page shows of the free films (draft 1 of A95, Fuchs 4.12.2026; E30-21):
/// the lock while the trip's film waits for the unlock, and the line under the big trip. The app puts it into
/// words (`TravelStageView`, `StartFreeFilmsLine`); the rule is here, tested on Linux (`FilmBadgeTests`).
public enum FilmBadge: Hashable, Sendable {
    /// Nothing: the unlock bought, the purchase not read yet (a buyer never sees a lock), or no free film left for a
    /// trip that plays anyway (it played free before, or it is a sample trip).
    case nothing
    /// The film offer's big trip (A92) while every free film is left: "Die ersten 3 Filme sind kostenlos."
    case firstFilmsFree
    /// "Kostenlos: noch N Reisen als Film" on this iPhone.
    case freeLeft(Int)
    /// The lock, and "Jede weitere Reise als Film gibt es mit der Vollversion.": no free film left on this iPhone and the
    /// trip never played free, so a tap shows the purchase sheet (`FilmGate.decide`).
    case locked

    public var isLocked: Bool { self == .locked }
}

extension FilmGate {
    /// The free films on `trip`'s "Film abspielen" (`FilmBadge`); `offer`: the trip is the film offer's big trip. Only
    /// with the purchase read and not bought, and the lock exactly where a tap would show the purchase sheet. "Die
    /// ersten 3 Filme" only while all three are left (a new install that found some used in the keychain says how many).
    public static func badge(_ trip: FilmTrip, in trips: FilmTrips, ledger: FreeFilmLedger, device: String?,
                             purchase: PurchaseState, offer: Bool = false) -> FilmBadge {
        guard purchase == .locked else { return .nothing }
        let left = ledger.remaining(on: device)
        if left > 0 { return offer && left == FreeFilmLedger.limit ? .firstFilmsFree : .freeLeft(left) }
        return decide(trip, in: trips, ledger: ledger, device: device, purchase: purchase) == .unlock ? .locked : .nothing
    }
}
