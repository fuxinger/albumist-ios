import Foundation
import SwiftUI
import Testing
import UIKit
import AlbumistMap
import AlbumistTestSupport
@testable import Albumist

/// The trip film's title card and closing titles in the image tests, in the suite "Screen images" (serialized: one
/// window drawn at a time), in a file of its own for the length of `ScreenImageTests.swift`.
extension ScreenImageTests {
    /// Below this the film's own buttons (pause and close, `FilmControls`) stand at the top of the screen, at most as
    /// large as at the largest normal text size.
    static let filmControlsHeight: CGFloat = 72

    /// Second check, 2.12.2026 (M4): without a limit on the text size, with numbers that never shrink and hanging from
    /// the bottom, the closing titles came to about 1,000 pt at the largest size, more than the screen of any iPhone, and
    /// their time and name stood above it; the title card was cut on the small iPhone. Neither was drawn at that size
    /// (only the photo of a station was, w8 of `WorldMapUITests`), nor with Increase Contrast.
    ///
    /// Both cards are drawn at the device's size in each variant: every part of them on the screen and under the film's
    /// buttons, and the usual checks; the text stops growing at `FilmStyle.largestType`, so the one-line check measures
    /// it there. The closing titles over a light grey, as over snow or sand, where their dark band matters most.
    ///
    /// Second check, 2.12.2026 (N1): VoiceOver's frame of the title card was the whole screen, and at the second
    /// accessibility size the closing titles filled the small iPhone, their time under the buttons.
    @Test(arguments: ScreenVariant.forThisRun)
    func filmTitlesFitTheScreen(_ variant: ScreenVariant) async throws {
        let facts = FilmFacts(days: 12, places: 9, photos: 1_284, highest: 2_518)
        let title = variant.english ? "Dolomites and Lake Garda" : "Dolomiten und Gardasee"
        let when = variant.english ? "July 2025" : "Juli 2025"
        let request = FilmRequest(title: title, when: when, facts: facts, stops: [], home: nil, captions: [], given: [])
        let cards = [
            FilmScreenCard(name: "film-title",
                           view: AnyView(FilmTitleCard(request: request, player: nil, numbersAtOnce: true).background(FilmStyle.cover)),
                           expected: ["worldmap.film.title"]),
            FilmScreenCard(name: "film-end",
                           view: AnyView(FilmEndCard(title: title, when: when, facts: facts, buttons: 1, onClose: {}, onAgain: {})
                               .frame(maxWidth: .infinity, maxHeight: .infinity)
                               .background(Color(white: 0.85))),
                           expected: ["worldmap.film.end", "worldmap.film.again", "worldmap.film.done"]),
        ]
        // `FilmStyle.largestType` (accessibility1) is UIKit's accessibilityMedium.
        let fonts = ScreenRendering.lineFonts(variant, upTo: .accessibilityMedium)
        for card in cards {
            let shown = try await ScreenRendering.render(card.view, variant, model: AppModel(), expecting: card.expected)
            defer { shown.close() }
            ScreenRendering.emit("screen-\(card.name)-\(variant.name)", shown)
            let elements = shown.elements()
            print("SCREEN_TREE \(card.name) \(variant.name): \(elements.map { "'\($0.label)' #\($0.identifier) \($0.frame)" })")
            for identifier in card.expected {
                #expect(elements.contains { $0.identifier == identifier }, "\(card.name) \(variant.name): \(identifier) not read back")
            }
            let top = variant.top + Self.filmControlsHeight, bottom = shown.bounds.height - variant.bottom
            for element in elements where !element.frame.isEmpty {
                let frame = element.frame
                #expect(frame.minY >= top - 1 && frame.maxY <= bottom + 1 && frame.minX >= -1 && frame.maxX <= shown.bounds.width + 1,
                        "\(card.name) \(variant.name): '\(element.label)' at \(frame), not between \(top) and \(bottom)")
            }
            let findings = ScreenChecks.findings(in: elements, screen: shown.bounds, english: variant.english, fonts: fonts)
            for finding in findings {
                print("SCREEN_FAIL \(card.name) \(variant.name) | \(finding)")
                Issue.record("\(card.name) \(variant.name): \(finding)")
            }
            if findings.isEmpty { print("SCREEN_OK \(card.name) \(variant.name)") }
        }
    }
}

/// One of the film's cards as an image test draws it: its name in the file names, the card, and the identifiers it must
/// read back.
private struct FilmScreenCard {
    let name: String
    let view: AnyView
    let expected: [String]
}
