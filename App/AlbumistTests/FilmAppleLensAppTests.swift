import CoreLocation
import MapKit
import Testing
import UIKit
@testable import Albumist
import AlbumistCore
import AlbumistMap

/// Apple's map shows places where the film's lens for it says (`FilmLens.apple`): the pictures of the ground lie on the map by
/// that lens. Until 22.12.2026 they lay 14 points too high and 4 % too large, and everything showed twice at each landing; a new
/// iOS may change its lens. On the iPhone 18 Pro 1.4 to 2.9 points off at the farthest of five spots (Mac run 51034966685: the
/// film's Earth is a sphere, Apple's is not); by the plan's lens more than 14 everywhere.
@MainActor
@Suite("Trip film: Apple's map shows places where the film's lens for it says")
struct FilmAppleLensAppTests {
    @Test func placesShowWhereTheLensSays() throws {
        let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        let map = MKMapView(frame: window.bounds)
        map.preferredConfiguration = MKImageryMapConfiguration(elevationStyle: .realistic)
        window.addSubview(map)
        window.isHidden = false
        defer { window.isHidden = true }
        map.layoutIfNeeded()
        let middle = Double(map.safeAreaInsets.top - map.safeAreaInsets.bottom) / 2
        let lens = FilmLens(width: Double(map.bounds.width), height: Double(map.bounds.height), below: middle).apple
        for (distance, pitch) in [(392_889.0, 0.0), (20_800, 33), (3_200, 33), (2_000, 33), (1_500, 48), (349, 48)] {
            let camera = FilmCamera(center: GeoCoordinate(latitude: 43.3183, longitude: 11.3314), distance: distance, pitch: pitch, heading: 40)
            map.setCamera(MKMapCamera(lookingAtCenter: CLLocationCoordinate2D(latitude: camera.center.latitude, longitude: camera.center.longitude),
                                      fromDistance: distance, pitch: CGFloat(pitch), heading: camera.heading), animated: false)
            map.layoutIfNeeded()
            var farthest = 0.0, spots = ""
            for (x, y) in [(0.5, 0.5), (0.15, 0.3), (0.85, 0.3), (0.15, 0.8), (0.85, 0.8)] {
                let at = CGPoint(x: x * lens.width, y: y * lens.height)
                let place = try #require(lens.ground(x: Double(at.x), y: Double(at.y), camera: camera))
                let shown = map.convert(CLLocationCoordinate2D(latitude: place.latitude, longitude: place.longitude), toPointTo: map)
                farthest = max(farthest, hypot(Double(shown.x - at.x), Double(shown.y - at.y)))
                spots += String(format: " %+.1f,%+.1f", Double(shown.x - at.x), Double(shown.y - at.y))
            }
            print(String(format: "FILM_LENS distance=%.0f pitch=%.0f middle=%.1f height=%.0f off=%.2f", distance, pitch, middle, lens.height, farthest)
                + spots)
            #expect(farthest < 4, "\(farthest) points off from \(distance) m at \(pitch)°")
        }
    }
}
