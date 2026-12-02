import SwiftUI
import UIKit
import XCTest
import AlbumistCore
import AlbumistMap
@testable import Albumist

// Mac proof of the Karte strand (2.12.2026, Fuchs: „Am besten dann gleich in die App“, „Früher geht nicht?“): the
// app's own film (`TripFlightView`, `FilmPlayer`, `FilmMap`) plays a sample trip of three stops in the Dolomites
// from a demo home (Bad Tölz, at the foot of the Alps; the third recording started in flat Munich, which from the
// height home allows, about 15 km across, cannot look 3D), with three free photos next to this file, while the
// workflow records the simulator's
// screen. It checks what only a Mac shows: Apple's 3D map draws the line up to the film's share (strokeEnd), the
// photo starts where the map draws its stop, Apple's camera does what the plan says, the map reports when it has
// drawn, and nothing covers Apple's logo. A proof only, on a proof branch: never merged.
// Photos: „Seceda 2.518 (Unsplash)“, Wikimedia Commons, CC0; the other two as on the branch
// claude/mac-proof-karte-station (free licences, logged there).
@MainActor
final class FilmProofTests: XCTestCase {
    static let home = GeoCoordinate(latitude: 47.7606, longitude: 11.5577)
    // Wow draft 3 (Fuchs 2.12.2026, 19:56: „irgendwie fehlt das wow“): three photos a stop, and the direction each
    // stop's first photo looks in, as set in the sample trip of the drafts (wow-konzepte-3, reise.json; not read from
    // the photos).
    static let stops = [
        TripFlight.Stop(coordinate: GeoCoordinate(latitude: 46.6008, longitude: 11.7235), height: 2_518, heading: 70, photos: 3),
        TripFlight.Stop(coordinate: GeoCoordinate(latitude: 46.6930, longitude: 12.0856), height: 1_494, heading: 190, photos: 3),
        TripFlight.Stop(coordinate: GeoCoordinate(latitude: 46.6187, longitude: 12.3046), height: 2_400, heading: 200, photos: 3),
    ]
    /// Each stop's further photos (Wikimedia Commons, CC0, licences in the drafts' licenses.json): Seceda (09 „Cottage
    /// in the Mountains“, 11 „Seceda mountains at dusk“), Pragser Wildsee (15 „Lago di Braies“, 19 „Lago di Braies,
    /// Italy“), Drei Zinnen (08 „Wanderweg Drei Zinnen“, 03 „Croda dei Toni“).
    static let shots = [["dolomiten-09", "dolomiten-11"], ["dolomiten-15", "dolomiten-19"], ["dolomiten-08", "dolomiten-03"]]
    static let captions = [
        FilmPlayer.Caption(place: "Seceda", detail: "Tag 2 · 13. Juli"),
        FilmPlayer.Caption(place: "Pragser Wildsee", detail: "Tag 4 · 15. Juli"),
        FilmPlayer.Caption(place: "Drei Zinnen", detail: "Tag 6 · 17. Juli"),
    ]

    func testFilmInTheApp() async throws {
        let photos = ["seceda-2518", "pragser-wildsee", "drei-zinnen"].map { Self.photo(named: $0) }
        XCTAssertEqual(photos.compactMap { $0 }.count, 3, "The photos next to this file could not be read")
        // Fifth recording (2.12.2026): as the fourth, now with the camera fine-tuned onto each stop under the cover
        // (`FilmAim`) and the fixes of the second check, round 1; in German, as Fuchs sees it.
        let facts = FilmFacts(days: 6, places: 3, photos: 184, highest: 2_518)
        var request = FilmRequest(title: "Dolomiten", when: "Juli 2025", facts: facts, stops: Self.stops, home: Self.home,
                                  captions: Self.captions, given: photos)
        request.givenShots = Self.shots.map { $0.compactMap { Self.photo(named: $0) } }
        XCTAssertEqual(request.givenShots?.flatMap { $0 }.count, 6, "The further photos next to this file could not be read")
        // The trip's best photo opens the film (here the Drei Zinnen's, „Tre Cime di Lavaredo“, CC0).
        request.hero = photos[2]
        try await play(request, label: "dolomites")
    }

    /// Second check, round 1 (2.12.2026, S1): a trip across half the globe (public cities, the photos of the Dolomites
    /// as stand-ins) ends on the globe with both ends in the picture, not on the far side of the Earth.
    func testFarTripFilm() async throws {
        let photos = ["seceda-2518", "drei-zinnen"].map { Self.photo(named: $0) }
        let stops = [TripFlight.Stop(coordinate: GeoCoordinate(latitude: 48.137, longitude: 11.575)),
                     TripFlight.Stop(coordinate: GeoCoordinate(latitude: -33.8688, longitude: 151.2093))]
        let captions = [FilmPlayer.Caption(place: "München", detail: "Tag 1 · 3. März"),
                        FilmPlayer.Caption(place: "Sydney", detail: "Tag 3 · 5. März")]
        let request = FilmRequest(title: "München und Sydney", when: "März 2025", facts: FilmFacts(days: 9, places: 2, photos: 212),
                                  stops: stops, home: nil, captions: captions, given: photos)
        try await play(request, label: "far")
    }

    /// Mac proof of 2.12.2026 (runs 46886846399, 46894411639): far out Apple's map shows the Earth flat and goes no
    /// farther than 38,953 km. An everyday trip from west to east (public cities) rises past both on an upright phone:
    /// the film's tilt fades out on the way up, and its camera stays within Apple's reach.
    func testWideTripFilm() async throws {
        let photos = ["pragser-wildsee", "drei-zinnen"].map { Self.photo(named: $0) }
        let stops = [TripFlight.Stop(coordinate: GeoCoordinate(latitude: 40.7128, longitude: -74.0060)),
                     TripFlight.Stop(coordinate: GeoCoordinate(latitude: 34.0522, longitude: -118.2437))]
        let captions = [FilmPlayer.Caption(place: "New York", detail: "Tag 1 · 8. Mai"),
                        FilmPlayer.Caption(place: "Los Angeles", detail: "Tag 5 · 12. Mai")]
        let request = FilmRequest(title: "New York und Los Angeles", when: "Mai 2025", facts: FilmFacts(days: 7, places: 2, photos: 163),
                                  stops: stops, home: nil, captions: captions, given: photos)
        try await play(request, label: "wide")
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
        // The film pauses while its scene is not active (second check, round 1); a window of its own has no scene phase
        // from SwiftUI, so both films of the fifth recording, third try, stood paused under the title (run 46886846399).
        window.rootViewController = UIHostingController(rootView: AnyView(film.environment(\.scenePhase, .active)))
        Self.mark("film start \(label) language=\(Locale.current.identifier) preferred=\(Locale.preferredLanguages.first ?? "-")")
        let started = Date()
        // About 75 s with the waits; the closing titles stay 4 s after the film's end, then the slate.
        while Date().timeIntervalSince(started) < 150, !closed, finished.map({ Date().timeIntervalSince($0) < 4 }) ?? true {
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

    private static func photo(named name: String) -> UIImage? {
        let here = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        if let image = UIImage(contentsOfFile: here.appendingPathComponent("\(name).jpg").path) { return image }
        let bundled = Bundle(for: FilmProofTests.self).url(forResource: name, withExtension: "jpg")
        return bundled.flatMap { UIImage(contentsOfFile: $0.path) }
    }
}

/// Black with a small ticking counter: the cut of the recording, and the simulator keeps drawing.
private struct FilmProofSlate: View {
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
