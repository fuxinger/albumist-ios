import MapKit
import SwiftUI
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
        let cl = CLLocationCoordinate2D(latitude: coordinate.latitude, longitude: coordinate.longitude)
        return await withTaskGroup(of: Bool.self) { group in
            group.addTask {
                let req = MKLookAroundSceneRequest(coordinate: cl)
                let scene = try? await req.scene
                return scene != nil
            }
            group.addTask {
                try? await Task.sleep(for: perStopTimeout)
                return false
            }
            let first = await group.next() ?? false
            group.cancelAll()
            return first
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
        let image: UIImage? = await withTaskGroup(of: UIImage?.self) { group in
            group.addTask {
                guard let snap = try? await snapshotter.start() else { return nil }
                return snap.image.preparingForDisplay() ?? snap.image
            }
            group.addTask {
                try? await Task.sleep(for: .milliseconds(2_200))
                return nil
            }
            let first = await group.next() ?? nil
            group.cancelAll()
            return first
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
