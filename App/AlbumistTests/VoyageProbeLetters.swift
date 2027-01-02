#if ALBUMIST_OWNER
import SwiftUI
import Testing
import UIKit
@testable import Albumist

extension ScreenImageTests {
    @Test(.enabled(if: FilmProofGate.isOn))
    func theNewStartPageInThreeTypefaces() async throws { try await VoyageProbe.letters() }
}

extension VoyageProbe {
    /// The first sentence, a trip and the search, as sharp as the iPhone shows them: in the letters they have, the same ones with „Fetter Text“, and in
    /// Apple's own two, with serifs and without („Schau auch mal was bei Apple für den Design Award die perfekt Schrift ist“, Fuchs, 2 January 2027).
    static func letters() async throws {
        defer {
            VoyageType.trial = nil
            sharpness = 2
            printPictures()
        }
        sharpness = 3
        for (face, name) in [(VoyageType.Face.own, "own"), (.own, "strong"), (.serif, "serif"), (.sans, "sans")] {
            VoyageType.trial = face
            for isFirstDay in [true, false] { try await letters(name, isFirstDay) }
        }
    }

    private static func letters(_ name: String, _ isFirstDay: Bool) async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("voyage-\(UUID().uuidString)", isDirectory: true)
        let model = try model(in: folder)
        if isFirstDay { model.snapshot = nil } else { givesTiles(model, to: "paris", from: ["start-paris", "paris"]) }
        // Nobody looks for what stands in front in a photo: here only the letters count.
        let root = VoyageRoot(photos: FreePhotos(), front: front(.largest)).environment(\.legibilityWeight, name == "strong" ? .bold : .regular)
        // The page before says once more how strong its letters are while it goes.
        try await Task.sleep(for: .seconds(0.5))
        let window = try open(root, model), page = Walk(window: window, look: .usual, model: model)
        defer {
            window.isHidden = true
            window.rootViewController = nil
            try? FileManager.default.removeItem(at: folder)
        }
        if isFirstDay {
            try #require(await until(10) { page.isThere("voyage.first.title") }, "no first day: \(page.known)")
            try await page.wait(3)
            if let strong = UIFont(name: "CormorantGaramond-Bold", size: 100) {
                let wide = Double(("Noch keine Reisen" as NSString).size(withAttributes: [.font: strong]).width)
                let isStrong = abs(VoyageType.width(of: "Noch keine Reisen", size: 100) - wide) < 0.5
                #expect(isStrong == (name == "strong"), "\(name): the letters are \(isStrong ? "bold" : "not bold")")
            }
            try await page.picture("letters-\(name)-first")
            return
        }
        try #require(await until(60) { page.isThere("voyage.open") }, "the page did not draw: \(page.known)")
        for file in ["Medium", "Bold"] { #expect(UIFont(name: "CormorantGaramond-\(file)", size: 12) != nil, "no \(file): the system's letters stand in") }
        try await page.photos()
        try await page.picture("letters-\(name)-trip")
        try await page.asks(for: "Paris")
        try await page.picture("letters-\(name)-search")
    }
}
#endif
