import SwiftUI
import UIKit
import AlbumistCore
import AlbumistMap

/// The album that opens the film (A185, 23.12.2026) with the sample photos: first single pictures, drawn into memory, then the whole opening as
/// it plays. The film box plays it instead of the film when the run names the probe `book`; `album` plays the film between the album's covers.
/// A picture's number stands in the film clock's strip; the opening's clock follows from 100 on.
@MainActor
enum FilmBoxBook {
    static let opening: [Double] = [0.6, 2.6, 4.8, 6.3, 8, 12.4, 16.2, 18.6, 19.6, 21, 22.5, 24, 24.6, 25.2]

    /// A window over everything, its view, and the screen's points for each of its own.
    static func window() throws -> (window: UIWindow, stage: UIView, scale: Double) {
        guard let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first else { throw FilmBoxMissing(line: #line) }
        let window = UIWindow(windowScene: scene)
        window.windowLevel = .alert + 1
        window.rootViewController = UIViewController()
        window.makeKeyAndVisible()
        guard let stage = window.rootViewController?.view else { throw FilmBoxMissing(line: #line) }
        return (window, stage, Double(scene.screen.scale))
    }

    static func run() async throws {
        let (window, stage, scale) = try Self.window(), strip = FilmClockStrip()
        window.addSubview(strip)

        let request = FilmProofTests.album()
        let stops = FilmProofTests.stops.map(\.coordinate)
        let camera = FilmCamera(center: stops[0], distance: 6_500, pitch: 29.6, heading: 2)
        let film = TravelBookPlayer.Film(stops: stops, line: stops, camera: camera, below: 14, photos: [], title: "Toskana")

        try await single(film, of: request, on: stage, scale: scale, strip: strip)
        try await whole(film, of: request, on: stage, strip: strip)
        window.isHidden = true
    }

    /// Single pictures: its own pictures come within a few seconds, the opening's clock is not needed.
    private static func single(_ film: TravelBookPlayer.Film, of request: TravelBookRequest, on stage: UIView, scale: Double,
                               strip: FilmClockStrip) async throws {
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
        let wide = Int(stage.bounds.width * scale), tall = Int(stage.bounds.height * scale)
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
        still.removeFromSuperview()
        player.close()
        player.canvas.removeFromSuperview()
    }

    /// The whole opening, slower than on an iPhone, so the recording keeps up.
    private static func whole(_ film: TravelBookPlayer.Film, of request: TravelBookRequest, on stage: UIView, strip: FilmClockStrip) async throws {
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
        var pace = TravelBookPace.Counts()
        for _ in 0..<1_200 where !played.isOver {
            if let now = played.renderer?.pace.counts { pace = now }
            try await Task.sleep(for: .milliseconds(100))
        }
        FilmProofTests.mark("FILM_BOOK played over=\(played.isOver) pictures=\(pace.all) slow=\(pace.slow) longest=\(pace.longest) " +
            "mem=\(FilmMemory.megabytes() ?? 0)")
    }
}
