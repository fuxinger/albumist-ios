import MapKit
import Testing
import UIKit
import AlbumistCore
import AlbumistMap
import AlbumistWorldMap
@testable import Albumist

/// Apple's map in the globe's view (E30-133): when it is made, that it lies unseen until it is drawn, that its photos come with it, and that
/// it is gone with its switch. What it shows needs the network and is seen in the Mac proof only (`EarthMapProofTests`).
@MainActor
@Suite("Apple's map in the globe's view", .serialized)
struct EarthMapTests {
    /// The globe's view in a window, as `EarthSurface` puts it together.
    @MainActor
    private struct Globe {
        let window: UIWindow, view: EarthMetalView, fingers: EarthFingers, model: EarthModel
        var map: MKMapView? { view.subviews.flatMap(\.subviews).compactMap { $0 as? MKMapView }.first }

        /// Moves the earth on, as its pictures would, until it rests.
        func rest() { EarthModelTests.rest(model) }
    }

    private static func open(_ names: Set<String>, isAllowed: Bool) throws -> Globe {
        let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let model = try EarthModelTests.open(PassportFixture.earth(only: names), calm: false)
        let window = UIWindow(windowScene: scene), view = EarthMetalView(frame: CGRect(x: 0, y: 0, width: 402, height: 874), device: nil)
        let fingers = EarthFingers(model: model)
        fingers.attach(to: view)
        fingers.map.isAllowed = isAllowed
        window.frame = view.frame
        window.addSubview(view)
        window.isHidden = false
        return Globe(window: window, view: view, fingers: fingers, model: model)
    }

    private static func close(_ globe: Globe) {
        globe.fingers.map.stop()
        globe.fingers.renderer.stop()
        globe.window.isHidden = true
    }

    @Test func itComesUnderATripSeenFromNearAndGoesWithItsSwitch() async throws {
        let globe = try Self.open(["florenz", "rom"], isAllowed: true), model = globe.model
        defer { Self.close(globe) }
        #expect(globe.map == nil, "the whole earth loads nothing")
        let trip = try #require(model.trips.first { $0.places.count == 2 })
        model.select(trip.id)
        globe.rest()
        #expect(globe.map == nil, "only once the earth has rested for a moment")
        for _ in 0..<60 where globe.map == nil { try await Task.sleep(for: .milliseconds(50)) }
        let map = try #require(globe.map), container = try #require(map.superview)
        #expect(container.alpha == 0 && container.accessibilityElementsHidden && map.annotations.isEmpty)
        #expect(!map.isScrollEnabled && !map.isZoomEnabled && !map.isRotateEnabled && !map.showsUserLocation)
        // Drawn: it comes over the earth, with a photo at each place.
        model.mapChanged(isThere: true)
        model.select(trip.id, radius: model.motion.frame.radius(across: 120_000))
        globe.rest()
        #expect(container.alpha == 1 && model.landing == 1)
        #expect(map.annotations.count { $0 is EarthMapPin } == model.pins.pins.count + (model.pins.home == nil ? 0 : 1))
        model.showWhole()
        globe.rest()
        #expect(container.alpha == 0 && model.landing == 0 && globe.map === map)
        model.select(trip.id, radius: model.motion.frame.town)
        globe.rest()
        globe.fingers.map.isAllowed = false
        #expect(globe.map == nil && container.alpha == 0)
        globe.rest()
        #expect(model.landing == 0 && model.motion.aim.radius <= model.motion.frame.closest)
        EarthModelTests.pinch(model, to: model.motion.frame.town)
        #expect(globe.map == nil && model.landing == 0)
    }

    /// With the switch off no map is made, however near and however long.
    @Test func withoutTheSwitchThereIsNoMap() async throws {
        let globe = try Self.open(["rom"], isAllowed: false)
        defer { Self.close(globe) }
        globe.model.select(try #require(globe.model.trips.first).id)
        globe.rest()
        EarthModelTests.pinch(globe.model, to: globe.model.motion.frame.town)
        try await Task.sleep(for: .milliseconds(900))
        #expect(globe.map == nil && globe.model.landing == 0 && globe.model.motion.aim.radius == globe.model.motion.frame.closest)
    }
}
