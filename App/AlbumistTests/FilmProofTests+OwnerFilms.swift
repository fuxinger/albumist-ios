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

        let window = try Self.window(for: films)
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
            for line in (film.measured?.lines ?? []) + [film.left?.line ?? "nothing said of what stays"] { Self.mark("OWNERFILM \(film.trip) \(line)") }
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

    /// BEFUNDE Z802: over 19 films on Fuchs' iPhone the graphics memory grew from 19 to 1,603 MB, all of them over Apple's map. The same film again and
    /// again, over Apple's map here and over the invented island below, each in a launch of its own: nothing of any film may stay. The simulator says 0 MB
    /// of graphics memory whatever happens (run 52733704368, 30.12.2026: six films over Apple's map, nothing of them left, 309 MB after each); how much
    /// Apple's map itself keeps only an iPhone tells.
    func testLeftOverApplesMap() async throws {
        try FilmProofGate.require()
        try await left(over: nil)
    }

    func testLeftOverOwnLandscape() async throws {
        try FilmProofGate.require()
        let island = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("../../.github/film-box/insel").standardizedFileURL
        let files = OwnWorldFiles(all: island)
        XCTAssertFalse(files.names.isEmpty, "the invented island is missing")
        // The simulator draws the page without a graphics chip, the first one after a launch longer than the title card stays (`FilmBoxWelt`).
        let longest = FilmPlayer.longestLoad
        FilmPlayer.longestLoad = 60
        defer { FilmPlayer.longestLoad = longest }
        try await left(over: .init(look: .own, number: 0, files: files))
    }

    private func left(over ground: OwnWorld.Asked?) async throws {
        let name = "owner-films-left", defaults = try XCTUnwrap(UserDefaults(suiteName: name)), kind = ground == nil ? "apple" : "own"
        defaults.removePersistentDomain(forName: name)
        TravelBookSeen.forget()
        let trips = (1...6).map { AlbumistID("\(kind)-\($0)") }, films = OwnerFilms(defaults: defaults, build: "proof", isShort: { false })
        let window = try Self.window(for: films)
        defer { window.isHidden = true }
        let photos = [["lissabon-morgen", "lissabon-gasse"], ["montalcino", "pienza"], ["lissabon-abend", "lissabon-tram"], ["san-quirico", "siena"]]
            .map { $0.compactMap { Self.photo(named: $0) } }
        XCTAssertEqual(photos.map(\.count), [2, 2, 2, 2], "The photos next to the film's tests could not be read")

        let before = FilmMemory.reading()
        Self.mark("OWNERLEFT \(kind) before graphics=\(before?.graphics ?? -1) whole=\(before?.whole ?? -1)")
        var isDone = false, told = 0
        films.play(trips, request: { trip in
            var request = FilmRequest.ownSample(.sample, title: "Insel", photos: photos)
            (request.tripID, request.sound, request.ownWorld) = (trip, nil, ground)
            return request
        }, done: { isDone = $0 })
        let begun = Date()
        while films.isOpen || told < films.kept.items.count, Date().timeIntervalSince(begun) < 960 {
            if told < films.kept.items.count {
                let film = films.kept.items[told], faults = film.faults.map { "\($0.rule.rawValue): \($0.words)" }
                Self.mark("OWNERLEFT \(film.trip) end=\(film.end.rawValue) seconds=\(film.seconds) \(film.left?.line ?? "-") faults=\(faults)")
                let had = film.left?.things.map { "\($0.name) \($0.had)" }.joined(separator: ", ") ?? "-"
                Self.mark("OWNERLEFT \(film.trip) had \(had)")
                for line in WorldMapDiagnostics.lines() where line.contains("own world") { Self.mark("OWNERLEFT \(film.trip) \(line)") }
                told += 1
            }
            try await Task.sleep(for: .seconds(1))
        }
        Self.mark("OWNERLEFT \(kind) graphics after a memory warning=\(films.kept.items.last?.left?.warned ?? -1)")
        XCTAssertTrue(isDone && films.kept.items.count == trips.count, "\(films.kept.items.count) of \(trips.count) have played")
        XCTAssertEqual(Set(films.kept.items.map(\.end)), [.whole])
        // Each film had a map, photos and an album, else this says nothing.
        for film in films.kept.items {
            XCTAssertTrue((film.left?.things.count ?? 0) >= 7, "\(film.trip): \(film.left?.things ?? [])")
            XCTAssertEqual(film.left?.stays, [], "\(film.trip)")
        }
    }

    private static func window(for films: OwnerFilms) throws -> UIWindow {
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.windowLevel = .alert + 1
        // A window of its own has no scene phase from SwiftUI.
        window.rootViewController = UIHostingController(rootView: OwnerFilmsStage(films: films).environment(\.scenePhase, .active))
        window.makeKeyAndVisible()
        return window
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
