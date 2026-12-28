#if ALBUMIST_OWNER
import SwiftUI
import UIKit
import XCTest
import AlbumistCore
import AlbumistMap
@testable import Albumist

/// The films' part of the big self-test (A228), as it plays them: two films one after the other by themselves, the second with a photo that
/// is not there. Only in the Mac proof, as every film (`FilmProofGate`). It says how long each took and what the self-test found.
extension FilmProofTests {
    func testOwnerFilms() async throws {
        try FilmProofGate.require()
        let defaults = try XCTUnwrap(UserDefaults(suiteName: "owner-films-proof"))
        defaults.removePersistentDomain(forName: "owner-films-proof")
        TravelBookSeen.forget()
        let trips = [AlbumistID("whole"), AlbumistID("lacking")], films = OwnerFilms(defaults: defaults, build: "proof")
        WorldMapDiagnostics.keptFilm = Data("watched".utf8)

        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.windowLevel = .alert + 1
        // A window of its own has no scene phase from SwiftUI.
        window.rootViewController = UIHostingController(rootView: OwnerFilmsStage(films: films).environment(\.scenePhase, .active))
        window.makeKeyAndVisible()
        defer { window.isHidden = true }

        var isDone = false
        films.play(trips, request: { trip in Self.shortFilm(trip, lacking: trip == trips[1]) }, done: { isDone = $0 })
        let begun = Date()
        while films.isOpen, Date().timeIntervalSince(begun) < 900 {
            try await Task.sleep(for: .seconds(2))
            Self.mark("owner films \(films.place.number) of \(films.place.count) seconds=\(Int(Date().timeIntervalSince(begun)))")
        }
        for film in films.kept.items {
            let faults = film.faults.map { "\($0.rule.rawValue): \($0.words)" }
            Self.mark("OWNERFILM \(film.trip) end=\(film.end.rawValue) seconds=\(film.seconds) faults=\(faults)")
            for line in film.measured?.lines ?? [] { Self.mark("OWNERFILM \(film.trip) \(line)") }
        }
        XCTAssertTrue(isDone && films.kept.left(of: trips.map(\.rawValue)).isEmpty, "both have played")
        XCTAssertEqual(films.kept.items.map(\.end), [.whole, .whole])
        XCTAssertTrue(films.kept.items.first?.faults.contains { $0.rule == .photos } == false, "every photo was there")
        XCTAssertTrue(films.kept.items.last?.faults.contains { $0.rule == .photos } == true, "the photo that was not there")
        // Nobody watched them.
        XCTAssertFalse(trips.contains { TravelBookSeen.contains($0) })
        XCTAssertEqual(WorldMapDiagnostics.keptFilm, Data("watched".utf8))
        WorldMapDiagnostics.keptFilm = nil
    }

    /// The weekend of `testKurzeReise`, short; `lacking`: Photos never gives its third stop's photo.
    private static func shortFilm(_ trip: AlbumistID, lacking: Bool) -> FilmRequest {
        let photos = shortPhotos.enumerated().map { lacking && $0.offset == 2 ? nil : photo(named: $0.element) }
        let captions = ["Florenz", "Piazzale Michelangelo", "Fiesole", "Settignano"].map { FilmPlayer.Caption(place: $0, detail: "") }
        var request = FilmRequest(title: "Florenz", when: when, facts: FilmFacts(days: 3, places: 4, photos: 96, busiestDay: 41, kilometers: 11),
                                  stops: shortStops, home: nil, captions: captions, given: photos, days: [1, 1, 2, 3])
        request.edition = .journey
        request.homes = []
        request.tripID = trip
        return request
    }
}
#endif
