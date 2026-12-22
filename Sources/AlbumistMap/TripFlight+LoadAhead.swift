import Foundation
import AlbumistCore

/// The new film loads its whole way at the start (Fuchs 22.12.2026: „Es muss einfach flüssig laufen. Von mir aus kann es
/// auch 10-15 Sekunden am Anfang vorladen“): after the first flight's views the hidden map visits those of all later
/// flights, so Apple's map has them on the iPhone when the film comes there. Behind the photo fan the map shows, and
/// nothing can be visited there (`openCamera`).
extension TripFlight {
    /// Two views this near are one: about as far away, looking at about the same place and, tilted, the same way.
    static let aheadZoom = 1.6
    static let aheadAlong = 0.45
    static let aheadTurn = 40.0
    static let aheadTilt = 20.0
    /// In a dive (`FilmDive`) nearer still: tilted that far the map shows ground kilometres behind the place, and other ground with
    /// every few degrees it turns or tilts.
    static let diveTurn = 12.0
    static let diveTilt = 10.0

    /// Farther away than this the flights' own pictures of the ground lie over Apple's map (`groundShots`): the hidden map
    /// needs no view there, but the whole trip's at the end, where it shows itself.
    static let aheadFarthest = 5_200.0

    /// Puts the later windows' views into the first one, before its last: every flight's landing first, as the app reads there
    /// how high Apple aims (`FilmAim`; recording 50961707574 came to 16 of 33 views, never to Siena's, and the picture of its
    /// ground lay 13 points beside the map's: „Doppelbild“), then the lowest view of each of `dives` (`Drift.diveViews`), the whole
    /// trip at the end, flight by flight, the other views of the dives, and last those that tell how high the roads lie (`survey`).
    /// Short of time, the hidden map leaves out the last ones (`FilmPreloader`).
    static func loadAhead(_ windows: inout [FilmPreload], dives: [[FilmCamera]] = [], survey: [FilmCamera] = []) {
        guard windows.count > 1, let reveal = windows[0].views.last else { return }
        var seen = windows[0].views, ahead: [FilmCamera] = []
        func add(_ view: FilmCamera) {
            seen.append(view)
            ahead.append(view)
        }
        for window in windows.dropFirst().dropLast() {
            // The lowest view away from where the flight begins, also behind a place it only passes over.
            guard let begins = window.views.first,
                  let landing = window.views.filter({ !looksAlike($0, begins) }).min(by: { $0.distance < $1.distance }) else { continue }
            if landing.distance <= aheadFarthest, !seen.contains(where: { isNear($0, landing) && looksAlike($0, landing) }) { add(landing) }
        }
        for view in dives.compactMap(\.first) where !seen.contains(where: { isNearInDive($0, view) }) { add(view) }
        if let whole = windows[windows.count - 1].views.first, !seen.contains(where: { isNear($0, whole) }) { add(whole) }
        for window in [windows[windows.count - 1]] + windows.dropFirst().dropLast() {
            for view in window.views where view.distance <= aheadFarthest && !seen.contains(where: { isNear($0, view) }) { add(view) }
        }
        for view in dives.joined() where !seen.contains(where: { isNearInDive($0, view) }) { add(view) }
        survey.forEach(add)
        windows[0].views = windows[0].views.dropLast() + ahead + [reveal]
        windows[0].ahead = ahead.count
    }

    /// Where the hidden map stands to see how high the ground lies along the roads (`FilmRelief`): on each flight over one at these shares
    /// of the way, as far away as the flight is there.
    static let surveyed = [0.18, 0.5, 0.82]

    static func surveyViews(_ shots: [TimedShot]) -> [FilmCamera] {
        shots.flatMap { timed -> [FilmCamera] in
            guard case .flight(let flight) = timed.shot, flight.ride != nil else { return [] }
            let times = stride(from: flight.start, through: flight.end, by: 1.0 / 30)
            return surveyed.compactMap { share in times.first { flight.spot(at: $0).along >= share }.map { flight.camera(at: $0) } }
        }
    }

    /// Whether both look at the same point, as near as the app needs to read a stop's height (`FilmAim.looks(at:camera:)`).
    private static func looksAlike(_ one: FilmCamera, _ other: FilmCamera) -> Bool {
        GeoMath.distance(one.center, other.center) <= 0.002 * min(one.distance, other.distance) * FilmLens.extentPerDistance
    }

    static func isNear(_ one: FilmCamera, _ other: FilmCamera) -> Bool {
        abs(log(one.distance / other.distance)) < log(aheadZoom)
            && GeoMath.distance(one.center, other.center) < min(one.distance, other.distance) * FilmLens.extentPerDistance * aheadAlong
            && (max(one.pitch, other.pitch) < aheadTilt || abs(FilmCamera.turn(from: one.heading, to: other.heading)) < aheadTurn)
    }

    static func isNearInDive(_ one: FilmCamera, _ other: FilmCamera) -> Bool {
        isNear(one, other) && abs(one.pitch - other.pitch) < diveTilt && abs(FilmCamera.turn(from: one.heading, to: other.heading)) < diveTurn
    }
}
