import Foundation
import AlbumistCore

/// Provenance tier of a hero photo's normalized depth map (`Sprint C`).
public enum FilmDepthSource: String, Codable, Hashable, Sendable {
    case coreMLModel
    case nativeDisparity
    case foregroundMask
    case saliencySynthesis
    case flat

    /// Calibrated maximum screen-point disparity offset per depth tier so synthetic Gaussian fields never bend straight architecture.
    public var maxPointOffset: Double {
        switch self {
        case .coreMLModel, .nativeDisparity: 10.5
        case .foregroundMask: 7.5
        case .saliencySynthesis: 5.4
        case .flat: 0.0
        }
    }
}

/// Per-frame 2.5D spatial parallax state for an active hero photo (`Sprint C`).
public struct FilmParallaxSample: Hashable, Sendable {
    public var x: Double
    public var y: Double
    public var envelope: Double

    public static let zero = FilmParallaxSample(x: 0, y: 0, envelope: 0)
    public static let maxPointOffset = 8.5
    public static let editorialPrintFactor = 0.52
    public static let cityDayFactor = 0.68

    public init(x: Double, y: Double, envelope: Double) {
        self.x = min(max(x, -1), 1)
        self.y = min(max(y, -1), 1)
        self.envelope = min(max(envelope, 0), 1)
    }

    public var isActive: Bool { envelope > 0.002 && (abs(x) > 0.001 || abs(y) > 0.001) }

    public func scaled(_ factor: Double) -> FilmParallaxSample {
        FilmParallaxSample(x: x * factor, y: y * factor, envelope: envelope)
    }

    /// Evaluates smooth zero-onset 2.5D parallax (`sweep(0) == 0`), avoiding any whip-snap jump as the photo finishes blooming.
    public static func evaluate(
        progress: Double,
        growth: Double,
        isHighlight: Bool,
        lateralSign: Double,
        calm: Bool
    ) -> FilmParallaxSample {
        guard !calm else { return .zero }
        let env = FlightPace.smoothstep((growth - 0.85) / 0.15)
        guard env > 0.001 else { return .zero }
        let u = min(max(progress, 0), 1)
        let sweep = FlightPace.smoothstep(u)
        let amplitude = isHighlight ? 1.0 : 0.76
        let sign = lateralSign >= 0 ? 1.0 : -1.0
        let dx = sign * sweep * amplitude * env
        let dy = -0.24 * sin(u * .pi) * amplitude * env
        return FilmParallaxSample(x: dx, y: dy, envelope: env)
    }
}

extension TripFlight {
    /// Computes the 2.5D spatial parallax sample for `photo` at film time `t`, continuing the rotational turn direction
    /// of the 3D map camera landing (`Sprint C`). Returns `.zero` in `.today`, `calm`, or paired prints.
    public func photoParallax(at t: Double, photo: FilmPhoto?) -> FilmParallaxSample {
        guard edition == .journey, !calm, let photo, photo.pair == 0, visits.indices.contains(photo.stop) else {
            return .zero
        }
        let visit = visits[photo.stop]
        guard visit.pass == nil else { return .zero }
        let span = max(visit.shrink - visit.full, 0.5)
        let progress = min(max((t - visit.full) / span, 0), 1)
        let beforeHeading = camera(at: max(visit.arrival - 0.8, start)).heading
        let afterHeading = camera(at: min(visit.arrival + 0.5, duration)).heading
        let turn = FilmCamera.turn(from: beforeHeading, to: afterHeading)
        let sign = turn == 0 ? (photo.stop.isMultiple(of: 2) ? 1.0 : -1.0) : (turn > 0 ? 1.0 : -1.0)
        return FilmParallaxSample.evaluate(
            progress: progress,
            growth: photo.growth,
            isHighlight: highlight == photo.stop,
            lateralSign: sign,
            calm: calm
        )
    }

    /// Evaluates the 2- or 3-beat editorial photo montage at the trip's highlight stop (`Sprint D`), dissolving cleanly
    /// across up to three distinct photos (`34 % -> 32 % -> 34 %`) with alternating 2.5D spatial drift while keeping
    /// the place title and personal note steady below. Returns `nil` when fewer than 2 photos are available.
    public func highlightMontage(at t: Double, photo: FilmPhoto?, availableBeats: Int) -> FilmHighlightBeat? {
        let count = min(availableBeats, 3)
        guard edition == .journey, !calm, let photo, photo.pair == 0,
              highlight == photo.stop, count >= 2, visits.indices.contains(photo.stop)
        else { return nil }

        let visit = visits[photo.stop]
        guard visit.pass == nil else { return nil }
        let beforeHeading = camera(at: max(visit.arrival - 0.8, start)).heading
        let afterHeading = camera(at: min(visit.arrival + 0.5, duration)).heading
        let turn = FilmCamera.turn(from: beforeHeading, to: afterHeading)
        let baseSign = turn == 0 ? (photo.stop.isMultiple(of: 2) ? 1.0 : -1.0) : (turn > 0 ? 1.0 : -1.0)

        let holdStart = visit.full
        let holdEnd = max(visit.fall, holdStart + 1.2)
        if t <= holdStart {
            return FilmHighlightBeat(beatIndex: 0, previousIndex: nil, mix: 1.0,
                                     beatScale: photo.scale, parallax: photoParallax(at: t, photo: photo))
        }
        let cuts: [Double] = count == 3 ? [0.0, 0.29, 0.56, 1.0] : [0.0, 0.42, 1.0]
        let lastAmp = count == 2 ? 0.48 : 0.72
        let lastScale = count == 1 ? photo.scale : 1.034
        if t >= holdEnd {
            let p = FilmParallaxSample.evaluate(progress: 1.0, growth: photo.growth, isHighlight: true,
                                                lateralSign: baseSign, calm: false).scaled(lastAmp)
            return FilmHighlightBeat(beatIndex: count - 1, previousIndex: nil, mix: 1.0, beatScale: lastScale, parallax: p)
        }

        let holdSpan = holdEnd - holdStart
        let share = min(max((t - holdStart) / holdSpan, 0), 1)
        var beat = count - 1
        for i in 0..<(count - 1) where share < cuts[i + 1] {
            beat = i
            break
        }
        let segStart = holdStart + cuts[beat] * holdSpan
        let segEnd = holdStart + cuts[beat + 1] * holdSpan
        let localU = min(max((t - segStart) / max(segEnd - segStart, 0.2), 0), 1)
        let dissolve = 0.26
        let previous: Int? = (beat > 0 && t - segStart < dissolve) ? (beat - 1) : nil
        let mix = previous != nil ? FlightPace.smoothstep((t - segStart) / dissolve) : 1.0
        let scale = beat == 0
            ? max(photo.scale, 1.0 + 0.030 * FlightPace.smoothstep(localU))
            : (1.0 + 0.034 * FlightPace.smoothstep(localU))
        let amp = beat == 1 ? 0.48 : 0.72
        let parallax = FilmParallaxSample.evaluate(progress: localU, growth: photo.growth, isHighlight: true,
                                                   lateralSign: baseSign, calm: false).scaled(amp)
        let prevAmp = beat == 2 ? 0.48 : 0.72
        let prevEndScale = beat == 1 ? max(photo.scale, 1.030) : 1.034
        let prevParallax = FilmParallaxSample.evaluate(progress: 1.0, growth: photo.growth, isHighlight: true,
                                                       lateralSign: baseSign, calm: false).scaled(prevAmp)
        return FilmHighlightBeat(beatIndex: beat, previousIndex: previous, mix: mix, beatScale: scale,
                                 parallax: parallax, previousScale: prevEndScale, previousParallax: prevParallax)
    }
}

/// Active state of a multi-photo editorial beat-cut montage at the trip's highlight stop (`Sprint D`, `v6.3`).
public struct FilmHighlightBeat: Hashable, Sendable {
    public var beatIndex: Int
    public var previousIndex: Int?
    public var mix: Double
    public var beatScale: Double
    public var parallax: FilmParallaxSample
    public var previousScale: Double
    public var previousParallax: FilmParallaxSample

    public init(beatIndex: Int, previousIndex: Int?, mix: Double, beatScale: Double, parallax: FilmParallaxSample,
                previousScale: Double = 1.034, previousParallax: FilmParallaxSample = .zero) {
        self.beatIndex = max(beatIndex, 0)
        self.previousIndex = previousIndex
        self.mix = min(max(mix, 0), 1)
        self.beatScale = max(beatScale, 1.0)
        self.parallax = parallax
        self.previousScale = max(previousScale, 1.0)
        self.previousParallax = previousParallax
    }
}

/// Platform-independent depth-map normalization and fallback synthesis (`R8` `0 ... 255`, `255` = nearest foreground).
public enum FilmDepthSynthesizer {
    public static let defaultWidth = 96
    public static let defaultHeight = 160

    public static func normalizeFloatMap(
        _ values: [Float],
        width: Int,
        height: Int,
        invertDepthToDisparity: Bool = false
    ) -> [UInt8] {
        let count = width * height
        guard width >= 2, height >= 2, values.count >= count else { return [] }

        var finite: [Float] = []
        finite.reserveCapacity(count)
        for i in 0..<count where values[i].isFinite {
            finite.append(values[i])
        }
        guard finite.count >= 4 else { return Array(repeating: 128, count: count) }
        finite.sort()
        let pLow = finite[max(Int(Double(finite.count - 1) * 0.02), 0)]
        let pHigh = finite[min(Int(Double(finite.count - 1) * 0.98), finite.count - 1)]
        let span = max(pHigh - pLow, 1e-5)

        var normalized = [Float](repeating: 0.5, count: count)
        for i in 0..<count {
            let v = values[i]
            guard v.isFinite else { continue }
            var unit = min(max((v - pLow) / span, 0), 1)
            if invertDepthToDisparity { unit = 1 - unit }
            normalized[i] = unit
        }
        return smoothAndQuantize(normalized, width: width, height: height)
    }

    public static func synthesize(
        width: Int = defaultWidth,
        height: Int = defaultHeight,
        focus: (x: Double, y: Double),
        faces: [FilmNormalizedRect] = [],
        salientBoxes: [FilmNormalizedRect] = []
    ) -> [UInt8] {
        guard width >= 2, height >= 2 else { return [] }
        var field = [Float](repeating: 0, count: width * height)

        let landscapeOnly = faces.isEmpty
        for row in 0..<height {
            let v = Double(row) / Double(height - 1)
            let ground = (landscapeOnly ? 0.40 : 0.24) * FlightPace.smoothstep((v - 0.14) / 0.86)
            for col in 0..<width {
                let u = Double(col) / Double(width - 1)
                var depth = ground

                let dfx = (u - focus.x) / 0.42
                let dfy = (v - focus.y) / 0.46
                depth = max(depth, (landscapeOnly ? 0.34 : 0.48) * exp(-0.5 * (dfx * dfx + dfy * dfy)))

                for box in salientBoxes where box.width > 0.02 && box.height > 0.02 {
                    let rx = max(box.width * 0.62, 0.10)
                    let ry = max(box.height * 0.62, 0.10)
                    let dx = (u - box.midX) / rx
                    let dy = (v - box.midY) / ry
                    let mound = 0.78 * exp(-0.5 * (dx * dx + dy * dy))
                    depth = max(depth, mound)
                }

                for face in faces where face.width > 0.015 && face.height > 0.015 {
                    let frx = max(face.width * 0.78, 0.08)
                    let fry = max(face.height * 0.85, 0.08)
                    let fdx = (u - face.midX) / frx
                    let fdy = (v - face.midY) / fry
                    let head = 0.96 * exp(-0.5 * (fdx * fdx + fdy * fdy))

                    let torsoY = min(face.maxY + face.height * 0.95, 1.0)
                    let trx = max(face.width * 1.45, 0.12)
                    let tryRadius = max(face.height * 1.35, 0.12)
                    let tdx = (u - face.midX) / trx
                    let tdy = (v - torsoY) / tryRadius
                    let torso = 0.88 * exp(-0.5 * (tdx * tdx + tdy * tdy))
                    depth = max(depth, max(head, torso))
                }

                field[row * width + col] = Float(min(max(depth, 0), 1))
            }
        }
        return smoothAndQuantize(field, width: width, height: height)
    }

    /// Shapes binary foreground mattes with subtle face/torso bas-relief and 2-texel outward silhouette dilation so
    /// POM raymarching stretches background pixels rather than facial edges (`v6.2`).
    public static func conditionForegroundMask(
        matte: [Float], base: [UInt8], faces: [FilmNormalizedRect], width: Int, height: Int
    ) -> [UInt8] {
        let count = width * height
        guard width >= 4, height >= 4, matte.count >= count, base.count >= count else { return [] }
        var relief = [Float](repeating: 0, count: count)
        for y in 0..<height {
            let v = Double(y) / Double(height - 1)
            for x in 0..<width {
                let u = Double(x) / Double(width - 1)
                let m = min(max(matte[y * width + x], 0), 1)
                var fg = Float(0.76 + 0.14 * (1.0 - min(max(v, 0), 1)))
                for face in faces {
                    let dx = (u - face.midX) / max(face.width * 0.9, 0.08)
                    let dy = (v - face.midY) / max(face.height * 0.95, 0.08)
                    fg = max(fg, Float(0.95 * exp(-0.5 * (dx * dx + dy * dy))))
                }
                relief[y * width + x] = max(Float(base[y * width + x]) / 255.0 * 0.46, m * fg)
            }
        }
        var dilated = relief
        for y in 0..<height {
            for x in 0..<width {
                var peak = relief[y * width + x]
                for dy in -2...2 {
                    let ny = min(max(y + dy, 0), height - 1)
                    for dx in -2...2 {
                        peak = max(peak, relief[ny * width + min(max(x + dx, 0), width - 1)])
                    }
                }
                dilated[y * width + x] = peak
            }
        }
        return smoothAndQuantize(dilated, width: width, height: height)
    }

    private static func smoothAndQuantize(_ grid: [Float], width: Int, height: Int) -> [UInt8] {
        var out = [UInt8](repeating: 0, count: width * height)
        for y in 0..<height {
            let y0 = max(y - 1, 0), y1 = y, y2 = min(y + 1, height - 1)
            for x in 0..<width {
                let x0 = max(x - 1, 0), x1 = x, x2 = min(x + 1, width - 1)
                let sum = 4 * grid[y1 * width + x1]
                    + 2 * (grid[y1 * width + x0] + grid[y1 * width + x2] + grid[y0 * width + x1] + grid[y2 * width + x1])
                    + (grid[y0 * width + x0] + grid[y0 * width + x2] + grid[y2 * width + x0] + grid[y2 * width + x2])
                let avg = min(max(sum / 16.0, 0), 1)
                out[y * width + x] = UInt8((avg * 255.0).rounded())
            }
        }
        return out
    }
}
