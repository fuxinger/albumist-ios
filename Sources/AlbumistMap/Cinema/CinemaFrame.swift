import Foundation

/// Lineare RGB-Farbe für HDR-Atmosphäre, Sonnenlicht und Farb-Harmonisierung.
public struct CinemaColorRGB: Hashable, Codable, Sendable {
    public var r: Double
    public var g: Double
    public var b: Double

    public init(r: Double, g: Double, b: Double) {
        self.r = r
        self.g = g
        self.b = b
    }

    public var isFinite: Bool { r.isFinite && g.isFinite && b.isFinite }

    public static func lerp(_ a: CinemaColorRGB, _ b: CinemaColorRGB, t: Double) -> CinemaColorRGB {
        CinemaColorRGB(
            r: a.r + (b.r - a.r) * t,
            g: a.g + (b.g - a.g) * t,
            b: a.b + (b.b - a.b) * t
        )
    }
}

/// Phase innerhalb der dramaturgischen Zeitachse.
public enum CinemaPhase: String, Hashable, Codable, Sendable {
    case coldOpen
    case transit
    case landingPrimary
    case landingSecondary
    case glimpse
    case epilogue
}

/// Welches Foto eines Stopps im Spatial-Portal aktiv ist.
public enum CinemaPhotoSlot: String, Hashable, Codable, Sendable {
    case primary
    case secondary
}

/// Art des Übergangs zwischen 3D-Relief und Spatial-Foto-Portal.
public enum CinemaTransitionStyle: String, Hashable, Codable, Sendable {
    case none
    case horizonFogWipe
    case breathCut
    case glimpsePass
}

/// Vollständiger Zustand der virtuellen Kinokamera im ENU-Meterraum.
public struct CinemaCameraState: Hashable, Codable, Sendable {
    public var position: CinemaVec3
    public var lookAt: CinemaVec3
    /// Vertikales Sichtfeld im Hochformat (typisch 46°–54°).
    public var verticalFOVDegrees: Double
    /// Bewusst nahe 0° für ruhige Kino-Horizonte.
    public var rollDegrees: Double
    /// Gemessene reale Bodenfreiheit über dem DEM/Grobmodell (Meter).
    public var groundClearanceMeters: Double

    public init(
        position: CinemaVec3,
        lookAt: CinemaVec3,
        verticalFOVDegrees: Double,
        rollDegrees: Double = 0,
        groundClearanceMeters: Double
    ) {
        self.position = position
        self.lookAt = lookAt
        self.verticalFOVDegrees = verticalFOVDegrees
        self.rollDegrees = rollDegrees
        self.groundClearanceMeters = groundClearanceMeters
    }

    public var isFinite: Bool {
        position.isFinite && lookAt.isFinite
            && verticalFOVDegrees.isFinite && rollDegrees.isFinite
            && groundClearanceMeters.isFinite
    }
}

/// Parameter für Pass 1 (SkyAtmosphere) und Pass 2 (AtmosphericTerrain).
public struct CinemaAtmosphereState: Hashable, Codable, Sendable {
    /// Sonnen-Azimut in Grad ab Norden im Uhrzeigersinn (0° N, 90° O, 180° S, 270° W).
    public var sunAzimuthDegrees: Double
    /// Sonnen-Elevation über dem Horizont in Grad.
    public var sunElevationDegrees: Double
    public var sunTint: CinemaColorRGB
    public var skyTint: CinemaColorRGB
    public var ambientTint: CinemaColorRGB
    /// Basis-Extinktion des Talnebels am Talboden (höher = dichter).
    public var fogDensity: Double
    /// Referenzhöhe (m ü. M.), unterhalb derer der Talnebel maximal steht.
    public var fogFloorMeters: Double
    /// Höhenabfall-Konstante des Exponentialnebels (1/m).
    public var fogFalloff: Double
    /// Zusätzlicher Durchflug-Schleier (0..1) für sanfte Portal-Übergänge.
    public var atmosphericVeil: Double

    public var isFinite: Bool {
        sunAzimuthDegrees.isFinite && sunElevationDegrees.isFinite
            && sunTint.isFinite && skyTint.isFinite && ambientTint.isFinite
            && fogDensity.isFinite && fogFloorMeters.isFinite
            && fogFalloff.isFinite && atmosphericVeil.isFinite
    }
}

/// Parameter für Pass 3 (2-Layer Spatial-Portal) und Pass 4 (Depth-of-Field).
public struct CinemaPortalState: Hashable, Codable, Sendable {
    public var stopIndex: Int
    public var slot: CinemaPhotoSlot
    /// Sichtbarkeit des Spatial-Portals (0 = reines 3D-Relief, 1 = Vollbild-Tiefenraum).
    public var alpha: Double
    /// Fortschritt des atmosphärischen Wipes (0..1), steuert Horizon-Lock-Blend.
    public var wipeProgress: Double
    public var transition: CinemaTransitionStyle
    /// Virtueller Vorwärts-Dolly im Foto-Raum (-1..+1).
    public var dolly: Double
    /// Virtuelle Querfahrt durch breite Querformatfotos im Hochformat (-1..+1).
    public var pan: Double
    /// Normierte Parallaxe-Amplitude (0..1); wird auf GPU mit `parallaxSafetyScore` multipliziert.
    public var parallaxWeight: Double
    /// Fokusdistanz im normierten Tiefenpuffer (0 = nah, 1 = unendlich).
    public var focusDepth: Double
    /// Bokeh-Stärke (0 = alles scharf, 1 = starkes Kino-Bokeh).
    public var aperture: Double
    /// Optionales Vorgänger-Portal während eines weichen Breath-Cuts (z. B. Shot 2A -> 2B).
    public var outgoingSlot: CinemaPhotoSlot?
    public var outgoingAlpha: Double
    public var outgoingDolly: Double
    public var outgoingPan: Double

    public init(
        stopIndex: Int,
        slot: CinemaPhotoSlot,
        alpha: Double,
        wipeProgress: Double,
        transition: CinemaTransitionStyle,
        dolly: Double,
        pan: Double,
        parallaxWeight: Double,
        focusDepth: Double,
        aperture: Double,
        outgoingSlot: CinemaPhotoSlot? = nil,
        outgoingAlpha: Double = 0,
        outgoingDolly: Double = 0,
        outgoingPan: Double = 0
    ) {
        self.stopIndex = stopIndex
        self.slot = slot
        self.alpha = alpha
        self.wipeProgress = wipeProgress
        self.transition = transition
        self.dolly = dolly
        self.pan = pan
        self.parallaxWeight = parallaxWeight
        self.focusDepth = focusDepth
        self.aperture = aperture
        self.outgoingSlot = outgoingSlot
        self.outgoingAlpha = outgoingAlpha
        self.outgoingDolly = outgoingDolly
        self.outgoingPan = outgoingPan
    }

    public var isFinite: Bool {
        alpha.isFinite && wipeProgress.isFinite && dolly.isFinite && pan.isFinite
            && parallaxWeight.isFinite && focusDepth.isFinite && aperture.isFinite
            && outgoingAlpha.isFinite && outgoingDolly.isFinite && outgoingPan.isFinite
    }
}

/// Minimale Typografie ohne Karten-UI (Pass 6).
public struct CinemaCaptionState: Hashable, Codable, Sendable {
    public enum Placement: String, Hashable, Codable, Sendable {
        case skyTitle
        case lowerLeading
    }

    public var title: String
    public var subtitle: String
    public var opacity: Double
    public var placement: Placement

    public init(title: String, subtitle: String, opacity: Double, placement: Placement) {
        self.title = title
        self.subtitle = subtitle
        self.opacity = opacity
        self.placement = placement
    }
}

/// Einheitliche Kino-Optik für Pass 4 & 5 über Relief und Fotos identisch.
public struct CinemaPostFXState: Hashable, Codable, Sendable {
    public var fadeToBlack: Double
    public var halationStrength: Double
    public var grainStrength: Double
    public var vignetteStrength: Double

    public var isFinite: Bool {
        fadeToBlack.isFinite && halationStrength.isFinite
            && grainStrength.isFinite && vignetteStrength.isFinite
    }
}

/// Vollständiger, deterministischer Einzelbild-Zustand zum Zeitpunkt `time` (Sekunden).
public struct CinemaFrame: Hashable, Codable, Sendable {
    public var time: Double
    public var phase: CinemaPhase
    public var camera: CinemaCameraState
    public var atmosphere: CinemaAtmosphereState
    public var portal: CinemaPortalState?
    public var caption: CinemaCaptionState?
    public var postFX: CinemaPostFXState

    public var isFinite: Bool {
        time.isFinite && camera.isFinite && atmosphere.isFinite
            && (portal?.isFinite ?? true) && postFX.isFinite
    }
}
