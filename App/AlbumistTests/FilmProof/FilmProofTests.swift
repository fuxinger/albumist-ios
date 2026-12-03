import SwiftUI
import UIKit
import XCTest
import AlbumistCore
import AlbumistMap
@testable import Albumist

// Film demo after Fable's original (Fuchs 3.12.2026, 00:16–00:41: "mindestens 6 Stationen mit Anfang und Ende",
// "Er soll's möglichst genau machen"; 00:53: "Nein mach bitte keine Berge"): the app's own film (`TripFlightView`,
// `FilmPlayer`, `FilmMap`) plays a sample trip of six public places in Tuscany, a week like Fable's scripts, with free
// photos next to this file (CC0, `FOTOS.md`), while the workflow records the simulator's screen. A demo only: the
// recording is encrypted and never leaves the thread's branch unencrypted; this file is never merged.
@MainActor
final class FilmProofTests: XCTestCase {
    /// A stand-in home for the old film (Build 58 starts and ends at home 60 to 3,000 km away): a public city south of
    /// the trip, no mountains on the way. Never the owner's home.
    static let demoHome = GeoCoordinate(latitude: 41.9028, longitude: 12.4964)
    static let title = "Toskana"
    static let when = "September 2025"
    static let facts = FilmFacts(days: 9, places: 6, photos: 312)

    /// The six places, in the order of the trip (about 120 km in all, no mountains): Montepulciano, San Quirico d'Orcia
    /// (14 km), Montalcino (10 km), Siena (32 km), San Gimignano (29 km), Florenz (38 km).
    static let stops = [
        TripFlight.Stop(coordinate: GeoCoordinate(latitude: 43.0925, longitude: 11.7808), height: 605),
        TripFlight.Stop(coordinate: GeoCoordinate(latitude: 43.0642, longitude: 11.6108), height: 410),
        TripFlight.Stop(coordinate: GeoCoordinate(latitude: 43.0580, longitude: 11.4890), height: 564),
        TripFlight.Stop(coordinate: GeoCoordinate(latitude: 43.3183, longitude: 11.3314), height: 322),
        TripFlight.Stop(coordinate: GeoCoordinate(latitude: 43.4677, longitude: 11.0432), height: 324),
        TripFlight.Stop(coordinate: GeoCoordinate(latitude: 43.7687, longitude: 11.2531), height: 50),
    ]
    static let photoNames = ["montepulciano", "san-quirico", "montalcino", "siena", "san-gimignano", "florenz"]
    static let captions = [
        FilmPlayer.Caption(place: "Montepulciano", detail: "Tag 1 · 12. September"),
        FilmPlayer.Caption(place: "San Quirico d'Orcia", detail: "Tag 2 · 13. September"),
        FilmPlayer.Caption(place: "Montalcino", detail: "Tag 3 · 14. September"),
        FilmPlayer.Caption(place: "Siena", detail: "Tag 5 · 16. September"),
        FilmPlayer.Caption(place: "San Gimignano", detail: "Tag 6 · 17. September"),
        FilmPlayer.Caption(place: "Florenz", detail: "Tag 8 · 19. September"),
    ]

    /// Build 58 as Fuchs saw it (main 0007a20 with the camera fix #92): the comparison "alt gegen neu" of Fable's
    /// point 3.
    func testOldFilm() async throws {
        let photos = Self.photoNames.map { Self.photo(named: $0) }
        XCTAssertEqual(photos.compactMap { $0 }.count, 6, "The photos next to this file could not be read")
        let request = FilmRequest(title: Self.title, when: Self.when, facts: Self.facts, stops: Self.stops, home: Self.demoHome,
                                  captions: Self.captions, given: photos)
        try await play(request, label: "alt")
    }

    /// Fable's idea 2 „Reiseflug: Strecke machen, dann näher“ (Fuchs 3.12.2026: one idea finished at a time): the same
    /// trip, starting at the first stop without the way home (decided 2.12. 22:36), low over each leg, landing at 2 km.
    func testCruise() async throws {
        let photos = Self.photoNames.map { Self.photo(named: $0) }
        XCTAssertEqual(photos.compactMap { $0 }.count, 6, "The photos next to this file could not be read")
        let request = FilmRequest(title: Self.title, when: Self.when, facts: Self.facts, stops: Self.stops, home: nil,
                                  captions: Self.captions, given: photos)
        try await play(request, label: "reiseflug")
    }

    /// Plays `request` in a window over everything, between two slates, until its closing titles stood 4 s.
    private func play(_ request: FilmRequest, label: String) async throws {
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.windowLevel = .alert + 1
        window.rootViewController = UIHostingController(rootView: AnyView(FilmProofSlate(label: "start \(label)")))
        window.makeKeyAndVisible()
        Self.mark("slate start \(label)")
        try await Task.sleep(for: .seconds(1.5))
        var closed = false
        var finished: Date?
        let film = TripFlightView(request: request, onClose: { closed = true }, onAgain: {}, log: { line in
            Self.mark(line)
            if line.hasPrefix("FILM_REPORT"), finished == nil { finished = Date() }
        })
        // The film pauses while its scene is not active; a window of its own has no scene phase from SwiftUI.
        window.rootViewController = UIHostingController(rootView: AnyView(film.environment(\.scenePhase, .active)))
        Self.mark("film start \(label) language=\(Locale.current.identifier)")
        let started = Date()
        while Date().timeIntervalSince(started) < 240, !closed, finished.map({ Date().timeIntervalSince($0) < 4 }) ?? true {
            try await Task.sleep(for: .seconds(1))
            Self.mark("state app=\(UIApplication.shared.applicationState.rawValue) seconds=\(Int(Date().timeIntervalSince(started)))")
        }
        Self.mark("film end \(label)")
        window.rootViewController = UIHostingController(rootView: AnyView(FilmProofSlate(label: "end \(label)")))
        try await Task.sleep(for: .seconds(1.5))
        Self.mark("slate end \(label)")
        window.isHidden = true
    }

    nonisolated static func mark(_ what: String) {
        let milliseconds = Int((Date().timeIntervalSince1970 * 1000).rounded())
        print("STATION_PROOF \(what) unix_ms=\(milliseconds)")
    }

    static func photo(named name: String) -> UIImage? {
        let here = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        if let image = UIImage(contentsOfFile: here.appendingPathComponent("\(name).jpg").path) { return image }
        let bundled = Bundle(for: FilmProofTests.self).url(forResource: name, withExtension: "jpg")
        return bundled.flatMap { UIImage(contentsOfFile: $0.path) }
    }
}

/// Black with a small ticking counter: the cut of the recording, and the simulator keeps drawing.
struct FilmProofSlate: View {
    let label: String

    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.1)) { context in
            Text("\(label)  \(String(format: "%.1f", context.date.timeIntervalSince1970.truncatingRemainder(dividingBy: 100)))")
                .font(.system(size: 15, weight: .medium).monospacedDigit())
                .foregroundStyle(.white)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.black)
        .ignoresSafeArea()
    }
}
