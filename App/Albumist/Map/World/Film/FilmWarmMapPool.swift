import MapKit
import UIKit
import AlbumistCore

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
