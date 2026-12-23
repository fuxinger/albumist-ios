import SwiftUI
import UIKit
import AlbumistCore
import AlbumistMap

/// The album that opens and ends the film (A185, 23.12.2026) with the sample photos: first single pictures of the opening and the ending, drawn
/// into memory, then the whole opening as it plays. The film box plays it instead of the film when the run names the probe `book`.
/// A picture's number stands in the film clock's strip; the opening's clock follows from 100 on.
@MainActor
enum FilmBoxBook {
    static let opening: [Double] = [0.6, 2.6, 4.8, 6.3, 8, 12.4, 16.2, 18.6, 19.6, 21, 22.5, 24, 24.6, 25.2]
    static let ending: [Double] = [0, 1.2, 2.2, 3.4, 4.9, 5.6, 6.8, 7.9, 8.6, 9.5, 10.4, 11.9, 13.1, 15, 18]

    private static func id(_ name: String) -> AssetID { AssetID(name) }

    private static func trip(_ title: String, _ year: Int, _ month: Int, _ names: [String], moves: Set<String> = [],
                             photos: [AssetID: UIImage]) -> TravelBookTrip {
        let start = Calendar.current.date(from: DateComponents(year: year, month: month, day: 3)) ?? .now
        let looks = names.enumerated().map { index, name in
            let size = photos[id(name)]?.size ?? CGSize(width: 3, height: 2)
            return (id(name), PhotoPair.Look(taken: start.addingTimeInterval(Double(index) * 9_000), keywords: [], aspect: Double(size.width / size.height),
                                             beauty: 0.5, moves: moves.contains(name)))
        }
        return TravelBookTrip(id: AlbumistID(title), title: title, start: start, end: start.addingTimeInterval(800_000), photos: names.map(id),
                              looks: Dictionary(uniqueKeysWithValues: looks))
    }

    static func run() async throws {
        guard let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first else { throw FilmBoxMissing(line: #line) }
        let window = UIWindow(windowScene: scene)
        window.windowLevel = .alert + 1
        window.rootViewController = UIViewController()
        window.makeKeyAndVisible()
        guard let stage = window.rootViewController?.view else { throw FilmBoxMissing(line: #line) }
        let strip = FilmClockStrip()
        window.addSubview(strip)

        let lisbon = ["lissabon-tram", "lissabon-gasse", "lissabon-bica", "lissabon-balkon", "lissabon-abend"], paris = ["paris"], copenhagen = ["kopenhagen"]
        let tuscany = ["montalcino", "montalcino-strasse", "florenz-ponte-vecchio", "siena-dom", "montepulciano", "san-quirico", "san-gimignano", "florenz"]
        var photos: [AssetID: UIImage] = [:]
        for name in lisbon + paris + copenhagen + tuscany { photos[id(name)] = FilmProofTests.photo(named: name) }
        let request = TravelBookRequest(trip: trip("Toskana", 2025, 9, tuscany, photos: photos),
                                        others: [trip("Lissabon", 2023, 5, lisbon, photos: photos), trip("Paris", 2023, 10, paris, photos: photos),
                                                 trip("Kopenhagen", 2024, 6, copenhagen, photos: photos)], when: "September 2025 · 9 Tage", given: photos)
        let stops = FilmProofTests.stops.map(\.coordinate)
        let camera = FilmCamera(center: stops[0], distance: 6_500, pitch: 29.6, heading: 2)
        let film = TravelBookPlayer.Film(stops: stops, line: stops, camera: camera, below: 14, photos: ["montepulciano", "san-quirico", "montalcino", "siena-dom", "san-gimignano", "florenz"].map(id),
                                         title: "Toskana")

        // Its own pictures come within a few seconds; the opening's clock is not needed for single ones.
        let player = TravelBookPlayer(request, version: .long)
        player.log = { FilmProofTests.mark($0) }
        player.canvas.frame = stage.bounds
        stage.addSubview(player.canvas)
        player.film(film)
        player.pause()
        player.start()
        for _ in 0..<600 where !player.isLoadedForTesting && player.problem == nil { try await Task.sleep(for: .milliseconds(100)) }
        if let problem = player.problem { return FilmBoxChecks.failures.append("album: \(problem)") }
        FilmProofTests.mark("FILM_BOOK loaded=\(player.isLoadedForTesting)")
        let still = UIImageView(frame: stage.bounds)
        stage.addSubview(still)
        let wide = Int(stage.bounds.width * scene.screen.scale), tall = Int(stage.bounds.height * scene.screen.scale)
        var number = 0
        func show(_ name: String, _ time: Double, _ draw: () -> CGImage?) async throws {
            let began = CACurrentMediaTime(), image = draw()
            strip.show(Double(number))
            still.image = image.map { UIImage(cgImage: $0) }
            FilmProofTests.mark(String(format: "FILM_BOOK %@ picture=%ld time=%.1f made=%d ms=%.0f mem=%ld", name, number, time, image == nil ? 0 : 1,
                                       (CACurrentMediaTime() - began) * 1_000, FilmMemory.megabytes() ?? 0))
            number += 1
            try await Task.sleep(for: .seconds(0.6))
        }
        for time in opening { try await show("opening", time) { player.pictureForTesting(at: time, width: wide, height: tall) } }
        if let renderer = player.renderer, let country = player.countryForTesting {
            let printer = TravelBookPrinter(press: renderer.machine.press), all = (lisbon + tuscany + paris + copenhagen).compactMap { photos[id($0)] }
            renderer.pictures[.cards] = await printer.sheet((0..<64).map { all[$0 % all.count] }, aspects: Array(repeating: 1, count: 64), columns: 8, rows: 8,
                                                            side: 256)?.texture
            for (index, name) in ["lissabon-tram", "paris", "lissabon-balkon", "kopenhagen", "montalcino"].enumerated() {
                if let photo = photos[id(name)] { renderer.pictures[.big(index)] = await printer.photo(photo, width: 900, height: 600) }
            }
            for (index, name) in ["montepulciano", "san-quirico", "montalcino", "siena-dom", "florenz-ponte-vecchio"].enumerated() {
                if let photo = photos[id(name)] { renderer.pictures[.returned(index)] = await printer.photo(photo, width: 198, height: 254) }
            }
            if let photo = photos[id("florenz")] { renderer.pictures[.evening] = await printer.photo(photo, width: 2_100, height: 1_400) }
            var start = TravelBookOpening.Landing(x: -20, z: 166, distance: 2_364, tilt: 0, turn: -1.4, below: 0)
            if let sheet = TravelBookSheet(places: stops) { (start.x, start.z) = (0, sheet.point(stops[0]).z - 60) }
            let size = stage.bounds.size, row = size.width - 36, each = (row - 40) / 5
            var farewell = TravelBookFarewell(start: start, width: size.width, height: size.height, titlesTop: size.height - 273, small: 64,
                                              big: Array(repeating: 1.5, count: 5), evening: 1.5, landings: (0..<5).map {
                                                  .init(x: 18 + each / 2 + Double($0) * (each + 10), y: size.height - 475, width: each, height: each * 1.28)
                                              }, seed: 5)
            farewell.country = country
            for time in ending { try await show("ending", time) { renderer.pictureForTesting(farewell.frame(at: time), width: wide, height: tall) } }
        }
        still.removeFromSuperview()
        player.end()
        player.canvas.removeFromSuperview()

        // The whole opening, slower than on an iPhone, so the recording keeps up.
        FilmPlayer.proofSpeed = 0.5
        defer { FilmPlayer.proofSpeed = 1 }
        let played = TravelBookPlayer(request, version: .long)
        played.log = { FilmProofTests.mark($0) }
        played.onFrame = { strip.show(100 + $0) }
        played.canvas.frame = stage.bounds
        stage.addSubview(played.canvas)
        played.filmIsReady = true
        played.film(film)
        played.start()
        var pace = (all: 0, slow: 0, longest: 0)
        for _ in 0..<1_200 where !played.isOver {
            if let now = played.renderer?.pace.counts { pace = now }
            try await Task.sleep(for: .milliseconds(100))
        }
        FilmProofTests.mark("FILM_BOOK played over=\(played.isOver) pictures=\(pace.all) slow=\(pace.slow) longest=\(pace.longest) " +
            "mem=\(FilmMemory.megabytes() ?? 0)")
        window.isHidden = true
    }
}
