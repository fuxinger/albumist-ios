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
    static let stops = [
        TripFlight.Stop(coordinate: GeoCoordinate(latitude: 46.6008, longitude: 11.7235), height: 2_518),
        TripFlight.Stop(coordinate: GeoCoordinate(latitude: 46.6930, longitude: 12.0856), height: 1_494),
        TripFlight.Stop(coordinate: GeoCoordinate(latitude: 46.6187, longitude: 12.3046), height: 2_400),
    ]
    static let captions = [
        FilmPlayer.Caption(place: "Seceda", detail: "Tag 2 · 13. Juli"),
        FilmPlayer.Caption(place: "Pragser Wildsee", detail: "Tag 4 · 15. Juli"),
        FilmPlayer.Caption(place: "Drei Zinnen", detail: "Tag 6 · 17. Juli"),
    ]

    func testFilmInTheApp() async throws {
        let photos = ["seceda-2518", "pragser-wildsee", "drei-zinnen"].map { Self.photo(named: $0) }
        XCTAssertEqual(photos.compactMap { $0 }.count, 3, "The photos next to this file could not be read")
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.windowLevel = .alert + 1
        window.rootViewController = UIHostingController(rootView: AnyView(FilmProofSlate(label: "start")))
        window.makeKeyAndVisible()
        Self.mark("slate start")
        try await Task.sleep(for: .seconds(1.5))
        var closed = false
        var finished: Date?
        // Fourth recording (2.12.2026): as the third (title card, start over home, hidden map, closing titles), now with
        // the numbers counting once the screen runs, the title card at most 10 s, a second visit for views left
        // undrawn and the closing buttons in warm white; in German, as Fuchs sees it.
        let facts = FilmFacts(days: 6, places: 3, photos: 184, highest: 2_518)
        let request = FilmRequest(title: "Dolomiten", when: "Juli 2025", facts: facts, stops: Self.stops, home: Self.home,
                                  captions: Self.captions, given: photos)
        let film = TripFlightView(request: request, onClose: { closed = true }, onAgain: {}, log: { line in
            Self.mark(line)
            if line.hasPrefix("FILM_REPORT"), finished == nil { finished = Date() }
        })
        window.rootViewController = UIHostingController(rootView: AnyView(film))
        Self.mark("film start language=\(Locale.current.identifier) preferred=\(Locale.preferredLanguages.first ?? "-")")
        let started = Date()
        // About 75 s with the waits; the closing titles stay 4 s after the film's end, then the slate.
        while Date().timeIntervalSince(started) < 150, !closed, finished.map({ Date().timeIntervalSince($0) < 4 }) ?? true {
            try await Task.sleep(for: .seconds(1))
            Self.mark("state app=\(UIApplication.shared.applicationState.rawValue) seconds=\(Int(Date().timeIntervalSince(started)))")
        }
        Self.mark("film end")
        window.rootViewController = UIHostingController(rootView: AnyView(FilmProofSlate(label: "end")))
        try await Task.sleep(for: .seconds(1.5))
        Self.mark("slate end")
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
