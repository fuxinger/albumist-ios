#if ALBUMIST_OWNER
import Foundation

/// How the thread fetches the photo one is about to look at (A299), each time the app opens and after „Zeig mir Rom“: „Die Fotos sollen auch nicht einfach
/// da sein sondern vom Faden geholt werden“ (Fuchs, 1 January 2027). The photo glimmers a little further away in the dark. The thread runs in and has it,
/// tightens, and the photo comes along it to the person; then the silk is let go, swings a little and lies in its bow.
struct VoyageArrival: Hashable, Sendable {
    /// Seconds since it began.
    var time: Double
    /// Reduce Motion: nothing moves, the photo only comes out of the dark.
    var isCalm = false

    /// So long all of it takes, and when the thread has the photo.
    static let takes = 1.7
    static let caught = 0.5
    /// When the silk is let go again, how tight it was, and how far away the photo lay.
    private static let loose = 0.80
    private static let tight = 0.9
    private static let far = 0.74

    /// How far the photo has come out of the dark.
    var seen: Double { isCalm ? VoyageGlobe.smooth(time, 0, 0.5) : 0.2 + 0.8 * VoyageGlobe.smooth(time, 0.05, Self.takes - 0.35) }
    /// How much of the thread is there.
    var grown: Double { isCalm ? seen : VoyageGlobe.smooth(time, 0.03, Self.caught) }
    /// 0: where the thread finds it, 1: it is here. It comes a little too near and sinks back, so its edges leave the screen while it is still quick.
    var near: Double {
        guard !isCalm, time < Self.takes else { return 1 }
        let since = max(time - Self.caught, 0), left = exp(-3.96 * since) * (cos(5.28 * since) + 0.75 * sin(5.28 * since))
        return 1 - left * (1 - VoyageGlobe.smooth(time, Self.caught + 0.55, Self.caught + 1))
    }

    /// How tight the silk is, as in `VoyageSway`: it flies in half loose, tightens as it has the photo, and is let go while the photo still glides.
    var pull: Double {
        guard !isCalm, time < Self.takes else { return 0 }
        guard time > Self.loose else { return Self.tight * (0.4 + 0.6 * VoyageGlobe.smooth(time, Self.caught - 0.16, Self.caught + 0.05)) }
        // The same silk as under a finger: its spring, let go.
        let since = time - Self.loose, swing = exp(-6.25 * since) * (cos(13.07 * since) + 0.478 * sin(13.07 * since))
        return Self.tight * swing * (1 - VoyageGlobe.smooth(time, Self.takes - 0.4, Self.takes))
    }

    /// How fast that changes, in a second.
    var pullSpeed: Double { (VoyageArrival(time: time + 0.002, isCalm: isCalm).pull - VoyageArrival(time: time - 0.002, isCalm: isCalm).pull) / 0.004 }

    /// From where one sees the page: nearer by the same share with every moment, as something that really comes.
    func lens(in room: VoyageRoom) -> VoyageLens {
        VoyageLens(scale: pow(Self.far, 1 - near), centre: SIMD2(room.width * 0.8, room.height * 0.42))
    }

    /// So much of the thread one sees before the photo begins, as far away as it lies at first.
    static func lead(in room: VoyageRoom) -> Double { room.width * 0.8 * (1 - far) / far + 12 }
}

extension VoyageRow {
    /// The page while the thread fetches its photo. In the end it is the page at rest, point for point.
    func arriving(_ number: Int, _ arrival: VoyageArrival) -> VoyagePicture {
        guard pages.contains(where: { $0.number == number }) else { return VoyagePicture() }
        var row = self
        row.goesOnArriving(number, arrival)
        var sway = VoyageSway()
        sway.isPulled(by: arrival)
        return row.coming(row.picture(at: Double(number), sway), arrival)
    }

    /// So much of its photo and of its thread is there by now; its neighbours come only when it is.
    mutating func goesOnArriving(_ number: Int, _ arrival: VoyageArrival) {
        guard let index = pages.firstIndex(where: { $0.number == number }) else { return }
        for other in pages.indices where other != index { pages[other].seen = min(pages[other].seen, arrival.near) }
        (pages[index].seen, pages[index].grown) = (arrival.seen, arrival.grown)
    }

    /// Its photo comes later than its page, and the thread lay there already.
    mutating func isLate(_ number: Int, at time: Double) {
        guard let index = pages.firstIndex(where: { $0.number == number }) else { return }
        let seen = VoyageArrival(time: time, isCalm: isCalm).seen
        (pages[index].seen, pages[index].grown) = (isCalm ? seen : min(seen, VoyageGlobe.smooth(time, 0, 0.15)), nil)
    }

    /// From where the thread has it: as long as one sees a photo's sides they melt into the dark.
    func coming(_ picture: VoyagePicture, _ arrival: VoyageArrival) -> VoyagePicture {
        let lens = arrival.lens(in: room)
        var made = picture.seen(through: lens)
        guard lens.scale < 1 else { return made }
        for (index, shot) in made.shots.enumerated() {
            let place = shot.place, beside = SIMD4(place.x, place.y, room.width - place.x - place.z, room.height - place.y - place.w)
            made.shots[index].edges = pointwiseMax(shot.edges, pointwiseMin(beside * 7, SIMD4(repeating: 0.36 * place.z)))
            (made.shots[index].whole, made.shots[index].cloud, made.shots[index].oval) = (0, 0.3 + 0.4 * (1 - arrival.near), 0.8 * (1 - arrival.near))
        }
        return made
    }
}
#endif
