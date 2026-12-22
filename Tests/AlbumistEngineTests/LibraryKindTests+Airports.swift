import Foundation
import AlbumistCore
import AlbumistTestSupport

/// Rule R4: photos at the airport near home on the way out and back belong to the trip's album (Fuchs 17.12.2026, E30-91 R4),
/// for every kind of library.
extension LibraryKindTests {
    /// A photo at the airport near home, and the trip's first (on the way out) or last photo with a place.
    struct AirportPhoto {
        var id: AssetID
        var next: AssetID
    }

    /// The airport the people of a town fly from: near home, and home not next to it. Nil where there is none.
    static func airport(near home: Town) -> GeoCoordinate? {
        guard Airports.airport(at: home.place) == nil else { return nil }
        return Airports.all.filter { (7_000...22_000).contains(GeoMath.distance($0, home.place)) }
            .min { GeoMath.distance($0, home.place) < GeoMath.distance($1, home.place) }
    }

    /// Every photo at the airport near home is in a trip suggestion: the one with the trip's photo next to it, or between two
    /// trips the one nearer in time.
    static func airportPhotosAreInTheTrip(_ result: Result, in scene: Scene) -> String? {
        let inTrips = result.tripSuggestions.reduce(into: Set<AssetID>()) { $0.formUnion($1.assetIDs) }
        for photo in scene.atTheAirport where !inTrips.contains(photo.id) {
            guard let trip = result.tripSuggestions.first(where: { $0.assetIDs.contains(photo.next) }) else { continue }
            return "the photo at the airport near home on \(result.dates[photo.id].map(RandomLibraryTests.iso) ?? "no day") is not in „\(trip.title)“"
        }
        return nil
    }
}

extension LibraryKindTests.Maker {
    /// On half of the trips a photo at the airport near home, an hour before the flight or after it. Made last, with a
    /// random row of its own: the libraries stay as they were. Not around a move, when either home may be the one, and not
    /// with a camera whose clock is wrong.
    mutating func airportPhotos(_ trips: [RandomLibraryTests.PlannedTrip], _ scene: inout Scene) {
        guard kind != .wrongClock else { return }
        var random = LibraryPropertyTests.random(scene.seed, 0xE30_91A4)
        let window = TimeInterval(TripDetector.Configuration().homeWindowDays) * 86_400
        let placed = Dictionary(uniqueKeysWithValues: photos.assets.compactMap { asset in
            asset.usableLocation.flatMap { place in asset.creationDate.map { (asset.id, (date: $0, place: place)) } }
        })
        for trip in trips {
            let taken = trip.photos.filter { placed[$0] != nil }.sorted { (placed[$0]!.date, $0) < (placed[$1]!.date, $1) }
            guard let first = taken.first, let last = taken.last else { continue }
            if let moved = scene.moved, abs(moved.day.timeIntervalSince(trip.start)) < window { continue }
            guard let airport = LibraryKindTests.airport(near: scene.moved.map { trip.start < $0.day ? home : $0.home } ?? home) else { continue }
            for (next, sign) in [(first, -1.0), (last, 1.0)] where Bool.random(using: &random) {
                guard let edge = placed[next] else { continue }
                let way = (LibraryRuleTests.travelTime(airport, edge.place) + 3_600).rounded()
                let id = photos.photo(at: edge.date.addingTimeInterval(sign * way), airport, jitterMeters: 800)
                scene.atTheAirport.append(LibraryKindTests.AirportPhoto(id: id, next: next))
                scene.unsettled.insert(id)
            }
        }
    }
}
