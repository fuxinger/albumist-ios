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

    /// Second check, round 1 (2.12.2026, S1): the last picture of a trip across half the globe lies up to 60,000 km away
    /// (`TripFlight.farthestFinaleDistance`). How far Apple's 3D satellite map lets the camera go, flat and tilted: each
    /// camera is set, drawn, then read back.
    func testHowFarAppleZooms() async throws {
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
        // `cameraZoomRange` is optional in the SDK (rec5 build failed on reading it as a value, run 46878566284).
        let range = map.cameraZoomRange.map { "\(Int($0.minCenterCoordinateDistance))...\(Int($0.maxCenterCoordinateDistance))" } ?? "none"
        Self.mark("zoom start size=\(Int(map.bounds.width))x\(Int(map.bounds.height)) range=\(range)")
        // Between München and Sydney, as the film's last picture of that trip.
        let center = CLLocationCoordinate2D(latitude: 12, longitude: 80)
        for distance in [2_000_000.0, 8_000_000, 16_000_000, 24_000_000, 32_000_000, 45_000_000, 60_000_000] {
            for pitch in [0.0, 25.0] {
                drawn = false
                map.setCamera(MKMapCamera(lookingAtCenter: center, fromDistance: distance, pitch: pitch, heading: 0), animated: false)
                let set = Date()
                while !drawn, Date().timeIntervalSince(set) < 8 { try await Task.sleep(for: .milliseconds(100)) }
                let waited = Date().timeIntervalSince(set)
                try await Task.sleep(for: .seconds(1.0))
                let camera = map.camera
                let top = map.convert(CGPoint(x: map.bounds.midX, y: map.bounds.height * 0.1), toCoordinateFrom: map)
                Self.mark(String(format: "ZOOM wanted=%.0f pitch=%.0f got=%.0f gotPitch=%.1f altitude=%.0f center=%.3f,%.3f top=%.3f,%.3f "
                                 + "drawn=%ld waited=%.1f", distance, pitch, camera.centerCoordinateDistance, camera.pitch, camera.altitude,
                                 camera.centerCoordinate.latitude, camera.centerCoordinate.longitude, top.latitude, top.longitude,
                                 drawn ? 1 : 0, waited))
            }
        }
        Self.mark("zoom end")
        window.isHidden = true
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
