import Foundation

/// The places the user said they are often at and those Albumist found by itself (`RegularPlace`, A274), side by side.
extension RecurringPlaceAnswers {
    static func answerID(_ center: GeoCoordinate) -> AlbumistID {
        .stable("place-answer", String(format: "%.4f,%.4f", center.latitude, center.longitude))
    }

    /// The places found by itself that the user gave no answer for: theirs always wins, also „Nein, das sind Reisen“.
    public var regularWithoutAnswer: [RegularPlace] { regular.filter { answer(near: $0.center) == nil } }

    /// Those „Dein Zuhause“ lists beside `home`, that of today: one they moved to since is listed as that. A town they lived in before and are
    /// regularly at since is listed, for only so they can take it back.
    public func regularToShow(home: GeoCoordinate?) -> [RegularPlace] {
        regularWithoutAnswer.filter { place in home.map { GeoMath.distance($0, place.center) >= RegularPlaces.awayMeters } ?? true }
    }

    /// Whether Albumist found the place at `coordinate` by itself: then it does not ask about it.
    public func isRegular(_ coordinate: GeoCoordinate) -> Bool {
        regular.contains { GeoMath.distance($0.center, coordinate) <= Self.matchRadiusMeters }
    }

    /// Every place whose stays are not trips, and when.
    var often: [OftenPlace] {
        oftenHere.map { OftenPlace(center: $0.center) } + regularWithoutAnswer.map { OftenPlace(center: $0.center, found: $0) }
    }
}

/// A place whose stays are not trips, as the detection asks for it: always (the user said so), or when Albumist `found` it to be one.
struct OftenPlace: Hashable, Sendable {
    var center: GeoCoordinate
    var found: RegularPlace?

    func holds(at date: Date) -> Bool { found?.holds(at: date) ?? true }

    /// Whether it counts beside the `homes` of a day. One found by Albumist does not within `radius` of one of them: seen from another home, a
    /// friend's flat 20 km from where one lived is such a place too, and day trips from that home went 30 km around it.
    func counts(beside homes: [GeoCoordinate], radius: Double) -> Bool {
        found == nil || homes.allSatisfy { GeoMath.distance($0, center) > radius }
    }
}

extension [OftenPlace] {
    /// `distance` to the nearest of `homes`, or that to one of these places that counts beside them at `date`, whichever is shorter.
    func nearest(_ distance: Double, to coordinate: GeoCoordinate, at date: Date, radius: Double, homes: @autoclosure () -> [GeoCoordinate]) -> Double {
        reduce(distance) { shortest, place in
            guard place.holds(at: date) else { return shortest }
            let own = GeoMath.distance(place.center, coordinate)
            return own < shortest && place.counts(beside: homes(), radius: radius) ? own : shortest
        }
    }
}

/// A place the user said they are often at, or Albumist found by itself, with the photos taken there: one album
/// suggestion instead of a trip per stay.
public struct RecurringPlace: Hashable, Sendable, Codable, Identifiable {
    /// The answer's id.
    public var id: AlbumistID
    public var center: GeoCoordinate
    public var name: String?
    public var assetIDs: [AssetID]
    public var distinctDays: Int
    public var firstDate: Date
    public var lastDate: Date
    /// What the place is to the user ("Eltern", "Arbeit"), when they said so.
    public var kind: PersonalPlaceKind?
    /// Of a place Albumist found by itself the trips there that stay some (`RegularPlace.trips`); nil: the user said they are often there.
    public var keptTrips: [DateInterval]?
    /// And the trips there as they are without it: only among all of them it shows which visits outside its times are a habit.
    public var visits: [Trip]?
}

extension TripAnalysis {
    /// Each place Albumist found by itself with its visits (`RecurringPlace.visits`): those of `usual`, the trips found without such places.
    public func withVisits(of usual: [Trip], in photos: [AssetSnapshot], radius: Double) -> TripAnalysis {
        var result = self
        guard places.contains(where: { $0.keptTrips != nil }) else { return self }
        let located = Dictionary(photos.compactMap { photo in photo.usableLocation.map { (photo.id, $0) } }, uniquingKeysWith: { first, _ in first })
        for index in places.indices where places[index].keptTrips != nil {
            result.places[index].visits = usual.filter { trip in
                trip.geotaggedAssetIDs.contains { id in located[id].map { GeoMath.distance($0, places[index].center) <= radius } ?? false }
            }
        }
        return result
    }
}
