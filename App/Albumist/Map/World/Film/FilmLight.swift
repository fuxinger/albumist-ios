import MapKit
import QuartzCore
import UIKit
import AlbumistCore
import AlbumistMap

/// An invisible marker on a leg's way (`FilmLight`): the map lifts it onto its ground like every marker, and where it
/// draws it tells where the light line lies. Nothing to see, nothing to hear.
final class FilmSupportAnnotation: NSObject, MKAnnotation {
    let leg: Int
    let index: Int
    let coordinate: CLLocationCoordinate2D

    init(leg: Int, index: Int, coordinate: GeoCoordinate) {
        self.leg = leg
        self.index = index
        self.coordinate = CLLocationCoordinate2D(latitude: coordinate.latitude, longitude: coordinate.longitude)
    }
}

final class FilmSupportView: MKAnnotationView {
    static let reuse = "film.support"

    override init(annotation: (any MKAnnotation)?, reuseIdentifier: String?) {
        super.init(annotation: annotation, reuseIdentifier: reuseIdentifier)
        frame = CGRect(x: 0, y: 0, width: 2, height: 2)
        backgroundColor = .clear
        displayPriority = .required
        collisionMode = .none
        canShowCallout = false
        isEnabled = false
        isAccessibilityElement = false
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }
}

/// The markers along every leg (`TripFlight.lightSupports`), all on the map from the film's start (Fable: „Die
/// Stützmarken müssen also vor dem Flug gesetzt sein, sonst zuckt die Linie“), and what they tell: per marker that stood
/// `FilmLight.settle` on the map, where the map draws it against where its coordinate alone lands (its lift).
@MainActor
final class FilmLightSupports {
    let shares: [[Double]]
    let annotations: [[FilmSupportAnnotation]]
    /// Per marker: since when the map shows it (the screen's clock), its lift and when it was last read.
    private var since: [[Double?]]
    private var lifts: [[FilmLight.Lift?]]
    private var readAt: [[Double]]
    #if DEBUG
    /// The largest step of a lift from one reading to the next (points): a marker the map lifted late.
    private(set) var largestStep = 0.0
    /// Readings left out as misread (a lift over `FilmLight.largestLift`).
    private(set) var misread = 0
    #endif

    init(flight: TripFlight, shares: [[Double]]) {
        self.shares = shares
        annotations = shares.indices.map { leg in
            shares[leg].indices.map { index in
                FilmSupportAnnotation(leg: leg, index: index, coordinate: flight.route.legs[leg].point(along: shares[leg][index]))
            }
        }
        since = shares.map { Array(repeating: nil, count: $0.count) }
        lifts = shares.map { Array(repeating: nil, count: $0.count) }
        readAt = shares.map { Array(repeating: -.infinity, count: $0.count) }
    }

    /// Reads the markers of `legs` as the map draws them now, under the camera it was given last: before the camera
    /// moves again, so that a marker and its coordinate are seen through the same camera.
    func read(legs: [Int], in map: MKMapView, now: Double) {
        // Far off the picture the map's answers mean nothing (`FilmLight.readReach`, `FilmLight.largestLift`).
        let size = map.bounds.size
        let reach = map.bounds.insetBy(dx: -size.width * FilmLight.readReach, dy: -size.height * FilmLight.readReach)
        let largest = Double(size.height) * FilmLight.largestLift
        for leg in legs where annotations.indices.contains(leg) {
            for (index, annotation) in annotations[leg].enumerated() {
                guard let view = map.view(for: annotation), let superview = view.superview else {
                    since[leg][index] = nil
                    continue
                }
                let first = since[leg][index] ?? now
                since[leg][index] = first
                guard now - first >= FilmLight.settle else { continue }
                let point = map.convert(view.center, from: superview)
                let ground = map.convert(annotation.coordinate, toPointTo: map)
                guard point.x.isFinite, point.y.isFinite, ground.x.isFinite, ground.y.isFinite, reach.contains(point), reach.contains(ground)
                else { continue }
                let lift = FilmLight.Lift(x: Double(point.x - ground.x), y: Double(point.y - ground.y))
                guard hypot(lift.x, lift.y) <= largest else {
                    #if DEBUG
                    misread += 1
                    #endif
                    continue
                }
                let elapsed = now - readAt[leg][index]
                if let old = lifts[leg][index], elapsed < 0.25 {
                    // A late lift glides onto the ground instead of jumping.
                    let f = min(elapsed / FilmLight.liftSmoothing, 1)
                    let smoothed = FilmLight.Lift(x: old.x + (lift.x - old.x) * f, y: old.y + (lift.y - old.y) * f)
                    #if DEBUG
                    largestStep = max(largestStep, hypot(smoothed.x - old.x, smoothed.y - old.y))
                    #endif
                    lifts[leg][index] = smoothed
                } else {
                    lifts[leg][index] = lift
                }
                readAt[leg][index] = now
            }
        }
    }

    /// Leg `leg`'s lifts read at `now`; nil for the markers not read then (not on the map, or not settled yet).
    func freshLifts(_ leg: Int, now: Double) -> [FilmLight.Lift?] {
        guard lifts.indices.contains(leg) else { return [] }
        return lifts[leg].indices.map { readAt[leg][$0] == now ? lifts[leg][$0] : nil }
    }
}

/// The light line over the film's map (`FilmLight`): Fable's idea 1. A layer of its own over Apple's map, under the photo
/// and the titles; it never covers Apple's logo and legal link (blind check 6, M5).
@MainActor
final class FilmLightView: UIView {
    private let solid = FilmLightLayers()
    /// The leg fading in in the calm film.
    private let fading = FilmLightLayers()
    private let head = CALayer()
    private let ringGlow = CAShapeLayer()
    private let ring = CAShapeLayer()
    private let cutOut = CAShapeLayer()
    private var holes: [CGRect] = []

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        isAccessibilityElement = false
        accessibilityElementsHidden = true
        backgroundColor = .clear
        solid.add(to: layer)
        fading.add(to: layer)
        head.bounds = CGRect(x: 0, y: 0, width: 34, height: 34)
        head.contents = Self.headImage().cgImage
        head.isHidden = true
        layer.addSublayer(head)
        for shape in [ringGlow, ring] {
            shape.fillColor = nil
            shape.isHidden = true
            layer.addSublayer(shape)
        }
        ringGlow.strokeColor = FilmStyle.warmLine.withAlphaComponent(0.45).cgColor
        ringGlow.lineWidth = 6
        ring.strokeColor = FilmStyle.warmWhiteLine.cgColor
        ring.lineWidth = 2
        cutOut.fillRule = .evenOdd
        // Nothing of the line's moves is animated: each frame sets it anew.
        for item in [head, ringGlow, ring] { item.actions = Self.noActions }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    static let noActions: [String: any CAAction] = ["position": NSNull(), "bounds": NSNull(), "path": NSNull(), "opacity": NSNull(),
                                                     "hidden": NSNull(), "transform": NSNull(), "lineWidth": NSNull(),
                                                     "strokeColor": NSNull(), "contents": NSNull()]

    /// Shows the line's pieces on the screen (`solid` at full strength, `fading` at `fadingOpacity`), the light at its
    /// end, and a ring around `ring` at its `radius` and `opacity`.
    func show(solid legs: [[CGPoint]], fading fadingLegs: [[CGPoint]], fadingOpacity: Double, head point: CGPoint?,
              ring: (center: CGPoint, radius: Double, opacity: Double)?) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        solid.show(legs)
        fading.show(fadingLegs)
        fading.opacity = Float(fadingOpacity)
        if let point {
            head.position = point
            head.isHidden = false
        } else {
            head.isHidden = true
        }
        if let ring {
            let path = UIBezierPath(arcCenter: ring.center, radius: CGFloat(ring.radius), startAngle: 0, endAngle: 2 * .pi, clockwise: true).cgPath
            self.ring.path = path
            ringGlow.path = path
            self.ring.opacity = Float(ring.opacity)
            ringGlow.opacity = Float(ring.opacity)
            self.ring.isHidden = false
            ringGlow.isHidden = false
        } else {
            self.ring.isHidden = true
            ringGlow.isHidden = true
        }
        CATransaction.commit()
    }

    /// Keeps the line off Apple's logo and legal link (`frames`, in this view's points).
    func keepClear(of frames: [CGRect]) {
        guard frames != holes || cutOut.frame != bounds else { return }
        holes = frames
        let path = CGMutablePath()
        path.addRect(bounds)
        for frame in frames { path.addRect(frame.insetBy(dx: -4, dy: -4)) }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        cutOut.frame = bounds
        cutOut.path = path
        layer.mask = frames.isEmpty ? nil : cutOut
        CATransaction.commit()
    }

    /// The point of light at the line's end (Schritt 4: „ein heller Lichtpunkt“): a warm white core in a soft warm glow,
    /// drawn once.
    private static func headImage() -> UIImage {
        let side: CGFloat = 34
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: side, height: side))
        return renderer.image { context in
            let colors = [FilmStyle.warmWhiteLine.cgColor, FilmStyle.warmWhiteLine.cgColor, FilmStyle.warmLine.withAlphaComponent(0.55).cgColor,
                          FilmStyle.warmLine.withAlphaComponent(0).cgColor] as CFArray
            guard let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors, locations: [0, 0.16, 0.3, 1]) else { return }
            let center = CGPoint(x: side / 2, y: side / 2)
            context.cgContext.drawRadialGradient(gradient, startCenter: center, startRadius: 0, endCenter: center, endRadius: side / 2, options: [])
        }
    }
}

/// One set of the light line's layers, from the bottom: a faint wide glow, the soft glow, the dark edge, the bright core.
/// Each is one path for all the line's pieces, so where they meet nothing shows twice.
@MainActor
private final class FilmLightLayers {
    private let group = CALayer()
    private let outer = CAShapeLayer()
    private let glow = CAShapeLayer()
    private let seam = CAShapeLayer()
    private let core = CAShapeLayer()

    init() {
        outer.strokeColor = FilmStyle.warmLine.withAlphaComponent(0.13).cgColor
        outer.lineWidth = CGFloat(FilmLight.outerGlowWidth)
        glow.strokeColor = FilmStyle.warmLine.withAlphaComponent(0.3).cgColor
        glow.lineWidth = CGFloat(FilmLight.glowWidth)
        seam.strokeColor = UIColor.black.withAlphaComponent(0.35).cgColor
        seam.lineWidth = CGFloat(FilmLight.seamWidth)
        core.strokeColor = FilmStyle.warmWhiteLine.cgColor
        core.lineWidth = CGFloat(FilmLight.coreWidth)
        for shape in [outer, glow, seam, core] {
            shape.fillColor = nil
            shape.lineCap = .round
            shape.lineJoin = .round
            shape.actions = FilmLightView.noActions
            group.addSublayer(shape)
        }
        group.actions = FilmLightView.noActions
    }

    var opacity: Float {
        get { group.opacity }
        set { group.opacity = newValue }
    }

    func add(to layer: CALayer) {
        layer.addSublayer(group)
    }

    func show(_ pieces: [[CGPoint]]) {
        let path = CGMutablePath()
        for piece in pieces where piece.count >= 2 { path.addLines(between: piece) }
        for shape in [outer, glow, seam, core] { shape.path = path }
    }
}
