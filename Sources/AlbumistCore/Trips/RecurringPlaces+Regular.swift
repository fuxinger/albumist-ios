import Foundation

/// The places the user said they are often at and those Albumist found by itself (`RegularPlace`, A274), side by side.
extension RecurringPlaceAnswers {
    static func answerID(_ center: GeoCoordinate) -> AlbumistID {
        .stable("place-answer", String(format: "%.4f,%.4f", center.latitude, center.longitude))
    }

    /// The places found by itself that the user gave no answer for: theirs always wins, also „Nein, das sind Reisen“.
    public var regularWithoutAnswer: [RegularPlace] { regular.filter { answer(near: $0.center) == nil } }

    /// Those „Dein Zuhause“ lists beside `homes`, the home of today and those the user set: one they moved to since, or from, is listed as that.
    public func regularToShow(homes: [GeoCoordinate]) -> [RegularPlace] {
        regularWithoutAnswer.filter { place in homes.allSatisfy { GeoMath.distance($0, place.center) >= RegularPlaces.awayMeters } }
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
}

extension [OftenPlace] {
    /// `distance`, or that to one of them that holds at `date`, whichever is shorter.
    func nearest(_ distance: Double, to coordinate: GeoCoordinate, at date: Date) -> Double {
        reduce(distance) { $1.holds(at: date) ? Swift.min($0, GeoMath.distance($1.center, coordinate)) : $0 }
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
}
