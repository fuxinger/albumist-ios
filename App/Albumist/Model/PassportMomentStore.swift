import Foundation
import Observation
import AlbumistCore
import AlbumistMap

/// Which countries the user has seen stamped on this iPhone (`PassportMoment`): only their codes, in the user defaults beside the
/// app's other small memories, so a rebuilt database celebrates nothing again. And while a moment runs, what the passport's tile
/// shows meanwhile: its book is on its way, its number still the one before.
@MainActor @Observable
final class PassportMomentStore {
    static let shared = PassportMomentStore()

    private static let key = "passport.stamped"
    @ObservationIgnored private var stamped: Set<String>?
    /// The countries on the tile until the book has landed there; nil: no moment runs.
    private(set) var countBefore: Int?
    /// Where the closed passport lies on its tile, on screen. Written while the page scrolls, read once: not observed.
    @ObservationIgnored var tile: CGRect?

    private init() {
        stamped = UserDefaults.standard.stringArray(forKey: Self.key).map(Set.init)
    }

    /// How many countries were seen stamped, for the diagnosis report; -1: the passport was never shown.
    var seen: Int { stamped?.count ?? -1 }

    /// The moment due now. What it does not celebrate it notes as seen.
    func due(_ passport: Passport, today: Date = Date()) -> PassportMoment? {
        let next = PassportMoment.next(passport, stamped: stamped, today: LocalDay(today, timeZone: .current))
        if next.moment == nil, let known = next.stamped { keep(known) }
        return next.moment
    }

    /// The moment is on screen: it never comes again, however it ends.
    func began(_ passport: Passport) {
        if let known = PassportMoment.next(passport, stamped: stamped, today: LocalDay(Date(), timeZone: .current)).stamped { keep(known) }
    }

    /// Unseen under the dark stage: the tile's book is away, and its number the one before.
    func waits(for moment: PassportMoment, passport: Passport) {
        countBefore = if case .newCountry = moment { passport.countries.count - 1 } else { passport.countries.count }
    }

    /// The book lies on its tile, or the moment is gone.
    func ended() { countBefore = nil }

    /// UI runs only, at every launch (`UITestSupport.prepareLaunch`): a passport nobody has seen yet.
    static func forgetForUITests() {
        guard UITestSupport.isRunning else { return }
        UserDefaults.standard.removeObject(forKey: key)
    }

    private func keep(_ known: Set<String>) {
        guard known != stamped else { return }
        stamped = known
        UserDefaults.standard.set(known.sorted(), forKey: Self.key)
    }
}
