import Foundation
import AlbumistCore

/// Plattformfreies Höhen-Abtastmodell für den DEM-Kollisionsschutz.
/// Kann in Produktion & Linux-Tests direkt aus `height_coarse.json` befüllt werden
/// oder konservativ zwischen den bekannten Stopp-Höhen interpolieren.
public struct CinemaElevationSampler: Hashable, Codable, Sendable {
    public var gridSize: Int
    public var extentMeters: Double
    /// Zeilenweise Nord-nach-Süd gespeicherte Maximalhöhen (Meter ü. M.).
    public var rowsNorthToSouth: [[Double]]

    public init(gridSize: Int, extentMeters: Double, rowsNorthToSouth: [[Double]]) {
        self.gridSize = gridSize
        self.extentMeters = extentMeters
        self.rowsNorthToSouth = rowsNorthToSouth
    }

    /// Fallback ohne externes Gitter: konservatives Höhenprofil aus den Stopp-Höhen.
    public static func fromStops(_ stops: [CinemaVec3], extentMeters: Double = 61_440.0) -> CinemaElevationSampler {
        let peak = stops.map(\.up).max() ?? 600.0
        return CinemaElevationSampler(gridSize: 1, extentMeters: extentMeters, rowsNorthToSouth: [[peak]])
    }

    /// Konservative Bodenhöhe (Meter ü. M.) am ENU-Punkt `point` (Maximum der 4 umliegenden Zellen).
    public func conservativeGroundHeight(at point: CinemaVec3, frame: CinemaCoordinateFrame) -> Double {
        guard gridSize > 0, rowsNorthToSouth.count == gridSize else { return 0 }
        if gridSize == 1 { return rowsNorthToSouth[0].first ?? 0 }

        let (u, v) = frame.textureUV(for: point)
        let fx = min(max(u, 0), 1) * Double(gridSize - 1)
        let fy = min(max(v, 0), 1) * Double(gridSize - 1)
        let x0 = Int(floor(fx)), x1 = min(x0 + 1, gridSize - 1)
        let y0 = Int(floor(fy)), y1 = min(y0 + 1, gridSize - 1)

        let h00 = rowsNorthToSouth[y0][x0]
        let h10 = rowsNorthToSouth[y0][x1]
        let h01 = rowsNorthToSouth[y1][x0]
        let h11 = rowsNorthToSouth[y1][x1]
        return max(max(h00, h10), max(h01, h11))
    }
}

/// Licht- und Paletten-Profil eines Zielstopps (lineare RGB-Werte für den HDR-Shader).
public struct CinemaLightProfile: Hashable, Codable, Sendable {
    public var sunAzimuthDegrees: Double
    public var sunElevationDegrees: Double
    public var sunTint: CinemaColorRGB
    public var skyTint: CinemaColorRGB
    public var ambientTint: CinemaColorRGB
    public var fogDensity: Double
    public var fogFloorMeters: Double

    public init(
        sunAzimuthDegrees: Double,
        sunElevationDegrees: Double,
        sunTint: CinemaColorRGB,
        skyTint: CinemaColorRGB,
        ambientTint: CinemaColorRGB,
        fogDensity: Double,
        fogFloorMeters: Double
    ) {
        self.sunAzimuthDegrees = sunAzimuthDegrees
        self.sunElevationDegrees = sunElevationDegrees
        self.sunTint = sunTint
        self.skyTint = skyTint
        self.ambientTint = ambientTint
        self.fogDensity = fogDensity
        self.fogFloorMeters = fogFloorMeters
    }
}

/// Eingabe-Beschreibung eines Stopps für die 24-Sekunden-PoC-Zeitachse.
public struct CinemaStopSpec: Hashable, Codable, Sendable {
    public var name: String
    public var dayLabel: String
    public var coordinate: GeoCoordinate
    public var altitudeMeters: Double
    public var hasSecondaryPhoto: Bool
    public var isGlimpse: Bool
    public var light: CinemaLightProfile

    public init(
        name: String,
        dayLabel: String,
        coordinate: GeoCoordinate,
        altitudeMeters: Double,
        hasSecondaryPhoto: Bool = false,
        isGlimpse: Bool = false,
        light: CinemaLightProfile
    ) {
        self.name = name
        self.dayLabel = dayLabel
        self.coordinate = coordinate
        self.altitudeMeters = altitudeMeters
        self.hasSecondaryPhoto = hasSecondaryPhoto
        self.isGlimpse = isGlimpse
        self.light = light
    }
}

/// Deterministische Zeitachse für den 24-Sekunden-PoC („Tiefe & Horizont“).
/// Reine Funktion: identisches `t` liefert unter Linux und iOS bit-identische `CinemaFrame`-Werte.
public struct CinemaTimeline: Sendable {
    public static let pocDuration: Double = 24.0
    public static let minGroundClearanceMeters: Double = 120.0

    public let title: String
    public let when: String
    public let frame: CinemaCoordinateFrame
    public let stops: [CinemaStopSpec]
    public let stopPoints: [CinemaVec3]
    public let elevation: CinemaElevationSampler
    public let duration: Double

    public init(
        title: String,
        when: String,
        frame: CinemaCoordinateFrame,
        stops: [CinemaStopSpec],
        elevation: CinemaElevationSampler? = nil
    ) {
        precondition(stops.count == 3, "Der 24-Sekunden-PoC erwartet exakt 3 Stationen.")
        self.title = title
        self.when = when
        self.frame = frame
        self.stops = stops
        let projected = stops.map { frame.project($0.coordinate, altitudeMeters: $0.altitudeMeters) }
        self.stopPoints = projected
        self.elevation = elevation ?? .fromStops(projected, extentMeters: frame.extentMeters)
        self.duration = Self.pocDuration
    }

    /// Exakte Build-73-Referenzdaten der ersten drei Toskana-Stationen (lineare HDR-Lichtdefaults).
    public static func tuscanyPoC(elevation: CinemaElevationSampler? = nil) -> CinemaTimeline {
        let montepulcianoLight = CinemaLightProfile(
            sunAzimuthDegrees: 105.0,
            sunElevationDegrees: 14.0,
            sunTint: CinemaColorRGB(r: 1.00, g: 0.72, b: 0.43),
            skyTint: CinemaColorRGB(r: 0.15, g: 0.30, b: 0.64),
            ambientTint: CinemaColorRGB(r: 0.05, g: 0.06, b: 0.10),
            fogDensity: 0.00018,
            fogFloorMeters: 380.0
        )
        let sanQuiricoLight = CinemaLightProfile(
            sunAzimuthDegrees: 92.0,
            sunElevationDegrees: 9.0,
            sunTint: CinemaColorRGB(r: 1.00, g: 0.52, b: 0.17),
            skyTint: CinemaColorRGB(r: 0.28, g: 0.24, b: 0.43),
            ambientTint: CinemaColorRGB(r: 0.07, g: 0.05, b: 0.06),
            fogDensity: 0.00032,
            fogFloorMeters: 360.0
        )
        let montalcinoLight = CinemaLightProfile(
            sunAzimuthDegrees: 122.0,
            sunElevationDegrees: 22.0,
            sunTint: CinemaColorRGB(r: 1.00, g: 0.83, b: 0.61),
            skyTint: CinemaColorRGB(r: 0.11, g: 0.30, b: 0.75),
            ambientTint: CinemaColorRGB(r: 0.04, g: 0.06, b: 0.11),
            fogDensity: 0.00012,
            fogFloorMeters: 340.0
        )

        let stops = [
            CinemaStopSpec(
                name: "Montepulciano",
                dayLabel: "Tag 1",
                coordinate: GeoCoordinate(latitude: 43.0925, longitude: 11.7808),
                altitudeMeters: 605,
                hasSecondaryPhoto: false,
                isGlimpse: false,
                light: montepulcianoLight
            ),
            CinemaStopSpec(
                name: "San Quirico d'Orcia",
                dayLabel: "Tag 2",
                coordinate: GeoCoordinate(latitude: 43.0642, longitude: 11.6108),
                altitudeMeters: 410,
                hasSecondaryPhoto: true,
                isGlimpse: false,
                light: sanQuiricoLight
            ),
            CinemaStopSpec(
                name: "Montalcino",
                dayLabel: "Tag 3",
                coordinate: GeoCoordinate(latitude: 43.0580, longitude: 11.4890),
                altitudeMeters: 564,
                hasSecondaryPhoto: false,
                isGlimpse: true,
                light: montalcinoLight
            ),
        ]

        return CinemaTimeline(
            title: "Toskana",
            when: "September 2025",
            frame: .tuscanyPoC,
            stops: stops,
            elevation: elevation
        )
    }

    // MARK: - Frame-Evaluation

    public func frame(at rawTime: Double) -> CinemaFrame {
        let t = min(max(rawTime, 0.0), duration)
        return CinemaFrame(
            time: t,
            phase: phase(at: t),
            camera: camera(at: t),
            atmosphere: atmosphere(at: t),
            portal: portal(at: t),
            caption: caption(at: t),
            postFX: postFX(at: t)
        )
    }

    private func phase(at t: Double) -> CinemaPhase {
        switch t {
        case ..<5.0: return .coldOpen
        case ..<10.0: return .transit
        case ..<15.0: return .landingPrimary
        case ..<19.0: return .landingSecondary
        case ..<20.8: return .transit
        case ..<23.2: return .glimpse
        default: return .epilogue
        }
    }

    // MARK: - Kamera-Choreografie (ENU-Meter, garantierte Bodenfreiheit >= 120 m)

    private func camera(at t: Double) -> CinemaCameraState {
        let p0 = stopPoints[0] // Montepulciano (605 m)
        let p1 = stopPoints[1] // San Quirico (410 m)
        let p2 = stopPoints[2] // Montalcino (564 m)

        let dir01 = (p1 - p0).normalized()
        let dir12 = (p2 - p1).normalized()

        let startPos = CinemaVec3(east: p0.east - dir01.east * 1800, north: p0.north - dir01.north * 1800, up: p0.up + 315)
        let arrival1Pos = CinemaVec3(east: p1.east - dir01.east * 1400, north: p1.north - dir01.north * 1400, up: p1.up + 270)
        let depart1Pos = CinemaVec3(east: p1.east - dir12.east * 1200, north: p1.north - dir12.north * 1200, up: p1.up + 290)
        let arrival2Pos = CinemaVec3(east: p2.east - dir12.east * 1100, north: p2.north - dir12.north * 1100, up: p2.up + 260)
        let epiloguePos = CinemaVec3(east: p2.east + dir12.east * 1600, north: p2.north + dir12.north * 1600, up: p2.up + 420)

        var rawPos: CinemaVec3
        var lookTarget: CinemaVec3
        var fov = 50.0

        if t < 5.0 {
            let u = smootherstep(t, from: 3.4, to: 5.0)
            let near0 = CinemaVec3(east: p0.east - dir01.east * 900, north: p0.north - dir01.north * 900, up: p0.up + 240)
            rawPos = .lerp(near0, startPos, t: u)
            lookTarget = CinemaVec3(east: p0.east + dir01.east * 5500, north: p0.north + dir01.north * 5500, up: p1.up + 80)
            fov = 48.0 + 2.0 * u
        } else if t < 10.0 {
            let u = smootherstep(t, from: 5.0, to: 10.0)
            let arcLift = sin(.pi * u) * 180.0
            let base = CinemaVec3.lerp(startPos, arrival1Pos, t: u)
            rawPos = CinemaVec3(east: base.east, north: base.north, up: base.up + arcLift)
            let ahead = CinemaVec3.lerp(p0 + dir01 * 5500, p1 + dir01 * 6500, t: u)
            lookTarget = CinemaVec3(east: ahead.east, north: ahead.north, up: p1.up + 60.0 + 90.0 * smootherstep(t, from: 8.5, to: 10.0))
            fov = 50.0 + 2.0 * sin(.pi * u)
        } else if t < 19.0 {
            let u = smootherstep(t, from: 11.2, to: 18.6)
            rawPos = .lerp(arrival1Pos, depart1Pos, t: u)
            let ahead = CinemaVec3.lerp(p1 + dir01 * 6500, p2 + dir12 * 4500, t: u)
            lookTarget = CinemaVec3(east: ahead.east, north: ahead.north, up: p2.up + 40)
            fov = 50.0
        } else if t < 20.8 {
            let u = smootherstep(t, from: 19.0, to: 20.8)
            let arcLift = sin(.pi * u) * 95.0
            let base = CinemaVec3.lerp(depart1Pos, arrival2Pos, t: u)
            rawPos = CinemaVec3(east: base.east, north: base.north, up: base.up + arcLift)
            let ahead = CinemaVec3.lerp(p2 + dir12 * 3500, p2 + dir12 * 7000, t: u)
            lookTarget = CinemaVec3(east: ahead.east, north: ahead.north, up: p2.up + 70)
            fov = 51.0
        } else {
            let u = smootherstep(t, from: 20.8, to: 24.0)
            rawPos = .lerp(arrival2Pos, epiloguePos, t: u)
            lookTarget = CinemaVec3(east: p2.east + dir12.east * 12000, north: p2.north + dir12.north * 12000, up: p2.up + 120)
            fov = 51.0 - 3.0 * u
        }

        let ground = elevation.conservativeGroundHeight(at: rawPos, frame: frame)
        let safeUp = max(rawPos.up, ground + Self.minGroundClearanceMeters)
        let clampedPos = CinemaVec3(east: rawPos.east, north: rawPos.north, up: safeUp)
        let clearance = clampedPos.up - ground

        return CinemaCameraState(
            position: clampedPos,
            lookAt: lookTarget,
            verticalFOVDegrees: fov,
            rollDegrees: 0,
            groundClearanceMeters: clearance
        )
    }

    // MARK: - Foto-gekoppelte Atmosphäre

    private func atmosphere(at t: Double) -> CinemaAtmosphereState {
        let l0 = stops[0].light
        let l1 = stops[1].light
        let l2 = stops[2].light

        let active: CinemaLightProfile
        if t < 5.0 {
            active = l0
        } else if t < 10.0 {
            active = blendLight(l0, l1, t: smootherstep(t, from: 5.0, to: 10.0))
        } else if t < 19.0 {
            active = l1
        } else if t < 21.2 {
            active = blendLight(l1, l2, t: smootherstep(t, from: 19.0, to: 21.2))
        } else {
            active = l2
        }

        let veilExit0 = gaussianPulse(t, center: 4.35, sigma: 0.42) * 0.55
        let veilEnter1 = gaussianPulse(t, center: 10.10, sigma: 0.55) * 0.80
        let veilExit1 = gaussianPulse(t, center: 18.85, sigma: 0.38) * 0.50
        let veilEnter2 = gaussianPulse(t, center: 20.90, sigma: 0.35) * 0.55
        let veil = min(max(max(veilExit0, veilEnter1), max(veilExit1, veilEnter2)), 0.85)

        return CinemaAtmosphereState(
            sunAzimuthDegrees: active.sunAzimuthDegrees,
            sunElevationDegrees: active.sunElevationDegrees,
            sunTint: active.sunTint,
            skyTint: active.skyTint,
            ambientTint: active.ambientTint,
            fogDensity: active.fogDensity,
            fogFloorMeters: active.fogFloorMeters,
            fogFalloff: 0.0085,
            atmosphericVeil: veil
        )
    }

    // MARK: - 3D-Spatial-Photo-Portale

    private func portal(at t: Double) -> CinemaPortalState? {
        // 00.0 - 05.0 s: Cold Open Montepulciano
        if t < 5.0 {
            let exit = smootherstep(t, from: 3.8, to: 5.0)
            let progress = t / 5.0
            return CinemaPortalState(
                stopIndex: 0,
                slot: .primary,
                alpha: 1.0 - exit,
                wipeProgress: 1.0 - exit,
                transition: exit > 0 ? .horizonFogWipe : .none,
                dolly: 0.35 * progress - 0.55 * exit,
                pan: -0.18 + 0.36 * progress,
                parallaxWeight: 0.75,
                focusDepth: 0.25 + 0.35 * smootherstep(t, from: 0.5, to: 3.5),
                aperture: 0.32
            )
        }

        // 09.6 - 15.0 s: San Quirico Shot A (Horizon-Lock-Eintauchen + Panorama-Querfahrt)
        if t >= 9.6 && t < 15.0 {
            let enter = smootherstep(t, from: 9.6, to: 11.0)
            let local = (t - 9.6) / 5.4
            return CinemaPortalState(
                stopIndex: 1,
                slot: .primary,
                alpha: enter,
                wipeProgress: enter,
                transition: enter < 1.0 ? .horizonFogWipe : .none,
                dolly: 0.10 + 0.28 * local,
                pan: -0.58 + 1.16 * smoothstep(local),
                parallaxWeight: 0.85,
                focusDepth: 0.65 - 0.35 * smootherstep(t, from: 11.0, to: 14.2),
                aperture: 0.28
            )
        }

        // 15.0 - 19.2 s: San Quirico Shot B (Zypressen-Stresstest, nahtloser 0,35-s-Breath-Cut)
        if t >= 15.0 && t < 19.2 {
            let cut = smootherstep(t, from: 15.0, to: 15.35)
            let exit = smootherstep(t, from: 18.4, to: 19.2)
            let local = (t - 15.0) / 4.2
            let inCut = cut < 1.0
            return CinemaPortalState(
                stopIndex: 1,
                slot: .secondary,
                alpha: cut * (1.0 - exit),
                wipeProgress: inCut ? 1.0 : (1.0 - exit),
                transition: inCut ? .breathCut : (exit > 0 ? .horizonFogWipe : .none),
                dolly: -0.05 + 0.42 * local,
                pan: -0.10 + 0.20 * local,
                parallaxWeight: 0.65,
                focusDepth: 0.18 + 0.22 * smootherstep(t, from: 15.6, to: 18.0),
                aperture: 0.45,
                outgoingSlot: inCut ? .primary : nil,
                outgoingAlpha: inCut ? (1.0 - cut) : 0,
                // Kontinuierliche Fortsetzung der Shot-A-Endwerte (0.38 / +0.58) ohne Kameraruck
                outgoingDolly: inCut ? (0.38 + 0.03 * cut) : 0,
                outgoingPan: inCut ? (0.58 + 0.04 * cut) : 0
            )
        }

        // 20.6 - 23.4 s: Montalcino Streiflicht-Glimpse (durchgängiger Vorwärtsimpuls)
        if t >= 20.6 && t < 23.4 {
            let enter = smootherstep(t, from: 20.6, to: 21.15)
            let exit = smootherstep(t, from: 22.8, to: 23.4)
            let local = (t - 20.6) / 2.8
            return CinemaPortalState(
                stopIndex: 2,
                slot: .primary,
                alpha: enter * (1.0 - exit),
                wipeProgress: enter * (1.0 - exit),
                transition: .glimpsePass,
                dolly: -0.15 + 0.60 * local,
                pan: -0.22 + 0.44 * local,
                parallaxWeight: 0.70,
                focusDepth: 0.35,
                aperture: 0.26
            )
        }

        return nil
    }

    // MARK: - Minimale Typografie & Post-FX

    private func caption(at t: Double) -> CinemaCaptionState? {
        if t >= 0.8 && t <= 4.1 {
            let op = smootherstep(t, from: 0.8, to: 1.4) * (1.0 - smootherstep(t, from: 3.4, to: 4.1))
            return CinemaCaptionState(title: title, subtitle: when, opacity: op, placement: .skyTitle)
        }
        if t >= 10.8 && t <= 14.5 {
            let op = smootherstep(t, from: 10.8, to: 11.4) * (1.0 - smootherstep(t, from: 13.8, to: 14.5))
            return CinemaCaptionState(title: stops[1].name, subtitle: stops[1].dayLabel, opacity: op, placement: .lowerLeading)
        }
        if t >= 21.0 && t <= 23.1 {
            let op = smootherstep(t, from: 21.0, to: 21.4) * (1.0 - smootherstep(t, from: 22.6, to: 23.1))
            return CinemaCaptionState(title: stops[2].name, subtitle: stops[2].dayLabel, opacity: op, placement: .lowerLeading)
        }
        return nil
    }

    private func postFX(at t: Double) -> CinemaPostFXState {
        let fadeIn = 1.0 - smootherstep(t, from: 0.0, to: 0.65)
        let fadeOut = smootherstep(t, from: 23.1, to: 24.0)
        return CinemaPostFXState(
            fadeToBlack: max(fadeIn, fadeOut),
            halationStrength: 0.22,
            grainStrength: 0.032,
            vignetteStrength: 0.14
        )
    }

    // MARK: - Hilfsfunktionen

    private func blendLight(_ a: CinemaLightProfile, _ b: CinemaLightProfile, t: Double) -> CinemaLightProfile {
        CinemaLightProfile(
            sunAzimuthDegrees: a.sunAzimuthDegrees + (b.sunAzimuthDegrees - a.sunAzimuthDegrees) * t,
            sunElevationDegrees: a.sunElevationDegrees + (b.sunElevationDegrees - a.sunElevationDegrees) * t,
            sunTint: .lerp(a.sunTint, b.sunTint, t: t),
            skyTint: .lerp(a.skyTint, b.skyTint, t: t),
            ambientTint: .lerp(a.ambientTint, b.ambientTint, t: t),
            fogDensity: a.fogDensity + (b.fogDensity - a.fogDensity) * t,
            fogFloorMeters: a.fogFloorMeters + (b.fogFloorMeters - a.fogFloorMeters) * t
        )
    }

    private func smoothstep(_ x: Double) -> Double {
        let c = min(max(x, 0), 1)
        return c * c * (3.0 - 2.0 * c)
    }

    private func smootherstep(_ value: Double, from edge0: Double, to edge1: Double) -> Double {
        guard edge1 > edge0 else { return value >= edge1 ? 1.0 : 0.0 }
        let x = min(max((value - edge0) / (edge1 - edge0), 0.0), 1.0)
        return x * x * x * (x * (x * 6.0 - 15.0) + 10.0)
    }

    private func gaussianPulse(_ t: Double, center: Double, sigma: Double) -> Double {
        let d = (t - center) / sigma
        return exp(-0.5 * d * d)
    }
}
