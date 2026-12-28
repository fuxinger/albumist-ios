import Foundation
import Observation
import AlbumistCore
import AlbumistMap

/// How the closed passport lies on its tile (`TileTable.cover`): where, turned on the table and tipped back from the eye, in degrees.
struct PassportLanding: Equatable {
    var rect: CGRect
    var turn: Double
    var back: Double

    /// `picture`: the tile's picture on the screen.
    init(on picture: CGRect, wide: Bool) {
        let scale = Double(picture.width) / TileTable.Picture(globe: false, wide: wide).size.width
        let page = PassportStyle.page, lying = TileTable.cover(wide: wide).scaled(by: scale).lying(proportion: Double(page.height / page.width))
        let left = Double(picture.minX) + lying.middle.x - lying.width / 2, top = Double(picture.minY) + lying.middle.y - lying.height / 2
        rect = CGRect(x: left, y: top, width: lying.width, height: lying.height)
        (turn, back) = (lying.turn, lying.back)
    }
}

/// Which countries the user has seen stamped on this iPhone (`PassportMoment`): only their codes, in the user defaults beside the
/// app's other small memories, so a rebuilt database celebrates nothing again. And while a moment runs, what the passport's tile
/// shows meanwhile: its book is on its way, its number still the one before.
@MainActor @Observable
final class PassportMomentStore {
    static let shared = PassportMomentStore()

    /// What is remembered. The sample photos have a memory of their own: "Dein Reisepass ist da" for their countries does not use up
    /// the one for the user's.
    private struct Memory {
        var stamped: Set<String>?
        /// A moment was shown.
        var celebrated: Bool

        static let own = "passport", samples = "passport.samples"

        init(_ name: String) {
            stamped = UserDefaults.standard.stringArray(forKey: name + ".stamped").map(Set.init)
            celebrated = UserDefaults.standard.bool(forKey: name + ".celebrated")
        }

        func save(_ name: String) {
            UserDefaults.standard.set(stamped?.sorted(), forKey: name + ".stamped")
            UserDefaults.standard.set(celebrated, forKey: name + ".celebrated")
        }
    }

    @ObservationIgnored private var memories: [String: Memory] = [:]
    /// How many countries the moment on screen brought.
    @ObservationIgnored private var arrived = 1
    /// The countries on the tile until the book has landed there; nil: no moment runs.
    private(set) var countBefore: Int?
    /// Where the closed passport lies on its tile, on screen. Written while the page scrolls, read once: not observed.
    @ObservationIgnored var tile: PassportLanding?

    private init() {}

    private var name: String { SamplePhotos.shared.arePresent ? Memory.samples : Memory.own }
    private var memory: Memory {
        get { memories[name] ?? Memory(name) }
        set {
            memories[name] = newValue
            newValue.save(name)
        }
    }

    /// How many countries were seen stamped, for the diagnosis report; -1: the passport was never shown.
    var seen: Int { memory.stamped?.count ?? -1 }

    /// The moment due now. What it does not celebrate it notes as seen.
    func due(_ passport: Passport) -> PassportMoment? {
        let next = next(passport)
        if next.moment == nil, next.stamped != memory.stamped { memory.stamped = next.stamped }
        return next.moment
    }

    /// The moment is on screen: it never comes again, however it ends.
    func began(_ passport: Passport) {
        guard let known = next(passport).stamped else { return }
        var now = memory
        arrived = known.subtracting(now.stamped ?? []).count
        now.stamped = known
        now.celebrated = true
        memory = now
    }

    private func next(_ passport: Passport) -> (moment: PassportMoment?, stamped: Set<String>?) {
        let memory = memory
        return PassportMoment.next(passport, stamped: memory.stamped, celebrated: memory.celebrated, today: LocalDay(Date(), timeZone: .current))
    }

    /// Unseen under the dark stage: the tile's book is away, and its number the one before.
    func waits(for moment: PassportMoment, passport: Passport) {
        countBefore = if case .newCountry = moment { max(0, passport.countries.count - arrived) } else { passport.countries.count }
    }

    /// The book lies on its tile, or the moment is gone.
    func ended() { countBefore = nil }

    /// UI runs only, at every launch (`UITestSupport.prepareLaunch`): a passport nobody has seen yet.
    static func forgetForUITests() {
        guard UITestSupport.isRunning else { return }
        for name in [Memory.own, Memory.samples] {
            for key in [".stamped", ".celebrated"] { UserDefaults.standard.removeObject(forKey: name + key) }
        }
    }
}
