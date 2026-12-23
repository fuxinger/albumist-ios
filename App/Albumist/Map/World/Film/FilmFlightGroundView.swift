import MapKit
import QuartzCore
import UIKit
import AlbumistMap

/// The pictures of the ground (`FilmSnapshotGround`) over Apple's map while the film flies (`FilmGroundCover`): in the map's
/// own view, over its ground and under its photos and markers.
@MainActor
final class FilmFlightGroundView: UIView {
    /// The layers of each picture that shows, twice its number the one with its veil, the next the one without
    /// (`FilmGroundVeil.lifted`): it keeps them as long as it does, whatever comes over or under it.
    private var layers: [Int: CALayer] = [:]
    private var spare: [CALayer] = []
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
    func show(at time: Double, camera: FilmCamera, lens: FilmLens, drawn: Bool) -> Bool {
        let ground = FilmSnapshotGround.shared
        var cover = cover ?? FilmGroundCover(shots: ground.shots, lens: lens)
        if cover.shots != ground.shots { cover = FilmGroundCover(shots: ground.shots, lens: lens) }
        shown = cover.layers(at: time, camera: camera, drawn: drawn, ready: ground.ready)
        self.cover = cover
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for key in layers.keys where !shown.contains(where: { $0.index == key / 2 }) { put(away: key) }
        let lifted = cover.lifted(at: time)
        for (order, one) in shown.enumerated() {
            guard let picture = ground.pictures[one.index] else { continue }
            let taken = cover.shots[one.index].lens, veiled = ground.images[one.index], clear = ground.unveiled[one.index]
            let place = one.place.adjusted(zoom: picture.zoom, beside: (Double(picture.beside.dx), Double(picture.beside.dy)), taken: taken)
            // The one without its veil comes and goes over the one with it, so the ground never shows through both.
            let parts: [(image: CGImage?, share: Double)] = [(clear == nil || lifted < 1 ? veiled : nil, 1), (lifted > 0 ? clear : nil, lifted)]
            for (part, (image, share)) in parts.enumerated() {
                let key = one.index * 2 + part
                guard let image else {
                    put(away: key)
                    continue
                }
                let layer = layers[key] ?? layer(of: key, showing: image, taken: taken)
                layer.zPosition = CGFloat(order * 2 + part)
                layer.transform = Self.transform(place)
                layer.opacity = Float(one.opacity * share)
            }
        }
        // All of them together come over the map and go: one alone half gone would show the coarser one under it.
        alpha = CGFloat(cover.share)
        isHidden = shown.isEmpty
        CATransaction.commit()
        return !shown.isEmpty && cover.share > 0.5
    }

    private func layer(of key: Int, showing image: CGImage, taken: FilmLens) -> CALayer {
        let layer = spare.popLast() ?? newLayer()
        layer.contents = image
        // Without the strip at the foot, where the picture has Apple's logo: the map shows its own.
        let shows = taken.height - FilmGroundPlace.foot
        layer.contentsRect = CGRect(x: 0, y: 0, width: 1, height: shows / taken.height)
        layer.bounds = CGRect(x: 0, y: 0, width: taken.width, height: shows)
        layer.isHidden = false
        layers[key] = layer
        return layer
    }

    private func newLayer() -> CALayer {
        let new = CALayer()
        new.anchorPoint = .zero
        new.position = .zero
        new.contentsGravity = .resize
        layer.addSublayer(new)
        return new
    }

    private func put(away key: Int) {
        guard let layer = layers.removeValue(forKey: key) else { return }
        layer.isHidden = true
        layer.contents = nil
        spare.append(layer)
    }

    /// The pictures as they lie over the map now, the lowest first: what lies right on their ground goes by them (`FilmRoadPlace`).
    var sheets: [FilmGroundSheet] {
        guard let cover else { return [] }
        return shown.map { FilmGroundSheet(index: $0.index, shot: cover.shots[$0.index], place: $0.place, opacity: $0.opacity) }
    }

    /// How much of the map the pictures cover now, 0 ... 1.
    var share: Double { isHidden ? 0 : cover?.share ?? 0 }

    func hide() {
        guard !isHidden else { return }
        isHidden = true
        cover = nil
        shown = []
        for key in Array(layers.keys) { put(away: key) }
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
        return String(format: "%@ share=%.2f mem=%ld veils=%ld", pictures, cover?.share ?? 0, FilmMemory.megabytes() ?? 0, layers.count - now.count)
    }
    #endif
}
