#if ALBUMIST_OWNER
import Foundation

/// When which photo of the first opening is where (A299). The photos lie side by side on the one thread, as on the start page; here not a finger
/// moves them but the thread: slowly past the first ones, then quicker and quicker, then slower, until it finds the place again; and once more
/// until the newest trip. In seconds from the moment the thread begins to pull.
struct VoyageTaleScore: Hashable, Sendable {
    /// Which photos lie side by side, from the left.
    let pages: [VoyageTale.Photo]
    /// The page with two photos, and the earlier one of them; nil: there is none.
    let again: Again?
    /// The time it takes until it stands there and waits for the person, and the time until it has arrived.
    let returns: Double?
    let arrives: Double
    private let keys: [Key]
    private let stays: [Stay]

    struct Again: Hashable, Sendable {
        var page: Int
        var old: VoyageTale.Photo
        var isSamePlace: Bool
    }

    private struct Key: Hashable, Sendable {
        var time: Double
        var place: Double
        /// Photos a second.
        var speed: Double
    }

    /// A page that stands still for a while, so its words can be read.
    private struct Stay: Hashable, Sendable {
        var page: Int
        var from: Double
        var until: Double
    }

    /// Never more photos a second than this: they pass, they do not flicker (WCAG 2.3.1 allows three changes).
    static let fastest = 2.0
    /// From one photo one has time for to the next.
    static let way = 1.8
    static let first = 5.0
    static let hold = 3.2
    /// How long it waits at the place it came back to if nobody touches anything.
    static let pause = 6.0

    init(_ tale: VoyageTale) {
        var pages: [VoyageTale.Photo] = [], keys: [Key] = [], stays: [Stay] = [], again: Again?, returns: Double?, time = 0.0
        /// The next page comes and stands. The very first one comes out of the dark on the spot.
        func stands(_ photo: VoyageTale.Photo, _ hold: Double) {
            time += keys.isEmpty ? 0 : Self.way
            pages.append(photo)
            let page = pages.count - 1
            keys.append(Key(time: time, place: Double(page), speed: 0))
            stays.append(Stay(page: page, from: time, until: time + hold))
            time += hold
            if hold > 0 { keys.append(Key(time: time, place: Double(page), speed: 0)) }
        }
        for (index, part) in tale.parts.enumerated() {
            switch part {
            case .calm(let photo): stands(photo, index == 0 ? Self.first : Self.hold)
            case .quick(let photos):
                for (number, photo) in photos.enumerated() {
                    // Quickest in the middle.
                    let share = (Double(number) + 0.5) / Double(photos.count), speed = 0.9 + (Self.fastest - 0.9) * sin(.pi * share)
                    let before = keys.last?.speed ?? 0
                    time += keys.isEmpty ? 0 : 2 / (before + speed) * (before == 0 ? 0.75 : 1)
                    pages.append(photo)
                    keys.append(Key(time: time, place: Double(pages.count - 1), speed: speed))
                }
            case .again(let old, let new, let isSamePlace):
                stands(new, Self.pause)
                again = Again(page: pages.count - 1, old: old, isSamePlace: isSamePlace)
                returns = time - Self.pause
            case .arrival(let photo): stands(photo, 0)
            }
        }
        (self.pages, self.keys, self.stays, self.again, self.returns, arrives) = (pages, keys, stays, again, returns, time)
    }

    /// Which photo is in the middle, 3.5 is halfway between two.
    func place(at time: Double) -> Double {
        guard let first = keys.first, let last = keys.last else { return 0 }
        guard time > first.time else { return first.place }
        guard time < last.time, let next = keys.firstIndex(where: { $0.time > time }) else { return last.place }
        let one = keys[next - 1], two = keys[next], long = two.time - one.time, share = (time - one.time) / long
        // A curve through both that has their speeds, and never runs back.
        let most = 3 * (two.place - one.place) / long, from = min(one.speed, most) * long, to = min(two.speed, most) * long
        let square = share * share, cube = square * share
        return one.place * (2 * cube - 3 * square + 1) + from * (cube - 2 * square + share) + two.place * (3 * square - 2 * cube) + to * (cube - square)
    }

    /// How much of a page's words is seen: they come once it stands and go before it leaves.
    func words(of page: Int, at time: Double) -> Double {
        guard let stay = stays.first(where: { $0.page == page }), stay.until > stay.from else { return 0 }
        return VoyageGlobe.smooth(time, stay.from - 0.35, stay.from + 0.35) * (1 - VoyageGlobe.smooth(time, stay.until - 0.45, stay.until))
    }

    /// On the way from photo to photo they step back a little into the dark: 0 where one stands, 1 halfway. In a hurry less, else it would pump.
    func distance(at time: Double) -> Double {
        let place = place(at: time), between = sin(.pi * (place - place.rounded(.down)))
        let speed = abs(self.place(at: time + 0.05) - self.place(at: time - 0.05)) / 0.1
        return between * between * (1 - VoyageGlobe.smooth(speed, 0.9, 1.6) * 0.6)
    }
}
#endif
