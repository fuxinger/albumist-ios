import MapKit
import QuartzCore
import UIKit
import AlbumistMap

/// The pictures of the ground (`FilmSnapshotGround`) over Apple's map while the film flies (`FilmGroundCover`): in the map's
/// own view, over its ground and under its photos and markers.
@MainActor
final class FilmFlightGroundView: UIView {
    /// The layers from the lowest up, each with the shot it holds.
    private var layers: [(layer: CALayer, shot: Int?)] = []
    private var cover: FilmGroundCover?
    private var shown: [FilmGroundCover.Layer] = []
    #if DEBUG
    private var noted: [Int] = []
    #endif

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        clipsToBounds = true
        accessibilityIgnoresInvertColors = true
        isHidden = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("not used") }

    /// Lies in `map` right under the view that holds `marker`; false while the map has no view for it.
    @discardableResult
    func lie(in map: MKMapView, under marker: MKAnnotationView?) -> Bool {
        guard let holder = marker?.superview, let host = holder.superview else { return superview != nil }
        if superview !== host {
            host.insertSubview(self, belowSubview: holder)
            #if DEBUG
            let views = map.subviews.map { "\(type(of: $0))\(holder.isDescendant(of: $0) ? "*" : "")" }.joined(separator: ",")
            FilmSnapshotGround.shared.log?("FILM_GROUND in=\(type(of: host)) under=\(type(of: holder)) map=\(views)")
            #endif
        }
        let place = host.convert(map.bounds, from: map)
        if frame != place { frame = place }
        return true
    }

    /// The pictures for this frame (`FilmGroundCover.layers`); true while they cover the map.
    func show(at time: Double, camera: FilmCamera, lift: Double, lens: FilmLens, drawn: Bool) -> Bool {
        let ground = FilmSnapshotGround.shared
        var cover = cover ?? FilmGroundCover(shots: ground.shots, lens: lens)
        if cover.shots != ground.shots { cover = FilmGroundCover(shots: ground.shots, lens: lens) }
        shown = cover.layers(at: time, camera: camera, lift: lift, drawn: drawn, ready: ground.ready)
        self.cover = cover
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        while layers.count < shown.count { addLayer() }
        for index in layers.indices {
            let layer = layers[index].layer
            guard index < shown.count, let image = ground.images[shown[index].index], let picture = ground.pictures[shown[index].index] else {
                layer.isHidden = true
                layer.contents = nil
                layers[index].shot = nil
                continue
            }
            let one = shown[index], taken = cover.shots[one.index].lens
            let place = one.place.adjusted(zoom: picture.zoom, beside: (Double(picture.beside.dx), Double(picture.beside.dy)), taken: taken)
            if layers[index].shot != one.index {
                layers[index].shot = one.index
                layer.contents = image
                // Without the strip at the foot, where the picture has Apple's logo: the map shows its own.
                let shows = taken.height - FilmGroundPlace.foot
                layer.contentsRect = CGRect(x: 0, y: 0, width: 1, height: shows / taken.height)
                layer.bounds = CGRect(x: 0, y: 0, width: taken.width, height: shows)
            }
            layer.isHidden = false
            layer.transform = Self.transform(place)
            layer.opacity = Float(one.opacity)
        }
        isHidden = shown.isEmpty
        CATransaction.commit()
        return shown.first.map { $0.opacity > 0.5 } ?? false
    }

    private func addLayer() {
        let layer = CALayer()
        layer.anchorPoint = .zero
        layer.position = .zero
        layer.contentsGravity = .resize
        self.layer.addSublayer(layer)
        layers.append((layer, nil))
    }

    func hide() {
        guard !isHidden else { return }
        isHidden = true
        cover = nil
        shown = []
        for index in layers.indices {
            layers[index].layer.contents = nil
            layers[index].shot = nil
        }
    }

    /// `FilmGroundPlace` as Core Animation takes it: rows times columns, the depth in the fourth.
    static func transform(_ place: FilmGroundPlace) -> CATransform3D {
        var t = CATransform3DIdentity
        t.m11 = place.a; t.m12 = place.d; t.m14 = place.g
        t.m21 = place.b; t.m22 = place.e; t.m24 = place.h
        t.m41 = place.c; t.m42 = place.f
        return t
    }

    #if DEBUG
    /// What shows now where it changed, for the Mac proof: each picture, how much larger than taken, how much of it.
    var change: String? {
        let now = shown.map(\.index)
        guard now != noted else { return nil }
        noted = now
        let pictures = now.isEmpty ? "none" : shown.map { String(format: "%ld*%.2f@%.2f", $0.index, $0.place.scale, $0.opacity) }.joined(separator: ",")
        return "\(pictures) mem=\(FilmMemory.megabytes() ?? 0)"
    }
    #endif
}
