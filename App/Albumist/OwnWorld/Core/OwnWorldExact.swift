#if ALBUMIST_OWNER
import Foundation
import AlbumistCore
import AlbumistMap

/// A photo of the trip the film may end in exactly (A272): the landscape arises into it, and the camera stands where the person stood.
struct OwnWorldExactPhoto: Hashable, Sendable {
    var stop: Int
    /// The photo in the landscape's file.
    var file: String
    var place: GeoCoordinate
    /// Metres of the eye above the ground.
    var above: Double
    var direction: Double
    var camera: LandingCamera
    /// Its width as a share of its height.
    var shape: Double

    /// The stops with one single photo, and that one exactly found. Where there are more, the film lays them over the map as ever.
    static func all(_ landings: LandingResults?, photos: [OwnWorldPhoto], stops: Set<Int>) -> [OwnWorldExactPhoto] {
        guard let landings, landings.problem == nil else { return [] }
        return stops.sorted().compactMap { stop in
            let own = photos.filter { $0.stop == stop }
            guard own.count == 1, let file = own.first?.file, let entry = landings.photos[file], entry.ending == .exact, let spot = entry.spot,
                  let direction = entry.direction, let pitch = entry.pitch, let roll = entry.roll, let focal = entry.focal, focal > 0.1, spot.shape > 0.1,
                  [spot.latitude, spot.longitude, spot.above, direction, pitch, roll, focal, spot.shape].allSatisfy(\.isFinite) else { return nil }
            return OwnWorldExactPhoto(stop: stop, file: file, place: GeoCoordinate(latitude: spot.latitude, longitude: spot.longitude), above: spot.above,
                                      direction: direction, camera: LandingCamera(pitch: pitch, roll: roll, focal: focal), shape: spot.shape)
        }
    }

    /// `height`: the ground there as the page has it, in metres above the sea.
    func pose(on height: Double) -> OwnWorldPose {
        OwnWorldPose(place: place, eye: height + max(above, Self.least), direction: direction, camera: camera, shape: shape)
    }

    /// A person's eye is at least so high above the ground that is drawn.
    static let least = 1.4
}

/// One of them with its way flown (`OwnWorldApproach`).
struct OwnWorldExactLanding: Hashable, Sendable {
    var photo: OwnWorldExactPhoto
    var pose: OwnWorldPose
    var times: OwnWorldApproach.Times

    /// The film's time in which the camera is on this way and not on its own.
    var way: ClosedRange<Double> { times.turns...max(times.settles, times.turns) }

    /// What the page is told, first to look there (`welt.sicht`), then to let the photo arise (`welt.genau`). Lengths in thousandths of its height.
    struct Word: Encodable {
        var halt: Int
        var datei: String
        var t: Double
        var geht: Double
        var ort: [Double]
        var richtung: Double
        var neigung: Double
        var rolle: Double
        var w: Double
        var h: Double
        var f: Double
        var genau: OwnWorldReveal?
    }

    func word(_ reveal: OwnWorldReveal? = nil) -> Word {
        Word(halt: photo.stop, datei: photo.file, t: times.stands, geht: times.goes, ort: [pose.place.latitude, pose.place.longitude, pose.eye],
             richtung: pose.direction, neigung: pose.camera.pitch, rolle: pose.camera.roll, w: pose.shape * 1_000, h: 1_000,
             f: pose.camera.focal * 1_000 * max(pose.shape, 1), genau: reveal)
    }

    static func json(_ words: [Word]) -> String? { (try? JSONEncoder().encode(words)).flatMap { String(data: $0, encoding: .utf8) } }

    /// Says whether what was reckoned before still holds: the same photo seen from the same spot at the same time of the film.
    var key: String {
        let numbers = [pose.place.latitude, pose.place.longitude, pose.eye, pose.direction, pose.camera.pitch, pose.camera.roll, pose.camera.focal, pose.shape,
                       times.stands]
        return "\(OwnWorldReveal.rules) " + numbers.map { String(format: "%.6f", $0) }.joined(separator: " ")
    }

    /// The page's answers to `welt.sicht`, one for every photo; nil where it has none.
    static func sights(_ answer: Any?, count: Int) -> [OwnWorldSight?] {
        guard let all = answer as? [Any], all.count == count else { return Array(repeating: nil, count: count) }
        return all.map { one in
            guard let one = one as? [String: Any], let width = OwnWorldMessage.number(one["b"]), let height = OwnWorldMessage.number(one["h"]),
                  (1...4_096).contains(width), (1...4_096).contains(height), let colours = (one["farben"] as? String).flatMap({ Data(base64Encoded: $0) }),
                  let metres = (one["weit"] as? String).flatMap({ Data(base64Encoded: $0) }) else { return nil }
            return OwnWorldSight(width: Int(width), height: Int(height), colours: colours, metres: metres)
        }
    }

    /// The stops the page says it lets arise exactly.
    static func stops(_ answer: Any?, of asked: [Int]) -> Set<Int> {
        Set(((answer as? [Any]) ?? []).compactMap { OwnWorldMessage.number($0).flatMap(Int.init(exactly:)) }).intersection(asked)
    }
}

/// What the exact endings need of every photo, kept beside the landscape on this iPhone and gone with it.
struct OwnWorldReveals: Sendable {
    let folder: URL

    private struct Kept: Codable {
        var key: String
        var reveal: OwnWorldReveal
    }

    private func place(_ file: String, _ end: String) -> URL {
        folder.appendingPathComponent(file.replacingOccurrences(of: "/", with: "_") + "." + end)
    }

    func keep(_ photo: OwnWorldRevealPhoto, of file: String) { write(photo.data, to: place(file, "foto")) }

    func photo(of file: String) -> OwnWorldRevealPhoto? { (try? Data(contentsOf: place(file, "foto"))).flatMap(OwnWorldRevealPhoto.init) }

    func keep(_ reveal: OwnWorldReveal, of file: String, key: String) {
        if let data = try? JSONEncoder().encode(Kept(key: key, reveal: reveal)) { write(data, to: place(file, "genau")) }
    }

    func reveal(of file: String, key: String) -> OwnWorldReveal? {
        guard let data = try? Data(contentsOf: place(file, "genau")), let kept = try? JSONDecoder().decode(Kept.self, from: data) else { return nil }
        return kept.key == key ? kept.reveal : nil
    }

    private func write(_ data: Data, to file: URL) {
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try? data.write(to: file, options: .atomic)
    }

    func forget() { try? FileManager.default.removeItem(at: folder) }
}

/// How the exact endings went, for the diagnosis report: counts and fixed words, no place.
struct OwnWorldExactMeasurement: Codable, Hashable, Sendable {
    /// Photos found exactly at stops of their own, those whose way could be flown, and those the page lets arise.
    var asked = 0
    var flown = 0
    var arisen = 0
    /// Why the camera does not fly into some.
    var refused: [String: Int] = [:]
    /// How many were reckoned before, milliseconds the page took to look there, and the app to reckon.
    var known = 0
    var sight: Int?
    var reckoned: Int?

    var line: String {
        "own world: \(asked) stops with an exactly found photo, \(flown) flown into, \(arisen) arise in the landscape"
            + refused.sorted { $0.key < $1.key }.map { ", \($0.value) not: \($0.key)" }.joined()
            + "; \(known) known before" + (sight.map { ", the page looked \($0) ms" } ?? "") + (reckoned.map { ", reckoned in \($0) ms" } ?? "")
    }
}
#endif
