/// How much the year's front photo answers a tilt of the iPhone (A220): it comes as the photo stands (`JourneyClock.shining`), stays while a
/// finger holds the year, and goes with the next flight. One photo at a time, and never at one blow, whatever a finger does.
public struct JourneyLean: Hashable, Sendable {
    /// The stop whose photo answers, and how much.
    public private(set) var stop = 0
    public private(set) var share = 0.0

    public init() {}

    /// `shining`: the stop whose photo stands now, nil on the way.
    public mutating func advance(by seconds: Double, shining: Int?) {
        if share == 0, let shining { stop = shining }
        let way = JourneyFlight.clamp(seconds.isFinite ? seconds : 0) / JourneyFlight.lightAhead
        share = JourneyFlight.clamp(share + (shining == stop ? way : -way))
    }

    /// How much the photo of this stop answers, softly begun and ended.
    public func share(of stop: Int) -> Double { stop == self.stop ? JourneyFlight.step(0, 1, share) : 0 }
}
