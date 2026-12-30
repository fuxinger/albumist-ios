import Foundation
import AlbumistCore
import AlbumistMap

/// The landing in a photo as the app finds it out by itself (A272): an invented land and drawn photos of it (`landen/land.py`) come as one file, as
/// Fuchs loads a landscape in the settings, with the network that says what is where in a photo (`landen/network.py`). Three photos show the
/// land from a known place: the app has to find where the camera looked. One says another place, one has a compass that is far off: they must
/// never count as sure. Linux checks the rules the same way; only here the network runs in Core ML and the photos are read by Apple's ImageIO.
@MainActor
enum FilmBoxLanden {
    private struct Truth: Decodable {
        var direction: Double
        var pitch: Double
        var roll: Double
        var eye: Double
    }

    private static let sure = ["mountains.jpg", "leaning.jpg", "upright.jpg"]

    static func run() async throws {
        let folder = URL(filePath: try XCTUnwrap(ProcessInfo.processInfo.environment["FILM_BOX_LANDEN"], "FILM_BOX_LANDEN names no folder"))
        let truth = try JSONDecoder().decode([String: Truth].self, from: Data(contentsOf: folder.appending(path: "truth.json")))
        let shelf = OwnWorldShelf(folder: FileManager.default.temporaryDirectory.appending(path: "landen"))
        shelf.remove()
        let package = try shelf.load(folder.appending(path: "welt.zip"))
        let finder = OwnWorldLandings(files: shelf.files(of: package), ready: shelf.network, reveals: shelf.reveals)
        expect(finder.isOffered, "the landscape brings its network")
        let results = await finder.results(package)
        for line in results.lines { print("FILM_LANDEN \(line)") }
        expect(results.problem == nil, "it can be found out")
        expect(results.photos.count == package.photos.count, "every photo has an answer")
        for (name, entry) in results.photos.sorted(by: { $0.key < $1.key }) {
            let right = truth[name]
            print("FILM_LANDEN photo \(name) \(entry.ending) (\(entry.reason.rawValue)) value=\(said(entry.value)) direction=\(said(entry.direction)) "
                + "right=\(said(right?.direction)) pitch=\(said(entry.pitch)) right=\(said(right?.pitch)) roll=\(said(entry.roll)) right=\(said(right?.roll)) "
                + "eye=\(said(entry.eye)) right=\(said(right?.eye)) network=\(entry.network ?? -1) all=\(entry.all)")
            guard sure.contains(name) else {
                expect(entry.ending == .soft, "\(name) is never sure")
                continue
            }
            expect(entry.ending == .exact, "\(name) is sure")
            expect(shelf.reveals.photo(of: name)?.colours.width == OwnWorldReveal.width && entry.spot != nil, "\(name): what its exact ending needs is kept")
            guard let right, let direction = entry.direction, let pitch = entry.pitch, let roll = entry.roll else { continue }
            expect(abs((direction - right.direction).remainder(dividingBy: 360)) < 1, "\(name): the direction")
            expect(abs(pitch - right.pitch) < 1, "\(name): the tilt")
            expect(abs(roll - right.roll) < 1, "\(name): the lean")
        }
        // Kept, it is known without asking again; the network, once made ready, opens faster.
        shelf.keep(results)
        expect(shelf.landings() == results, "what was found out is kept")
        let again = await finder.results(package)
        print("FILM_LANDEN again: network ready after \(again.opened ?? -1) ms")
        expect(again.photos.mapValues(\.ending) == results.photos.mapValues(\.ending), "the same answers again")
        shelf.remove()
    }

    private static func said(_ value: Double?) -> String { value.map { String(format: "%.2f", $0) } ?? "-" }

    private static func expect(_ isRight: Bool, _ what: String) {
        if !isRight { FilmBoxChecks.failures.append("landen: not so: \(what)") }
    }
}
