#if ALBUMIST_OWNER
import Foundation

/// How the thread fetches the photo one is about to look at (A299), each time the app opens and after „Zeig mir Rom“: „Die Fotos sollen auch nicht einfach
/// da sein sondern vom Faden geholt werden“ (Fuchs, 1 January 2027). The photo glimmers a little further away in the dark. The thread runs in and has it,
/// tightens, and the photo comes along it to the person; then the silk is let go, swings a little and lies in its bow.
struct VoyageArrival: Hashable, Sendable {
    /// What the thread does as the photo comes.
    enum Kind: Hashable, Sendable {
        /// It runs into the dark and has it there.
        case runsIn
        /// The photo is still to be found: the thread runs ahead into the dark.
        case runsAhead
        /// There it waited for it, or one swiped on faster than the photos come.
        case waited
    }

    /// Seconds since it began.
    var time: Double
    /// Reduce Motion: nothing moves, the photo only comes out of the dark.
    var isCalm = false
    var kind = Kind.runsIn
    /// So tight the silk was as it began.
    var held = 0.0

    /// So long all of it takes, and when the thread has the photo.
    static let takes = 1.7
    static let caught = 0.5
    /// The thread that waited has it that soon.
    static let feels = 0.26
    /// When the silk is let go again, how tight it was, and how far away the photo lay.
    private static let loose = 0.80
    private static let tight = 0.9
    private static let far = 0.74

    /// The same moment for a thread that runs in: from the catch on all photos come alike.
    private var clock: Double { kind == .waited && !isCalm ? time + Self.caught - Self.feels : time }
    var isOver: Bool { clock > (kind == .runsAhead ? Self.caught : Self.takes) }

    /// How far the photo has come out of the dark.
    var seen: Double {
        if kind == .runsAhead { return 0 }
        if isCalm { return VoyageGlobe.smooth(time, 0, 0.5) }
        guard kind == .waited else { return 0.2 + 0.8 * VoyageGlobe.smooth(time, 0.05, Self.takes - 0.35) }
        return 0.2 * VoyageGlobe.smooth(time, 0, 0.2) + 0.8 * VoyageGlobe.smooth(clock, 0.3, Self.takes - 0.35)
    }

    /// How much of the thread is there; nil: all of it, and it lay there already.
    var grown: Double? {
        if isCalm { return kind == .waited ? abs(1 - 2 * VoyageGlobe.smooth(time, 0, 0.4)) : VoyageGlobe.smooth(time, 0, 0.5) }
        return kind == .waited ? nil : VoyageGlobe.smooth(time, 0.03, Self.caught)
    }

    /// The thread waited as it lies where there is no photo: how far it has gone over to its way through this one. It does that while it is tight.
    var turned: Double { isCalm ? (time < 0.2 ? 0 : 1) : VoyageGlobe.smooth(time, 0.1, Self.feels + 0.24) }

    /// 0: where the thread finds it, 1: it is here. It comes a little too near and sinks back, so its edges leave the screen while it is still quick.
    var near: Double {
        guard !isCalm, kind != .runsAhead, clock < Self.takes else { return 1 }
        let since = max(clock - Self.caught, 0), left = exp(-3.96 * since) * (cos(5.28 * since) + 0.75 * sin(5.28 * since))
        return 1 - left * (1 - VoyageGlobe.smooth(clock, Self.caught + 0.55, Self.caught + 1))
    }

    /// How round its light still is: it comes as a glow, and opens to the corners like an eye only when its sides have left the screen. As a box with
    /// soft sides it looked like a card somebody pushes in.
    var round: Double { isCalm || kind == .runsAhead ? 0 : 1 - VoyageGlobe.smooth(clock, Self.caught + 0.36, Self.caught + 1) }

    /// How tight the silk is, as in `VoyageSway`: it flies in half loose, tightens as it has the photo, and is let go while the photo still glides.
    var pull: Double {
        guard !isCalm, clock < Self.takes else { return 0 }
        guard clock > Self.loose else {
            switch kind {
            case .runsAhead: return Self.tight * 0.4
            case .runsIn: return Self.tight * (0.4 + 0.6 * VoyageGlobe.smooth(time, Self.caught - 0.16, Self.caught + 0.05))
            case .waited: return held + (Self.tight - held) * VoyageGlobe.smooth(time, 0, Self.feels)
            }
        }
        // The same silk as under a finger: its spring, let go.
        let since = clock - Self.loose, swing = exp(-6.25 * since) * (cos(13.07 * since) + 0.478 * sin(13.07 * since))
        return Self.tight * swing * (1 - VoyageGlobe.smooth(clock, Self.takes - 0.4, Self.takes))
    }

    /// How fast that changes, in a second.
    var pullSpeed: Double {
        var (next, last) = (self, self)
        (next.time, last.time) = (time + 0.002, time - 0.002)
        return (next.pull - last.pull) / 0.004
    }

    /// The light at the tip that runs in: as the tip has the photo it flares up, and then it is the silk's.
    var ahead: (reach: Double, strength: Double) {
        guard !isCalm, kind != .waited else { return (0, 0) }
        let flares = kind == .runsIn ? VoyageGlobe.smooth(time, Self.caught - 0.12, Self.caught + 0.03) : 0
        let goes = 1 - VoyageGlobe.smooth(time, kind == .runsIn ? Self.caught + 0.05 : Self.caught - 0.2, kind == .runsIn ? Self.takes - 0.3 : Self.caught)
        return (9 + 12 * flares * goes, VoyageGlobe.smooth(time, 0.03, 0.15) * goes * (0.28 + 0.45 * flares))
    }

    /// From where one sees the page: nearer by the same share with every moment, as something that really comes.
    func lens(in room: VoyageRoom) -> VoyageLens {
        VoyageLens(scale: pow(Self.far, 1 - near), centre: SIMD2(room.width * 0.8, room.height * 0.42))
    }

    /// So much of the thread one sees before the photo begins, as far away as it lies at first.
    func lead(in room: VoyageRoom) -> Double { kind == .runsAhead ? 12 : room.width * 0.8 * (1 - Self.far) / Self.far + 12 }
}

extension VoyageRow {
    /// The page while the thread fetches its photo. In the end it is the page at rest, point for point.
    func arriving(_ number: Int, _ arrival: VoyageArrival, from bare: VoyageRest? = nil) -> VoyagePicture {
        guard pages.contains(where: { $0.number == number }) else { return VoyagePicture() }
        var row = self
        row.goesOnArriving(number, arrival, from: bare)
        row.winds(round: number)
        var sway = VoyageSway()
        sway.isPulled(by: arrival)
        return row.coming(row.picture(at: Double(number), sway), arrival)
    }

    /// So much of its photo and of its thread is there by now; its neighbours come only when it is. `bare`: how the thread lay there without a photo.
    mutating func goesOnArriving(_ number: Int, _ arrival: VoyageArrival, from bare: VoyageRest? = nil) {
        guard let index = pages.firstIndex(where: { $0.number == number }) else { return }
        for other in pages.indices where other != index { pages[other].seen = min(pages[other].seen, arrival.near) }
        (pages[index].seen, pages[index].grown, lead, ahead) = (arrival.seen, arrival.grown, arrival.lead(in: room), arrival.ahead)
        if arrival.kind != .runsIn, let bare { pages[index].rest = bare.goingOver(to: pages[index].rest, arrival.kind == .waited ? arrival.turned : 0) }
    }

    /// Its photo comes while the photos move, and the thread lay there already.
    mutating func isLate(_ number: Int, at time: Double, from bare: VoyageRest? = nil) {
        guard let index = pages.firstIndex(where: { $0.number == number }) else { return }
        let seen = VoyageArrival(time: time, isCalm: isCalm).seen
        (pages[index].seen, pages[index].grown) = (isCalm ? seen : min(seen, VoyageGlobe.smooth(time, 0, 0.15)), nil)
        if let bare, !isCalm { pages[index].rest = bare.goingOver(to: pages[index].rest, VoyageGlobe.smooth(time, 0, 0.35)) }
    }

    /// From where the thread has it: as long as one sees a photo's sides they melt into the dark. A thread that waited here stays here.
    func coming(_ picture: VoyagePicture, _ arrival: VoyageArrival) -> VoyagePicture {
        let lens = arrival.lens(in: room)
        var made = picture.seen(through: lens)
        if arrival.kind == .waited { made.threads = picture.threads }
        let round = arrival.round
        for (index, shot) in made.shots.enumerated() where round > 0 {
            let place = shot.place, beside = SIMD4(place.x, place.y, room.width - place.x - place.z, room.height - place.y - place.w)
            made.shots[index].edges = pointwiseMax(shot.edges, pointwiseMin(beside * 7, SIMD4(repeating: 0.36 * place.z)))
            (made.shots[index].whole, made.shots[index].cloud, made.shots[index].oval) = (0, 0.3 + 0.4 * round, round)
        }
        return made
    }
}
#endif
