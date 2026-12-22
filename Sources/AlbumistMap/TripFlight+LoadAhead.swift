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

    /// Puts the later windows' views into the first one, before its last: the rise to the whole trip first (its grey
    /// showed longest: 1 s, Mac run 50935063795), then flight by flight. Short of time, the hidden map leaves out the
    /// last ones (`FilmPreloader`).
    static func loadAhead(_ windows: inout [FilmPreload]) {
        guard windows.count > 1, let reveal = windows[0].views.last else { return }
        var seen = windows[0].views, ahead: [FilmCamera] = []
        for window in [windows[windows.count - 1]] + windows.dropFirst().dropLast() {
            for view in window.views where !seen.contains(where: { isNear($0, view) }) {
                seen.append(view)
                ahead.append(view)
            }
        }
        windows[0].views = windows[0].views.dropLast() + ahead + [reveal]
        windows[0].ahead = ahead.count
    }

    static func isNear(_ one: FilmCamera, _ other: FilmCamera) -> Bool {
        abs(log(one.distance / other.distance)) < log(aheadZoom)
            && GeoMath.distance(one.center, other.center) < min(one.distance, other.distance) * FilmLens.extentPerDistance * aheadAlong
            && (max(one.pitch, other.pitch) < aheadTilt || abs(FilmCamera.turn(from: one.heading, to: other.heading)) < aheadTurn)
    }
}
