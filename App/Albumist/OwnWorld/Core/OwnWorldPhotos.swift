#if ALBUMIST_OWNER
import Foundation
import AlbumistCore
import AlbumistMap

/// The photos the film ends in, as the landscape gets them before the film starts (`welt.fotos`, A272, Fuchs 30.12.2026: „Ja, so einbauen“).
/// The page marks the place with a point of light and goes out of focus; the photo grows out of it as a card that the app lays over the page
/// (`FilmSoftLanding`). The page never sees the photo itself.
struct OwnWorldPhotos: Hashable, Sendable {
    /// The page's file that does it. Over a landscape without it the film shows its photos as over Apple's map.
    static let file = "foto.js"

    struct Landing: Encodable, Hashable, Sendable {
        var halt: Int
        /// How the film ends there; so far always softly.
        var art = "weich"
        /// Latitude, longitude, metres above the sea as the page gave them itself (`welt.orte`).
        var ort: [Double]
        /// The film's time as the camera rests and the landscape begins to go out of focus, and as the photo is back in its place.
        var da: Double
        var weg: Double
    }

    let landings: [Landing]

    /// The stops with a photo where the film lands; `counts`: the photos of each stop.
    static func stops(_ flight: TripFlight, counts: [Int]) -> Set<Int> {
        Set(counts.indices.filter { counts[$0] > 0 && flight.fans($0, photos: counts[$0], softly: true) })
    }

    init(_ flight: TripFlight, stops: Set<Int>, ground: FilmWorldGround) {
        func short(_ value: Double, _ places: Double) -> Double { (value * places).rounded() / places }
        landings = stops.sorted().compactMap { stop in
            guard flight.visits.indices.contains(stop), let height = ground.height(landing: stop) else { return nil }
            let place = flight.landing(at: stop), visit = flight.visits[stop]
            return Landing(halt: stop, ort: [short(place.latitude, 1e7), short(place.longitude, 1e7), short(height, 1e2)],
                           da: short(visit.open - FilmSoftLanding.after, 1e3), weg: short(visit.closed, 1e3))
        }
    }

    /// Nil without any.
    var json: String? { landings.isEmpty ? nil : (try? JSONEncoder().encode(landings)).flatMap { String(data: $0, encoding: .utf8) } }

    /// For the report: the page's places beside the app's own, which the photos really grow out of.
    func measured(_ answer: OwnWorldPhotosAnswer, track: OwnWorldTrack, flight: TripFlight, ground: FilmWorldGround) -> OwnWorldMeasurement.Photos {
        let apart = landings.compactMap { landing -> Double? in
            guard let spot = answer.spots[landing.halt], spot.isSeen else { return nil }
            let view = track.view(at: landing.da), lens = view.field.map(flight.lens.seeing) ?? flight.lens.apple
            let hold = FilmGroundHold(camera: view.camera, lens: lens, share: 1, ground: ground)
            guard let own = hold.onGround(flight.landing(at: landing.halt), height: ground.height(landing: landing.halt)) else { return nil }
            return hypot(own.x - spot.x * flight.lens.width, own.y - spot.y * flight.lens.height)
        }
        return .init(asked: landings.count, taken: answer.taken, hidden: answer.shown.values.count { !$0 }, apart: apart.max())
    }
}

/// What the page says to `OwnWorldPhotos`.
struct OwnWorldPhotosAnswer: Hashable, Sendable {
    /// Where it shows a photo's place at `Landing.da`, in shares of the screen's width and height, and whether a mountain or the screen's edge
    /// hides it.
    struct Spot: Hashable, Sendable {
        var x: Double, y: Double, isSeen: Bool
    }

    var taken = 0
    var spots: [Int: Spot] = [:]
    /// Per stop whether its place is to be seen: yes where the page does not say.
    var shown: [Int: Bool] = [:]

    init(_ answer: Any?, of photos: OwnWorldPhotos) {
        shown = Dictionary(uniqueKeysWithValues: photos.landings.map { ($0.halt, true) })
        guard let row = answer as? [Any], row.count == 2 else { return }
        taken = OwnWorldMessage.number(row[0]).map { Int(min(max($0, 0), Double(photos.landings.count))) } ?? 0
        guard let places = row[1] as? [Any], places.count == photos.landings.count else { return }
        for (landing, place) in zip(photos.landings, places) {
            guard let place = place as? [Any], place.count == 3, let x = OwnWorldMessage.number(place[0]), let y = OwnWorldMessage.number(place[1]),
                  let isSeen = OwnWorldMessage.number(place[2]) else { continue }
            spots[landing.halt] = Spot(x: x, y: y, isSeen: isSeen != 0)
            shown[landing.halt] = isSeen != 0
        }
    }
}
#endif
