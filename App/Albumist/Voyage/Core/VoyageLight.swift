#if ALBUMIST_OWNER
import Foundation

/// What the graphics chip gets for one photo on the stage; the same groups of four as `Light` in `VoyageLightShader.metal`.
struct VoyageLightValues: Hashable, Sendable {
    /// The picture's size, which grain, and how much of the blurred photo its light is taken from, in halvings.
    var screen = SIMD4<Float>()
    /// Where it stands, in points of the picture, and which part of the photo that is.
    var place = SIMD4<Float>(0, 0, 1, 1)
    var part = SIMD4<Float>(0, 0, 1, 1)
    /// How far its edges melt into the dark: left, top, right, foot; below one point of the picture it has none there.
    var edges = SIMD4<Float>(repeating: 1)
    /// Its light in red, green and blue, and its contrast.
    var tone = SIMD4<Float>(1, 1, 1, 1)
    /// How far it has come out of the dark, its colour, how much out of focus, how solid it is.
    var look = SIMD4<Float>(1.25, 1, 0, 1)
    /// How round the whole is, how much its edges fray, how dark its corners are, and whether it has edges at all.
    var shape = SIMD4<Float>(0, 0.3, 0.4, 0)
    /// How much it covers what lies under it, and whether its light covers that too: the page lies under it then, not the dark; and how far it is drawn
    /// beyond its edges.
    var covers = SIMD4<Float>(1, 0, 0, 0)
    /// Where its light spreads from, how far, and how much that counts.
    var lamp = SIMD4<Float>(0, 0, 1, 0)
    /// The silk shines on it: how much that adds to what is seen, how much it brings out of the dark, and whether it shines at all.
    var silk = SIMD4<Float>()

    /// `wide`: so many points the photo's picture is wide. `isLit`: the silk's light is known (`SilkGlowShader`). `isAbove`: it lies over the page.
    init(_ shot: VoyagePicture.Shot, on screen: SilkScreen, wide: Double, grain: Float = 0, isLit: Bool = false, isAbove: Bool = false) {
        let scale = screen.scale, points = wide * shot.part.z, here = max(shot.place.z * scale, 1)
        self.screen = SIMD4(Float((screen.width * scale).rounded()), Float((screen.height * scale).rounded()), grain, Float(max(log2(points / 50), 0)))
        place = SIMD4<Float>(shot.place * scale)
        part = SIMD4<Float>(shot.part)
        edges = SIMD4<Float>(pointwiseMax(shot.edges * scale, SIMD4(repeating: 0.25)))
        let light = shot.bright * shot.tone.bright
        tone = SIMD4(Float(shot.tone.tint.x * light), Float(shot.tone.tint.y * light), Float(shot.tone.tint.z * light), Float(shot.tone.contrast))
        look = SIMD4(Float(shot.light), Float(shot.tone.colour), Float(shot.soft + max(log2(points / here), 0)), Float(shot.solid))
        shape = SIMD4(Float(shot.oval), Float(shot.cloud), Float(shot.corners), Float(shot.whole))
        covers = SIMD4(Float(shot.covers), isAbove ? 1 : 0, Float(shot.beyond * scale), 0)
        lamp = SIMD4(Float(shot.lamp.x * scale), Float(shot.lamp.y * scale), Float(max(shot.lamp.z * scale, 1)), Float(shot.lamp.w))
        if isLit { silk = SIMD4(SilkGlowShader.onPhoto.x, SilkGlowShader.onPhoto.y, 1, 0) }
    }
}

/// A photo as it comes out of the dark (A299, the draft's film): first its lights glimmer, cold and grey, then the rest of it and its colours; its
/// edges melt and fray like a cloud. Under the words of the start page lies the page's own dark.
enum VoyageLightShader {
    static let metal = """
    struct Light { float4 screen, place, part, edges, tone, look, shape, covers, lamp, silk; };
    struct Spot { float4 at [[position]]; float2 here; };
    struct Dark { float4 screen, heights, darks; };

    static float hash(float2 q) { return fract(sin(dot(q, float2(127.1, 311.7))) * 43758.5453); }
    static float cloud(float2 q) {
        float2 i = floor(q), f = fract(q);
        f = f * f * (3. - 2. * f);
        return mix(mix(hash(i), hash(i + float2(1., 0.)), f.x), mix(hash(i + float2(0., 1.)), hash(i + float2(1., 1.)), f.x), f.y);
    }

    vertex Spot lightSpot(uint corner [[vertex_id]], constant Light &v [[buffer(0)]]) {
        float2 p = clamp(v.place.xy - v.covers.z + float2(corner % 2, corner / 2) * (v.place.zw + 2. * v.covers.z), float2(0.), v.screen.xy);
        Spot out;
        out.at = clip(p, v.screen.xy);
        out.here = p;
        return out;
    }

    fragment float4 lightPoint(Spot in [[stage_in]], constant Light &v [[buffer(0)]], texture2d<float> photo [[texture(0)]],
                               texture2d<float> field [[texture(1)]], sampler s [[sampler(0)]]) {
        const float3 eye = float3(.2290, .6917, .0793);
        float2 p = in.here, at = (p - v.place.xy) / v.place.zw, in_ = v.part.xy + at * v.part.zw;
        float seen = 1.;
        if (v.shape.w < 1.) {
            float fray = (cloud(at * 3.1 + 7.) * .6 + cloud(at * 7.3 + 2.) * .3 + cloud(at * 16.) * .1 - .5) * v.shape.y;
            float4 k = (float4(p - v.place.xy, v.place.xy + v.place.zw - p) + v.covers.z) / v.edges;
            k = smoothstep(0., 1., k + fray * step(1.5, v.edges) * smoothstep(0., .35, k));
            seen = k.x * k.y * k.z * k.w;
            // A round light, and the less round it is the wider it opens, until it has the corners too.
            if (v.shape.x > 0.) seen *= 1. - smoothstep(.30, 1.02, length((at - float2(.5, .47)) * 2.) + fray * .8 - 1.45 * (1. - v.shape.x));
            seen = mix(seen, 1., v.shape.w);
        }
        float3 c = photo.sample(s, in_, level(v.look.z)).rgb;
        float2 off = (p - v.lamp.xy) / v.lamp.z;
        float around = dot(photo.sample(s, in_, level(max(v.look.z, v.screen.w))).rgb, eye), own = dot(c, eye);
        // What lies beside the silk is lit by it; what hides it gets half of that.
        float4 near = v.silk.z > 0. ? field.sample(s, p / v.screen.xy) : float4(0.);
        float silk = near.r + near.g * .5, light = v.look.x * mix(1., 1. / (1. + dot(off, off)), v.lamp.w) + v.silk.y * silk;
        c = pow(max(mix(float3(own), c, v.look.y), 0.), float3(v.tone.w)) * pow(.18, 1. - v.tone.w);
        // The brightest parts come first, and they too begin from nothing.
        float turn = 1. - pow(saturate(around), .42), out = smoothstep(turn - .10, turn + .55, light * 1.55) * saturate(light * 25.);
        c = mix(own * float3(.62, .80, 1.06) * .8, c, smoothstep(.25, .95, light)) * out * v.tone.rgb * (1. + v.silk.x * glowing(silk));
        float lit = mix(seen * seen * (.55 + .45 * seen), 1., v.shape.w);
        float corner = 1. - v.shape.z * smoothstep(.30, 1.05, length((at - float2(.5, .52)) * float2(1.55, 1.75)));
        c = onScreen(c * lit * corner) + (grain(p, v.screen.z) - .5) / 170. * min(1., seen * 8.);
        // Over the page a colour must never be stronger than what it covers, else its edge turns grey there.
        return float4(c, max(lit * v.covers.x, v.covers.y * saturate(max(c.r, max(c.g, c.b))))) * v.look.w;
    }

    vertex Spot darkSpot(uint corner [[vertex_id]], constant Dark &v [[buffer(0)]]) {
        float2 p = float2(corner % 2, corner / 2) * v.screen.xy;
        Spot out;
        out.at = clip(p, v.screen.xy);
        out.here = p;
        return out;
    }

    fragment float4 darkPoint(Spot in [[stage_in]], constant Dark &v [[buffer(0)]]) {
        float y = in.here.y / v.screen.y + v.heights.w, high = v.darks.x * (1. - smoothstep(0., v.heights.x, y));
        float low = v.darks.y * smoothstep(v.heights.y, v.heights.z, y) + (v.darks.z - v.darks.y) * smoothstep(v.heights.z, 1., y);
        float much = saturate(max(high, low) * step(y, 1.) * v.screen.w + (grain(in.here, v.screen.z) - .5) / 200.);
        return float4(onScreen(float3(.0009, .0015, .0030)) * much, much);
    }

    """
}

/// The start page's own dark: a little under the clock, more under the words, so they can be read on every photo.
struct VoyageShade: Hashable, Sendable {
    /// Down to where the upper one goes, from where the lower one begins, and where it is as dark as the words need it; in shares of the height.
    var high = 0.15
    var low = 0.57
    var words = 0.71
    /// How dark: at the top, at the words, at the foot.
    var darks = SIMD3<Double>(0.34, 0.34, 0.62)
    /// How much of all that is there.
    var much = 1.0
    /// How far it is pulled up with the photo, in shares of the height.
    var up = 0.0

    func mixed(with other: VoyageShade, _ share: Double) -> VoyageShade {
        guard share > 0, self != other else { return self }
        func at(_ one: Double, _ two: Double) -> Double { one + (two - one) * share }
        var made = self
        (made.high, made.low, made.words) = (at(high, other.high), at(low, other.low), at(words, other.words))
        (made.darks, made.much, made.up) = (darks + (other.darks - darks) * share, at(much, other.much), at(up, other.up))
        return made
    }

    /// Where the words stand on the page, in shares of its height.
    struct Words: Hashable, Sendable {
        /// The name's upper edge, and where the small line under it stands.
        var top = 0.725
        var line = 0.826...0.854
        /// Down to the foot of the button.
        var foot = 0.93
    }

    init() {}

    /// As dark as the draft has it, and darker where the photo's own light asks for it: the name and the small line are read as well as the small
    /// letters of a book (4.5 to 1), the clock as well as large ones (3 to 1). `isStrong`: Increase Contrast, 7 to 1.
    init(for glance: VoyageGlance, words place: Words, isStrong: Bool = false) {
        self.init()
        (low, words) = (max(place.top - 0.155, 0.05), max(place.top - 0.015, 0.2))
        // How much light may be left behind the words, and behind the line, which is a little fainter than they are.
        // The button lays a breath of light on top of that (`VoyageVeil`), and its letters are small.
        let most = isStrong ? (words: 0.086, line: 0.086, clock: 0.16) : (words: 0.161, line: 0.130, clock: 0.30), button = isStrong ? 0.086 : 0.104
        darks.x = Self.clock(for: glance, most: most.clock)
        darks.y = min(max(darks.y, Self.dark(for: glance.light(from: place.top, until: place.line.lowerBound), most: most.words)), 0.85)
        // Down to the foot it only grows darker: as much as the line and the button ask for.
        func grown(_ y: Double) -> Double { max(VoyageGlobe.smooth(y, words, 1), 0.05) }
        let line = Self.dark(for: glance.light(from: place.line.lowerBound, until: place.line.upperBound), most: most.line)
        let film = Self.dark(for: glance.light(from: place.line.upperBound, until: place.foot), most: button)
        let asked = max((line - darks.y) / grown(place.line.lowerBound), (film - darks.y) / grown(place.line.upperBound + 0.02))
        darks.z = min(max(darks.z, darks.y + asked), 0.92)
    }

    /// How dark it has to be at the top for the clock. At its foot three quarters of that are left.
    static func clock(for glance: VoyageGlance, most: Double = 0.30) -> Double {
        min(max(VoyageShade().darks.x, dark(for: glance.light(from: 0.02, until: 0.06), most: most) / 0.74), 0.8)
    }

    /// Only that: where no words stand on the photo.
    static func under(clock dark: Double) -> VoyageShade {
        var made = VoyageShade()
        made.darks = SIMD3(dark, 0, 0)
        return made
    }

    /// How much of the page's dark leaves no more light than that. It is mixed in as the screen shows light, not as the eye adds it.
    static func dark(for light: Double, most: Double) -> Double { light > most ? 1 - pow(most / light, 1 / 2.2) : 0 }

    /// How dark it is at a height, 0 to 1; the same sum as in `VoyageLightShader`.
    func dark(at y: Double) -> Double {
        let above = darks.x * (1 - VoyageGlobe.smooth(y, 0, high))
        return much * max(above, darks.y * VoyageGlobe.smooth(y, low, words) + (darks.z - darks.y) * VoyageGlobe.smooth(y, words, 1))
    }
}

/// The breath of light the film's button is made of: how much of it lies on the photo at its upper edge and at its foot.
enum VoyageVeil {
    static let light = (top: 0.15, foot: 0.075)
}

struct VoyageShadeValues: Hashable, Sendable {
    var screen: SIMD4<Float>
    var heights: SIMD4<Float>
    var darks: SIMD4<Float>

    init(_ shade: VoyageShade, on screen: SilkScreen) {
        self.screen = SIMD4(Float((screen.width * screen.scale).rounded()), Float((screen.height * screen.scale).rounded()), 0, Float(shade.much))
        heights = SIMD4(Float(shade.high), Float(shade.low), Float(shade.words), Float(shade.up))
        darks = SIMD4(Float(shade.darks.x), Float(shade.darks.y), Float(shade.darks.z), 0)
    }
}
#endif
