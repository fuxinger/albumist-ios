import MapKit
import MetalKit
import SwiftUI
import UIKit
import AlbumistCore
import AlbumistMap
@testable import Albumist

/// The page „Weltkugel“ in a window over everything, for `EarthMapProofTests`: its globe, Apple's map over it, and what the proof says.
@MainActor
final class EarthMapProofStage {
    struct Missing: Error { let what: String }

    let window: UIWindow
    let app: AppModel
    let earth: EarthModel

    private init(window: UIWindow, app: AppModel, earth: EarthModel) {
        (self.window, self.app, self.earth) = (window, app, earth)
    }

    static func open() async throws -> EarthMapProofStage {
        guard let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first else { throw Missing(what: "scene") }
        let names: Set<String> = ["florenz", "rom", "lissabon", "wien", "paris", "kopenhagen"], app = PassportFixture.model(PassportFixture.count(only: names))
        let content = PassportFixture.earth(only: names), window = UIWindow(windowScene: scene)
        keepPhotos(of: content)
        window.windowLevel = .alert + 1
        window.rootViewController = UIHostingController(rootView: AnyView(FilmProofSlate(label: "start earth")))
        window.makeKeyAndVisible()
        try await Task.sleep(for: .seconds(1.5))
        let page = ScreenTabs(selected: 0) { EarthScreen(given: content) }.environment(app).environment(Purchases.shared).environment(\.scenePhase, .active)
        window.rootViewController = UIHostingController(rootView: page)
        var earth: EarthModel?
        for _ in 0..<100 where earth?.bloomed != true {
            try await Task.sleep(for: .milliseconds(200))
            earth = first(EarthMetalView.self, in: window).flatMap { ($0.delegate as? EarthRenderer)?.model }
        }
        guard let earth, earth.bloomed else { throw Missing(what: "globe: \(earth?.problem ?? "not drawn")") }
        let stage = EarthMapProofStage(window: window, app: app, earth: earth)
        try await stage.wait(3)
        return stage
    }

    /// The free photos stand for the made-up trips' own, at the sizes of the photos on the earth.
    private static func keepPhotos(of content: EarthContent) {
        let names = ["florenz": ["florenz", "siena-dom"], "lissabon": ["lissabon-tram", "lissabon-abend"], "paris": ["paris"], "kopenhagen": ["kopenhagen"],
                     "rom": ["montepulciano"], "wien": ["florenz-ponte-vecchio"]]
        for (part, stay) in PassportFixture.stays.enumerated() {
            guard let files = names[stay.trip] else { continue }
            let first = PassportFixture.stays.firstIndex { $0.trip == stay.trip } ?? part
            guard let photo = FilmProofTests.photo(named: files[min(part - first, files.count - 1)]) else { continue }
            for number in 0..<stay.days * stay.photosADay {
                for side in [EarthPins.Sizes.large.current, EarthPins.Sizes.large.other, EarthPins.Sizes.small.current, 134] {
                    let small = photo.preparingThumbnail(of: CGSize(width: side * 3 * photo.size.width / photo.size.height, height: side * 3)) ?? photo
                    ThumbnailCache.shared.keepThumbnail(small, for: AssetID("passport-\(stay.trip)-\(part)-\(number)"), side: side)
                }
            }
        }
    }

    func close() { window.isHidden = true }
    func wait(_ seconds: Double) async throws { try await Task.sleep(for: .seconds(seconds)) }
    func mark(_ what: String) { print("EARTH_PROOF \(what) unix_ms=\(Int((Date().timeIntervalSince1970 * 1_000).rounded()))") }

    var map: MKMapView? { Self.first(MKMapView.self, in: window) }

    static func first<View: UIView>(_ kind: View.Type, in view: UIView) -> View? {
        if let view = view as? View { return view }
        for inside in view.subviews { if let found = first(kind, in: inside) { return found } }
        return nil
    }

    // MARK: Globe against map

    struct Away: CustomStringConvertible {
        /// How far the map puts the place in the middle of the globe from there, and the farthest of nine places, in points.
        var middle: CGVector
        var most: Double
        /// A stretch of the globe on the map: 1 is as large.
        var scale: Double
        var apple: String
        var description: String {
            "middle=\(format(middle.dx)),\(format(middle.dy)) most=\(format(most)) scale=\(String(format: "%.4f", scale)) apple=\(apple)"
        }
        private func format(_ value: Double) -> String { String(format: "%.2f", value) }
    }

    func away() -> Away? {
        guard let map else { return nil }
        let frame = earth.motion.frame, view = earth.motion.view, side = min(frame.width, frame.bottom - frame.top) * 0.42
        func onMap(_ x: Double, _ y: Double) -> CGPoint? {
            view.place(at: .init(x: x, y: y)).map { map.convert($0.clCoordinate, toPointTo: map) }
        }
        let centre = view.centre
        guard let middle = onMap(centre.x, centre.y), let left = onMap(centre.x - side, centre.y),
              let right = onMap(centre.x + side, centre.y) else { return nil }
        var most = 0.0
        for x in [-side, 0, side] {
            for y in [-side, 0, side] {
                guard let point = onMap(centre.x + x, centre.y + y) else { continue }
                most = max(most, hypot(point.x - centre.x - x, point.y - centre.y - y))
            }
        }
        return Away(middle: CGVector(dx: middle.x - centre.x, dy: middle.y - centre.y), most: most,
                    scale: hypot(right.x - left.x, right.y - left.y) / (2 * side),
                    apple: "\(Int(map.camera.centerCoordinateDistance)),\(Int(map.camera.heading))")
    }

    /// The photos stand on the map where the globe has them, or would jump where the two meet.
    func markPins() {
        guard let map else { return mark("pins: no map") }
        let stands = map.annotations.compactMap { $0 as? EarthMapPin }.compactMap { pin -> String? in
            guard let shown = pin.look?.pin, let view = map.view(for: pin), let globe = earth.pins.pins.first(where: { $0.id == shown.id }) else { return nil }
            return String(format: "%.1f", hypot(view.center.x - globe.x, view.center.y - globe.y))
        }
        mark("pins globe=\(earth.pins.pins.count) map=\(stands.count) apart=\(stands.joined(separator: ","))")
    }

    /// Apple's name and link have to stand over the cards, and a finger has to reach what answers a tap on the link.
    func linkIsReached() -> Bool {
        guard let map, let surface = Self.first(EarthMetalView.self, in: window) else { return false }
        func found(_ view: UIView) -> [UIView] {
            view.subviews.flatMap { inside in
                (inside is UIControl || inside is UILabel || String(describing: type(of: inside)).contains("Attribution") ? [inside] : []) + found(inside)
            }
        }
        var isReached = false
        for part in found(map) where !part.isHidden {
            let place = part.convert(part.bounds, to: surface), hit = surface.hitTest(CGPoint(x: place.midX, y: place.midY), with: nil)
            var answers: [String] = [], next = hit
            while let view = next, view !== surface {
                let recognizers = (view.gestureRecognizers ?? []).filter { $0.isEnabled }
                answers.append("\(type(of: view))(\(recognizers.map { "\(type(of: $0))" }.joined(separator: " ")))")
                if view is UIControl || recognizers.contains(where: { $0 is UITapGestureRecognizer }) { isReached = true }
                next = view.superview
            }
            mark("link \(type(of: part)) frame=\(Int(place.minX)),\(Int(place.minY)),\(Int(place.width)),\(Int(place.height)) "
                 + "cards from \(Int(earth.motion.frame.bottom)) own=\(part.gestureRecognizers?.count ?? 0) reached=\(answers.joined(separator: ">"))")
        }
        return isReached
    }

    // MARK: Fingers

    /// Two fingers at `point` that zoom until the earth is `radius` large, and turn, in `seconds`.
    func pinch(to radius: Double, turning: Double = 0, at point: EarthView.Point, seconds: Double) async throws {
        let from = earth.motion.aim.radius, began = CACurrentMediaTime(), gaps = EarthMapProofGaps()
        mark("pinch from=\(Int(from)) to=\(Int(radius))")
        earth.touched()
        earth.gripped(at: point)
        while true {
            let share = min(1, (CACurrentMediaTime() - began) / seconds), smooth = share * share * (3 - 2 * share)
            earth.held(at: point, scale: pow(radius / from, smooth), rotation: turning * smooth)
            if share == 1 { break }
            try await Task.sleep(for: .milliseconds(12))
        }
        earth.endGrip()
        mark("pinch done landing=\(earth.landing) heading=\(Int(earth.heading)) \(gaps.stop())")
    }
}

/// How long the main thread left out pictures: only the longest gap counts, a simulator's rate says nothing about an iPhone's.
@MainActor
final class EarthMapProofGaps: NSObject {
    private var link: CADisplayLink?
    private var last: CFTimeInterval?
    private var longest = 0.0
    private var count = 0

    override init() {
        super.init()
        link = CADisplayLink(target: self, selector: #selector(step(_:)))
        link?.add(to: .main, forMode: .common)
    }

    @objc private func step(_ link: CADisplayLink) {
        let now = CACurrentMediaTime()
        if let last { longest = max(longest, now - last) }
        (last, count) = (now, count + 1)
    }

    func stop() -> String {
        link?.invalidate()
        return "steps=\(count) longest gap=\(Int(longest * 1_000)) ms"
    }
}
