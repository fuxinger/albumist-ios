import AlbumistCore
import AlbumistSunWidget
import Foundation

/// Which photo the sun widget shows on which day (A254, E30-203): a landscape with sky and nobody in it, every day another trip, and on an
/// anniversary the trip of that day. Whether the sun finds room in it says only the photo itself (`SunWidgetSpot`), so there is an order.
public struct SunWidgetChoice: Sendable {
    public struct Candidate: Hashable, Sendable {
        public var photo: AssetID
        public var trip: AlbumistID
        /// The day it was taken, on its own clock (`LocalTime.day`).
        public var day: Int
        /// Larger is better.
        public var rank: Double

        public init(photo: AssetID, trip: AlbumistID, day: Int, rank: Double) {
            (self.photo, self.trip, self.day, self.rank) = (photo, trip, day, rank)
        }
    }

    /// Sure enough that a photo shows the sky: walls, woods and water that looked like one were the wrong pictures of the measurement.
    static let sureSky = 0.5
    static let skies: Set<String> = ["sky", "blue_sky", "cloudy"]
    /// A photo with a sun of its own would show two, and a night has no sky to light.
    static let ownLight: Set<String> = ["sunset_sunrise", "night_sky", "moon", "sun", "fireworks", "aurora"]
    static let ownLightTrace = 0.3
    /// Below it the photo was taken by night, in degrees above the horizon.
    static let lowestSun = -2.0

    /// How well the photo suits, nil where it does not at all. The rules of the time journey count too (`JourneyScenery`): no people, no
    /// papers, nothing private or sad.
    public static func rank(_ analysis: ContentAnalysis, of asset: AssetSnapshot) -> Double? {
        guard JourneyScenery.shows(analysis, of: asset) else { return nil }
        let sky = analysis.labels.filter { skies.contains($0.identifier) }.map(\.confidence).max() ?? 0
        guard sky >= sureSky, !analysis.labels.contains(where: { ownLight.contains($0.identifier) && $0.confidence >= ownLightTrace }) else { return nil }
        if let place = asset.location, let taken = asset.creationDate, FilmSolar.position(at: place, taken: taken).elevation < lowestSun { return nil }
        return (analysis.aestheticsScore ?? 0) + sky * 0.5 + (asset.isFavorite ? 0.25 : 0)
    }

    /// The trips' photos, the best of each trip first; the trips in an order that has nothing to do with their time.
    private let trips: [[Candidate]]
    /// The photos of each day of the year (month and day).
    private let anniversaries: [Int: [Candidate]]

    /// So many photos of a trip take turns.
    static let perTrip = 12

    public init(_ candidates: [Candidate]) {
        func better(_ a: Candidate, _ b: Candidate) -> Bool { a.rank != b.rank ? a.rank > b.rank : a.photo.rawValue < b.photo.rawValue }
        trips = Dictionary(grouping: candidates, by: \.trip).sorted { StableHash.hex($0.key.rawValue) < StableHash.hex($1.key.rawValue) }
            .map { Array($0.value.sorted(by: better).prefix(Self.perTrip)) }
        anniversaries = Dictionary(grouping: candidates) { Self.yearDay($0.day) }.mapValues { $0.sorted(by: better) }
    }

    public var count: Int { trips.reduce(0) { $0 + $1.count } }
    public var tripCount: Int { trips.count }
    /// Every photo there is to choose from.
    var photos: Set<String> { Set(anniversaries.values.joined().map(\.photo.rawValue)) }

    /// The photos for the day `day` (`LocalTime.day`) in the order they are to be tried; `most` at the most.
    public func order(for day: Int, most: Int = 24) -> [Candidate] {
        guard !trips.isEmpty else { return [] }
        var order = (anniversaries[Self.yearDay(day)] ?? []).filter { $0.day < day }
        // Every day the next trip, and each time round another of its photos.
        let rounds = Int((Double(day) / Double(trips.count)).rounded(.down)), first = day - rounds * trips.count
        for later in 0..<max(most, trips.count) {
            let trip = trips[(first + later) % trips.count], turn = rounds + (first + later) / trips.count
            order.append(trip[((turn % trip.count) + trip.count) % trip.count])
        }
        var seen = Set<AssetID>()
        return Array(order.filter { seen.insert($0.photo).inserted }.prefix(most))
    }

    /// Month and day of a day (`LocalTime.day`), as one number.
    static func yearDay(_ day: Int) -> Int {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        let parts = calendar.dateComponents([.month, .day], from: Date(timeIntervalSinceReferenceDate: Double(day) * 86_400 + 43_200))
        return (parts.month ?? 0) * 100 + (parts.day ?? 0)
    }
}
