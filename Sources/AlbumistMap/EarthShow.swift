import Foundation
import AlbumistCore

/// „2011 bis heute“ on the globe (E30-111, over its button only): at home first, then to each country as it gets its colour, and at
/// the end the whole earth with the number of countries. It runs on the clock of the pictures, so the words never run ahead of them.
public struct EarthShow: Hashable, Sendable {
    public enum Event: Hashable, Sendable {
        case fly(EarthFrame.Aim, seconds: Double)
        /// Home has its colour from the start: „2011 · Zuhause“.
        case home(year: Int)
        case step(EarthStory.Step)
        /// The words of the step before go while the earth turns on.
        case quiet
        /// „8 Länder · seit 2011“
        case total(countries: Int, since: Int)
        case end
    }

    struct Beat: Hashable, Sendable {
        var at: Double
        var event: Event
    }

    let beats: [Beat]
    private var passed = 0.0
    private var next = 0

    /// `home`: a place in the home country, never the home itself; nil without one. `halfWidth`: half a country's width as an angle.
    /// `calm` with Reduce Motion: the pictures change by fading, so each stays a little longer. `countries`: how many the one count
    /// knows, when that is more than the story can show (a country without a place on the map).
    public init(story: EarthStory, home: GeoCoordinate?, since: Int?, countries: Int? = nil, frame: EarthFrame, calm: Bool, halfWidth: (String) -> Double) {
        var beats: [Beat] = [], clock = 0.0
        guard let first = since ?? story.visits.map(\.year).min() else { self.beats = [Beat(at: 0, event: .end)]; return }
        var from = EarthFrame.Aim(middle: home ?? story.visits.first?.place ?? GeoCoordinate(latitude: 40, longitude: 10), radius: frame.start)
        if home != nil {
            beats += [Beat(at: 0, event: .home(year: first)), Beat(at: 0, event: .fly(from, seconds: calm ? 0 : 0.7))]
            clock = 0.8
        }
        for step in story.steps {
            let to = frame.countries(step.visits.map { ($0.place, halfWidth($0.code)) })
            let far = GlobeVector(from.middle).angle(to: GlobeVector(to.middle)), seconds = min(1.25, max(0.56, 0.52 + far * 0.62))
            beats += [Beat(at: clock, event: .quiet), Beat(at: clock, event: .fly(to, seconds: calm ? 0 : seconds))]
            clock += calm ? 0.48 : seconds * 0.8
            beats.append(Beat(at: clock, event: .step(step)))
            clock += calm ? 0.9 : 0.78
            from = to
        }
        let all = frame.all(over: story.visits.map(\.place))
        beats += [Beat(at: clock, event: .quiet), Beat(at: clock, event: .fly(all, seconds: calm ? 0 : 1.3))]
        clock += calm ? 0.48 : 1.1
        beats += [Beat(at: clock, event: .total(countries: countries ?? story.visits.count, since: first)), Beat(at: clock + 1.5, event: .end)]
        self.beats = beats
    }

    public var seconds: Double { beats.last?.at ?? 0 }
    public var isOver: Bool { next >= beats.count }

    /// What is due after `seconds` more, in order.
    public mutating func advance(by seconds: Double) -> [Event] {
        passed += max(0, seconds)
        let start = next
        while next < beats.count, beats[next].at <= passed { next += 1 }
        return beats[start..<next].map(\.event)
    }
}
