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
            Self.keepPhotos(for: model, width: variant.width - 2 * Theme.Spacing.l)
            let tiles = ScrollView { StartWorldTile().padding(Theme.Spacing.l) }.background(Theme.background)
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

    /// After a new trip the tile keeps the globe from before, also over a new start of the app, turns to the new one once, and that is kept.
    /// When the newest trip is taken out again, nothing turns.
    @Test func theGlobeTurnsOnceToANewTrip() async throws {
        let germany = GeoCoordinate(latitude: 51.2, longitude: 10.4), rome = GeoCoordinate(latitude: 41.9, longitude: 12.5)
        let iceland = GeoCoordinate(latitude: 64.1, longitude: -21.9), store = TileGlobeStore()
        store.forget()
        defer { store.forget() }
        func show(_ trips: [(id: String, place: GeoCoordinate)], _ countries: [String]) async {
            let globe = TileGlobe(home: germany, trips: trips.map(\.place)), ids = trips.reversed().map(\.id)
            let order = EarthStill.Order(middle: globe.middle, countries: countries, isDark: false, highContrast: false, radius: 64, scale: 2)
            await store.show(globe, of: trips.first.map { AlbumistID($0.id) }, for: (ids + ["DE"] + countries).joined(separator: "|"), order,
                             turns: true)
        }
        await show([("rom", rome)], ["IT"])
        #expect(store.shown?.trip?.rawValue == "rom" && store.next == nil)
        await show([("island", iceland), ("rom", rome)], ["IS", "IT"])
        #expect(store.shown?.trip?.rawValue == "rom" && store.next?.trip?.rawValue == "island")
        let later = TileGlobeStore(), mark = try #require(store.next).mark
        await later.showKept(for: mark, isDark: false)
        #expect(later.shown?.trip?.rawValue == "rom" && later.next?.trip?.rawValue == "island", "after a new start")
        await store.turn()
        print("EARTH_FACT \(EarthDiagnostics.lines().last ?? "nothing said of the turn")")
        #expect(store.shown?.trip?.rawValue == "island" && store.next == nil && store.turning == nil)
        var kept = TileGlobeStore()
        for _ in 0..<40 where kept.shown == nil || kept.next != nil {
            try await Task.sleep(for: .milliseconds(50))
            kept = TileGlobeStore()
            await kept.showKept(for: mark, isDark: false)
        }
        #expect(kept.shown?.trip?.rawValue == "island" && kept.next == nil, "the turn is kept as done")
        await show([("rom", rome)], ["IT"])
        #expect(store.shown?.trip?.rawValue == "rom" && store.next == nil, "the trip before is the newest again")
    }

    /// A landscape for every photo the prints and the needle can ask for, in their sizes: the simulator's library is empty.
    static func keepPhotos(for model: AppModel, width: CGFloat) {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let photo = UIGraphicsImageRenderer(size: CGSize(width: 336, height: 224), format: format).image { _ in
            AtlasRenderingTests.sampleCover().draw(in: CGRect(x: 0, y: 0, width: 336, height: 224))
        }
        // Few and small enough: the cache keeps 120 covers of 24 MB together and threw the first ones out again, so the prints stayed empty
        // (Mac run 51497090570).
        let ids = Set(model.proposals.filter { $0.kind == .trip }.flatMap { model.proposalCoverIDs(for: $0).prefix(2) })
        let displayScale = max(UITraitCollection.current.displayScale, 1)
        var covers: [CGSize] = [], needles: Set<Int> = []
        for picture in TileTable.Picture.allCases {
            let tile = picture.isWide ? width : (width - Theme.Spacing.m) / 2
            // The tile's width comes to whole pixels, up or down.
            for laid in [(tile * displayScale).rounded(.down) / displayScale, (tile * displayScale).rounded(.up) / displayScale] {
                let scale = Double(laid) / picture.size.width
                for pixels in picture.prints.map({ $0.pixels(scale: scale, displayScale: displayScale) }) where !covers.contains(pixels) {
                    covers.append(pixels)
                }
                needles.insert(Int((TileGlobe.photo * 2 - 3.8) * scale))
            }
        }
        for id in ids {
            for pixels in covers { ThumbnailCache.shared.keepCover(photo, screenshot: false, for: id, pixels: pixels) }
            for side in needles { ThumbnailCache.shared.keepThumbnail(photo, for: id, side: CGFloat(side)) }
        }
        #expect(ids.count * covers.count <= 120, "\(ids.count) photos in \(covers.count) sizes are more than the cache keeps")
    }
}
