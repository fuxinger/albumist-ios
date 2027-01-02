#if ALBUMIST_OWNER
import Foundation

/// When which photo of the first opening comes, stands and goes (A299, parts II to V, with the times of the draft's film): each comes out of the dark
/// while the one before sinks back into it, the first ones slowly, then quicker, then slower until the thread finds a place again; and once more until
/// the newest trip. In seconds from the moment the words have gone.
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
        /// The thread sets out into the dark, and so long it runs until it has the photo; then it pulls it up, and so long that takes.
        var from: Double
        var runs: Double
        /// So long the one before and this one hang on the thread together, before it is pulled (`VoyageFilm.Loop`). 0: it is pulled at once.
        var hangs = 0.0
        var comes: Double
        /// It begins to draw back, and so long it is still seen. The newest one never does.
        var leaves: Double
        var goes: Double
        /// It is the very first: the thread pulls it up from far away.
        var isFirst = false
        /// Its silk does not leave with it: that runs on to the next one, which `hangs` there.
        var isLooped = false

        /// The thread has it and pulls; it stands; it is gone.
        var caught: Double { from + runs + hangs }
        var stands: Double { caught + comes }
        var gone: Double { leaves + goes }
        /// So long it draws back: it is nearly there as the thread has the next one.
        var draws: Double { 1.35 * (goes - VoyageTaleScore.both) }

        /// How much of it is there, 0 to 1.
        func isThere(at time: Double) -> Double { VoyageGlobe.smooth(time, caught, stands) * (1 - isGone(at: time)) }
        func isGone(at time: Double) -> Double { VoyageGlobe.smooth(time, leaves, gone) }
    }

    let scenes: [Scene]
    /// When the newest photo begins to grow, and when it is the start page.
    let grows: Double
    let arrives: Double

    /// Never more new photos a second than this: they pass, they do not flicker (WCAG 2.3.1 allows three changes).
    static let fastest = 1.1
    /// Once the newer one of the two photos of one place stands: so long until the years stand beside each other, and so long the tale waits then if
    /// nobody touches anything.
    static let meeting = 2.9
    static let pause = 5.6
    static let growing = 3.0
    /// So long before the end the start page's words begin to come: the newest photo stands, and the silk still winds into it.
    static let ahead = 1.2

    /// So long one sees two photos at once: the next one has begun to come, and the one before still glimmers at the other side.
    static let both = 0.47

    /// So long a loop of silk hangs between two photos that are looked at in calm.
    static let hanging = 0.72

    /// So long the thread runs ahead, the photo comes and stands.
    private struct Takes {
        var runs: Double
        var comes: Double
        var stands: Double
    }

    init(_ tale: VoyageTale) {
        var scenes: [Scene] = [], time = 0.0
        // The next thread sets out as a photo begins to draw back, and that one is seen until the thread has had the next one for a moment.
        func plays(_ kind: Kind, _ photo: VoyageTale.Photo, _ takes: Takes) {
            let hangs = scenes.last?.kind == .calm && kind != .quick ? Self.hanging : 0, leaves = time + takes.runs + hangs + takes.comes + takes.stands
            if let before = scenes.indices.last { (scenes[before].goes, scenes[before].isLooped) = (takes.runs + hangs + Self.both, hangs > 0) }
            scenes.append(Scene(kind: kind, photo: photo, from: time, runs: takes.runs, hangs: hangs, comes: takes.comes, leaves: leaves, goes: 1,
                                isFirst: scenes.isEmpty))
            time = leaves
        }
        for part in tale.parts {
            switch part {
            // The first of all hangs on the thread already, far away, and stays longest.
            case .calm(let photo) where scenes.isEmpty: plays(.calm, photo, .init(runs: 0, comes: 3.0, stands: 5.7))
            case .calm(let photo): plays(.calm, photo, .init(runs: 0.5, comes: 1.05, stands: 2.2))
            case .quick(let photos):
                for (number, photo) in photos.enumerated() {
                    let share = (Double(number) + 0.5) / Double(photos.count), slow = 1 - sin(.pi * share)
                    plays(.quick, photo, .init(runs: 0.27 + 0.08 * slow, comes: 0.58 + 0.12 * slow, stands: 1 / Self.fastest - 0.85 + 0.4 * slow))
                }
            case .again(let old, let new, let isSamePlace):
                plays(.again(old: old, isSamePlace: isSamePlace), new, .init(runs: 0.55, comes: 1.15, stands: Self.meeting + Self.pause))
            case .arrival(let photo): plays(.arrival, photo, .init(runs: 0.55, comes: 1.15, stands: 1_000))
            }
        }
        let last = scenes.last?.stands ?? 0
        (self.scenes, grows, arrives) = (scenes, last + 1.5, last + 5.8)
    }

    /// The scenes that are seen at a moment, the older one first.
    func seen(at time: Double) -> [Int] { scenes.indices.filter { scenes[$0].from <= time && time < scenes[$0].gone } }

    /// How many photos the thread has caught so far: each catch is felt in the hand. The very first hangs on it from the beginning.
    func caught(by time: Double) -> Int { scenes.count { !$0.isFirst && $0.caught <= time } }

    /// Which scene plays; a new one from the moment its photo begins to come.
    func scene(at time: Double) -> Int { max((scenes.firstIndex { $0.from > time } ?? scenes.count) - 1, 0) }

    /// How much of a scene's words is seen: they come when the photo is nearly there and go as it begins to sink back. From year to year they run ahead
    /// with the thread and go over into each other, so each can be read and none blinks.
    func words(of number: Int, at time: Double) -> Double {
        guard scenes.indices.contains(number) else { return 0 }
        let scene = scenes[number], comes: Double, goes: Double
        switch scene.kind {
        // Not before the thread has fallen into its bow around them.
        case .calm where scene.isFirst: (comes, goes) = (scene.from + 5.8, scene.leaves - 0.4)
        // They have gone when the tip of the thread runs over their place.
        case .calm: (comes, goes) = (scene.stands - 0.15, scene.leaves - (scene.isLooped ? 0.4 : 0.1))
        case .quick: (comes, goes) = (number > 0 && scenes[number - 1].kind == .quick ? scene.from + 0.1 : scene.stands - 0.25, scene.leaves)
        case .again: (comes, goes) = (scene.stands - 0.1, scene.leaves - 0.2)
        case .arrival: (comes, goes) = (scene.stands - 0.1, grows - 0.2)
        }
        let isQuick = scene.kind == .quick
        return VoyageGlobe.smooth(time, comes, comes + (isQuick ? 0.28 : 0.6)) * (1 - VoyageGlobe.smooth(time, goes, goes + (isQuick ? 0.35 : 0.6)))
    }

    /// Nobody touches the two photos: it shows by itself that one can go from one to the other. 0: the newer one, 1: the older one.
    static func shows(after stood: Double) -> Double { VoyageGlobe.smooth(stood, 1.3, 2.5) * (1 - VoyageGlobe.smooth(stood, 3.5, 4.6)) }

    /// How far the newest photo has grown into the start page.
    func grown(at time: Double) -> Double { Self.softer(time, grows, grows + Self.growing) }

    /// A step that begins and ends more softly than `VoyageGlobe.smooth`: for what is large.
    static func softer(_ time: Double, _ from: Double, _ until: Double) -> Double {
        let share = min(max((time - from) / max(until - from, 1e-9), 0), 1)
        return share * share * share * (share * (share * 6 - 15) + 10)
    }

    /// When the page with the two photos stands, and until when; nil: there is none.
    var again: Again? {
        scenes.firstIndex { if case .again = $0.kind { true } else { false } }
            .map { Again(scene: $0, stands: scenes[$0].stands + Self.meeting, until: scenes[$0].leaves) }
    }

    struct Again: Hashable, Sendable {
        var scene: Int
        var stands: Double
        var until: Double
    }
}
#endif
