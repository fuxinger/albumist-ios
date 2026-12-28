import MapKit
import SwiftUI
import UIKit
import AlbumistCore
import AlbumistMap

/// A look at Apple's map before a film is built for it (22.12.2026): still pictures of places from planned cameras, how long each
/// took, and a few moving cameras over the live map. The film box plays it instead of the film when the run names the probe
/// `look` (`FilmBox.probe`). Each picture's number stands in the film clock's strip, so a script finds it in the recording.
@MainActor
enum FilmBoxLook {
    struct Still {
        var name: String
        var at: GeoCoordinate
        var distance: Double
        var pitch: Double
        var heading: Double
        /// How much larger than the screen the picture is taken, by its size in points or by its scale.
        var larger = 1.0
        var scale = 1.0
    }

    struct Way {
        var name: String
        var at: GeoCoordinate
        /// Second, distance, tilt and direction.
        var keys: [(t: Double, distance: Double, pitch: Double, heading: Double)]
    }

    private static func place(_ latitude: Double, _ longitude: Double) -> GeoCoordinate { GeoCoordinate(latitude: latitude, longitude: longitude) }

    /// The places the own film world is laid beside (A231): the same camera draws them there. Only for a blind comparison, never shown.
    static let stills: [Still] = [
        Still(name: "bora-otemanu", at: place(-16.50161, -151.73327), distance: 6_000, pitch: 68, heading: 320),
        Still(name: "bora-matira", at: place(-16.53585, -151.74087), distance: 2_600, pitch: 64, heading: 10),
        Still(name: "bora-bungalows", at: place(-16.53271, -151.73229), distance: 2_000, pitch: 62, heading: 40),
        Still(name: "bora-insel", at: place(-16.50222, -151.73847), distance: 17_000, pitch: 52, heading: 0),
        Still(name: "bora-flughafen", at: place(-16.44446, -151.75383), distance: 3_200, pitch: 62, heading: 150),
        Still(name: "bora-motu", at: place(-16.48436, -151.70112), distance: 2_600, pitch: 64, heading: 235),
        Still(name: "zermatt-dorf", at: place(46.0207, 7.7491), distance: 3_200, pitch: 70, heading: 232),
        Still(name: "zermatt-nah", at: place(46.0207, 7.7491), distance: 1_300, pitch: 62, heading: 225),
        Still(name: "zermatt-matterhorn", at: place(45.97655, 7.65845), distance: 6_500, pitch: 68, heading: 240),
        Still(name: "zermatt-gornergrat", at: place(45.9833, 7.7850), distance: 4_500, pitch: 68, heading: 255),
        Still(name: "zermatt-tal", at: place(46.0113, 7.7455), distance: 14_000, pitch: 55, heading: 205),
        Still(name: "zermatt-hang", at: place(46.0053, 7.7235), distance: 2_600, pitch: 64, heading: 215),
        Still(name: "florenz-dom", at: place(43.7731, 11.2560), distance: 2_000, pitch: 64, heading: 330),
        Still(name: "new-york", at: place(40.7484, -73.9857), distance: 3_000, pitch: 62, heading: 200),
        Still(name: "santorin", at: place(36.4618, 25.3753), distance: 2_500, pitch: 64, heading: 100),
        Still(name: "rom", at: place(41.8902, 12.4922), distance: 1_800, pitch: 62, heading: 320),
        Still(name: "sossusvlei", at: place(-24.7592, 15.2920), distance: 5_000, pitch: 64, heading: 60),
        Still(name: "toskana", at: place(43.0767, 11.6789), distance: 4_000, pitch: 64, heading: 200),
    ]

    static let ways: [Way] = []

    static func run() async throws {
        guard let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first else { throw FilmBoxMissing(line: #line) }
        let window = UIWindow(windowScene: scene)
        window.windowLevel = .alert + 1
        window.rootViewController = UIViewController()
        window.makeKeyAndVisible()
        let strip = FilmClockStrip()
        let picture = UIImageView(frame: window.bounds)
        picture.contentMode = .scaleAspectFill
        picture.backgroundColor = .black
        window.rootViewController?.view.addSubview(picture)
        window.addSubview(strip)
        for (index, still) in stills.enumerated() {
            let began = CACurrentMediaTime()
            let image = await taken(still, size: window.bounds.size, scale: scene.screen.scale)
            let seconds = CACurrentMediaTime() - began
            picture.image = image
            strip.show(Double(index))
            FilmProofTests.mark(String(format: "LOOK still=%ld taken=%d ms=%.0f px=%.0fx%.0f d=%.0f p=%.0f h=%.0f larger=%.1f scale=%.1f mem=%ld name=%@",
                                       index, image == nil ? 0 : 1, seconds * 1_000, (image?.size.width ?? 0) * (image?.scale ?? 0),
                                       (image?.size.height ?? 0) * (image?.scale ?? 0), still.distance, still.pitch, still.heading, still.larger, still.scale,
                                       FilmMemory.megabytes() ?? 0, still.name))
            try await Task.sleep(for: .seconds(1.2))
        }
        picture.removeFromSuperview()
        for (index, way) in ways.enumerated() {
            let flight = FilmBoxLookFlight(way: way, frame: window.bounds)
            window.rootViewController?.view.addSubview(flight.map)
            await flight.play { strip.show(100 + Double(index) * 12 + $0) }
            flight.map.removeFromSuperview()
        }
        window.isHidden = true
    }

    private static func taken(_ still: Still, size: CGSize, scale: Double) async -> UIImage? {
        let options = MKMapSnapshotter.Options()
        options.camera = camera(still.at, still.distance, still.pitch, still.heading)
        options.size = CGSize(width: size.width * still.larger, height: size.height * still.larger)
        options.scale = scale * still.scale
        options.preferredConfiguration = MKImageryMapConfiguration(elevationStyle: .realistic)
        let snapshotter = MKMapSnapshotter(options: options)
        let answer = FilmFirstAnswer<UIImage?>()
        return await withCheckedContinuation { continuation in
            answer.wait(continuation)
            snapshotter.start(with: .global(qos: .userInitiated)) { snapshot, _ in answer.give(snapshot?.image) }
            Task { @MainActor in
                try? await Task.sleep(for: .seconds(25))
                if answer.give(nil) { snapshotter.cancel() }
            }
        }
    }

    static func camera(_ at: GeoCoordinate, _ distance: Double, _ pitch: Double, _ heading: Double) -> MKMapCamera {
        MKMapCamera(lookingAtCenter: CLLocationCoordinate2D(latitude: at.latitude, longitude: at.longitude), fromDistance: distance, pitch: CGFloat(pitch),
                    heading: (heading + 360).truncatingRemainder(dividingBy: 360))
    }
}

/// One moving camera over Apple's live map: it waits until the first view stands drawn (8 s at most), then flies.
@MainActor
final class FilmBoxLookFlight: NSObject, MKMapViewDelegate {
    let map: MKMapView
    private let way: FilmBoxLook.Way
    private var drawn = false
    private var link: CADisplayLink?
    private var began = 0.0
    private var show: ((Double) -> Void)?
    private var frames = 0

    init(way: FilmBoxLook.Way, frame: CGRect) {
        self.way = way
        map = MKMapView(frame: frame)
        super.init()
        map.preferredConfiguration = MKImageryMapConfiguration(elevationStyle: .realistic)
        map.showsCompass = false
        map.delegate = self
        map.camera = camera(at: 0)
    }

    func mapViewDidFinishRenderingMap(_ mapView: MKMapView, fullyRendered: Bool) {
        if fullyRendered { drawn = true }
    }

    func play(_ show: @escaping (Double) -> Void) async {
        let asked = CACurrentMediaTime()
        while !drawn, CACurrentMediaTime() - asked < 8 { try? await Task.sleep(for: .milliseconds(50)) }
        FilmProofTests.mark(String(format: "LOOK way=%@ first drawn=%d ms=%.0f", way.name, drawn ? 1 : 0, (CACurrentMediaTime() - asked) * 1_000))
        self.show = show
        began = CACurrentMediaTime()
        // Half the pace, as the film's recording (`FilmProofTests.slowly`).
        let link = CADisplayLink(target: self, selector: #selector(step))
        link.add(to: .main, forMode: .common)
        self.link = link
        try? await Task.sleep(for: .seconds((way.keys.last?.t ?? 0) * 2 + 0.3))
        link.invalidate()
        let reached = map.camera
        FilmProofTests.mark(String(format: "LOOK way=%@ frames=%ld mem=%ld apple=%.0f,%.1f,%.1f", way.name, frames, FilmMemory.megabytes() ?? 0,
                                   reached.centerCoordinateDistance, Double(reached.pitch), reached.heading))
    }

    @objc private func step() {
        let t = (CACurrentMediaTime() - began) / 2
        map.camera = camera(at: t)
        frames += 1
        show?(min(t, way.keys.last?.t ?? 0))
    }

    private func camera(at t: Double) -> MKMapCamera {
        let next = way.keys.firstIndex { $0.t >= t } ?? way.keys.count - 1, a = way.keys[max(next - 1, 0)], b = way.keys[next]
        let x = b.t > a.t ? min(max((t - a.t) / (b.t - a.t), 0), 1) : 1, share = x * x * (3 - 2 * x)
        return FilmBoxLook.camera(way.at, exp(log(a.distance) + (log(b.distance) - log(a.distance)) * share), a.pitch + (b.pitch - a.pitch) * share,
                                  a.heading + (b.heading - a.heading) * share)
    }
}
