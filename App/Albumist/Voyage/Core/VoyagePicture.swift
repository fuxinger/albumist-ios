#if ALBUMIST_OWNER
import Foundation

/// One moment of the first opening as it is drawn (A299): the photos in the dark, the older one below, and the silk over them.
struct VoyagePicture: Hashable, Sendable {
    /// A photo on the stage (`VoyageLightShader`).
    struct Shot: Hashable, Sendable {
        /// Which one.
        var photo: String
        /// Where it stands, in points of the screen, and which part of its picture that is, in shares: left, top, width, height.
        var place: SIMD4<Double>
        var part = SIMD4<Double>(0, 0, 1, 1)
        /// How far it has come out of the dark: its lights come first, its shadows last. Above 1 all of it is there.
        var light = 1.25
        var tone = VoyageTone()
        /// Its light on top of its tone.
        var bright = 1.0
        /// How much out of focus, in halvings of its size.
        var soft = 0.0
        /// How far its edges melt into the dark, in points: left, top, right, foot; how much they fray; and how round the whole is.
        var edges = SIMD4<Double>(repeating: 0)
        var cloud = 0.3
        var oval = 0.0
        /// Its corners lie a little in the shade.
        var corners = 0.4
        /// 1: it has no edges any more.
        var whole = 0.0
        /// How solid it is; and how much it covers what lies under it while it is still dark itself.
        var solid = 1.0
        var covers = 1.0
    }

    /// A piece of silk.
    struct Thread: Hashable, Sendable {
        var way: SilkWay
        var light: SilkLight
        var shadow: SilkShadow?
        /// The photos whose front hides it, and where they stand.
        var cover: Cover?
        /// Which of its points are drawn; the others only say where it comes from and goes to. nil: all of them.
        var part: ClosedRange<Int>?
        var solid = 1.0
    }

    struct Cover: Hashable, Sendable {
        var photo: String
        var place: SIMD4<Double>
        var part = SIMD4<Double>(0, 0, 1, 1)
        /// Another photo of the same place, and how much of its front counts.
        var other: String?
        var blend = 0.0
    }

    var shots: [Shot] = []
    var threads: [Thread] = []
    /// The start page's own dark, under the clock and under the words.
    var shade: VoyageShade?
}

/// A look at the stage from a little nearer or further away: everything on it grows and moves together, the photo and its thread.
struct VoyageLens: Hashable, Sendable {
    var scale = 1.0
    /// What stays where it is, and how far everything is pushed aside, in points.
    var centre = SIMD2<Double>(0, 0)
    var aside = SIMD2<Double>(0, 0)

    func place(_ spot: SIMD2<Double>) -> SIMD2<Double> { centre + (spot - centre) * scale + aside }

    func place(_ part: SIMD4<Double>) -> SIMD4<Double> {
        let corner = place(SIMD2(part.x, part.y))
        return SIMD4(corner.x, corner.y, part.z * scale, part.w * scale)
    }

    func place(_ way: SilkWay) -> SilkWay {
        SilkWay(points: way.points.map { point in
            var made = point
            let spot = place(SIMD2(point.x, point.y))
            (made.x, made.y, made.width, made.blur) = (spot.x, spot.y, point.width * scale, point.blur * scale)
            return made
        })
    }

    func place(_ light: SilkLight) -> SilkLight {
        var made = light
        made.place = place(light.place)
        made.reach *= scale
        made.gold?.place = place(light.gold?.place ?? light.place)
        made.gold?.reach *= scale
        return made
    }
}
#endif
