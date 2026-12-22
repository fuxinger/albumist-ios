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

    static func play() async {
        guard !started else { return }
        started = true
        do {
            // The first film after a launch loses a stretch of the recording at its first flight near the ground (13 s of the
            // opening and the first landing on 22.12.2026, run 50935063795): this short one takes it. It has no film clock,
            // so the recording's cut leaves it out (`retime.py`).
            try await FilmProofTests().testAAWarmUp()
            try await FilmProofTests().testGesamtfilmSatellit()
        } catch {
            FilmBoxChecks.failures.append("\(error)")
        }
        for failure in FilmBoxChecks.failures { print("FILM_BOX error: \(failure)") }
        print("FILM_BOX end failures=\(FilmBoxChecks.failures.count)")
        fflush(nil)
        exit(FilmBoxChecks.failures.isEmpty ? 0 : 1)
    }
}
