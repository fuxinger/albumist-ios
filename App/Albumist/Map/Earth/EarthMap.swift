import MapKit
import SwiftUI
import UIKit
import AlbumistCore
import AlbumistMap

/// Apple's map over the globe of „Deine Welt“, for everything nearer than the earth's own picture is sharp (E30-133, Fuchs 23.12.2026:
/// „Mann muss viel weiter rein zoomen können“). It lies in the earth's view, unseen until it is drawn, and always shows what the
/// earth's camera shows (`EarthFrame.mapCamera`); fingers go through it to the earth, so one hold leads from the whole earth to a street.
///
/// It loads its pictures from Apple: made only while `isAllowed` says so („Orte online genauer bestimmen“, docs/PRIVACY.md), and only
/// once a trip is shown from near or fingers go nearer than that, never for the whole earth.
@MainActor
final class EarthMap: NSObject {
    /// Lies in the earth's view, over what Metal draws.
    let container = UIView()
    private let model: EarthModel
    private var view: MKMapView?
    /// The switch. Off, the map goes at once.
    var isAllowed = false { didSet { if isAllowed != oldValue { isAllowed ? model.needsPicture() : close(atOnce: true) } } }
    /// The trips' own photos.
    var covers: [AlbumistID: AssetID] = [:]
    private var pins: [EarthPins.Subject: EarthMapPin] = [:]
    private var house: EarthMapPin?
    /// What the map was last told to show.
    private var shown: FilmCamera?
    private var shownFrame: EarthFrame?
    /// The photos on the map can be seen (`showsPins(_:)`).
    private var showsPins = false
    private var followedAt = 0.0
    private var openedAt = 0.0
    /// Waits until the earth has rested for a moment before the map is made: that takes a few pictures' time.
    private var waiting: Task<Void, Never>?
    private var warning: (any NSObjectProtocol)?

    init(model: EarthModel) {
        self.model = model
        super.init()
        container.alpha = 0
        container.accessibilityElementsHidden = true
        model.moved = { [weak self] rests in self?.follow(rests: rests) }
    }

    func attach(to earth: UIView) {
        container.frame = earth.bounds
        container.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        earth.addSubview(container)
        warning = NotificationCenter.default.addObserver(forName: UIApplication.didReceiveMemoryWarningNotification, object: nil,
                                                         queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { if let self, self.model.landing == 0 { self.close(atOnce: false) } }
        }
    }

    func stop() {
        close(atOnce: true)
        if let warning { NotificationCenter.default.removeObserver(warning) }
        warning = nil
        model.moved = { _ in }
    }

    // MARK: Made and gone

    private func open() {
        waiting?.cancel()
        waiting = nil
        guard isAllowed, view == nil, container.bounds.width > 0 else { return }
        let map = EarthMapView(frame: container.bounds)
        // Flat as the globe has rolled out by then (`EarthFrame.flat`). With mountains it might be a globe of its own from far away, and their
        // coarse shapes lay torn over the coasts (Mac proof 51449028313).
        let look = MKStandardMapConfiguration(elevationStyle: .flat, emphasisStyle: .muted)
        look.pointOfInterestFilter = .excludingAll
        map.preferredConfiguration = look
        map.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        // The earth's fingers lead (`EarthFingers`); only Apple's legal link is the map's own (`legalLink`).
        (map.isScrollEnabled, map.isZoomEnabled, map.isRotateEnabled, map.isPitchEnabled) = (false, false, false, false)
        (map.showsCompass, map.showsScale, map.showsUserLocation) = (false, false, false)
        map.insetsLayoutMarginsFromSafeArea = false
        map.delegate = self
        container.addSubview(map)
        view = map
        openedAt = CACurrentMediaTime()
        show()
    }

    private func close(atOnce: Bool) {
        waiting?.cancel()
        waiting = nil
        view?.delegate = nil
        view?.removeFromSuperview()
        view = nil
        (pins, house, shown, shownFrame, showsPins) = ([:], nil, nil, nil, false)
        model.mapChanged(isThere: false, atOnce: atOnce)
        container.alpha = 0
    }

    // MARK: In step with the earth

    /// After each picture of the earth.
    private func follow(rests: Bool) {
        guard isAllowed else { return }
        let aim = model.motion.aim, frame = model.motion.frame
        guard view != nil else {
            if aim.radius > frame.near * 1.12, model.telling == nil { open() } else if rests { openSoon() }
            return
        }
        // Far away the map waits where it was; coming nearer it loads what it will show, a few times a second.
        let now = CACurrentMediaTime(), isSeen = model.landing > 0
        guard isSeen || aim.radius >= frame.near * 0.98 && (rests || now - followedAt > 0.2) else {
            if container.alpha != 0 { container.alpha = 0 }
            showPins(false)
            return
        }
        followedAt = now
        show()
        // The photos over the earth (`EarthStage`) lead through the change: the map's take over in the picture in which only the map is left,
        // and on the way back they stay one picture longer, for SwiftUI's come with the next.
        let wasLast = container.alpha == 1
        if container.alpha != model.landing { container.alpha = model.landing }
        showPins(model.landing == 1 || wasLast)
    }

    private func showPins(_ shows: Bool) {
        guard shows != showsPins, let view else { return }
        showsPins = shows
        for pin in Array(pins.values) + [house].compactMap({ $0 }) { (view.view(for: pin) as? EarthMapPinView)?.isSeen = shows }
    }

    private func openSoon() {
        guard waiting == nil, wantsMap else { return }
        waiting = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(500))
            guard let self, !Task.isCancelled else { return }
            waiting = nil
            if wantsMap, !model.motion.isMoving { open() }
        }
    }

    /// A trip is shown from near: the next thing may be to go nearer still.
    private var wantsMap: Bool { model.telling == nil && !model.isCovered && model.motion.aim.radius >= model.motion.frame.near * 0.98 }

    private func show() {
        guard let view else { return }
        let frame = model.motion.frame, camera = frame.mapCamera(model.motion.aim)
        if frame != shownFrame {
            shownFrame = frame
            // The map puts the place it looks at in the middle of this room, and Apple's name and link at its lower edge.
            view.layoutMargins = UIEdgeInsets(top: frame.top, left: Theme.Spacing.l, bottom: frame.height - frame.bottom, right: Theme.Spacing.l)
        }
        if camera != shown {
            shown = camera
            view.setCamera(MKMapCamera(lookingAtCenter: camera.center.clCoordinate, fromDistance: camera.distance, pitch: 0, heading: camera.heading),
                           animated: false)
        }
        if model.landing > 0 { showPins(on: view) }
    }

    private func showPins(on view: MKMapView) {
        let wanted = Dictionary(model.pins.pins.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let gone = pins.filter { wanted[$0.key] == nil }
        view.removeAnnotations(Array(gone.values))
        gone.keys.forEach { pins[$0] = nil }
        for (id, pin) in wanted {
            let look = EarthMapPin.Look(pin: pin, cover: covers[pin.trip].map { pin.cover ?? $0 })
            if let known = pins[id] {
                known.stand(at: pin.coordinate)
                if known.look != look {
                    known.look = look
                    (view.view(for: known) as? EarthMapPinView)?.show(known)
                }
            } else {
                let new = EarthMapPin(look, at: pin.coordinate)
                pins[id] = new
                view.addAnnotation(new)
            }
        }
        let home = model.pins.home == nil ? nil : model.content.home
        if house?.place != home {
            if let house { view.removeAnnotation(house) }
            house = home.map { EarthMapPin(nil, at: $0) }
            if let house { view.addAnnotation(house) }
        }
    }

    // MARK: Apple's link

    /// What a finger at `point` of the earth's view means besides the earth: Apple's legal link, where the map is seen. It stands with
    /// Apple's name at the lower left of the free room (`layoutMargins`); there the map itself says what the finger meets, for the link is
    /// no control of its own that could be asked for (Mac proof 51449028313).
    func legalLink(at point: CGPoint, with event: UIEvent?) -> UIView? {
        guard let view, model.landing == 1, Self.legalRoom(in: model.motion.frame).contains(point) else { return nil }
        return view.hitTest(point, with: event)
    }

    /// Measured: Apple's name from the margin on, then the link, 10 points high and from 96 to 198 points from the left, 11 over the edge.
    static func legalRoom(in frame: EarthFrame) -> CGRect {
        CGRect(x: Theme.Spacing.l, y: frame.bottom - 30, width: 210 - Theme.Spacing.l, height: 30)
    }

    /// Round the link's beginning, for VoiceOver, whose tap lands in the middle: on the word in every language, however short.
    static func linkRoom(in frame: EarthFrame) -> CGRect { CGRect(x: 88, y: frame.bottom - 32, width: 44, height: 32) }
}

extension EarthMap: @preconcurrency MKMapViewDelegate {
    func mapViewDidFinishRenderingMap(_ mapView: MKMapView, fullyRendered: Bool) {
        guard fullyRendered, NetworkStatus.shared.isOnline, mapView === view, !model.hasMap else { return }
        EarthDiagnostics.store(mapMilliseconds: Int((CACurrentMediaTime() - openedAt) * 1_000))
        model.mapChanged(isThere: true)
    }

    /// Offline the earth stays, and the map, once it is out of sight.
    func mapViewDidFailLoadingMap(_ mapView: MKMapView, withError error: any Error) {
        guard mapView === view, !NetworkStatus.shared.isOnline else { return }
        model.mapChanged(isThere: false)
    }

    func mapView(_ mapView: MKMapView, viewFor annotation: any MKAnnotation) -> MKAnnotationView? {
        guard let pin = annotation as? EarthMapPin else { return nil }
        let view = mapView.dequeueReusableAnnotationView(withIdentifier: EarthMapPinView.reuse) as? EarthMapPinView
            ?? EarthMapPinView(annotation: pin, reuseIdentifier: EarthMapPinView.reuse)
        view.annotation = pin
        view.show(pin)
        view.isSeen = showsPins
        return view
    }
}

/// Apple's map blurs itself above its safe area, sharply cut off right across the screen where the title ends (critique 24.12.2026, M3). Under
/// the title lies the globe's own veil, which runs out softly, and what the map needs to keep free it is told (`layoutMargins`).
private final class EarthMapView: MKMapView {
    override var safeAreaInsets: UIEdgeInsets { .zero }
}

/// A photo or the house on the map: MapKit moves it with the ground, so it never slides over it.
final class EarthMapPin: NSObject, MKAnnotation {
    struct Look: Equatable {
        var pin: EarthPins.Pin
        var cover: AssetID?

        /// Where it stands on the screen is the map's to say.
        init(pin: EarthPins.Pin, cover: AssetID?) {
            self.pin = pin
            self.cover = cover
            (self.pin.x, self.pin.y, self.pin.opacity, self.pin.apart) = (0, 0, 1, nil)
        }
    }

    /// nil: the house.
    var look: Look?
    private(set) var place: GeoCoordinate
    /// The map moves the photo with it.
    @objc dynamic private(set) var coordinate: CLLocationCoordinate2D

    init(_ look: Look?, at place: GeoCoordinate) {
        self.look = look
        self.place = place
        coordinate = place.clCoordinate
        super.init()
    }

    /// From far a trip's photo stands at its place, near where it was taken.
    func stand(at place: GeoCoordinate) {
        guard place != self.place else { return }
        self.place = place
        coordinate = place.clCoordinate
    }
}

/// The same views as over the earth, the foot of the pole or the house in the middle.
private final class EarthMapPinView: MKAnnotationView {
    static let reuse = "earth.pin"
    private var content: (UIView & UIContentView)?
    var isSeen = false { didSet { content?.isHidden = !isSeen } }

    func show(_ pin: EarthMapPin) {
        let look = pin.look, side = look.map { ($0.pin.lift + $0.pin.side / 2 + 8) * 2 } ?? 60
        bounds = CGRect(x: 0, y: 0, width: side, height: side)
        isEnabled = false
        displayPriority = .required
        zPriority = look?.pin.isCurrent == true ? .max : look == nil ? .min : .defaultUnselected
        let shown = UIHostingConfiguration {
            Group {
                if let look { EarthPinView(pin: look.pin, cover: look.cover) } else { EarthHouse() }
            }
            .frame(width: side, height: side)
        }
        .margins(.all, 0)
        if let content {
            content.configuration = shown
        } else {
            let new = shown.makeContentView()
            new.backgroundColor = .clear
            addSubview(new)
            new.isHidden = !isSeen
            content = new
        }
        content?.frame = bounds
    }
}
