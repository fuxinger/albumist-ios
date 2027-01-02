#if ALBUMIST_OWNER
import Foundation

/// What the graphics chip gets for the light around the silk; the same groups of four as `Haze` in `SilkGlowShader.metal`.
struct SilkHazeValues: Hashable, Sendable {
    /// The sheet's size in its pixels, how many of them are a point of the screen, and how many lamps there are.
    var screen = SIMD4<Float>()
    /// How much haze there is, how cloudy, whether the screen shows the wide colours, and whether the light covers what lies there.
    var haze = SIMD4<Float>(0.0085, 0.55, 0, 0)
    /// The single lights: where, how far they reach, in pixels, and how bright they are.
    var one = SIMD4<Float>(0, 0, 1, 0)
    var two = SIMD4<Float>(0, 0, 1, 0)
    var three = SIMD4<Float>(0, 0, 1, 0)

    init(on screen: SilkScreen, lamps: Int = 0, sparks: ArraySlice<SilkSpark> = [], isAlone: Bool = false) {
        let scale = screen.scale
        self.screen = SIMD4(Float((screen.width * scale).rounded()), Float((screen.height * scale).rounded()), Float(scale), Float(lamps))
        (haze.z, haze.w) = (screen.isWide ? 1 : 0, isAlone ? 1 : 0)
        let lights = sparks.map { SIMD4(Float($0.place.x * scale), Float($0.place.y * scale), Float(max($0.reach * scale, 1)), Float($0.strength)) }
        if let first = lights.first { one = first }
        if lights.count > 1 { two = lights[1] }
        if lights.count > 2 { three = lights[2] }
    }

    /// So many single lights one sheet can have.
    static let most = 3
}

/// The silk shines (A299, „Das Mystische, ruhige“): first a small sheet says how much of its light arrives where; with that the photos are lit
/// (`VoyageLightShader`) and the haze in front of them. Right at the silk there is a gleam of its own, and single lights are drawn by themselves.
enum SilkGlowShader {
    /// So many points of the screen are one of the small sheet.
    static let cell = 3.0
    /// How much the light adds to what a photo shows already, and how much of the photo it brings out of the dark.
    static let onPhoto = SIMD2<Float>(1.1, 0.10)

    static let metal = """
    struct Haze { float4 screen, haze, one, two, three; };
    struct Lamp { float4 near, far; };
    struct Gleam { float4 at [[position]]; float2 here; float4 shown; };

    vertex Spot hazeSpot(uint corner [[vertex_id]], constant Haze &v [[buffer(0)]]) {
        float2 p = float2(corner % 2, corner / 2) * v.screen.xy;
        Spot out;
        out.at = clip(p, v.screen.xy);
        out.here = p;
        return out;
    }

    // How much light arrives here: from what lies open, from what is hidden, and into the haze, which is cloudy.
    fragment float4 fieldPoint(Spot in [[stage_in]], constant Haze &v [[buffer(0)]], const device Lamp *lamps [[buffer(1)]]) {
        float2 p = in.here / v.screen.z;
        float3 sum = float3(0.);
        for (int i = 0; i < int(v.screen.w); i++) {
            float4 near = lamps[i].near, far = lamps[i].far;
            float2 off = p - near.xy;
            float away = dot(off, off), h = near.z * near.z, w = far.y * far.y, one = rsqrt(away + h), two = rsqrt(away + w);
            float light = near.w * .5 * h * one * one * one;
            sum += float3(light * (1. - far.x), light * far.x, far.z * .5 * w * two * two * two);
        }
        float2 z = in.here / v.screen.x;
        float n = cloud(z * 3.3) * .55 + cloud(z * 7.1) * .30 + cloud(z * 15.3) * .15;
        return float4(sum.x, sum.y, sum.z * mix(1., smoothstep(.18, .86, n) * 1.55, v.haze.y), 0.);
    }

    static float3 spark(float2 p, float4 light) {
        if (light.w <= 0.) return float3(0.);
        float2 off = (p - light.xy) / light.z;
        float r = dot(off, off);
        return light.w * (.9 * pow(1. + r / .10, -1.8) * float3(1., .60, .36) + .40 * pow(1. + r / .60, -1.7) * float3(1., .33, .20)
            + .060 * pow(1. + r / 6., -1.5) * float3(1., .12, .12));
    }
    static float most(float3 c) { return min(1., max(c.r, max(c.g, c.b))); }

    fragment float4 hazePoint(Spot in [[stage_in]], constant Haze &v [[buffer(0)]], texture2d<float> field [[texture(0)]], sampler s [[sampler(0)]]) {
        float far = field.sample(s, in.here / v.screen.xy).b;
        float3 c = far * mix(float3(1., .055, .085), float3(1., .20, .15), saturate((far - .5) * .4)) * v.haze.x;
        c += spark(in.here, v.one) + spark(in.here, v.two) + spark(in.here, v.three);
        c = max(onScreen(wide(c, v.haze.z)) + (grain(in.here, 0.) - .5) / 150. * min(1., far * 6.), 0.);
        return float4(c, v.haze.w * most(c));
    }

    // The heart of a single light, over the silk.
    vertex Spot sparkSpot(uint corner [[vertex_id]], constant Haze &v [[buffer(0)]]) {
        float2 p = v.one.xy + (float2(corner % 2, corner / 2) * 2. - 1.) * v.one.z * 2.;
        Spot out;
        out.at = clip(p, v.screen.xy);
        out.here = p;
        return out;
    }
    fragment float4 sparkPoint(Spot in [[stage_in]], constant Haze &v [[buffer(0)]]) {
        float2 off = (in.here - v.one.xy) / v.one.z;
        float r = dot(off, off);
        float3 c = onScreen(wide(v.one.w * 1.5 * pow(1. + r / .05, -2.2) * float3(1., .76, .50), v.haze.z)) * (1. - smoothstep(2.2, 4., r));
        return float4(c, most(c));
    }

    // So far beside the silk nothing else of it is nearer, at most `wide`: in a narrow bend its gleam would lie over itself there, as a bright crease.
    static float roomBeside(const device WayPoint *way, int i, int count, float2 beside, float wide) {
        float room = wide;
        for (int k = 2; k <= 24; k += 2) {
            for (int s = -1; s <= 1; s += 2) {
                float2 off = way[clamp(i + s * k, 0, count - 1)].place.xy - way[i].place.xy;
                float high = dot(off, beside);
                if (high > 1e-3) room = min(room, dot(off, off) / (2. * high) + wide * smoothstep(16., 24., float(k)));
            }
        }
        return room;
    }

    // Right at the silk: as wide as it is thick, and where it ends the gleam ends softly.
    vertex Gleam silkGleam(uint corner [[vertex_id]], constant Values &v [[buffer(0)]], const device WayPoint *way [[buffer(1)]]) {
        int count = int(v.screen.w), i = int(corner / 2), first = int(v.shadowPart.x), last = int(v.shadowPart.y);
        float4 place = way[i].place, look = way[i].look;
        float2 along = course(way, i, count), beside = float2(along.y, -along.x) * (corner % 2 == 0 ? -1. : 1.);
        float tight = max(1.6, place.z * .5 + place.w * .25 + 1.2), room = roomBeside(way, i, count, beside, 6. * tight);
        float2 p = (place.xy + beside * room) * v.screen.z;
        float side = (corner % 2 == 0 ? -1. : 1.) * room / tight;
        float ends = saturate(float(i - first) / 4.) * saturate(float(last - i) / 4.);
        Gleam out;
        out.at = clip(p, v.screen.xy);
        out.here = p;
        out.shown = float4(side, look.x * way[i].under.w * ends, look.z, 0.);
        return out;
    }
    fragment float4 silkGleamPoint(Gleam in [[stage_in]], constant Values &v [[buffer(0)]], texture2d<float> cover [[texture(0)]],
                                   texture2d<float> other [[texture(1)]], sampler s [[sampler(0)]]) {
        float x = in.shown.x, ends = saturate(1. - x * x / 36.);
        float3 c = onScreen(wide(glowing(in.shown.y / (1. + x * x)) * v.glow.y * ends * ends, v.table.z)) * v.lamp.z;
        // What stands in front lets a little of it pass at its sides.
        c *= mix(.35, 1., covered(v, cover, other, s, in.here, in.shown.z));
        return float4(c, v.glow.w * most(c));
    }

    """
}
#endif
