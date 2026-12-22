import MapKit
import SwiftUI
import Synchronization
import UIKit
import AlbumistCore
import AlbumistMap

/// MainActor-isolated, cancellation-safe 3D Flyover / LookAround probe (`<= 650 ms` hard wall-clock budget, explicit
/// `MKLookAroundSceneRequest.cancel()`, timeouts excluded from cache (`K1`), selective urban showcase picking (`O3`)).
@MainActor
enum FilmLookAroundProbe {
    private enum Outcome: Sendable {
        case available
        case unavailable
        case timedOut
    }

    private static var cache: [String: Bool] = [:]
    static let hardTimeout: Duration = .milliseconds(650)

    private static func key(for coordinate: GeoCoordinate) -> String {
        String(format: "%.3f,%.3f", coordinate.latitude, coordinate.longitude)
    }

    /// Selects at most 1–2 showcase stops for close-up 3D orbit (`O3`), keeping rural intermediate stops and the final
    /// stop before a multi-stop regional `.rise` at smooth skyline height so VectorKit VRAM tiles do not thrash.
    static func candidateIndices(
        stops: [TripFlight.Stop],
        passing: Set<Int>,
        highlight: Int?
    ) -> [Int] {
        let landings = stops.indices.filter { !passing.contains($0) }
        guard !landings.isEmpty else { return [] }
        if stops.count <= 3 {
            return Array(landings.prefix(2))
        }
        let nonFinal = landings.filter { $0 < stops.count - 1 }
        var picked: [Int] = []
        if let highlight, nonFinal.contains(highlight) {
            picked.append(highlight)
        }
        if picked.isEmpty, let mid = nonFinal.dropFirst().first ?? nonFinal.first {
            picked.append(mid)
        }
        return Array(picked.prefix(1))
    }

    static func enrich(
        stops: [TripFlight.Stop],
        passing: Set<Int>,
        highlight: Int?,
        enabled: Bool
    ) async -> [TripFlight.Stop] {
        guard enabled, !stops.isEmpty else { return stops }
        let candidates = candidateIndices(stops: stops, passing: passing, highlight: highlight)
        guard !candidates.isEmpty else { return stops }

        var detailed: Set<Int> = []
        for index in candidates {
            guard !Task.isCancelled else { break }
            let target = stops[index].focusCoordinate
            let cacheKey = key(for: target)
            if let cached = cache[cacheKey] {
                if cached { detailed.insert(index) }
                continue
            }
            switch await probeSingleWithHardTimeout(target) {
            case .available:
                cache[cacheKey] = true
                detailed.insert(index)
            case .unavailable:
                cache[cacheKey] = false
            case .timedOut:
                break
            }
        }
        guard !detailed.isEmpty else { return stops }
        return stops.enumerated().map { idx, stop in
            var copy = stop
            copy.hasDetailed3D = detailed.contains(idx)
            return copy
        }
    }

    private static func probeSingleWithHardTimeout(_ coordinate: GeoCoordinate) async -> Outcome {
        guard coordinate.isPlausible else { return .unavailable }
        // The exact place, on purpose (Fuchs 21.12.2026: „Nein, er soll schon genau sein. Wird später evtl gebaucht“); only
        // the coordinate goes to Apple's Look Around service, never a photo or a name (docs/PRIVACY.md, second check B2).
        let cl = CLLocationCoordinate2D(latitude: coordinate.latitude, longitude: coordinate.longitude)
        let request = MKLookAroundSceneRequest(coordinate: cl)
        let answer = FilmFirstAnswer<Outcome>()
        return await withCheckedContinuation { continuation in
            answer.wait(continuation)
            // An error (offline, Apple's server) is no answer: only a place without a scene is remembered as such (K1).
            request.getSceneWithCompletionHandler { scene, error in
                answer.give(scene != nil ? .available : error == nil ? .unavailable : .timedOut)
            }
            Task { @MainActor in
                try? await Task.sleep(for: hardTimeout)
                // The time limit really ends the request: a cancelled Swift task does not reach Apple's completion
                // handler (second check M6).
                if answer.give(.timedOut) { request.cancel() }
            }
        }
    }
}

/// The trip's last view as one soft picture (`MKMapSnapshotter`), taken in the background once the film runs (`M6`):
/// `FilmSnapshotGroundLayer` lays it over ground Apple's map has not drawn yet. Kept for „Nochmal“ (one trip, `M3c`),
/// gone on close and on `MemoryPressure`.
@MainActor @Observable
final class FilmSnapshotGround {
    static let shared = FilmSnapshotGround()

    struct Overview: Sendable {
        let image: UIImage
        let picture: FilmOverviewBridge.Picture
    }

    /// The picture is for the film's end: it may take its time (2 s were too short in the recording of 22.12.2026, and
    /// nothing asked again: the grey stayed).
    static let timeLimit: Duration = .seconds(20)

    private(set) var overview: Overview?
    @ObservationIgnored private var cachedKey: String?
    @ObservationIgnored private var activeSnapshotter: MKMapSnapshotter?
    @ObservationIgnored private var activeTask: Task<Void, Never>?

    private init() {
        MemoryPressure.shared.register("filmSnapshot", owner: self) { $0.clear() }
    }

    func clear() {
        activeTask?.cancel()
        activeTask = nil
        activeSnapshotter?.cancel()
        activeSnapshotter = nil
        overview = nil
        cachedKey = nil
    }

    /// Asks for the picture unless it is there or on its way: once the film runs, and again at each landing.
    func schedule(last: FilmCamera, lens: FilmLens, drawn: Bool) {
        guard let ground = FilmOverviewBridge.ground(of: last, lens: lens) else { return }
        let key = String(format: "%@:%.3f,%.3f,%.0f:%.0fx%.0f", drawn ? "d" : "s", ground.center.latitude, ground.center.longitude,
                         ground.width, lens.width, lens.height)
        if cachedKey == key, overview != nil { return }
        if cachedKey != key {
            cachedKey = key
            overview = nil
        }
        guard activeTask == nil else { return }
        activeTask = Task { @MainActor [weak self] in
            guard let self else { return }
            defer { self.activeTask = nil }
            await self.capture(ground, key: key, lens: lens, drawn: drawn)
        }
    }

    private func capture(_ ground: FilmOverviewBridge.Ground, key: String, lens: FilmLens, drawn: Bool) async {
        activeSnapshotter?.cancel()
        let center = CLLocationCoordinate2D(latitude: ground.center.latitude, longitude: ground.center.longitude)
        let options = MKMapSnapshotter.Options()
        options.region = MKCoordinateRegion(center: center, latitudinalMeters: ground.height, longitudinalMeters: ground.width)
        options.size = CGSize(width: lens.width, height: lens.height)
        // One pixel per point: shown larger it is soft by itself, needs no blur on every frame and few tiles.
        options.scale = 1
        if drawn {
            let cfg = MKStandardMapConfiguration(elevationStyle: .realistic, emphasisStyle: .muted)
            cfg.pointOfInterestFilter = .excludingAll
            options.preferredConfiguration = cfg
            options.traitCollection = UITraitCollection(userInterfaceStyle: .light)
        } else {
            options.preferredConfiguration = MKImageryMapConfiguration(elevationStyle: .realistic)
        }

        let snapshotter = MKMapSnapshotter(options: options)
        activeSnapshotter = snapshotter
        let answer = FilmFirstAnswer<Overview?>()
        let taken: Overview? = await withCheckedContinuation { continuation in
            answer.wait(continuation)
            snapshotter.start(with: .global(qos: .userInitiated)) { snapshot, _ in
                answer.give(snapshot.flatMap { Self.overview($0, center: ground.center) })
            }
            Task { @MainActor in
                try? await Task.sleep(for: Self.timeLimit)
                // A cancelled Swift task does not stop the snapshotter: the time limit cancels it (second check M6).
                if answer.give(nil) { snapshotter.cancel() }
            }
        }
        if activeSnapshotter === snapshotter { activeSnapshotter = nil }
        if let taken, cachedKey == key { overview = taken }
    }

    /// The picture with its size and scale as Apple drew them (the region asked for is only fitted into it).
    nonisolated private static func overview(_ snapshot: MKMapSnapshotter.Snapshot, center: GeoCoordinate) -> Overview? {
        let image = snapshot.image
        let north = GeoCoordinate(latitude: center.latitude + 0.05, longitude: center.longitude)
        let middle = snapshot.point(for: CLLocationCoordinate2D(latitude: center.latitude, longitude: center.longitude))
        let above = snapshot.point(for: CLLocationCoordinate2D(latitude: north.latitude, longitude: north.longitude))
        let points = Double(hypot(above.x - middle.x, above.y - middle.y))
        guard points.isFinite, points > 0.01 else { return nil }
        return Overview(image: image.preparingForDisplay() ?? image,
                        picture: .init(center: center, width: Double(image.size.width), height: Double(image.size.height),
                                       metersPerPoint: GeoMath.distance(center, north) / points))
    }
}

/// Retains at most ONE warm `MKMapView` strictly across „Nochmal“ replays (`forReplay == true`) and purges immediately
/// on film close or iOS `MemoryPressure` (`M3a`, `M3b`, `O8`, `K4`).
@MainActor
final class FilmWarmMapPool {
    static let shared = FilmWarmMapPool()

    private var warmView: MKMapView?

    private init() {
        MemoryPressure.shared.register("filmWarmMap", owner: self) { $0.purge() }
    }

    func acquire(size: CGSize) -> MKMapView {
        if let view = warmView {
            warmView = nil
            view.frame = CGRect(origin: .zero, size: size)
            view.overrideUserInterfaceStyle = .unspecified
            return view
        }
        return MKMapView(frame: CGRect(origin: .zero, size: size))
    }

    func release(_ view: MKMapView, owner: any MKMapViewDelegate, forReplay: Bool) {
        if view.delegate === owner || view.delegate == nil {
            view.delegate = nil
            view.removeOverlays(view.overlays)
            view.removeAnnotations(view.annotations)
            view.overrideUserInterfaceStyle = .unspecified
        }
        if forReplay {
            warmView = view
        } else if warmView === view || !forReplay {
            warmView = nil
        }
    }

    func purge() {
        warmView?.delegate = nil
        if let warmView {
            warmView.removeOverlays(warmView.overlays)
            warmView.removeAnnotations(warmView.annotations)
        }
        warmView = nil
    }
}

/// The overview picture (`FilmSnapshotGround`) over ground Apple's map has not drawn yet, exactly on that ground
/// (`FilmOverviewBridge`), and never over Apple's logo and legal link.
struct FilmSnapshotGroundLayer: View {
    let player: FilmPlayer

    static let opacity = 0.75

    var body: some View {
        if let overview = FilmSnapshotGround.shared.overview, let place = player.motion.bridge {
            let clear = player.map.view.safeAreaInsets.bottom + FilmAtmosphereView.attributionClearance
            Image(uiImage: overview.image)
                .interpolation(.high)
                .accessibilityIgnoresInvertColors()
                .scaleEffect(x: place.scale, y: place.scale * place.flatten)
                .offset(x: place.x, y: place.y)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .mask {
                    VStack(spacing: 0) {
                        Color.black
                        LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom).frame(height: 36)
                        Color.clear.frame(height: clear)
                    }
                }
                .animation(.easeOut(duration: 0.22)) { $0.opacity(player.motion.bridgeShows ? Self.opacity : 0) }
                .ignoresSafeArea()
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
    }
}

/// The first of several answers wins, later ones are dropped: Apple's completion handler or the time limit (second check of
/// the film update 21.12.2026, M6). `give` says whether this answer was the first.
final class FilmFirstAnswer<Value: Sendable>: Sendable {
    private struct Box {
        var continuation: CheckedContinuation<Value, Never>?
        var pending: Value?
        var done = false
    }

    private let state = Mutex(Box())

    func wait(_ continuation: CheckedContinuation<Value, Never>) {
        let early: Value? = state.withLock { box in
            if box.done, let value = box.pending { box.pending = nil; return value }
            box.continuation = continuation
            return nil
        }
        if let early { continuation.resume(returning: early) }
    }

    @discardableResult
    func give(_ value: Value) -> Bool {
        let waiting: (first: Bool, continuation: CheckedContinuation<Value, Never>?) = state.withLock { box in
            guard !box.done else { return (false, nil) }
            box.done = true
            guard let continuation = box.continuation else { box.pending = value; return (true, nil) }
            box.continuation = nil
            return (true, continuation)
        }
        waiting.continuation?.resume(returning: value)
        return waiting.first
    }
}
