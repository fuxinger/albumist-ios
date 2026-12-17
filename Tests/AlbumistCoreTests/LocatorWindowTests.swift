import Foundation
import Testing
import AlbumistCore
import AlbumistTestSupport

/// A159 point 13: „Andere Orte“ in „Dein Zuhause“ showed each place by its name only; now each has a small map drawn from
/// the offline map. Here the window round the place and the pieces of land near it (`LocatorWindow`); the view
/// (`PlaceLocatorMap`) and that nothing in it reaches the network, from the app's source.
@Suite("Small map round a place")
struct LocatorWindowTests {
    static let munich = GeoCoordinate(latitude: 48.137, longitude: 11.575)

    static func ring(_ corners: [(Double, Double)]) -> [GeoCoordinate] {
        corners.map { GeoCoordinate(latitude: $0.0, longitude: $0.1) }
    }

    /// A square of land `half` degrees each way round `center`.
    static func square(around center: GeoCoordinate, half: Double) -> [GeoCoordinate] {
        ring([(center.latitude - half, center.longitude - half), (center.latitude - half, center.longitude + half),
              (center.latitude + half, center.longitude + half), (center.latitude + half, center.longitude - half)])
    }

    @Test func thePlaceIsInTheMiddleAndTheWindowSpansItsWidth() {
        let window = LocatorWindow(center: Self.munich)
        let middle = window.point(Self.munich, side: 100)
        #expect(abs(middle.x - 50) < 1e-9 && abs(middle.y - 50) < 1e-9)
        // 400 km east and 400 km north of the place: the right and the top edge of the 800 km window.
        let degreesEast = 400 / (111.32 * cos(Self.munich.latitude * .pi / 180))
        let east = GeoCoordinate(latitude: Self.munich.latitude, longitude: Self.munich.longitude + degreesEast)
        let north = GeoCoordinate(latitude: Self.munich.latitude + 400 / 111.32, longitude: Self.munich.longitude)
        #expect(abs(window.point(east, side: 100).x - 100) < 1e-6)
        #expect(abs(window.point(east, side: 100).y - 50) < 1e-6)
        #expect(abs(window.point(north, side: 100).y) < 1e-6)
        // A wider window: the same point nearer the middle.
        #expect(abs(LocatorWindow(center: Self.munich, widthKilometers: 1_600).point(east, side: 100).x - 75) < 1e-6)
    }

    @Test func nearThePolesTheWindowStaysSane() {
        for latitude in [89.9, -89.9, 90, -90] {
            let window = LocatorWindow(center: GeoCoordinate(latitude: latitude, longitude: 0))
            #expect(window.longitudeSpan.isFinite && window.longitudeSpan > 0 && window.longitudeSpan <= 360)
        }
        #expect(LocatorWindow(center: Self.munich, widthKilometers: 0).latitudeSpan > 0, "never a window of nothing")
    }

    @Test func landNearThePlaceIsGivenWholeAsItLands() {
        let window = LocatorWindow(center: Self.munich)
        let land = Self.square(around: GeoCoordinate(latitude: 48.5, longitude: 13), half: 1)
        let pieces = window.pieces(land, side: 100)
        #expect(pieces.count == 1)
        for (piece, corner) in zip(pieces[0], land) {
            let point = window.point(corner, side: 100)
            #expect(abs(piece.x - point.x) < 1e-9 && abs(piece.y - point.y) < 1e-9)
        }
        #expect(window.pieces([], side: 100).isEmpty)
    }

    @Test func landFarAwayIsLeftOut() {
        let window = LocatorWindow(center: Self.munich)
        #expect(window.pieces(Self.square(around: GeoCoordinate(latitude: 35.7, longitude: 139.7), half: 1), side: 100).isEmpty, "Tokyo")
        #expect(window.pieces(Self.square(around: GeoCoordinate(latitude: 34, longitude: 11.6), half: 1), side: 100).isEmpty,
                "1,450 km south and more: beyond one window round the window")
    }

    /// In the middle of Australia every corner of the land is far away, yet the place is on land.
    @Test func landAllRoundThePlaceIsDrawnThoughNoCornerIsNear() {
        let alice = GeoCoordinate(latitude: -23.7, longitude: 133.88)
        let pieces = LocatorWindow(center: alice).pieces(Self.square(around: alice, half: 18), side: 100)
        #expect(pieces.count == 1)
    }

    /// Fiji: an island across the date line stays one piece, east of the place and inside the window.
    @Test func acrossTheDateLineTheLandStaysOnePieceBesideThePlace() {
        let fiji = GeoCoordinate(latitude: -17.7, longitude: 178.1)
        let island = Self.ring([(-16.5, 179.5), (-16.5, -179.5), (-17.5, -179.5), (-17.5, 179.5)])
        let pieces = LocatorWindow(center: fiji).pieces(island, side: 100)
        #expect(pieces.count == 1)
        let xs = pieces.first?.map(\.x) ?? []
        #expect(xs.count == 4 && xs.allSatisfy { $0 > 50 && $0 < 100 }, "\(xs)")
        // And seen from the other side of the line.
        let east = LocatorWindow(center: GeoCoordinate(latitude: -17, longitude: -178.5)).pieces(island, side: 100)
        #expect(east.count == 1 && (east.first ?? []).allSatisfy { $0.x < 50 && $0.x > 0 }, "\(east)")
    }

    /// Anchorage: 30° E (Finland, Russia) is the meridian opposite. Taken point by point the short way round, land across
    /// that meridian at Anchorage's latitudes jumped from the far right to the far left and drew a band across the map.
    @Test func landAcrossTheMeridianOppositeThePlaceMakesNoBand() {
        let anchorage = GeoCoordinate(latitude: 61.2, longitude: -149.9)
        let land = Self.ring([(60, 25), (60, 35), (70, 35), (70, 25)])
        #expect(LocatorWindow(center: anchorage).pieces(land, side: 100).isEmpty)
        // A country stretching round half the world (as Russia does) with its far side near the place: only the near
        // turn is drawn, continuous, no point jumping across the picture.
        let wide = Self.ring([(60, 20), (60, 100), (60, 179), (60, -175), (66, -170), (70, -175), (70, 100), (70, 20)])
        let pieces = LocatorWindow(center: GeoCoordinate(latitude: 65, longitude: -165)).pieces(wide, side: 100)
        #expect(pieces.count == 1)
        let xs = pieces.first?.map(\.x) ?? []
        for (a, b) in zip(xs, xs.dropFirst()) { #expect(abs(a - b) < 1_000, "a step of \(abs(a - b)) points") }
    }

    /// The view draws from the offline map with this window, the dot in the middle, hidden from VoiceOver, and never asks
    /// the network; „Andere Orte“ shows it beside each place's name.
    @Test func theRowsShowTheirPlaceOnTheOfflineMap() throws {
        let view = AppSource.code(try AppSource.read("App/Albumist/Views/PlaceLocatorMap.swift"), keepStrings: true)
        for part in ["LocatorWindow(center: center)", "window.pieces(ring, side: Double(size.width))", "FillStyle(eoFill: true)",
                     "AtlasOutlines.shared.load(from: model.worldMap)", ".accessibilityHidden(true)"] {
            #expect(view.contains(part), "\(part)")
        }
        for never in ["MapKit", "URLSession", "MKMapSnapshotter", "Map(", "CLGeocoder"] {
            #expect(!view.contains(never), "\(never): the small map never asks the network")
        }
        let settings = AppSource.code(try AppSource.read("App/Albumist/Views/HomeSettingsView.swift"), keepStrings: true)
        let places = try #require(AppSource.body(of: "private var placesSection", in: settings))
        #expect(places.contains("PlaceLocatorMap(center: answer.center)"), "\(places)")
        #expect(!places.contains("HomeText.symbol("), "the map, not the kind's symbol, beside the name")
    }
}
