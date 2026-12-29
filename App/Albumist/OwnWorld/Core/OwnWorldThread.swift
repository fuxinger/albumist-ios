#if ALBUMIST_OWNER
import Foundation
import AlbumistCore
import AlbumistMap

/// The film's line as the landscape draws it itself (Fuchs 29.12.2026: „War flüssig aber die Linie hat nicht gepasst. Gibt auch auch bereits
/// eine neue“): the red silk thread that flies along the roads from stop to stop. It is in the very picture that shows the ground, so nothing
/// can run after it, and a mountain in front hides it; the film's own light line lay over the page, drawn by another program. The page gets the
/// roads and how far the line has come at every moment, as `FilmFrame` says, before the film starts (`welt.linie`).
struct OwnWorldThread: Encodable, Hashable, Sendable {
    /// The page's file that draws it. A landscape without it keeps the film's light line.
    static let file = "faden.js"
    /// Moments a second, as many as the camera has (`OwnWorldTrack.rate`), and metres from one point of a road to the next (`FilmRoad.spacing`).
    static let rate = 60.0, step = 10.0
    static let mostPoints = 4_096

    /// Per leg its road as latitude and longitude, evenly along the way.
    var wege: [[[Double]]] = []
    /// Per moment, for each leg how far the line has come (0 ... 1) and how strongly it shows.
    var werte: [[Double]] = []
    var takt = OwnWorldThread.rate
    /// The film's time of the first moment.
    var ab: Double
    /// The stops: where the road passes one the thread lays a small loop.
    var halte: [[Double]]

    init(_ flight: TripFlight) {
        func short(_ value: Double, _ places: Double) -> Double { (value * places).rounded() / places }
        func place(_ at: GeoCoordinate) -> [Double] { [short(at.latitude, 1e7), short(at.longitude, 1e7)] }
        ab = flight.start
        halte = flight.stops.map { place($0.coordinate) }
        wege = flight.route.legs.map { leg in
            let count = min(max(Int((leg.way / Self.step).rounded(.up)), 2), Self.mostPoints)
            return (0...count).map { place(leg.point(along: Double($0) / Double(count))) }
        }
        werte = (0...Int(((flight.duration - flight.start) * Self.rate).rounded(.up))).map { index in
            let frame = flight.frame(at: min(flight.start + Double(index) / Self.rate, flight.duration))
            // The route that shows whole under the album as it opens is no flight: the thread would take every place for passed (`FilmMap.addLeg`
            // leaves a fading line out just the same).
            return zip(frame.lineTips, frame.lineOpacities).flatMap { tip, opacity in opacity < 0.999 ? [0, 1] : [short(tip, 1e5), 1] }
        }
    }

    var json: String? { (try? JSONEncoder().encode(self)).flatMap { String(data: $0, encoding: .utf8) } }
}
#endif
