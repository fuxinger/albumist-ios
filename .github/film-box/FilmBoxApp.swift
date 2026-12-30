import SwiftUI

/// The film box (A164, 22.12.2026): a small app that holds only the trip film and plays one probe once after its launch,
/// so a recording needs neither the whole app nor XCTest. Never shipped: its project is made on the Mac for a recording
/// (`film_box.py`, mac-proof.yml, mode filmbox) and stands beside the app's.
@main
struct FilmBoxApp: App {
    var body: some Scene {
        WindowGroup {
            Color.black
                .ignoresSafeArea()
                .task { await FilmBox.play() }
        }
    }
}

@MainActor
enum FilmBox {
    private static var started = false
    /// What the run names as its test (mac-proof.yml, `only_testing`); `look` plays `FilmBoxLook`, `roads` `FilmBoxRoads`,
    /// `book` `FilmBoxBook`, `album` the film between the album's covers, `album-short` its beginning from the second time on, `long`
    /// and `short` the same for a long and a short trip with the ground as the iPhone takes it,
    /// `landen` what the app finds out about photos of an invented land (`FilmBoxLanden`),
    /// `stage` the way from the start page's photo into the album (`FilmBoxStage`), `welt` the film on a ground of its own (`FilmBoxWelt`),
    /// anything else the film alone.
    private static var probe: String { ProcessInfo.processInfo.environment["FILM_BOX_PROBE"] ?? "" }

    static func play() async {
        guard !started else { return }
        started = true
        do {
            if probe == "look" {
                try await FilmBoxLook.run()
                return end()
            }
            if probe == "welt" {
                try await FilmBoxWelt.run()
                return end()
            }
            if probe == "landen" {
                try await FilmBoxLanden.run()
                return end()
            }
            if ["book", "album", "album-short", "long", "short", "stage"].contains(probe) { FilmProofTests.albumFilms = await FilmBoxFilms.make() }
            if probe == "book" {
                try await FilmBoxBook.run()
                return end()
            }
            if probe == "stage" {
                try await FilmBoxStage.run()
                return end()
            }
            if probe == "roads" {
                try await FilmBoxRoads.run()
                return end()
            }
            // The first film after a launch loses a stretch of the recording at its first flight near the ground (13 s of the
            // opening and the first landing on 22.12.2026, run 50935063795): this short one takes it. It has no film clock,
            // so the recording's cut leaves it out (`retime.py`).
            try await FilmProofTests().testAAWarmUp()
            switch probe {
            case "album": try await FilmProofTests().testFilmMitAlbum()
            case "long": try await FilmProofTests().testLangeReise()
            case "short": try await FilmProofTests().testKurzeReise()
            case "album-short": try await FilmProofTests().testFilmMitKurzemAlbum()
            default: try await FilmProofTests().testGesamtfilmSatellit()
            }
        } catch {
            FilmBoxChecks.failures.append("\(error)")
        }
        end()
    }

    private static func end() {
        for failure in FilmBoxChecks.failures { print("FILM_BOX error: \(failure)") }
        print("FILM_BOX end failures=\(FilmBoxChecks.failures.count)")
        fflush(nil)
        exit(FilmBoxChecks.failures.isEmpty ? 0 : 1)
    }
}
