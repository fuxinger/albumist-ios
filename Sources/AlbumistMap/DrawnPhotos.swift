import Foundation
import AlbumistCore

/// What `MapSummary.make` works out: what the map shows, and which photos it draws, for the new film.
public struct MapWork: Sendable {
    public var summary: MapSummary
    public var drawn: DrawnPhotos
}

/// Which photos of a library the map draws, and where: on the ground (`FlightJudgement`), with a date, no screenshot, not
/// taken at home and none within the rounding of today's home (`MapHome.maximumRoundingMeters`). One rule for the map's
/// places, route and countries (`MapSummary.build`) and for the new film, which lands where a photo was taken, asks Apple
/// for „Umsehen“ there and leads its line over the photos between two stops (`TripPhotos.locations(of:drawn:)`).
///
/// Second check of the film update (22.12.2026, S1 and M1): the film took the trip's photos as the analysis stores them.
/// So it flew to 14 m from a flat visited before moving in, while the map keeps today's home rounded, and to a photo out of
/// the plane window, 1,563 km beside the stop it named.
///
/// It holds today's home exactly: only ever in memory, never in a text, a log or a report.
public struct DrawnPhotos: Sendable {
    private let homeToday: GeoCoordinate?
    private let flights: FlightJudgement

    /// `homeToday`: today's home exactly (`MapSummary.exactHomeToday`); `flights`: the whole library's photos judged
    /// (`AirborneFilter.judge`).
    init(homeToday: GeoCoordinate? = nil, flights: FlightJudgement = FlightJudgement()) {
        self.homeToday = homeToday
        self.flights = flights
    }

    /// Nearer to today's home than the house's rounding, taken before or after moving in: drawn as little as a photo taken
    /// at home (a visit to the flat before moving in would otherwise put a pin on it, as exact as the house is not).
    func isNearTodaysHome(_ fact: AssetFacts) -> Bool {
        guard let homeToday, let location = fact.asset.usableLocation else { return false }
        return GeoMath.distance(location, homeToday) <= MapHome.maximumRoundingMeters
    }

    /// Where the photo was taken, if the map draws it; else nil.
    public func location(of fact: AssetFacts) -> GeoCoordinate? {
        guard MapSummary.isDrawn(fact, airborne: flights.airborne, maybeInFlight: flights.maybeInFlight), !isNearTodaysHome(fact) else { return nil }
        return fact.asset.usableLocation
    }
}
