import QuartzCore
import SwiftUI
import UIKit
import AlbumistMap

/// Pitch-coupled horizon haze, directional astronomical EXIF sunlight, and twilight/constellation optical grading over
/// `MKMapView` (`Sprint B`). Uses three pre-allocated `srcOver` `CAGradientLayer`s with disabled implicit actions and
/// clears to `alpha = 0` `44 pt` above `safeAreaInsets.bottom` so Apple's Maps logo and legal link stay uncovered.
@MainActor
final class FilmAtmosphereView: UIView {
    static let attributionClearance: CGFloat = 44

    private let horizonLayer = CAGradientLayer()
    private let sunLayer = CAGradientLayer()
    private let twilightLayer = CAGradientLayer()

    private(set) var lastBottomStopLocation: Double = 1.0
    private(set) var lastHorizonAlpha: Double = 0.0
    private(set) var lastSunPoint: CGPoint = CGPoint(x: 0.5, y: 0.0)

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        isAccessibilityElement = false
        accessibilityElementsHidden = true
        backgroundColor = .clear

        horizonLayer.type = .axial
        horizonLayer.startPoint = CGPoint(x: 0.5, y: 0.0)
        horizonLayer.endPoint = CGPoint(x: 0.5, y: 0.40)

        sunLayer.type = .radial
        sunLayer.startPoint = CGPoint(x: 0.5, y: 0.06)
        sunLayer.endPoint = CGPoint(x: 1.15, y: 0.58)

        twilightLayer.type = .axial
        twilightLayer.startPoint = CGPoint(x: 0.5, y: 0.0)
        twilightLayer.endPoint = CGPoint(x: 0.5, y: 1.0)

        let disabled: [String: any CAAction] = [
            "colors": NSNull(), "locations": NSNull(), "startPoint": NSNull(), "endPoint": NSNull(),
            "opacity": NSNull(), "bounds": NSNull(), "position": NSNull(), "hidden": NSNull(),
        ]
        for sub in [twilightLayer, horizonLayer, sunLayer] {
            sub.actions = disabled
            layer.addSublayer(sub)
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    override func layoutSubviews() {
        super.layoutSubviews()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for sub in [twilightLayer, horizonLayer, sunLayer] { sub.frame = bounds }
        CATransaction.commit()
    }

    /// What it shows now, the lowest first, to be drawn without its layers (`TravelBookStill.Picture`).
    var glows: [FilmSkyGlow] {
        [twilightLayer, horizonLayer, sunLayer].map { layer in
            FilmSkyGlow(place: layer.frame, colours: layer.colors as? [CGColor] ?? [], stops: (layer.locations ?? []).map { CGFloat($0.doubleValue) },
                        from: layer.startPoint, to: layer.endPoint, isRound: layer.type == .radial)
        }
    }

    func update(solar frame: FilmSolarFrame, isLightMap: Bool, constellationDim: Double, safeBottom: CGFloat) {
        let height = max(bounds.height, 1)
        let mapScale = isLightMap ? 0.45 : 1.0
        let solar = frame.solar

        let baseHaze = (0.025 + 0.19 * solar.warmth + 0.14 * solar.twilight) * frame.horizonWeight * mapScale
        let horizonColor = Self.blendedHorizonColor(warmth: max(solar.warmth, 0.35), twilight: solar.twilight)
        lastHorizonAlpha = baseHaze

        let relRad = frame.relativeAzimuth * .pi / 180.0
        let sunX = 0.5 + 0.44 * sin(relRad)
        let sunY = 0.04 + 0.14 * (1 - cos(relRad)) * 0.5
        let forwardFacing = 0.45 + 0.55 * max(cos(relRad * 0.5), 0)
        let activeWarmLight = max(solar.warmth, solar.twilight * 0.5)
        let sunAlpha = 0.24 * solar.directionalStrength * activeWarmLight * (0.35 + 0.65 * frame.horizonWeight) * forwardFacing * mapScale
        let sunTone = Self.blendedColor(from: FilmStyle.solarDaySky, to: FilmStyle.solarGolden,
                                        share: max(solar.warmth, 0.65))
        lastSunPoint = CGPoint(x: sunX, y: sunY)

        let clearHeight = min(safeBottom + Self.attributionClearance, height * 0.45)
        let clearStart = max(min(Double((height - clearHeight - 36) / height), 0.88), 0.45)
        let clearEnd = max(min(Double((height - clearHeight) / height), 0.96), clearStart + 0.04)
        lastBottomStopLocation = clearEnd

        let ambientTwilight = solar.twilight * (isLightMap ? 0.14 : 0.28)
        let topShade = min(max(ambientTwilight + constellationDim + (isLightMap ? 0.01 : 0.025) * solar.warmth, 0), 0.52)
        let midShade = min(max(ambientTwilight * 0.85 + constellationDim * 0.92, 0), 0.46)
        let shadeBase = constellationDim > 0.05
            ? UIColor(red: 0.04, green: 0.06, blue: 0.14, alpha: 1)
            : FilmStyle.solarTwilight

        CATransaction.begin()
        CATransaction.setDisableActions(true)

        horizonLayer.colors = [
            horizonColor.withAlphaComponent(CGFloat(baseHaze)).cgColor,
            horizonColor.withAlphaComponent(CGFloat(baseHaze * 0.42)).cgColor,
            horizonColor.withAlphaComponent(0).cgColor,
        ]
        horizonLayer.locations = [0.0, 0.52, 1.0]

        sunLayer.startPoint = lastSunPoint
        sunLayer.endPoint = CGPoint(x: sunX + (sunX >= 0.5 ? -0.75 : 0.75), y: min(sunY + 0.58, 0.82))
        sunLayer.colors = [
            sunTone.withAlphaComponent(CGFloat(sunAlpha)).cgColor,
            sunTone.withAlphaComponent(CGFloat(sunAlpha * 0.35)).cgColor,
            sunTone.withAlphaComponent(0).cgColor,
        ]
        sunLayer.locations = [0.0, 0.48, 1.0]

        twilightLayer.colors = [
            shadeBase.withAlphaComponent(CGFloat(topShade)).cgColor,
            shadeBase.withAlphaComponent(CGFloat(midShade)).cgColor,
            shadeBase.withAlphaComponent(CGFloat(midShade * 0.55)).cgColor,
            shadeBase.withAlphaComponent(0).cgColor,
            shadeBase.withAlphaComponent(0).cgColor,
        ]
        twilightLayer.locations = [
            0.0,
            0.42,
            NSNumber(value: clearStart),
            NSNumber(value: clearEnd),
            1.0,
        ]

        CATransaction.commit()
    }

    private static func blendedHorizonColor(warmth: Double, twilight: Double) -> UIColor {
        let dayToGold = blendedColor(from: FilmStyle.solarDaySky, to: FilmStyle.solarGolden, share: warmth)
        return blendedColor(from: dayToGold, to: FilmStyle.solarTwilight, share: twilight * 0.75)
    }

    private static func blendedColor(from a: UIColor, to b: UIColor, share: Double) -> UIColor {
        let t = CGFloat(min(max(share, 0), 1))
        var r1: CGFloat = 0, g1: CGFloat = 0, b1: CGFloat = 0, a1: CGFloat = 0
        var r2: CGFloat = 0, g2: CGFloat = 0, b2: CGFloat = 0, a2: CGFloat = 0
        a.getRed(&r1, green: &g1, blue: &b1, alpha: &a1)
        b.getRed(&r2, green: &g2, blue: &b2, alpha: &a2)
        return UIColor(red: r1 + (r2 - r1) * t, green: g1 + (g2 - g1) * t, blue: b1 + (b2 - b1) * t, alpha: 1)
    }
}

/// One of the sky's lights in numbers. Core Animation's layers are no way to draw off the main thread: other apps crashed there on their
/// commits (Apple's forums, 773107), and Apple calls it „extremely inefficient relative to just drawing your content directly“ (774527).
struct FilmSkyGlow {
    let place: CGRect, colours: [CGColor], stops: [CGFloat]
    /// In shares of `place`, as a `CAGradientLayer` has them: along the line between them, or round `from` with `to` on its edge.
    let from: CGPoint, to: CGPoint, isRound: Bool

    func draw(in context: CGContext) {
        guard !place.isEmpty, colours.count == stops.count, let space = CGColorSpace(name: CGColorSpace.sRGB),
              let fade = CGGradient(colorsSpace: space, colors: colours as CFArray, locations: stops) else { return }
        let options: CGGradientDrawingOptions = [.drawsBeforeStartLocation, .drawsAfterEndLocation]
        context.saveGState()
        context.clip(to: place)
        context.translateBy(x: place.minX, y: place.minY)
        context.scaleBy(x: place.width, y: place.height)
        if isRound {
            context.translateBy(x: from.x, y: from.y)
            context.scaleBy(x: max(abs(to.x - from.x), 0.001), y: max(abs(to.y - from.y), 0.001))
            context.drawRadialGradient(fade, startCenter: .zero, startRadius: 0, endCenter: .zero, endRadius: 1, options: options)
        } else {
            context.drawLinearGradient(fade, start: from, end: to, options: options)
        }
        context.restoreGState()
    }
}

struct FilmAtmosphereLayer: UIViewRepresentable {
    let map: FilmMap

    func makeUIView(context: Context) -> FilmAtmosphereView { map.atmosphere }
    func updateUIView(_ view: FilmAtmosphereView, context: Context) {}
}
