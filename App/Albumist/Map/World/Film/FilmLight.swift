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
    /// The line's layers, kept off the stops' photos as the light runs at the end (`photoMask`).
    private let lines = CALayer()
    private let photoMask = CAShapeLayer()
    private let solid = FilmLightLayers()
    /// The leg fading in in the calm film.
    private let fading = FilmLightLayers()
    /// Fable's idea 9: the bright stretch behind the light running along the whole line at the end, its older half
    /// fainter.
    private let trail = FilmLightLayers(glow: FilmLight.runGlow, core: FilmLight.runCore)
    private let trailFaint = FilmLightLayers(glow: FilmLight.runGlow, core: FilmLight.runCore)
    private let head = CALayer()
    private let ringGlow = CAShapeLayer()
    private let ring = CAShapeLayer()
    private let cutOut = CALayer()
    private var holes: [CGRect] = []
    /// Fable's idea 9: the soft shadows at the standing photos' feet, over the line (its glow hid them).
    private let feetLayer = CALayer()
    private var footLayers: [CALayer] = []
    private var isHot = false
    /// The combined film on the light drawn map (film review 4.12.2026): the line's core warm and dark instead of warm
    /// white, at least 3 to 1 against the ground (warm white measured 1.0 to 1.1 to 1); nil: warm white. The bright
    /// stretch of the light run keeps its white core.
    var darkCore: UIColor? {
        didSet { for part in [solid, fading] { part.core(darkCore) } }
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        isAccessibilityElement = false
        accessibilityElementsHidden = true
        backgroundColor = .clear
        layer.addSublayer(lines)
        for part in [solid, fading, trailFaint, trail] { part.add(to: lines) }
        lines.actions = Self.noActions
        feetLayer.actions = Self.noActions
        layer.addSublayer(feetLayer)
        photoMask.fillRule = .evenOdd
        photoMask.actions = Self.noActions
        head.bounds = CGRect(x: 0, y: 0, width: 34, height: 34)
        head.contents = Self.warmHead.cgImage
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
        // Nothing of the line's moves is animated: each frame sets it anew.
        for item in [head, ringGlow, ring] { item.actions = Self.noActions }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    static let noActions: [String: any CAAction] = ["position": NSNull(), "bounds": NSNull(), "path": NSNull(), "opacity": NSNull(),
                                                     "hidden": NSNull(), "transform": NSNull(), "lineWidth": NSNull(),
                                                     "strokeColor": NSNull(), "contents": NSNull()]

    override func layoutSubviews() {
        super.layoutSubviews()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        lines.frame = bounds
        photoMask.frame = bounds
        feetLayer.frame = bounds
        CATransaction.commit()
    }

    /// Shows the line's pieces on the screen (`solid` at full strength, `fading` at `fadingOpacity`), the light at its
    /// end, a ring around `ring` at its `radius` and `opacity`, and the light running along the whole line at the end
    /// (`run`), the line kept off the stops' `photos` meanwhile and the shadows at their `feet` over it.
    /// `tint`: the line's glow in this colour instead of warm (Fable's version 2, `FilmMap.tonesLine`). `hot`: the light
    /// the camera rides to the first stop, its trail and its rings in `FilmStyle.hotLine` (Fuchs 4.12.2026).
    func show(solid legs: [[CGPoint]], fading fadingLegs: [[CGPoint]], fadingOpacity: Double, head point: CGPoint?,
              ring: (center: CGPoint, radius: Double, opacity: Double)?, run: FilmLightRun? = nil, photos: [CGRect] = [],
              feet: [FilmFoot] = [], tint: UIColor? = nil, hot: Bool = false) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        solid.tint(tint ?? FilmStyle.warmLine)
        showHot(hot)
        solid.show(legs)
        fading.show(fadingLegs)
        fading.opacity = Float(fadingOpacity)
        trail.show(run?.bright ?? [])
        trailFaint.show(run?.faint ?? [])
        trail.opacity = Float(run?.light ?? 0)
        trailFaint.opacity = Float((run?.light ?? 0) * FilmLight.runFaint)
        if let shown = point ?? run?.head {
            head.position = shown
            head.opacity = point == nil ? Float(run?.light ?? 0) : 1
            let scale = CGFloat(point == nil ? run?.size ?? 1 : 1)
            head.transform = CATransform3DMakeScale(scale, scale, 1)
            head.isHidden = false
        } else {
            head.isHidden = true
        }
        showFeet(feet)
        // Fable's idea 9: the line never crosses a photo standing on its stem.
        if photos.isEmpty {
            lines.mask = nil
        } else {
            let path = CGMutablePath()
            path.addRect(bounds.insetBy(dx: -bounds.width, dy: -bounds.height))
            for photo in photos { path.addEllipse(in: photo) }
            photoMask.path = path
            lines.mask = photoMask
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

    /// The ride's light, its trail and its rings hot or as the line's (`show(hot:)`).
    private func showHot(_ hot: Bool) {
        guard hot != isHot else { return }
        isHot = hot
        let tone = hot ? FilmStyle.hotLine : FilmStyle.warmLine
        trail.tint(tone)
        trailFaint.tint(tone)
        head.contents = (hot ? Self.hotHead : Self.warmHead).cgImage
        ringGlow.strokeColor = (hot ? FilmStyle.hotLine.withAlphaComponent(0.55) : FilmStyle.warmLine.withAlphaComponent(0.45)).cgColor
        ringGlow.lineWidth = hot ? 9 : 6
        ring.strokeColor = (hot ? UIColor.white : FilmStyle.warmWhiteLine).cgColor
        ring.lineWidth = hot ? 3 : 2
    }

    /// The shadows at the standing photos' feet, a little below each foot as the stem's shadow on the ground.
    private func showFeet(_ feet: [FilmFoot]) {
        while footLayers.count < feet.count {
            let foot = CALayer()
            let image = FilmStopView.footImage
            foot.contents = image.cgImage
            foot.contentsScale = image.scale
            foot.bounds = CGRect(origin: .zero, size: image.size)
            foot.actions = Self.noActions
            feetLayer.addSublayer(foot)
            footLayers.append(foot)
        }
        for (index, foot) in footLayers.enumerated() {
            guard feet.indices.contains(index) else {
                foot.isHidden = true
                continue
            }
            foot.isHidden = false
            foot.position = CGPoint(x: feet[index].point.x, y: feet[index].point.y + 1)
            foot.opacity = Float(feet[index].strength)
        }
    }

    /// Keeps the line off Apple's logo and legal link (`frames`, in this view's points): clear `clearMargin` around
    /// them, fading in over `clearFade` (the blind critique of 3.12.2026 found a hard cut, a gap with square edges in
    /// the glow).
    func keepClear(of frames: [CGRect]) {
        guard frames != holes || cutOut.frame != bounds else { return }
        holes = frames
        let mask = frames.isEmpty ? nil : Self.clearMask(size: bounds.size, holes: frames)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        cutOut.frame = bounds
        cutOut.contents = mask?.cgImage
        layer.mask = mask == nil ? nil : cutOut
        CATransaction.commit()
    }

    static let clearMargin: CGFloat = 4
    static let clearFade: CGFloat = 10

    /// The mask for `keepClear`: opaque, clear over each hole and `clearMargin` around it, coming back in even steps over
    /// `clearFade`. Drawn once per change of the holes, at one pixel a point (the edge is soft anyway).
    private static func clearMask(size: CGSize, holes: [CGRect]) -> UIImage? {
        guard size.width >= 1, size.height >= 1 else { return nil }
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = false
        return UIGraphicsImageRenderer(size: size, format: format).image { context in
            let cg = context.cgContext
            cg.setFillColor(UIColor.white.cgColor)
            cg.fill(CGRect(origin: .zero, size: size))
            // From the outside in, each step takes the place of what it covers.
            cg.setBlendMode(.copy)
            let steps = 10
            for step in 0..<steps {
                let outset = clearMargin + clearFade * CGFloat(steps - step) / CGFloat(steps)
                cg.setFillColor(UIColor(white: 1, alpha: CGFloat(steps - step - 1) / CGFloat(steps)).cgColor)
                for hole in holes {
                    cg.addPath(UIBezierPath(roundedRect: hole.insetBy(dx: -outset, dy: -outset), cornerRadius: outset).cgPath)
                }
                cg.fillPath()
            }
        }
    }

    /// The point of light at the line's end (Schritt 4: „ein heller Lichtpunkt“): a warm white core in a soft warm glow,
    /// drawn once; and the ride's hot one (`FilmStyle.hotLine`): a white core in a hot orange glow.
    private static let warmHead = headImage(hot: false)
    private static let hotHead = headImage(hot: true)

    private static func headImage(hot: Bool) -> UIImage {
        let side: CGFloat = 34
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: side, height: side))
        return renderer.image { context in
            let colors = hot
                ? [UIColor.white.cgColor, UIColor.white.cgColor, FilmStyle.hotLine.withAlphaComponent(0.9).cgColor,
                   FilmStyle.hotLine.withAlphaComponent(0.4).cgColor, FilmStyle.hotLine.withAlphaComponent(0).cgColor] as CFArray
                : [FilmStyle.warmWhiteLine.cgColor, FilmStyle.warmWhiteLine.cgColor, FilmStyle.warmLine.withAlphaComponent(0.55).cgColor,
                   FilmStyle.warmLine.withAlphaComponent(0).cgColor] as CFArray
            let locations: [CGFloat] = hot ? [0, 0.18, 0.34, 0.6, 1] : [0, 0.16, 0.3, 1]
            guard let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors, locations: locations) else { return }
            let center = CGPoint(x: side / 2, y: side / 2)
            context.cgContext.drawRadialGradient(gradient, startCenter: center, startRadius: 0, endCenter: center, endRadius: side / 2, options: [])
        }
    }
}

/// The light running along the whole line at the end (Fable's idea 9, `FilmRun`) on the screen: the bright stretch behind
/// it (`bright`, its older half `faint`), the light itself, how strongly it shines and how big it is (1: as the line's
/// light; the light the camera rides to the first stop flashes up bigger, Fuchs 4.12.2026, `FilmRideLight`).
struct FilmLightRun {
    var bright: [[CGPoint]]
    var faint: [[CGPoint]]
    var head: CGPoint?
    var light: Double
    var size = 1.0
}

/// Where a standing photo's stem meets the ground at the end (Fable's idea 9), and how strong its soft shadow is (0 ... 1).
struct FilmFoot {
    var point: CGPoint
    var strength: Double
}

/// One set of the light line's layers, from the bottom: the bands of its soft glow, widest first (`FilmLight.glowBands`),
/// and the bright core. Each is one path for all the line's pieces, so where they meet nothing shows twice.
@MainActor
private final class FilmLightLayers {
    private let group = CALayer()
    private let shapes: [CAShapeLayer]
    private let strength: Double
    private var tone = FilmStyle.warmLine

    /// `glow`: the glow's bands this much stronger (the light run's bright stretch); `core`: the core's width.
    init(glow: Double = 1, core width: Double = FilmLight.coreWidth) {
        strength = glow
        var shapes = FilmLight.glowBands.map { band in
            let shape = CAShapeLayer()
            shape.strokeColor = FilmStyle.warmLine.withAlphaComponent(CGFloat(min(band.opacity * glow, 1))).cgColor
            shape.lineWidth = CGFloat(band.width)
            return shape
        }
        let core = CAShapeLayer()
        core.strokeColor = FilmStyle.warmWhiteLine.cgColor
        core.lineWidth = CGFloat(width)
        shapes.append(core)
        for shape in shapes {
            shape.fillColor = nil
            shape.lineCap = .round
            shape.lineJoin = .round
            shape.actions = FilmLightView.noActions
        }
        self.shapes = shapes
        for shape in shapes { group.addSublayer(shape) }
        group.actions = FilmLightView.noActions
    }

    var opacity: Float {
        get { group.opacity }
        set { group.opacity = newValue }
    }

    func add(to layer: CALayer) {
        layer.addSublayer(group)
    }

    /// The core in `color`, or warm white (nil).
    func core(_ color: UIColor?) {
        shapes.last?.strokeColor = (color ?? FilmStyle.warmWhiteLine).cgColor
    }

    /// The glow's bands in `color`, each as strong as before; the core stays as it is.
    func tint(_ color: UIColor) {
        guard !color.isEqual(tone) else { return }
        tone = color
        for (shape, band) in zip(shapes, FilmLight.glowBands) {
            shape.strokeColor = color.withAlphaComponent(CGFloat(min(band.opacity * strength, 1))).cgColor
        }
    }

    func show(_ pieces: [[CGPoint]]) {
        let path = CGMutablePath()
        for piece in pieces where piece.count >= 2 { path.addLines(between: piece) }
        for shape in shapes { shape.path = path }
    }
}
