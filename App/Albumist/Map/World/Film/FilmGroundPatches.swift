import AlbumistCore
import AlbumistMap
import MapKit
import QuartzCore
import UIKit

/// Lays Apple's own still pictures of the ground on its map where the camera goes on down over a sight (`FilmGroundPatch`). They are
/// taken one after the other from the title card on, kept small (JPEG), and lie unpacked on the map only around their landing; the film
/// never waits for them.
@MainActor
final class FilmGroundPatches {
    private weak var view: MKMapView?
    private var taking: Task<Void, Never>?
    /// The pictures there are, and those on the map (nil: still being unpacked), by stop.
    private var pictures: [Int: Picture] = [:]
    private var laid: [Int: FilmGroundPatchOverlay?] = [:]

    private struct Picture {
        let patch: FilmGroundPatch
        let data: Data
    }

    init(_ patches: [FilmGroundPatch], on view: MKMapView) {
        self.view = view
        guard !patches.isEmpty else { return }
        taking = Task { [weak self] in
            for patch in patches {
                #if DEBUG
                let began = CACurrentMediaTime()
                #endif
                let data = await Self.taken(patch)
                guard !Task.isCancelled, let self else { return }
                pictures[patch.stop] = data.map { Picture(patch: patch, data: $0) }
                #if DEBUG
                FilmSnapshotGround.shared.log?(String(format: "FILM_PATCH stop=%ld taken=%d ms=%.0f metres=%.0f pixels=%ld kb=%ld", patch.stop,
                                                      data == nil ? 0 : 1, (CACurrentMediaTime() - began) * 1_000, patch.side, patch.pixels,
                                                      (data?.count ?? 0) / 1_024))
                #endif
            }
        }
    }

    /// The film is at `time`, its camera `distance` away: the pictures it needs around now lie on the map, no others.
    func follow(_ time: Double, distance: Double) {
        for case let (stop, overlay?) in laid {
            guard let opacity = pictures[stop]?.patch.opacity(at: distance) else { continue }
            view?.renderer(for: overlay)?.alpha = max(CGFloat(opacity), FilmGroundPatchRenderer.hidden)
        }
        for (stop, picture) in pictures where picture.patch.shows.contains(time) != laid.keys.contains(stop) {
            if let old = laid.removeValue(forKey: stop) {
                if let old { view?.removeOverlay(old) }
                continue
            }
            laid.updateValue(nil, forKey: stop)
            Task {
                let image = await FilmSoftPicture.unpacked(picture.data)
                // Over meanwhile, or not to be unpacked: then the map stays as it is.
                guard let waiting = laid[stop], waiting == nil, let image, let view else { return }
                let overlay = FilmGroundPatchOverlay(image: image, over: Self.place(of: picture.patch))
                laid[stop] = overlay
                view.addOverlay(overlay, level: .aboveRoads)
            }
        }
    }

    /// The film is over; the map lets go of its overlays by itself (`FilmWarmMapPool`).
    func end() {
        taking?.cancel()
        taking = nil
        pictures = [:]
        laid = [:]
    }

    /// Its piece of the map.
    private static func place(of patch: FilmGroundPatch) -> MKMapRect {
        let middle = CLLocationCoordinate2D(latitude: patch.middle.latitude, longitude: patch.middle.longitude), point = MKMapPoint(middle)
        let side = patch.side * MKMapPointsPerMeterAtLatitude(middle.latitude)
        return MKMapRect(x: point.x - side / 2, y: point.y - side / 2, width: side, height: side)
    }

    private static func taken(_ patch: FilmGroundPatch) async -> Data? {
        let rect = place(of: patch), scale = 3.0, points = Double(patch.pixels) / scale
        // Apple's name stands at the foot of its pictures: that strip is taken as well and cut off.
        let foot = FilmGroundPlace.foot
        let options = MKMapSnapshotter.Options()
        options.mapRect = MKMapRect(x: rect.minX, y: rect.minY, width: rect.width, height: rect.height * (points + foot) / points)
        options.size = CGSize(width: points, height: points + foot)
        options.scale = scale
        options.preferredConfiguration = MKImageryMapConfiguration(elevationStyle: .realistic)
        let snapshotter = MKMapSnapshotter(options: options), answer = FilmFirstAnswer<Data?>()
        let picture: Data? = await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                answer.wait(continuation)
                snapshotter.start(with: .global(qos: .userInitiated)) { snapshot, _ in
                    let square = snapshot?.image.cgImage.flatMap { $0.cropping(to: CGRect(x: 0, y: 0, width: $0.width, height: $0.width)) }
                    answer.give(square.flatMap { UIImage(cgImage: $0).jpegData(compressionQuality: 0.9) }.map { BytesAside.put($0) ?? $0 })
                }
                Task {
                    try? await Task.sleep(for: FilmSnapshotGround.timeLimit)
                    answer.give(nil)
                }
            }
        } onCancel: {
            answer.give(nil)
        }
        // Neither the time limit nor the film's end stops the snapshotter by itself (Z517, K3; as `TravelBookStill.taken`).
        if picture == nil { snapshotter.cancel() }
        return picture
    }
}

/// One such picture over its own piece of the map.
final class FilmGroundPatchOverlay: NSObject, MKOverlay {
    let image: CGImage
    let boundingMapRect: MKMapRect
    let coordinate: CLLocationCoordinate2D

    init(image: CGImage, over rect: MKMapRect) {
        self.image = image
        boundingMapRect = rect
        coordinate = MKMapPoint(x: rect.midX, y: rect.midY).coordinate
    }
}

/// Draws it, its edges going over into the map.
final class FilmGroundPatchRenderer: MKOverlayRenderer {
    /// Not to be seen, yet drawn by the map, so it is ready when it comes in.
    static let hidden: CGFloat = 0.01

    override init(overlay: any MKOverlay) {
        super.init(overlay: overlay)
        alpha = Self.hidden
    }

    override func draw(_ mapRect: MKMapRect, zoomScale: MKZoomScale, in context: CGContext) {
        guard let patch = overlay as? FilmGroundPatchOverlay else { return }
        let place = rect(for: patch.boundingMapRect)
        context.saveGState()
        // The map draws top down, a picture bottom up.
        context.translateBy(x: place.minX, y: place.maxY)
        context.scaleBy(x: 1, y: -1)
        let area = CGRect(origin: .zero, size: place.size)
        if let edges = FilmGroundPatchEdges.mask { context.clip(to: area, mask: edges) }
        context.interpolationQuality = .high
        context.draw(patch.image, in: area)
        context.restoreGState()
    }
}

/// Clear at the outer edge, whole from `FilmGroundPatch.soft` of the side on.
private enum FilmGroundPatchEdges {
    static let mask: CGImage? = {
        let count = 128, rim = Double(count) * FilmGroundPatch.soft
        let along = (0..<count).map { min((Double(min($0, count - 1 - $0)) + 0.5) / rim, 1) }
        let bytes = along.flatMap { down in along.map { across in UInt8((255 * down * across).rounded()) } }
        return CGDataProvider(data: Data(bytes) as CFData).flatMap {
            CGImage(width: count, height: count, bitsPerComponent: 8, bitsPerPixel: 8, bytesPerRow: count, space: CGColorSpaceCreateDeviceGray(),
                    bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.none.rawValue), provider: $0, decode: nil, shouldInterpolate: true,
                    intent: .defaultIntent)
        }
    }()
}
