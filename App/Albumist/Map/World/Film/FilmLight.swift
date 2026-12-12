import MapKit
import QuartzCore
import UIKit
import AlbumistCore
import AlbumistMap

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
    /// The big trip's places between the stops (`FilmLightDots`): those of legs drawn whole, and those of legs fading.
    private let dots = CAShapeLayer()
    private let fadingDots = CAShapeLayer()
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
        didSet {
            for part in [solid, fading] { part.core(darkCore) }
            // The big trip's places' dots as the line's core, so they read on the light drawn map as it does.
            for shape in [dots, fadingDots] { shape.fillColor = (darkCore ?? FilmStyle.warmLine).cgColor }
        }
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        isAccessibilityElement = false
        accessibilityElementsHidden = true
        backgroundColor = .clear
        layer.addSublayer(lines)
        // The places' dots on the line, under the light running along it at the end.
        for part in [solid, fading] { part.add(to: lines) }
        for shape in [dots, fadingDots] {
            shape.fillColor = FilmStyle.warmLine.cgColor
            shape.strokeColor = FilmStyle.warmWhiteLine.cgColor
            shape.lineWidth = 1.5
            shape.actions = Self.noActions
            lines.addSublayer(shape)
        }
        for part in [trailFaint, trail] { part.add(to: lines) }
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
              ring: FilmLightRing?, run: FilmLightRun? = nil, photos: [CGRect] = [],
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

    /// The big trip's places between the stops on the line (film review 4.12.2026, probe 5: „weitere Orte nur in der
    /// Routenlinie und in der Übersicht“): a small dot each, as a stop's dot before its visit (`FilmStopView`) but half as
    /// large, on the light drawn map filled as the line's dark core (`darkCore`); in the line's layers, so they keep off
    /// the standing photos at the end and off Apple's logo.
    func show(dots shown: FilmLightDots) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        dots.path = Self.dotsPath(shown.solid)
        fadingDots.path = Self.dotsPath(shown.fading)
        fadingDots.opacity = Float(shown.fadingOpacity)
        CATransaction.commit()
    }

    /// A place's dot: its radius in points (a stop's is 6), with a warm white edge as a stop's.
    static let dotRadius: CGFloat = 3

    private static func dotsPath(_ points: [CGPoint]) -> CGPath? {
        guard !points.isEmpty else { return nil }
        let path = CGMutablePath()
        for point in points {
            path.addEllipse(in: CGRect(x: point.x - dotRadius, y: point.y - dotRadius, width: dotRadius * 2, height: dotRadius * 2))
        }
        return path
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

/// The big trip's places between the stops on the light line (`FilmMap.placeDots`), in the light's points: the dots of
/// the legs drawn whole, and those of the legs fading at the strongest opacity of those legs (`FilmLightLegs.add`).
struct FilmLightDots {
    var solid: [CGPoint] = []
    var fading: [CGPoint] = []
    var fadingOpacity = 0.0

    mutating func add(_ point: CGPoint, opacity: Double) {
        if opacity >= 0.999 {
            solid.append(point)
        } else {
            fading.append(point)
            fadingOpacity = max(fadingOpacity, opacity)
        }
    }
}

/// Where a standing photo's stem meets the ground at the end (Fable's idea 9), and how strong its soft shadow is (0 ... 1).
struct FilmFoot {
    var point: CGPoint
    var strength: Double
}

/// A ring of light on the screen (`FilmLight.ring`): its middle, its radius in points and how strongly it shows.
struct FilmLightRing {
    var center: CGPoint
    var radius: Double
    var opacity: Double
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
