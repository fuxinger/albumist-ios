import CoreGraphics
import simd

/// 16-byte-aligned vertex (`5 × SIMD4<Float>` = 80 bytes) shared identically with MSL `VertexIn`.
struct FilmLightVertex: Sendable {
    var posAndLocal: SIMD4<Float>
    var primaryColor: SIMD4<Float>
    var secondaryColor: SIMD4<Float>
    var params: SIMD4<Float>
    /// Kind 7: the length of its piece of the line, and how far behind the light's tip that begins and ends (below 0: no comet).
    var piece = SIMD4<Float>.zero
}

/// How a piece of the light looks: its core and the glow around it, points and linear colours.
struct FilmLightStroke {
    var core: SIMD4<Float>
    var glow: SIMD4<Float>
    var coreHalfWidth: Float
    var glowRadius: Float
    var halo: Float
}

extension FilmLightMeshBuilder {
    /// The glow of a line that winds, as along a road. A strip as wide as the glow folds over itself in every bend tighter than that,
    /// and shows bright and dark spots there. So each piece between two points is its own rounded box, as bright at each spot as the
    /// spot lies near to it, and where boxes overlap the brightest shows (`FilmLightMetalPipeline.windingState`): together one even
    /// glow around the line, however it winds. The core comes on top (`appendPolyline`), it is too narrow to fold.
    static func appendWinding(_ rawPoints: [CGPoint], as stroke: FilmLightStroke, comet: Bool = false, into out: inout [FilmLightVertex]) {
        let points = thinned(rawPoints)
        guard points.count >= 2 else { return }
        var behind = [Float](repeating: -1, count: points.count)
        if comet {
            behind[points.count - 1] = 0
            for index in stride(from: points.count - 2, through: 0, by: -1) {
                behind[index] = behind[index + 1] + simd_distance(points[index], points[index + 1])
            }
        }
        // No core of its own (its colour is clear); how wide it is still says where the dark edge beside it ends.
        let params = SIMD4<Float>(7, stroke.coreHalfWidth, stroke.glowRadius, stroke.halo), radius = max(stroke.glowRadius, stroke.coreHalfWidth + 1)
        for index in 0..<(points.count - 1) {
            let a = points[index], b = points[index + 1], length = max(simd_distance(a, b), 1e-3)
            let along = (b - a) / length, across = SIMD2<Float>(-along.y, along.x)
            func corner(_ x: Float, _ y: Float) -> FilmLightVertex {
                let at = a + along * x + across * y
                return FilmLightVertex(posAndLocal: SIMD4(at.x, at.y, x, y), primaryColor: .zero, secondaryColor: stroke.glow, params: params,
                                       piece: SIMD4(length, behind[index], behind[index + 1], 0))
            }
            let near = -radius, far = length + radius
            let c = [corner(near, -radius), corner(near, radius), corner(far, -radius), corner(far, radius)]
            out.append(contentsOf: [c[0], c[1], c[2], c[2], c[1], c[3]])
        }
    }

    /// `rawPoints` without those right beside the one before, the last one kept.
    static func thinned(_ rawPoints: [CGPoint]) -> [SIMD2<Float>] {
        var points: [SIMD2<Float>] = []
        points.reserveCapacity(rawPoints.count)
        for (index, point) in rawPoints.enumerated() {
            let here = SIMD2<Float>(Float(point.x), Float(point.y)), gap: Float = index == rawPoints.count - 1 ? 0.35 : 2.6
            if let last = points.last, simd_distance(last, here) < gap { continue }
            points.append(here)
        }
        return points
    }

    /// Whether two pieces of a line with these normals meet in so sharp a bend that it is rounded off with caps (more than 75°).
    static func isSharp(_ before: SIMD2<Float>, _ after: SIMD2<Float>) -> Bool { simd_dot(before, after) < 0.25 }

    static func appendHalfCap(
        center: SIMD2<Float>, tangent: SIMD2<Float>, normal: SIMD2<Float>, radius: Float,
        primary: SIMD4<Float>, secondary: SIMD4<Float>, params: SIMD4<Float>, into out: inout [FilmLightVertex]
    ) {
        let tip = center + tangent * radius
        let n = normal * radius
        let v0 = FilmLightVertex(posAndLocal: SIMD4(center.x + n.x, center.y + n.y, 0, radius),
                                 primaryColor: primary, secondaryColor: secondary, params: params)
        let v1 = FilmLightVertex(posAndLocal: SIMD4(center.x - n.x, center.y - n.y, 0, -radius),
                                 primaryColor: primary, secondaryColor: secondary, params: params)
        let v2 = FilmLightVertex(posAndLocal: SIMD4(tip.x + n.x, tip.y + n.y, radius, radius),
                                 primaryColor: primary, secondaryColor: secondary, params: params)
        let v3 = FilmLightVertex(posAndLocal: SIMD4(tip.x - n.x, tip.y - n.y, radius, -radius),
                                 primaryColor: primary, secondaryColor: secondary, params: params)
        out.append(contentsOf: [v0, v1, v2, v2, v1, v3])
    }
}
