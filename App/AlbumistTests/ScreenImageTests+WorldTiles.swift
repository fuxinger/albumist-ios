import Foundation
import SwiftUI
import Testing
import UIKit
import AlbumistCore
import AlbumistMap
import AlbumistTestSupport
@testable import Albumist

/// The tiles „Weltkugel“ and „Reisepass“ on the start page's table (A197, E30-145), alone and with a drawn landscape as everyone's photo:
/// in the whole page they stand far below the trips. The earth is the real one, drawn by Metal and kept (`EarthStill`, `TileGlobeStore`).
extension ScreenImageTests {
    enum TilesState: String, CaseIterable, Sendable {
        case trips, oneTrip, onlyHome, withoutGlobe

        /// What only this state shows, as `Screen.expected`.
        var expected: [String] {
            switch self {
            case .trips, .oneTrip: ["startPage.map"]
            case .onlyHome: ["Noch kein Stempel", "No stamp yet"]
            case .withoutGlobe: ["startPage.passport"]
            }
        }

        var hasGlobe: Bool { self != .withoutGlobe }

        @MainActor
        func model() -> AppModel {
            let names: Set<String>? = switch self {
            case .trips, .withoutGlobe: nil
            case .oneTrip: ["rom"]
            case .onlyHome: ["bodensee"]
            }
            let model = PassportFixture.model(PassportFixture.count(only: names))
            if !hasGlobe { model.settings.privacy.allowOnlineGeocoding = false }
            return model
        }
    }

    @Test(arguments: ScreenVariant.forThisRun + [.pro])
    func worldTiles(_ variant: ScreenVariant) async throws {
        for state in TilesState.allCases {
            let name = "world-tiles-\(state.rawValue)", model = state.model()
            TileGlobeStore.shared.setForTesting(nil)
            Self.keepPhotos(for: model, width: variant.width - 2 * Theme.Spacing.screen)
            let tiles = ScrollView { StartWorldTile().padding(Theme.Spacing.screen) }.background(Theme.background)
            let shown = try await ScreenRendering.render(AnyView(tiles), variant, model: model, expecting: state.expected)
            defer { shown.close() }
            if state.hasGlobe, TileGlobeStore.shared.shown == nil {
                // The places of the trips come with the map's work, or their countries stand in after 4 s; then the earth is drawn once.
                for _ in 0..<150 where TileGlobeStore.shared.shown == nil { try await Task.sleep(for: .milliseconds(100)) }
                #expect(TileGlobeStore.shared.shown != nil, "\(name) \(variant.name): no earth after 15 s")
                await ScreenRendering.settle(shown)
            }
            ScreenRendering.emit("screen-\(name)-\(variant.name)", shown)
            let elements = shown.elements()
            #expect(ScreenTree.shows(elements, state.expected), "\(name) \(variant.name): none of \(state.expected) read back, the state did not draw")
            #expect(elements.contains { $0.identifier == "startPage.map" } == state.hasGlobe, "\(name) \(variant.name): the globe's tile")
            Self.check(name, variant, elements: elements, in: shown, fonts: ScreenRendering.lineFonts(variant))
        }
    }

    /// A landscape for every photo the prints can ask for, in their sizes: the simulator's library is empty.
    private static func keepPhotos(for model: AppModel, width: CGFloat) {
        let photo = AtlasRenderingTests.sampleCover(), photos = Set(model.proposals.flatMap { model.proposalCoverIDs(for: $0) })
        for (globe, wide) in [(true, false), (true, true), (false, false), (false, true)] {
            let picture = TileTable.Picture(globe: globe, wide: wide)
            let scale = Double(wide ? width : (width - Theme.Spacing.m) / 2) / picture.size.width
            for (print, displayScale) in picture.prints.flatMap({ print in [2.0, 3].map { (print, CGFloat($0)) } }) {
                let pixels = print.pixels(scale: scale, displayScale: displayScale)
                for id in photos { ThumbnailCache.shared.keepCover(photo, screenshot: false, for: id, pixels: pixels) }
            }
        }
    }
}
