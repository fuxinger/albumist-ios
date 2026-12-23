import MapKit
import UIKit
import AlbumistCore
import AlbumistMap

/// How Apple's map looks at seven places, before the film is built on it (A193, 23.12.2026): which of them Apple has with its
/// houses standing up, how flat the view can go, and how near it stays sharp. Fuchs liked one scene of the test film, the dusk over
/// Florence, the only place of the sample trip with houses in 3D so far. Two places are neither in Italy nor large: a film must look
/// good there too. The film box plays it instead of the film when the run names the probe `places` (`FilmBox.probe`).
///
/// For each view: a black sheet with its name while the live map loads, then the live map turning slowly for 4 s, then the same view as
/// a still picture for 1 s. A still that is missing, black or of one colour makes the run red.
@MainActor
enum FilmBoxPlaces {
    struct Place {
        var name: String
        var at: GeoCoordinate
        var heading: Double
    }

    struct Look {
        var name: String
        var distance: Double
        var pitch: Double
    }

    private static func place(_ latitude: Double, _ longitude: Double) -> GeoCoordinate { GeoCoordinate(latitude: latitude, longitude: longitude) }

    static let places = [
        Place(name: "florenz", at: place(43.7731, 11.2560), heading: 20), Place(name: "siena", at: place(43.3180, 11.3300), heading: 330),
        Place(name: "san-gimignano", at: place(43.4677, 11.0432), heading: 20), Place(name: "montepulciano", at: place(43.0925, 11.7808), heading: 330),
        Place(name: "lucca", at: place(43.8437, 10.5066), heading: 20), Place(name: "hallstatt", at: place(47.5622, 13.6493), heading: 200),
        Place(name: "greetsiel", at: place(53.5017, 7.0986), heading: 330),
    ]

    /// The tilt is more than Apple allows: the map takes its own steepest one, which the marks name. The first two come first at every
    /// place, so a run that is cut off has them.
    static let looks = [
        Look(name: "flach", distance: 1_250, pitch: 85), Look(name: "tief", distance: 500, pitch: 85),
        Look(name: "weit", distance: 4_000, pitch: 85), Look(name: "ganz-tief", distance: 260, pitch: 85),
    ]

    /// Ends before the recording is cut off (11 minutes, mac-proof.yml).
    static let longest = 590.0

    static func run() async throws {
        guard let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first else { throw FilmBoxMissing(line: #line) }
        let window = UIWindow(windowScene: scene), root = UIViewController(), began = CACurrentMediaTime()
        window.windowLevel = .alert + 1
        window.rootViewController = root
        window.makeKeyAndVisible()
        root.view.backgroundColor = .black
        let sheet = UILabel(frame: window.bounds)
        sheet.backgroundColor = .black
        sheet.textColor = .white
        sheet.textAlignment = .center
        sheet.font = .systemFont(ofSize: 30)
        let picture = UIImageView(frame: window.bounds)
        picture.contentMode = .scaleAspectFill
        var number = 0
        for look in looks {
            for place in places {
                let name = "\(place.name) \(look.name)"
                guard CACurrentMediaTime() - began < longest else {
                    FilmBoxChecks.failures.append("no time left for \(name)")
                    continue
                }
                sheet.text = name
                let live = FilmBoxPlaceView(place: place, look: look, frame: window.bounds)
                root.view.addSubview(live.map)
                root.view.addSubview(sheet)
                // Apple's first pictures after a start take more than 10 s in the simulator.
                let waited = await live.ready(atMost: number == 0 ? 60 : 20)
                sheet.removeFromSuperview()
                await live.turn()
                let reached = live.map.camera
                let still = await stood(reached, size: window.bounds.size, scale: scene.screen.scale)
                picture.image = still.image
                root.view.addSubview(picture)
                try await Task.sleep(for: .seconds(1))
                picture.removeFromSuperview()
                live.map.removeFromSuperview()
                let view = String(format: "FILM_PLACE n=%ld name=%@-%@ at=%.0f drawn=%d waited=%.1f", number, place.name, look.name,
                                  CACurrentMediaTime() - began, live.isDrawn ? 1 : 0, waited)
                let seen = String(format: "still=%@ tries=%ld bright=%.0f spread=%.0f", still.isGood ? "good" : "BAD", still.tries, still.light.bright,
                                  still.light.spread)
                let camera = String(format: "apple=%.0f,%.1f,%.1f", reached.centerCoordinateDistance, Double(reached.pitch), reached.heading)
                FilmProofTests.mark("\(view) \(seen) \(camera)")
                if !still.isGood { FilmBoxChecks.failures.append("\(name): no picture (bright \(Int(still.light.bright)), spread \(Int(still.light.spread)))") }
                number += 1
            }
        }
        window.isHidden = true
    }

    struct Still {
        var image: UIImage?
        var light = Light()
        var tries = 0
        var isGood: Bool { image != nil && light.bright > 12 && light.spread > 5 }
    }

    /// The mean brightness of a picture and how far it varies, 0 to 255: black or one colour has a spread near 0.
    struct Light {
        var bright = 0.0
        var spread = 0.0
    }

    private static func stood(_ camera: MKMapCamera, size: CGSize, scale: Double) async -> Still {
        var still = Still()
        while !still.isGood, still.tries < 3 {
            still.tries += 1
            still.image = await taken(camera, size: size, scale: scale)
            still.light = still.image.map(light) ?? Light()
        }
        return still
    }

    private static func taken(_ camera: MKMapCamera, size: CGSize, scale: Double) async -> UIImage? {
        let options = MKMapSnapshotter.Options()
        options.camera = camera
        options.size = size
        options.scale = scale
        options.preferredConfiguration = MKImageryMapConfiguration(elevationStyle: .realistic)
        let snapshotter = MKMapSnapshotter(options: options)
        let answer = FilmFirstAnswer<UIImage?>()
        return await withCheckedContinuation { continuation in
            answer.wait(continuation)
            snapshotter.start(with: .global(qos: .userInitiated)) { snapshot, _ in answer.give(snapshot?.image) }
            Task { @MainActor in
                try? await Task.sleep(for: .seconds(20))
                if answer.give(nil) { snapshotter.cancel() }
            }
        }
    }

    private static func light(_ image: UIImage) -> Light {
        let side = 48
        var grey = [UInt8](repeating: 0, count: side * side)
        let isDrawn = grey.withUnsafeMutableBytes { bytes in
            guard let context = CGContext(data: bytes.baseAddress, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side,
                                          space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue),
                  let picture = image.cgImage else { return false }
            context.draw(picture, in: CGRect(x: 0, y: 0, width: side, height: side))
            return true
        }
        guard isDrawn else { return Light() }
        let mean = grey.reduce(0.0) { $0 + Double($1) } / Double(grey.count)
        let square = grey.reduce(0.0) { $0 + (Double($1) - mean) * (Double($1) - mean) } / Double(grey.count)
        return Light(bright: mean, spread: square.squareRoot())
    }
}

/// One view on Apple's live map: it waits until the map stands drawn, then turns slowly, so what stands up moves against the ground.
@MainActor
final class FilmBoxPlaceView: NSObject, MKMapViewDelegate {
    static let seconds = 4.0
    static let degrees = 16.0
    let map: MKMapView
    private(set) var isDrawn = false
    private let place: FilmBoxPlaces.Place
    private let look: FilmBoxPlaces.Look
    private var link: CADisplayLink?
    private var began = 0.0

    init(place: FilmBoxPlaces.Place, look: FilmBoxPlaces.Look, frame: CGRect) {
        self.place = place
        self.look = look
        map = MKMapView(frame: frame)
        super.init()
        map.preferredConfiguration = MKImageryMapConfiguration(elevationStyle: .realistic)
        map.showsCompass = false
        map.isUserInteractionEnabled = false
        map.delegate = self
        map.camera = camera(at: 0)
    }

    func mapViewDidFinishRenderingMap(_ mapView: MKMapView, fullyRendered: Bool) {
        if fullyRendered { isDrawn = true }
    }

    /// Two seconds more after Apple calls the map drawn: its houses come after the ground.
    func ready(atMost longest: Double) async -> Double {
        let asked = CACurrentMediaTime()
        while !isDrawn, CACurrentMediaTime() - asked < longest { try? await Task.sleep(for: .milliseconds(100)) }
        try? await Task.sleep(for: .seconds(2))
        return CACurrentMediaTime() - asked
    }

    func turn() async {
        began = CACurrentMediaTime()
        let link = CADisplayLink(target: self, selector: #selector(step))
        link.add(to: .main, forMode: .common)
        self.link = link
        try? await Task.sleep(for: .seconds(Self.seconds))
        link.invalidate()
        self.link = nil
    }

    @objc private func step() {
        map.camera = camera(at: min((CACurrentMediaTime() - began) / Self.seconds, 1))
    }

    private func camera(at share: Double) -> MKMapCamera {
        FilmBoxLook.camera(place.at, look.distance, look.pitch, place.heading + (share - 0.5) * Self.degrees)
    }
}
