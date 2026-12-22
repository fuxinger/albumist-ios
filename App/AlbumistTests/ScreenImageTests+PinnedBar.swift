import Foundation
import SwiftUI
import Testing
import UIKit
import AlbumistTestSupport
@testable import Albumist

/// The texts of the bars pinned to the bottom in the image tests (`ScreenChecks.pinnedBarTexts`),
/// in the suite "Screen images" (serialized: one window drawn at a time), in a file of its own
/// for the length of `ScreenImageTests.swift`.
extension ScreenImageTests {
    /// Proof on the Mac for the texts of the bars pinned to the bottom (`ScreenChecks.pinnedBarTexts`):
    /// at the largest size they stop growing at the first accessibility size (`pinnedBar()`) and are
    /// measured at that size. The hint over "Weiter" on two lines passes (PR #68, CI run 46729447483:
    /// measured at the largest size, its two lines read as one line cut to a third), and a pinned
    /// text cut on one line of its own size fails. Without a comma in either language, as the
    /// one-line check passes a label with one unjudged ("Name, 2013").
    @Test func pinnedBarTextsAreMeasuredAtTheirOwnSize() async throws {
        // Outside `#require`: inside, the key path made the macro's call throwing (CI 46745761301).
        let largest = ScreenVariant.forThisRun.first { $0.largest }
        let variant = try #require(largest, "no variant at the largest text size in this run")
        let hint = variant.english ? "First choose how precise your places should be." : "Wähle zuerst die Genauigkeit deiner Orte aus."
        let cut = variant.english ? "Your choice could not be saved. Free up some storage and try again."
                                  : "Deine Wahl konnte nicht gespeichert werden. Gib etwas Speicher frei und versuche es noch einmal."
        let bar = VStack(spacing: 16) {
            Text(verbatim: hint).font(.footnote).multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("bar.hint")
            Text(verbatim: cut).font(.footnote).lineLimit(1).frame(width: 200, alignment: .leading)
                .accessibilityIdentifier("bar.failure")
        }
        .pinnedBar()
        .padding(Theme.Spacing.l)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        let shown = try await ScreenRendering.render(bar, variant, model: AppModel())
        defer { shown.close() }
        let elements = shown.elements()
        let wrapped = try #require(elements.first { $0.identifier == "bar.hint" }, "the hint was not read back by its identifier")
        let fonts = ScreenRendering.lineFonts(variant)
        let pinned = ScreenRendering.lineFonts(variant, upTo: .accessibilityMedium)
        let found = ScreenChecks.findings(in: elements, screen: shown.bounds, english: variant.english, shelves: shown.shelves(),
                                          bars: shown.bars(), fonts: fonts, pinnedFonts: pinned,
                                          pinnedTexts: ["bar.hint", "bar.failure"])
        let unpinned = ScreenChecks.findings(in: elements, screen: shown.bounds, english: variant.english, fonts: fonts)
        print("SCREEN_PROOF pinned bar \(variant.name): hint \(wrapped.frame), \(found.map(\.description));"
              + " at the screen's size \(unpinned.map(\.description))")
        #expect(!found.contains { $0.label == hint }, "the hint on two lines of the pinned bar counted as cut: \(found)")
        #expect(found.contains { $0.label == cut && $0.problem == .cutOnOneLine }, "a pinned text cut on one line passed: \(found)")
    }
}
