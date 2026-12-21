import MapKit
import SwiftUI
import Synchronization
import UIKit
import AlbumistCore
import AlbumistMap

/// Lightweight, offline-safe 3D Flyover / LookAround coverage probe (`~0.8 s` timeout, cached by rounded coordinate)
/// plus pre-rendered `MKMapSnapshotter` safety ground and single-instance warm `MKMapView` reuse for Weg A preloading.
@MainActor
enum FilmLookAroundProbe {
    private static var cache: [String: Bool] = [:]
    static let perStopTimeout: Duration = .milliseconds(800)

    private static func key(for coordinate: GeoCoordinate) -> String {
        String(format: "%.3f,%.3f", coordinate.latitude, coordinate.longitude)
    }

    static func enrich(
        stops: [TripFlight.Stop],
        passing: Set<Int>,
        size: CGSize,
        scale: CGFloat,
        drawn: Bool,
        enabled: Bool
    ) async -> [TripFlight.Stop] {
        guard enabled, !stops.isEmpty else { return stops }
        async let overviewTask: Void = FilmSnapshotGround.shared.prepareOverview(
            stops: stops, size: size, scale: scale, drawn: drawn
        )
        let detailed = await detectDetailed3D(for: stops, passing: passing)
        _ = await overviewTask
        return stops.enumerated().map { idx, stop in
            var copy = stop
            copy.hasDetailed3D = detailed.contains(idx)
            return copy
        }
    }

    static func detectDetailed3D(for stops: [TripFlight.Stop], passing: Set<Int>) async -> Set<Int> {
        var result: Set<Int> = []
        await withTaskGroup(of: (Int, Bool).self) { group in
            for index in stops.indices where !passing.contains(index) {
                let target = stops[index].focusCoordinate
                if let cached = cache[key(for: target)] {
                    if cached { result.insert(index) }
                    continue
                }
                group.addTask {
                    let available = await probeSingle(target)
                    return (index, available)
                }
            }
            for await (index, available) in group {
                cache[key(for: stops[index].focusCoordinate)] = available
                if available { result.insert(index) }
            }
        }
        return result
    }

    private static func probeSingle(_ coordinate: GeoCoordinate) async -> Bool {
        guard coordinate.isPlausible else { return false }
        // Rounded to 0.001° (about 100 m), the grid of the cache key: Apple's Look Around service learns no more than the
        // map tiles of the close flight show anyway, never the photo's exact place (docs/PRIVACY.md, second check B2).
        let cl = CLLocationCoordinate2D(latitude: (coordinate.latitude * 1_000).rounded() / 1_000,
                                        longitude: (coordinate.longitude * 1_000).rounded() / 1_000)
        let request = MKLookAroundSceneRequest(coordinate: cl)
        let answer = FilmFirstAnswer<Bool>()
        return await withCheckedContinuation { continuation in
            answer.wait(continuation)
            request.getSceneWithCompletionHandler { scene, _ in answer.give(scene != nil) }
            Task { @MainActor in
                try? await Task.sleep(for: perStopTimeout)
                // The time limit really ends the request: a cancelled Swift task does not reach Apple's completion
                // handler (second check M6).
                if answer.give(false) { request.cancel() }
            }
        }
    }
}

/// Pre-rendered high-resolution satellite corridor texture (`MKMapSnapshotter`) held in app memory so VectorKit VRAM
/// eviction during fast climbs or the Finale never exposes raw grey grid tiles.
@MainActor @Observable
final class FilmSnapshotGround {
    static let shared = FilmSnapshotGround()

    private var cachedKey: String?
    private(set) var overviewImage: UIImage?
    private var activeSnapshotter: MKMapSnapshotter?

    func prepareOverview(stops: [TripFlight.Stop], size: CGSize, scale: CGFloat, drawn: Bool) async {
        guard !stops.isEmpty, size.width > 16, size.height > 16 else { return }
        let coords = stops.map(\.focusCoordinate).filter(\.isPlausible)
        guard let minLat = coords.map(\.latitude).min(),
              let maxLat = coords.map(\.latitude).max(),
              let minLon = coords.map(\.longitude).min(),
              let maxLon = coords.map(\.longitude).max() else { return }
        let key = String(format: "%@:%.2f,%.2f,%.2f,%.2f:%dx%d",
                         drawn ? "d" : "s", minLat, maxLat, minLon, maxLon, Int(size.width), Int(size.height))
        if cachedKey == key, overviewImage != nil { return }

        activeSnapshotter?.cancel()
        // Never show the overview of an earlier trip when this one cannot load (offline, second check M3 c).
        if cachedKey != key { cachedKey = nil; overviewImage = nil }
        let options = MKMapSnapshotter.Options()
        let spanLat = max((maxLat - minLat) * 1.45, 0.08)
        let spanLon = max((maxLon - minLon) * 1.45, 0.08)
        options.region = MKCoordinateRegion(
            center: CLLocationCoordinate2D(latitude: (minLat + maxLat) * 0.5, longitude: (minLon + maxLon) * 0.5),
            span: MKCoordinateSpan(latitudeDelta: min(spanLat, 140), longitudeDelta: min(spanLon, 180))
        )
        options.size = size
        options.scale = min(max(scale, 1), 3)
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
        let answer = FilmFirstAnswer<UIImage?>()
        let image: UIImage? = await withCheckedContinuation { continuation in
            answer.wait(continuation)
            snapshotter.start(with: .global(qos: .userInitiated)) { snap, _ in
                answer.give(snap.map { $0.image.preparingForDisplay() ?? $0.image })
            }
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(2_200))
                // A cancelled Swift task does not stop the snapshotter: the time limit cancels it (second check M6).
                if answer.give(nil) { snapshotter.cancel() }
            }
        }
        if activeSnapshotter === snapshotter { activeSnapshotter = nil }
        if let image {
            cachedKey = key
            overviewImage = image
        }
    }
}

/// Keeps at most ONE warm `MKMapView` across „Nochmal“ replays of the same session so tile caches stay resident in GPU memory.
@MainActor
enum FilmWarmMapPool {
    private static var warmView: MKMapView?

    static func acquire(size: CGSize) -> MKMapView {
        if let view = warmView {
            warmView = nil
            view.frame = CGRect(origin: .zero, size: size)
            return view
        }
        return MKMapView(frame: CGRect(origin: .zero, size: size))
    }

    static func recycle(_ view: MKMapView) {
        view.delegate = nil
        view.removeOverlays(view.overlays)
        view.removeAnnotations(view.annotations)
        // The drawn map sets a light style; the next film must start from the system's (second check M3 b).
        view.overrideUserInterfaceStyle = .unspecified
        warmView = view
    }
}

/// Softly bridges transient tile reloads with the cached satellite overview texture.
struct FilmSnapshotGroundLayer: View {
    let map: FilmMap

    var body: some View {
        if let image = FilmSnapshotGround.shared.overviewImage {
            let bridgeVisible = !map.isDrawn && map.isLoading
            Image(uiImage: image)
                .resizable()
                .interpolation(.high)
                .accessibilityIgnoresInvertColors()
                .scaledToFill()
                .blur(radius: 6)
                .opacity(bridgeVisible ? 0.38 : 0.0)
                .animation(.easeOut(duration: 0.25), value: bridgeVisible)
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
