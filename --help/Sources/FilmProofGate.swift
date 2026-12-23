#sourceLocation(file: "/home/user/albumist-ios/App/AlbumistTests/FilmProof/FilmProofGate.swift", line: 1)
import Foundation
import Foundation

/// The trip film's probes (this folder: films with free photos, `FOTOS.md`) run only in the Mac proof
/// (`.github/workflows/mac-proof.yml`, which sets `TEST_RUNNER_ALBUMIST_FILM_PROOF`; xcodebuild hands it to the tests
/// without the prefix). They are in the app's unit test bundle, which CI, the UI runs, the night, the sanitizer and
/// TestFlight run whole: there each one skips itself, as each plays minutes of film and records nothing
/// (`FilmProofOnlyInTheMacProofTests` in `.github/scripts/tests` checks every probe and every workflow).
enum FilmProofGate {
    /// Set by the Mac proof only.
    static var isOn: Bool { ProcessInfo.processInfo.environment["ALBUMIST_FILM_PROOF"] == "1" }

    /// The first line of every XCTest probe: skips it outside the Mac proof.
    static func require() throws {
        guard isOn else { throw XCTSkip("Mac proof only (ALBUMIST_FILM_PROOF, mac-proof.yml)") }
    }
}
