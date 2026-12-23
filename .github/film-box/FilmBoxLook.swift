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

    static let florenceBridge = place(43.7680, 11.2531), florenceArno = place(43.7700, 11.2497), florenceDome = place(43.7731, 11.2560)
    static let sienaDome = place(43.3177, 11.3289), sienaSquare = place(43.3183, 11.3314)

    static let stills: [Still] = {
        var all: [Still] = []
        // Which of these towns Apple has in 3D: once from straight above, once tilted.
        let towns: [(String, GeoCoordinate)] = [
            ("siena-dom", sienaDome), ("siena-campo", sienaSquare), ("san-gimignano", place(43.4677, 11.0432)), ("montepulciano", place(43.0925, 11.7808)),
            ("montalcino", place(43.0580, 11.4890)), ("lucca", place(43.8430, 10.5050)), ("pisa", place(43.7230, 10.3966)),
            ("arezzo", place(43.4634, 11.8796)), ("florenz", florenceDome),
        ]
        for (name, at) in towns {
            all.append(Still(name: "\(name) oben", at: at, distance: 1_000, pitch: 0, heading: 330))
            all.append(Still(name: "\(name) schraeg", at: at, distance: 1_000, pitch: 55, heading: 330))
        }
        for distance in [600.0, 800, 1_000] {
            for pitch in [60.0, 67] { all.append(Still(name: "florenz-bruecke", at: florenceBridge, distance: distance, pitch: pitch, heading: 27)) }
        }
        for heading in [10.0, 45, 255] { all.append(Still(name: "florenz-bruecke", at: florenceBridge, distance: 800, pitch: 65, heading: heading)) }
        for heading in [285.0, 300] { all.append(Still(name: "florenz-arno", at: florenceArno, distance: 700, pitch: 66, heading: heading)) }
        for heading in [330.0, 30] { all.append(Still(name: "florenz-dom", at: florenceDome, distance: 700, pitch: 66, heading: heading)) }
        for (distance, pitch) in [(1_000.0, 45.0), (1_450, 45), (1_450, 55), (2_000, 50)] {
            all.append(Still(name: "siena-flach", at: sienaDome, distance: distance, pitch: pitch, heading: 326))
        }
        // The land around in a flight: the same view in the screen's size, larger in points, and with a larger scale.
        for (larger, scale) in [(1.0, 1.0), (1.5, 1.0), (2, 1.0), (1, 1.5), (1, 2.0)] {
            all.append(Still(name: "umland-siena", at: place(43.2415, 11.3781), distance: 25_311, pitch: 33, heading: 316, larger: larger, scale: scale))
            all.append(Still(name: "umland-florenz", at: place(43.6459, 11.1672), distance: 29_994, pitch: 33, heading: 3, larger: larger, scale: scale))
        }
        return all
    }()

    static let ways: [Way] = [
        // Down to the bridge and round it, as planned, and nearer.
        Way(name: "florenz-landung", at: florenceBridge, keys: [(0, 3_200, 33, 15), (3, 850, 64, 24), (8, 780, 66, 66)]),
        Way(name: "florenz-tief", at: florenceBridge, keys: [(0, 1_250, 60, 5), (2, 560, 67, 12), (7, 520, 68, 52)]),
        Way(name: "florenz-dom", at: florenceDome, keys: [(0, 1_250, 60, 330), (2, 700, 66, 335), (7, 660, 67, 375)]),
        Way(name: "siena-flach", at: sienaDome, keys: [(0, 2_400, 40, 316), (2, 1_300, 50, 326), (6, 1_200, 52, 356)]),
    ]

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
            try await Task.sleep(for: .seconds(0.45))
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
                try? await Task.sleep(for: .seconds(15))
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
