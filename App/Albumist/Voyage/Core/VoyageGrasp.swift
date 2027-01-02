#if ALBUMIST_OWNER
import Foundation
import AlbumistCore

/// The earth in the hand (A299): „Wenn man die Welt bedienen will, sollten alle Punkte nach unten rutschen, dass nichts verdeckt wird“ (Fuchs,
/// 2 January 2027). A finger takes it, the words under it slide away, and it floats whole in the dark, as in his script: „Und irgendwann halte ich die
/// Erde vor mir.“ It turns under the finger in every direction, and two fingers bring it nearer. Left alone it turns back to the trip, and the words
/// come up again.
struct VoyageGrasp: Hashable, Sendable {
    private enum Phase: Hashable {
        /// It lies over the words.
        case lies
        case held
        /// The finger has left it, so many seconds ago; it runs out.
        case left(Double)
        /// It goes back: since when, in how long, and how it stood.
        case returns(Double, takes: Double, from: Stand)
    }

    /// How it stands: turned so many degrees away from how the page has it, and so much nearer.
    private struct Stand: Hashable {
        var hold = 0.0
        var east = 0.0
        var north = 0.0
        var near = 1.0
    }

    /// The screen, and between which heights of it nothing else stands: under the round buttons and over the iPhone's own foot.
    struct Room: Hashable, Sendable {
        var width: Double
        var height: Double
        var top: Double
        var foot: Double

        init(width: Double, height: Double, top: Double, foot: Double) { (self.width, self.height, self.top, self.foot) = (width, height, top, foot) }

        /// A note at the foot („Rückgängig“) does not count: it goes again.
        init(_ screen: VoyageScreen) {
            self.init(width: screen.size.width, height: screen.size.height, top: screen.top - 4, foot: screen.size.height - max(screen.foot, 11))
        }
    }

    let room: Room
    /// Reduce Motion: it turns under the finger and does nothing by itself. It stays as large as it is, and as it was turned, until the page goes.
    let isCalm: Bool

    private var phase = Phase.lies
    private var stand = Stand()
    /// The place under the finger, on a ball of radius 1, and where that is on the screen.
    private var grabbed: SIMD3<Double>?
    private var finger = SIMD2(0.0, 0.0)
    /// Degrees a second it turns under the finger, and what the last picture had.
    private var speed = SIMD2(0.0, 0.0)
    private var before = SIMD2(0.0, 0.0)
    /// How fast it goes into the hand.
    private var rise = 0.0

    /// The thread's free end: once the finger has left and the earth stands, it comes out over that.
    private(set) var loose = VoyageLoose()
    /// The thread on the earth, if it ends there; nil: it goes on to the next trip.
    var ends: VoyageWeb?

    /// So long it waits for the finger to come again, and so long if there is something to see meanwhile.
    static let waits = 3.0
    private var waits: Double { ends != nil && !isCalm ? VoyageLoose.comes + VoyageLoose.stays : Self.waits }
    /// Nearer than that it would be blurred.
    static let nearest = 2.4
    /// So much of the screen's width the whole earth takes, from its middle to its rim.
    private static let whole = 0.455

    init(room: Room, isCalm: Bool = false) { (self.room, self.isCalm) = (room, isCalm) }

    /// 0: it lies over the words, which are there. 1: it is alone.
    var alone: Double { stand.hold }
    var isHeld: Bool { phase == .held }
    /// Nothing moves, and nothing will by itself.
    var isStill: Bool { phase == .lies }
    /// Two fingers went on apart where it came no nearer: now the large globe is asked for.
    var wantsMore: Bool { stand.near > (isCalm ? 1.15 : Self.nearest * 1.04) }

    /// How it is seen. `rests`: as the page has it.
    func globe(_ rests: VoyageGlobe) -> VoyageGlobe {
        guard stand != Stand() else { return rests }
        let free = max(room.foot - room.top, 1), radius = min(room.width * Self.whole, free * 0.44), share = alone
        let times = pow(radius / rests.radius, share) * (1 + (stand.near - 1) * share), high = room.top + free * 0.47
        let middle = GeoCoordinate(latitude: min(max(rests.middle.latitude + stand.north, -80), 80),
                                   longitude: remainder(rests.middle.longitude + stand.east, 360))
        guard !isCalm else { return VoyageGlobe(middle: middle, radius: rests.radius, centre: rests.centre, wide: rests.wide) }
        return VoyageGlobe(middle: middle, radius: rests.radius * times,
                           centre: SIMD2(rests.centre.x + (room.width / 2 - rests.centre.x) * share, rests.centre.y + (high - rests.centre.y) * share),
                           wide: rests.wide * times)
    }

    // MARK: The finger

    /// It comes, or a second one joins it: then `finger` is between the two.
    mutating func takes(at finger: SIMD2<Double>, _ rests: VoyageGlobe) {
        phase = .held
        self.finger = finger
        grabbed = Self.place(at: finger, on: globe(rests))
        (speed, before) = (SIMD2(0, 0), SIMD2(stand.east, stand.north))
    }

    /// The ground goes along. `near`: two fingers went apart by so much since the last time.
    mutating func goes(to finger: SIMD2<Double>, near: Double = 1, _ rests: VoyageGlobe) {
        guard phase == .held else { return }
        let way = finger - self.finger
        self.finger = finger
        // Beyond its nearest it gives way a little, as everything on the iPhone does.
        let much = !isCalm && (stand.near * near > Self.nearest || stand.near * near < 1) ? pow(near, 0.3) : near
        stand.near = min(max(stand.near * much, 0.8), Self.nearest * 1.2)
        if grabbed != nil { follows(rests) } else {
            // Beside the earth it is turned all the same.
            let rate = 180 / .pi / globe(rests).radius
            turns(by: SIMD2(-way.x * rate, way.y * rate), rests)
            grabbed = Self.place(at: finger, on: globe(rests))
        }
    }

    mutating func leaves() {
        guard phase == .held else { return }
        phase = .left(0)
        grabbed = nil
    }

    /// The person wants the words back, or the page goes: now, and quicker.
    mutating func lets(go takes: Double? = nil) {
        if case .returns = phase { return }
        guard stand.hold > 0 else { return phase = .lies }
        let far = hypot(stand.east * cos(stand.north * .pi / 180), stand.north)
        phase = .returns(0, takes: takes ?? (isCalm ? 0.7 : 1.5 + 1.1 * min(far / 180, 1)), from: stand)
        (grabbed, speed, rise) = (nil, SIMD2(0, 0), 0)
    }

    /// Close to its rim the ground cannot be held: it would spin round.
    private static func place(at finger: SIMD2<Double>, on globe: VoyageGlobe) -> SIMD3<Double>? {
        let out = finger - globe.centre
        return hypot(out.x, out.y) < 0.92 * globe.radius ? globe.place(at: finger) : nil
    }

    /// What was taken stays under the finger, also while the earth goes back into the middle.
    private mutating func follows(_ rests: VoyageGlobe) {
        let globe = globe(rests)
        guard let grabbed, Self.place(at: finger, on: globe) != nil, let middle = globe.middle(with: grabbed, at: finger) else { return self.grabbed = nil }
        let north = min(max(middle.latitude, -80), 80) - rests.middle.latitude
        // On from where it stands: a whole turn stays one.
        stand.east += remainder(middle.longitude - rests.middle.longitude - stand.east, 360)
        stand.north = north
    }

    private mutating func turns(by way: SIMD2<Double>, _ rests: VoyageGlobe) {
        stand.east += way.x
        stand.north = min(max(stand.north + way.y, -80 - rests.middle.latitude), 80 - rests.middle.latitude)
    }

    // MARK: Time

    /// So many seconds later.
    mutating func beats(_ seconds: Double, _ rests: VoyageGlobe) {
        switch phase {
        case .lies: return
        case .held:
            loose.beats(seconds, isOut: false)
            rises(seconds)
            follows(rests)
            let now = SIMD2(stand.east, stand.north), keeps = exp(-seconds / 0.05)
            speed = speed * keeps + (now - before) / max(seconds, 1e-3) * (1 - keeps)
            before = now
        case .left(let since):
            rises(seconds)
            if isCalm { speed = SIMD2(0, 0) }
            speed.clamp(lowerBound: SIMD2(repeating: -260), upperBound: SIMD2(repeating: 260))
            turns(by: speed * seconds, rests)
            speed *= exp(-seconds / 0.7)
            let most = min(max(stand.near, 1), Self.nearest)
            stand.near = most + (stand.near - most) * exp(-seconds / 0.12)
            let fast = max(abs(speed.x), abs(speed.y))
            if let ends, !isCalm, stand.hold > 0.9, fast < 14 { loose.comes(of: ends, on: globe(rests), near: stand.near) }
            loose.beats(seconds, isOut: true)
            // It waits from when it stands still.
            phase = .left(fast > 3 ? 0 : since + seconds)
            if since + seconds >= waits { lets() }
        case .returns(let since, let takes, let from):
            loose.beats(seconds, isOut: false, within: 0.8 * takes - since)
            // First it turns, then it comes nearer, and the words with it.
            let gone = since + seconds, away = 1 - Self.softest(gone / takes / 0.76), left = 1 - Self.softest((gone / takes - 0.32) / 0.68)
            stand = Stand(hold: from.hold * left, east: remainder(from.east, 360) * away, north: from.north * away, near: 1 + (from.near - 1) * left)
            if gone >= takes { (stand, loose) = (Stand(), VoyageLoose()) }
            if isCalm { (stand.east, stand.north) = (from.east, from.north) }
            phase = gone >= takes ? .lies : .returns(gone, takes: takes, from: from)
        }
    }

    /// Into the hand: a heavy thing on a soft spring, which never swings over.
    private mutating func rises(_ seconds: Double) {
        let quick = 7.5, left = stand.hold - 1, pull = (rise + quick * left) * seconds, rest = exp(-quick * seconds)
        (stand.hold, rise) = (1 + (left + pull) * rest, (rise - quick * pull) * rest)
    }

    private static func softest(_ share: Double) -> Double {
        let share = min(max(share, 0), 1)
        return share * share * share * (share * (6 * share - 15) + 10)
    }
}
#endif
