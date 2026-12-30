import MapKit
import UIKit
import AlbumistCore
import AlbumistMap

/// The places' markers and the home while the pictures of the ground lie over Apple's map (`FilmFlightGroundView`): on those
/// pictures, set in the same moment as they are, where the ground they show has the place (`FilmGroundHold`). The map's own
/// markers do not show then: they swing with the map under the pictures (Fuchs 22.12.2026: „Und der Ziel Punkt wackelt“).
@MainActor
final class FilmGroundMarks: UIView {
    private var stops: [Int: FilmStopMark] = [:]
    private var house: FilmHouseMark?

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        isHidden = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("not used") }

    /// Lies right over the pictures, in the same place.
    func lie(over pictures: UIView) {
        guard let host = pictures.superview else { return }
        if superview !== host { host.insertSubview(self, aboveSubview: pictures) }
        if frame != pictures.frame { frame = pictures.frame }
    }

    /// Stop `index`'s marker where one shows on the pictures; nil where none does.
    func stop(_ index: Int) -> FilmStopMark? {
        stops[index].flatMap { $0.isHidden ? nil : $0 }
    }

    /// Puts stop `index`'s marker at `point`, none without one; a new one gets its `look` first.
    func put(stop index: Int, at point: CGPoint?, opacity: Double, look: (FilmStopMark) -> Void) {
        guard let point, opacity > 0 else {
            stops[index]?.isHidden = true
            return
        }
        let mark = stops[index] ?? FilmStopMark()
        if stops[index] == nil {
            stops[index] = mark
            addSubview(mark)
            look(mark)
        }
        mark.isHidden = false
        mark.alpha = CGFloat(opacity)
        mark.center = point
    }

    /// Stop `index`'s marker looks anew; nothing before it first shows on the pictures.
    func change(stop index: Int, look: (FilmStopMark) -> Void) {
        if let mark = stops[index] { look(mark) }
    }

    func put(houseAt point: CGPoint?, opacity: Double) {
        guard let point, opacity > 0 else {
            house?.isHidden = true
            return
        }
        let mark = house ?? FilmHouseMark()
        if house == nil {
            house = mark
            insertSubview(mark, at: 0)
        }
        mark.isHidden = false
        mark.alpha = CGFloat(opacity)
        mark.center = point
    }
}

extension FilmMap {
    /// Whether the markers show on the pictures of the ground now, not on the map.
    var isHeld: Bool { hold != nil }

    /// Where `place` shows: on the pictures of the ground while they lie over the map (`FilmGroundHold`), else where Apple's map
    /// has it (`apple`, asked only while the map shows).
    func held(_ place: GeoCoordinate, apple: @autoclosure () -> CGPoint?) -> CGPoint? {
        guard let hold else { return apple() }
        let map = hold.share < 1 ? apple() : nil
        return hold.point(place, apple: map.map { (x: Double($0.x), y: Double($0.y)) }).map { CGPoint(x: $0.x, y: $0.y) }
    }

    /// Where Apple's map draws `annotation`: its view, which the map lifts onto its ground, else the coordinate alone.
    func applePoint(_ annotation: any MKAnnotation) -> CGPoint? {
        if let marker = view.view(for: annotation), marker.superview != nil {
            return view.convert(marker.center, from: marker.superview)
        }
        let point = view.convert(annotation.coordinate, toPointTo: view)
        return point.x.isFinite && point.y.isFinite ? point : nil
    }

    /// What shows of stop `index` now, on the pictures of the ground or on the map.
    func mark(ofStop index: Int) -> FilmStopMark? {
        guard stops.indices.contains(index) else { return nil }
        if isHeld { return marks.stop(index) }
        guard let marker = view.view(for: stops[index]) as? FilmStopView, marker.superview != nil else { return nil }
        return marker.mark
    }

    /// Puts the markers and the home on the pictures of the ground in this frame, or shows the map's own again. Before the line,
    /// which ends at them.
    func placeMarks(at time: Double) {
        if marks.isHidden == isHeld {
            marks.isHidden = !isHeld
            for stop in stops { (view.view(for: stop) as? FilmStopView)?.mark.isHidden = isHeld }
            showHouse()
        }
        guard isHeld else { return }
        // A photo stands up to 70 points from its place, on its stem.
        let seen = view.bounds.insetBy(dx: -90, dy: -90)
        for index in stops.indices {
            let softly = softStops[index] != nil || exactStops.contains(index)
            let onLine = pictures.round[index] == nil ? 0 : flight.markOnDrawnLine(index, softly: softly, at: time)
            let opacity = groundDrawsLine ? onLine : markers[index].opacity
            let at = opacity > 0 ? point(ofStop: index) : nil
            marks.put(stop: index, at: at.flatMap { seen.contains($0) ? $0 : nil }, opacity: opacity) { dress($0, as: index) }
        }
        if let house, let home = flight.home {
            let at = houseOpacity > 0 ? held(stop: nil, at: home, apple: applePoint(house)) : nil
            marks.put(houseAt: at.flatMap { seen.contains($0) ? $0 : nil }, opacity: houseOpacity)
        }
    }

    /// The home on the map: not while it shows on the pictures of the ground.
    func showHouse() {
        guard let house else { return }
        view.view(for: house)?.alpha = isHeld ? 0 : CGFloat(houseOpacity)
    }
}
