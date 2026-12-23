import Foundation
import SwiftUI
import Testing
import UIKit
import AlbumistCore
import AlbumistEngine
@testable import Albumist

/// A202 only, never merged: the start page with free photos (FilmProof/FOTOS.md, CC0) for the owner, and the start page's checks.
@Suite("A202 pictures", .serialized)
@MainActor
struct A202Probe {
    private static let folder = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("FilmProof")
    /// The fixture's trips in its order, named as Albumist names trips, with a photo each.
    private static let trips = [("Siena, Oktober 2024", "siena-dom"), ("Lissabon, Mai 2025", "lissabon-tram"),
                                ("Kopenhagen, August 2025", "kopenhagen"), ("San Quirico d’Orcia, Februar 2025", "san-quirico-zypressen")]

    private static func model(film: Bool) -> AppModel {
        let model = ScreenFixture.model()
        var proposals = model.proposals
        for (index, trip) in trips.enumerated() {
            guard let place = proposals.firstIndex(where: { $0.title == ScreenFixture.trips[index].title }) else { continue }
            proposals[place].title = trip.0
            let photo = UIImage(contentsOfFile: folder.appendingPathComponent("\(trip.1).jpg").path)
            if photo == nil { print("DRAFT_FAIL no photo \(trip.1)") }
            for id in ScreenFixture.photoIDs(trip: index) { ThumbnailCache.shared.testCovers[id.rawValue] = photo }
        }
        model.snapshot = ProposalSnapshot(generatedAt: .now, scope: .all, proposals: proposals, matches: [:])
        if film { ScreenImageTests.StartState.playAll(model) }
        return model
    }

    @Test func pictures() async throws {
        guard ScreenVariant.runLanguage == "de" else { return }
        let host = StartPageProbe.hostSize()
        func pro(_ name: String, dark: Bool = false) -> ScreenVariant {
            ScreenVariant(name: name, width: host.size.width, height: host.size.height, top: host.insets.top, bottom: host.insets.bottom, dark: dark)
        }
        let looks: [(ScreenVariant, Bool, CGFloat)] = [
            (pro("pro-light-look"), false, 2), (pro("pro-light-film"), true, 2),
            (pro("pro-dark-look", dark: true), false, 2), (pro("pro-dark-film", dark: true), true, 2),
            (ScreenVariant(name: "se-light-look"), false, 1), (ScreenVariant(name: "se-dark-film", dark: true), true, 1),
            (ScreenVariant(name: "se-light-look-xxxl", largest: true), false, 1),
            (ScreenVariant(name: "se-light-look-xxxlarge", largestNormal: true), false, 1),
        ]
        for (variant, film, scale) in looks {
            let model = Self.model(film: film)
            let shown = try await ScreenRendering.render(AnyView(ScreenTabs(selected: 0) { OverviewView() }), variant, model: model,
                                                         expecting: ["startPage.hero.open"])
            try await Task.sleep(for: .seconds(1))
            AtlasRenderingTests.emit("a202-\(variant.name)", shown.image(scale: scale).jpegData(compressionQuality: scale > 1 ? 0.6 : 0.55))
            let bar = shown.tabBar()
            for element in shown.elements() {
                print("DRAFT_AT \(variant.name) #\(element.identifier) '\(element.label.prefix(90))' \(element.frame) tab bar \(bar?.minY ?? 0)")
            }
            shown.close()
        }
    }

    /// The page below the shelf and the passport's shelf, for the lines of the cards.
    @Test func shelf() async throws {
        guard ScreenVariant.runLanguage == "de" else { return }
        let variant = ScreenVariant(name: "page", width: 402, height: 874, top: 62, bottom: 34)
        let shown = try await ScreenRendering.render(AnyView(ScreenTabs(selected: 0) { OverviewView() }), variant, height: 1700,
                                                     model: Self.model(film: true), expecting: ["startPage.hero.open"])
        try await Task.sleep(for: .seconds(1))
        AtlasRenderingTests.emit("a202-page", shown.image(scale: 1).jpegData(compressionQuality: 0.6))
        for shelf in ScreenTree.views(in: shown.window, of: UIScrollView.self) where shelf.contentSize.width > shelf.bounds.width + 1 {
            shelf.setContentOffset(CGPoint(x: shelf.contentSize.width - shelf.bounds.width, y: 0), animated: false)
        }
        try await Task.sleep(for: .seconds(1))
        AtlasRenderingTests.emit("a202-page-end", shown.image(scale: 1).jpegData(compressionQuality: 0.6))
        shown.close()
    }

    @Test(arguments: ScreenVariant.forThisRun)
    func states(_ variant: ScreenVariant) async throws {
        AtlasRenderingTests.quiet = true
        defer { AtlasRenderingTests.quiet = false }
        try await ScreenImageTests().startPageStates(variant)
    }

    @Test func cards() {
        PhotoCardPiecesTests().cardsOfSingleLinesAreAllAsHigh()
    }
}
