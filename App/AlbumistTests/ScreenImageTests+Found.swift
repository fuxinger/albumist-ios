import Foundation
import SwiftUI
import Testing
import UIKit
import AlbumistCore
import AlbumistTestSupport
@testable import Albumist

/// The photo view as the search opens it, with why the photo was found and its album under it (`FoundPhotoNote`; Fuchs' iPhone
/// 17.12.2026: "Mehr Infos wenn ich ein Foto nach einer Suche aufrufe"), in the suite "Screen images" (one window drawn at a time).
extension ScreenImageTests {
    @Test(arguments: ScreenVariant.forThisRun)
    func thePhotoViewSaysWhyItWasFound(_ variant: ScreenVariant) async throws {
        let ids = ScreenFixture.photoIDs(trip: 0)
        let reasons = [SearchToken(kind: .country, label: "Portugal"), SearchToken(kind: .date, label: "2024", detail: "Sep. 2024"),
                       SearchToken(kind: .category, label: "Strand")]
        let viewer = PhotoViewer(ids: ids, current: ids[0], showsInfo: true, found: reasons)
        let shown = try await ScreenRendering.render(viewer, variant, model: AppModel(), expecting: ["viewer.found"])
        defer { shown.close() }
        ScreenRendering.emit("screen-viewer-found-\(variant.name)", shown)
        let elements = shown.elements()
        let note = try #require(elements.first { $0.identifier == "viewer.found" }, "found \(variant.name): no note under the photo")
        for word in ["Portugal", "2024 (Sep. 2024)", "Strand"] {
            #expect(note.label.contains(word), "found \(variant.name): '\(note.label)' without \(word)")
        }
        #expect(shown.bounds.contains(note.frame), "found \(variant.name): the note \(note.frame) leaves the screen \(shown.bounds)")
        // The photo keeps the larger part of the screen, at the largest text too.
        #expect(note.frame.height <= shown.bounds.height * 0.35, "found \(variant.name): the note takes \(note.frame.height) of \(shown.bounds.height)")
        print("SCREEN_FACT found \(variant.name): note \(note.frame) of \(shown.bounds)")
    }
}
