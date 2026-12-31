#if ALBUMIST_OWNER
import Foundation

/// When which photo of the first opening comes, stands and goes (A299, parts II to V, as the draft's film has it): one after the other in the same
/// place in the dark, the first ones slowly, then quicker and quicker, then slower until the thread finds a place again; and once more until the
/// newest trip. In seconds from the moment the first photo comes out of the dark.
struct VoyageTaleScore: Hashable, Sendable {
    enum Kind: Hashable, Sendable {
        /// The place and the year stand under it.
        case calm
        /// Only its year.
        case quick
        /// Two photos to go to and fro between; the tale waits here for the person.
        case again(old: VoyageTale.Photo, isSamePlace: Bool)
        /// The newest trip's: it grows until it is the start page.
        case arrival
    }

    struct Scene: Hashable, Sendable {
        var kind: Kind
        var photo: VoyageTale.Photo
        /// It begins to come.
        var from: Double
        /// It is there.
        var stands: Double
        /// The next one begins to come; the last one stays.
        var until: Double
    }

    let scenes: [Scene]
    /// When the newest photo begins to grow, and when it is the start page.
    let grows: Double
    let arrives: Double

    /// Never more new photos a second than this: they pass, they do not flicker (WCAG 2.3.1 allows three changes; A278: at most three).
    static let fastest = 2.0
    /// How long it waits at the place it came back to if nobody touches anything.
    static let pause = 6.4
    static let growing = 2.6

    init(_ tale: VoyageTale) {
        var scenes: [Scene] = [], time = 0.0
        func plays(_ kind: Kind, _ photo: VoyageTale.Photo, coming: Double, for long: Double) {
            scenes.append(Scene(kind: kind, photo: photo, from: time, stands: time + coming, until: time + long))
            time += long
        }
        for part in tale.parts {
            switch part {
            // The first of all comes out of the dark for longest.
            case .calm(let photo): plays(.calm, photo, coming: scenes.isEmpty ? 2.4 : 0.9, for: scenes.isEmpty ? 6.2 : 3.4)
            case .quick(let photos):
                for (number, photo) in photos.enumerated() {
                    let share = (Double(number) + 0.5) / Double(photos.count), pace = 0.9 + (Self.fastest - 0.9) * sin(.pi * share)
                    plays(.quick, photo, coming: 0.55 / pace, for: 1 / pace)
                }
            case .again(let old, let new, let isSamePlace): plays(.again(old: old, isSamePlace: isSamePlace), new, coming: 1.4, for: 1.4 + Self.pause)
            case .arrival(let photo): plays(.arrival, photo, coming: scenes.isEmpty ? 2.4 : 1.4, for: scenes.isEmpty ? 4.6 : 3.2)
            }
        }
        (self.scenes, grows, arrives) = (scenes, time, time + Self.growing)
    }

    /// Which scene plays; a new one from the moment its photo begins to come.
    func scene(at time: Double) -> Int { max((scenes.firstIndex { $0.from > time } ?? scenes.count) - 1, 0) }

    /// How much of a scene's photo is there over the one before it, 0 to 1.
    func isThere(_ number: Int, at time: Double) -> Double {
        guard scenes.indices.contains(number) else { return 0 }
        return VoyageGlobe.smooth(time, scenes[number].from, scenes[number].stands)
    }

    /// How much of a scene's words is seen: they come when the photo is nearly there and go before the next one comes. A year alone stays while the
    /// photos hurry, so nothing blinks: it only turns into the next one.
    func words(of number: Int, at time: Double) -> Double {
        guard scenes.indices.contains(number) else { return 0 }
        let scene = scenes[number], isCalm = scene.kind != .quick, coming = scene.stands - scene.from
        let comes = VoyageGlobe.smooth(time, scene.from + coming * (isCalm ? 0.55 : 0.15), scene.from + coming * (isCalm ? 1.1 : 0.8))
        guard number < scenes.count - 1 else { return comes }
        let next = scenes[number + 1], nextComing = next.stands - next.from
        // From year to year they pass into each other; else the words are gone before the next photo comes.
        if !isCalm, next.kind == .quick { return comes * (1 - VoyageGlobe.smooth(time, next.from + nextComing * 0.15, next.from + nextComing * 0.8)) }
        return comes * (1 - VoyageGlobe.smooth(time, scene.until - 0.4, scene.until))
    }

    /// Nobody touches the two photos: it shows by itself that one can go from one to the other. 0: the newer one, 1: the older one.
    static func shows(after stood: Double) -> Double { VoyageGlobe.smooth(stood, 1.3, 2.5) * (1 - VoyageGlobe.smooth(stood, 3.7, 4.9)) }

    /// How far the newest photo has grown into the start page.
    func grown(at time: Double) -> Double { VoyageGlobe.smooth(time, grows, arrives) }

    /// When the page with the two photos stands, and until when; nil: there is none.
    var again: Again? {
        scenes.firstIndex { if case .again = $0.kind { true } else { false } }.map { Again(scene: $0, stands: scenes[$0].stands, until: scenes[$0].until) }
    }

    struct Again: Hashable, Sendable {
        var scene: Int
        var stands: Double
        var until: Double
    }
}
#endif
