import MapKit
import UIKit
import XCTest
import AlbumistCore
import AlbumistMap
@testable import Albumist

// Mac proof of the Karte strand (2.12.2026): where Apple's 3D camera aims. In the fourth recording every stop arrived
// about 78 % down the screen instead of in its middle, although the film aimed at the point behind and below the stop,
// at sea level. This shows, for each of the three stops of the sample trip, the stop marked on the map by a magenta
// cross (an overlay lies on the drawn mountains) and a cyan dot (a marker, placed by the map), with the camera aimed
// at the stop itself, half way and all the way down to sea level, near and far. The recording shows where Apple draws
// the cross; the log says where the map says its marker and its coordinate are. A proof only, never merged.
@MainActor
final class FilmAimProofTests: XCTestCase {
    private var drawn = false

    func testWhereAppleAims() async throws {
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.windowLevel = .alert + 1
        let controller = UIViewController()
        let map = MKMapView(frame: window.bounds)
        map.preferredConfiguration = MKImageryMapConfiguration(elevationStyle: .realistic)
        map.delegate = self
        map.isUserInteractionEnabled = false
        controller.view = map
        window.rootViewController = controller
        window.makeKeyAndVisible()
        let headings = [174.5, 69.8, 116.4]
        for (index, stop) in FilmProofTests.stops.enumerated() {
            let lat = stop.coordinate.latitude, lon = stop.coordinate.longitude
            let dLat = 400 / 111_320.0, dLon = 400 / (111_320.0 * cos(lat * .pi / 180))
            var north = [CLLocationCoordinate2D(latitude: lat - dLat, longitude: lon), CLLocationCoordinate2D(latitude: lat + dLat, longitude: lon)]
            var east = [CLLocationCoordinate2D(latitude: lat, longitude: lon - dLon), CLLocationCoordinate2D(latitude: lat, longitude: lon + dLon)]
            map.addOverlay(MKPolyline(coordinates: &north, count: 2), level: .aboveLabels)
            map.addOverlay(MKPolyline(coordinates: &east, count: 2), level: .aboveLabels)
            let pin = MKPointAnnotation()
            pin.coordinate = CLLocationCoordinate2D(latitude: lat, longitude: lon)
            pin.title = "stop\(index)"
            map.addAnnotation(pin)
        }
        Self.mark("aim start size=\(Int(map.bounds.width))x\(Int(map.bounds.height))")
        let pitch = 33.0
        for (index, stop) in FilmProofTests.stops.enumerated() {
            let pin = map.annotations.first { ($0.title ?? nil) == "stop\(index)" }
            for (share, distance) in [(1.0, 6_800.0), (0.5, 6_800.0), (0.0, 6_800.0), (1.0, 3_000.0), (1.0, 16_000.0), (0.5, 3_000.0)] {
                let height = share * stop.height
                let shift = height * tan(pitch * .pi / 180)
                let heading = headings[index] * .pi / 180
                let lat = stop.coordinate.latitude + shift * cos(heading) / 111_320
                let lon = stop.coordinate.longitude + shift * sin(heading) / (111_320 * cos(stop.coordinate.latitude * .pi / 180))
                drawn = false
                map.setCamera(MKMapCamera(lookingAtCenter: CLLocationCoordinate2D(latitude: lat, longitude: lon),
                                          fromDistance: distance + height / cos(pitch * .pi / 180), pitch: pitch, heading: headings[index]),
                              animated: false)
                let set = Date()
                while !drawn, Date().timeIntervalSince(set) < 8 { try await Task.sleep(for: .milliseconds(100)) }
                let waited = Date().timeIntervalSince(set)
                try await Task.sleep(for: .seconds(1.5))
                let marker = pin.flatMap { map.view(for: $0) }.map { map.convert($0.center, from: $0.superview) }
                let ground = map.convert(stop.coordinate.aimProofPoint, toPointTo: map)
                let middle = map.convert(CGPoint(x: map.bounds.midX, y: map.bounds.midY), toCoordinateFrom: map)
                let camera = map.camera
                Self.mark(String(format: "AIM stop=%ld share=%.2f distance=%.0f drawn=%ld waited=%.1f marker=%.1f,%.1f ground=%.1f,%.1f "
                                 + "middle=%.5f,%.5f camera=%.5f,%.5f,%.0f,%.1f,%.1f altitude=%.0f",
                                 index, share, distance, drawn ? 1 : 0, waited, marker?.x ?? -1, marker?.y ?? -1, ground.x, ground.y,
                                 middle.latitude, middle.longitude, camera.centerCoordinate.latitude, camera.centerCoordinate.longitude,
                                 camera.centerCoordinateDistance, camera.pitch, camera.heading, camera.altitude))
                try await Task.sleep(for: .seconds(1.0))
            }
        }
        Self.mark("aim end")
        window.isHidden = true
    }

    /// Second check, round 1 (2.12.2026, S1), second look: the first look (run 46886846399) found Apple's map flat (pitch
    /// 0) at 16,000 km and farther, still tilted at 8,000 km, and no farther away than 38,953 km on a 390 x 844 map. Where
    /// between 8,000 and 16,000 km it turns flat, and whether that and the farthest distance depend on the map's size (a
    /// second map of half the size). Each camera is set, then read back.
    func testHowFarAppleZooms() async throws {
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.windowLevel = .alert + 1
        let controller = UIViewController()
        controller.view = UIView(frame: window.bounds)
        controller.view.backgroundColor = .black
        let full = MKMapView(frame: window.bounds)
        let half = MKMapView(frame: CGRect(x: 0, y: 0, width: window.bounds.width / 2, height: window.bounds.height / 2))
        for map in [full, half] {
            map.preferredConfiguration = MKImageryMapConfiguration(elevationStyle: .realistic)
            map.delegate = self
            map.isUserInteractionEnabled = false
            controller.view.addSubview(map)
        }
        window.rootViewController = controller
        window.makeKeyAndVisible()
        Self.mark("zoom start")
        // Between München and Sydney, as the film's last picture of that trip.
        let center = CLLocationCoordinate2D(latitude: 12, longitude: 80)
        for distance in [8_500_000.0, 9_000_000, 9_500_000, 10_000_000, 11_000_000, 12_000_000, 13_000_000, 14_000_000, 15_000_000] {
            try await measure(full, center: center, distance: distance, pitch: 10)
        }
        for (distance, pitch) in [(9_000_000.0, 10.0), (12_000_000, 10), (60_000_000, 0)] {
            try await measure(half, center: center, distance: distance, pitch: pitch)
        }
        Self.mark("zoom end")
        window.isHidden = true
    }

    /// Sets the camera, waits until the map has drawn (at most 3 s), then notes what Apple made of it.
    private func measure(_ map: MKMapView, center: CLLocationCoordinate2D, distance: Double, pitch: Double) async throws {
        drawn = false
        map.setCamera(MKMapCamera(lookingAtCenter: center, fromDistance: distance, pitch: pitch, heading: 0), animated: false)
        let set = Date()
        while !drawn, Date().timeIntervalSince(set) < 3 { try await Task.sleep(for: .milliseconds(100)) }
        let waited = Date().timeIntervalSince(set)
        try await Task.sleep(for: .seconds(0.5))
        let camera = map.camera
        Self.mark(String(format: "ZOOM size=%.0fx%.0f wanted=%.0f pitch=%.0f got=%.0f gotPitch=%.1f drawn=%ld waited=%.1f", map.bounds.width,
                         map.bounds.height, distance, pitch, camera.centerCoordinateDistance, camera.pitch, drawn ? 1 : 0, waited))
    }

    nonisolated static func mark(_ what: String) { FilmProofTests.mark(what) }
}

extension FilmAimProofTests: @preconcurrency MKMapViewDelegate {
    func mapView(_ mapView: MKMapView, rendererFor overlay: any MKOverlay) -> MKOverlayRenderer {
        let renderer = MKPolylineRenderer(overlay: overlay)
        renderer.strokeColor = UIColor.magenta
        renderer.lineWidth = 3
        return renderer
    }

    func mapView(_ mapView: MKMapView, viewFor annotation: any MKAnnotation) -> MKAnnotationView? {
        let view = MKAnnotationView(annotation: annotation, reuseIdentifier: nil)
        let dot = UIView(frame: CGRect(x: 0, y: 0, width: 10, height: 10))
        dot.backgroundColor = .cyan
        dot.layer.cornerRadius = 5
        view.frame = dot.frame
        view.addSubview(dot)
        view.centerOffset = .zero
        return view
    }

    func mapViewWillStartRenderingMap(_ mapView: MKMapView) {
        drawn = false
    }

    func mapViewDidFinishRenderingMap(_ mapView: MKMapView, fullyRendered: Bool) {
        drawn = fullyRendered
    }
}

private extension GeoCoordinate {
    var aimProofPoint: CLLocationCoordinate2D { CLLocationCoordinate2D(latitude: latitude, longitude: longitude) }
}
