import Foundation
import AlbumistCore

/// Normalized rectangle (`0 ... 1` in image coordinates, origin top-left) with `Hashable & Sendable` conformance for
/// face boxes, saliency boxes, and screen-aspect crop windows (`Sprint C`).
public struct FilmNormalizedRect: Hashable, Sendable {
    public var x: Double
    public var y: Double
    public var width: Double
    public var height: Double

    public init(x: Double, y: Double, width: Double, height: Double) {
        self.x = x
        self.y = y
        self.width = max(width, 0)
        self.height = max(height, 0)
    }

    public init(_ rect: PhotoPair.Rect) {
        self.init(x: rect.x, y: rect.y, width: rect.width, height: rect.height)
    }

    public var rect: PhotoPair.Rect {
        PhotoPair.Rect(x: x, y: y, width: width, height: height)
    }

    public var maxX: Double { x + width }
    public var maxY: Double { y + height }
    public var midX: Double { x + width * 0.5 }
    public var midY: Double { y + height * 0.5 }
    public var area: Double { width * height }

    /// Expands a face box with natural portrait headroom and side breathing room, clamped to `[0, 1]`.
    public func expandedForFace() -> FilmNormalizedRect {
        let padX = width * 0.18
        let padTop = height * 0.30
        let padBottom = height * 0.20
        let left = max(x - padX, 0)
        let top = max(y - padTop, 0)
        let right = min(maxX + padX, 1)
        let bottom = min(maxY + padBottom, 1)
        return FilmNormalizedRect(x: left, y: top, width: right - left, height: bottom - top)
    }

    public func contains(_ other: FilmNormalizedRect, tolerance: Double = 0.008) -> Bool {
        other.x >= x - tolerance
            && other.maxX <= maxX + tolerance
            && other.y >= y - tolerance
            && other.maxY <= maxY + tolerance
    }
}

/// How a single landing stop's primary photo is staged on the portrait screen (`Sprint C`).
public enum FilmPhotoPresentation: String, Codable, Hashable, Sendable {
    /// Edge-to-edge full-screen crop around the face-safe / salient focus point, animated with 2.5D spatial parallax.
    case fullBleed
    /// Uncut warm-bordered editorial print over the photo's soft colour wash (`FilmPhoto.wholePlace`), preventing
    /// severed faces on wide group shots and preserving wide panoramic compositions.
    case editorialPrint
}

/// Result of `FilmPhotoFraming.plan(...)` for one stop's primary photo.
public struct FilmPhotoFramingPlan: Hashable, Sendable {
    public var presentation: FilmPhotoPresentation
    public var cropWindow: FilmNormalizedRect
    /// Focus coordinates (`0 ... 1`) mapped into `cropWindow`, driving zoom anchor and 2.5D focal plane.
    public var focusX: Double
    public var focusY: Double
    /// Whether naive saliency-only centering would have clipped at least one detected face.
    public var rescuedFaceFromDefaultCrop: Bool

    public init(
        presentation: FilmPhotoPresentation,
        cropWindow: FilmNormalizedRect,
        focusX: Double,
        focusY: Double,
        rescuedFaceFromDefaultCrop: Bool
    ) {
        self.presentation = presentation
        self.cropWindow = cropWindow
        self.focusX = min(max(focusX, 0), 1)
        self.focusY = min(max(focusY, 0), 1)
        self.rescuedFaceFromDefaultCrop = rescuedFaceFromDefaultCrop
    }
}

/// Pure geometric framing engine (`Sprint C`): re-centers full-bleed crops to protect off-center faces and switches to
/// `.editorialPrint` whenever faces or wide landscape subjects cannot fit cleanly inside a portrait crop slice.
public enum FilmPhotoFraming {
    /// Panoramas and 16:9 wide landscapes at or above this aspect ratio (`width / height`) stage uncut as editorial prints.
    public static let panoramicPrintAspect = 1.62
    /// Classic 4:3 / 3:2 landscapes (`>= 1.22`) switch to editorial prints when multiple faces or wide salient spans exist.
    public static let landscapePrintAspect = 1.22
    /// Relative salient horizontal spread (compared to `cropWindow.width`) above which a landscape prefers `.editorialPrint`.
    public static let wideSalientSpreadFactor = 1.28

    public static func plan(
        imageAspect: Double,
        screenAspect: Double,
        focus: (x: Double, y: Double),
        faces: [FilmNormalizedRect] = [],
        salientBoxes: [FilmNormalizedRect] = [],
        isPaired: Bool = false,
        edition: FilmEdition = .journey
    ) -> FilmPhotoFramingPlan {
        let safeImageAspect = max(imageAspect, 0.1)
        let safeScreenAspect = max(screenAspect, 0.1)
        let defaultWindow = standardCropWindow(imageAspect: safeImageAspect, screenAspect: safeScreenAspect, focus: focus)

        guard edition == .journey else {
            let inDefault = mapPoint(focus, into: defaultWindow)
            return FilmPhotoFramingPlan(
                presentation: .fullBleed,
                cropWindow: defaultWindow,
                focusX: inDefault.x,
                focusY: inDefault.y,
                rescuedFaceFromDefaultCrop: false
            )
        }

        let expandedFaces = faces.filter { $0.width > 0.015 && $0.height > 0.015 }.map { $0.expandedForFace() }
        let defaultClipsFace = expandedFaces.contains { !defaultWindow.contains($0) }

        let (optimalWindow, blendedFocus) = faceAwareCropWindow(
            imageAspect: safeImageAspect,
            screenAspect: safeScreenAspect,
            focus: focus,
            expandedFaces: expandedFaces,
            rawFaces: faces
        )
        let inCrop = mapPoint(blendedFocus, into: optimalWindow)
        let stillClipsFace = expandedFaces.contains { !optimalWindow.contains($0) }
        let rescued = defaultClipsFace && !stillClipsFace

        if isPaired {
            return FilmPhotoFramingPlan(
                presentation: .fullBleed,
                cropWindow: optimalWindow,
                focusX: inCrop.x,
                focusY: inCrop.y,
                rescuedFaceFromDefaultCrop: rescued
            )
        }

        let presentation: FilmPhotoPresentation
        if stillClipsFace {
            presentation = .editorialPrint
        } else if safeImageAspect >= panoramicPrintAspect {
            presentation = .editorialPrint
        } else if safeImageAspect >= landscapePrintAspect
            && (expandedFaces.count >= 2 || hasWideSalientSpan(salientBoxes, windowWidth: optimalWindow.width)) {
            presentation = .editorialPrint
        } else {
            presentation = .fullBleed
        }

        return FilmPhotoFramingPlan(
            presentation: presentation,
            cropWindow: optimalWindow,
            focusX: inCrop.x,
            focusY: inCrop.y,
            rescuedFaceFromDefaultCrop: rescued
        )
    }

    public static func standardCropWindow(
        imageAspect: Double,
        screenAspect: Double,
        focus: (x: Double, y: Double)
    ) -> FilmNormalizedRect {
        let wNorm = imageAspect > screenAspect ? screenAspect / imageAspect : 1.0
        let hNorm = imageAspect > screenAspect ? 1.0 : imageAspect / screenAspect
        let x = min(max(focus.x - wNorm * 0.5, 0), 1 - wNorm)
        let y = min(max(focus.y - hNorm * 0.5, 0), 1 - hNorm)
        return FilmNormalizedRect(x: x, y: y, width: wNorm, height: hNorm)
    }

    private static func faceAwareCropWindow(
        imageAspect: Double,
        screenAspect: Double,
        focus: (x: Double, y: Double),
        expandedFaces: [FilmNormalizedRect],
        rawFaces: [FilmNormalizedRect]
    ) -> (window: FilmNormalizedRect, focus: (x: Double, y: Double)) {
        guard !expandedFaces.isEmpty else {
            return (standardCropWindow(imageAspect: imageAspect, screenAspect: screenAspect, focus: focus), focus)
        }
        let wNorm = imageAspect > screenAspect ? screenAspect / imageAspect : 1.0
        let hNorm = imageAspect > screenAspect ? 1.0 : imageAspect / screenAspect

        var totalWeight = 0.0, sumX = 0.0, sumY = 0.0
        for face in rawFaces where face.area > 0 {
            let w = max(face.area, 1e-4)
            sumX += face.midX * w
            sumY += face.midY * w
            totalWeight += w
        }
        let faceFocusX = totalWeight > 0 ? sumX / totalWeight : focus.x
        let faceFocusY = totalWeight > 0 ? sumY / totalWeight : focus.y
        let targetFocus = (x: 0.75 * faceFocusX + 0.25 * focus.x, y: 0.75 * faceFocusY + 0.25 * focus.y)

        let unionLeft = expandedFaces.map(\.x).min() ?? 0
        let unionRight = expandedFaces.map(\.maxX).max() ?? 1
        let unionTop = expandedFaces.map(\.y).min() ?? 0
        let unionBottom = expandedFaces.map(\.maxY).max() ?? 1

        let x: Double
        if unionRight - unionLeft <= wNorm {
            let lowX = max(unionRight - wNorm, 0)
            let highX = min(unionLeft, 1 - wNorm)
            x = min(max(targetFocus.x - wNorm * 0.5, lowX), highX)
        } else {
            x = min(max((unionLeft + unionRight - wNorm) * 0.5, 0), 1 - wNorm)
        }

        let y: Double
        if unionBottom - unionTop <= hNorm {
            let lowY = max(unionBottom - hNorm, 0)
            let highY = min(unionTop, 1 - hNorm)
            y = min(max(targetFocus.y - hNorm * 0.5, lowY), highY)
        } else {
            y = min(max((unionTop + unionBottom - hNorm) * 0.5, 0), 1 - hNorm)
        }

        return (FilmNormalizedRect(x: x, y: y, width: wNorm, height: hNorm), targetFocus)
    }

    private static func hasWideSalientSpan(_ boxes: [FilmNormalizedRect], windowWidth: Double) -> Bool {
        let valid = boxes.filter { $0.width > 0.03 && $0.height > 0.03 }
        guard let left = valid.map(\.x).min(), let right = valid.map(\.maxX).max() else { return false }
        return (right - left) > windowWidth * wideSalientSpreadFactor
    }

    private static func mapPoint(_ point: (x: Double, y: Double), into window: FilmNormalizedRect) -> (x: Double, y: Double) {
        let fx = window.width > 1e-6 ? (point.x - window.x) / window.width : 0.5
        let fy = window.height > 1e-6 ? (point.y - window.y) / window.height : 0.5
        return (min(max(fx, 0), 1), min(max(fy, 0), 1))
    }
}
