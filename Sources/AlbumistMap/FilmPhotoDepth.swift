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
        case .coreMLModel, .nativeDisparity: 8.5
        case .foregroundMask: 6.0
        case .saliencySynthesis: 3.8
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

        for row in 0..<height {
            let v = Double(row) / Double(height - 1)
            let ground = 0.24 * FlightPace.smoothstep((v - 0.18) / 0.82)
            for col in 0..<width {
                let u = Double(col) / Double(width - 1)
                var depth = ground

                let dfx = (u - focus.x) / 0.38
                let dfy = (v - focus.y) / 0.42
                depth = max(depth, 0.48 * exp(-0.5 * (dfx * dfx + dfy * dfy)))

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
