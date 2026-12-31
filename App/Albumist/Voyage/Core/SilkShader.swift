#if ALBUMIST_OWNER
import Foundation

/// What the graphics chip gets for one thread and one picture; the same groups of four as `Values` in `SilkShader.metal`.
struct SilkValues: Hashable, Sendable {
    /// The picture's size, its points for a point of the screen, how many points the way has.
    var screen = SIMD4<Float>()
    /// Light everywhere, light of the lamp, how far the lamp reaches, a glint over all of it.
    var light = SIMD4<Float>(1, 0, 1, 0)
    /// Where the lamp stands, how solid the thread is, whether something covers it.
    var lamp = SIMD4<Float>(0, 0, 1, 0)
    /// Where the light comes from, and which grain keeps the soft shades from showing steps.
    var from = SIMD4<Float>(-0.6228, -0.5224, 0.5826, 0)
    /// The one warm glint: where, how wide, how strong.
    var gold = SIMD4<Float>(0, 0, 1, 0)
    /// Where the picture that covers it lies on the screen, and which part of it.
    var coverPlace = SIMD4<Float>(0, 0, 1, 1)
    var coverPart = SIMD4<Float>(0, 0, 1, 1)
    /// A shadow: how far beside the thread, how wide, how dark.
    var shadow = SIMD4<Float>()
    /// Between which points of the way it lies.
    var shadowPart = SIMD4<Float>()
}

/// The silk as Metal draws it: every fibre a narrow strip, lit as a hair is (light runs along it), behind it soft shadows. The look and
/// every number are the draft's (A289), where the processor bent the fibres.
enum SilkShader {
    static let metal = """
    #include <metal_stdlib>
    using namespace metal;
    struct Values { float4 screen, light, lamp, from, gold, coverPlace, coverPart, shadow, shadowPart; };
    struct WayPoint { float4 place, look; };
    struct Fibre { float4 at [[position]]; float4 across, bundle; float2 here; float2 shown; };
    struct Shade { float4 at [[position]]; float2 across; float2 here; float2 shown; };

    static float grain(float2 p, float k) { return fract(52.9829189 * fract(dot(floor(p), float2(.06711056, .00583715)) + k * .61803)); }
    static float3 onScreen(float3 c) { return max(1.055 * pow(max(c, 0.), float3(.41666)) - .055, 0.); }
    static float4 clip(float2 p, float2 size) { return float4(p.x / size.x * 2. - 1., 1. - p.y / size.y * 2., 0., 1.); }
    static float covered(constant Values &v, texture2d<float> cover, sampler s, float2 p, float hidden) {
        if (v.lamp.w < .5 || hidden <= 0.) return 1.;
        float2 z = (p - v.coverPlace.xy) / v.coverPlace.zw;
        if (any(z <= 0.) || any(z >= 1.)) return 1.;
        return 1. - saturate(hidden) * cover.sample(s, v.coverPart.xy + z * v.coverPart.zw).r;
    }
    static float2 course(constant WayPoint *way, int i, int count) {
        float2 d = way[min(i + 1, count - 1)].place.xy - way[max(i - 1, 0)].place.xy;
        float l = length(d);
        return l > 1e-5 ? d / l : float2(1., 0.);
    }

    vertex Fibre silkFibre(uint corner [[vertex_id]], uint rank [[instance_id]], constant Values &v [[buffer(0)]],
                           constant WayPoint *way [[buffer(1)]], constant float4 *table [[buffer(2)]], constant float4 *kinds [[buffer(3)]],
                           constant ushort *order [[buffer(4)]]) {
        int count = int(v.screen.w), from = int(corner / 6), c = int(corner % 6), i = from + ((c == 2 || c == 3 || c == 5) ? 1 : 0);
        float side = (c == 0 || c == 2 || c == 3) ? -1. : 1.;
        int fibre = int(order[int(rank) * count + from]);
        float4 place = way[i].place, look = way[i].look, lies = table[fibre * count + i], kind = kinds[fibre];
        float2 along = course(way, i, count), beside = float2(along.y, -along.x), own = normalize(along + beside * lies.z);
        float radius = place.z * .5, half_ = max(.24, radius * kind.x * v.screen.z), blur = place.w * v.screen.z, wide = half_ + blur + 1.2;
        float2 p = (place.xy + beside * lies.x * radius) * v.screen.z + float2(own.y, -own.x) * wide * side;
        Fibre out;
        out.at = clip(p, v.screen.xy);
        out.across = float4(wide * side, half_, blur, lies.w);
        out.bundle = float4(lies.y, atan2(own.y, own.x), look.y, kind.y);
        out.here = p;
        out.shown = float2(look.x, look.z);
        return out;
    }

    fragment float4 silkFibrePoint(Fibre in [[stage_in]], constant Values &v [[buffer(0)]], texture2d<float> cover [[texture(0)]],
                                   sampler s [[sampler(0)]]) {
        float h = in.across.y, b = in.across.z, aa = .6, shade = in.bundle.w;
        float c = (1. - smoothstep(h - aa - b, h + aa + b, abs(in.across.x))) * min(1., (h + .25) / (h + b * .85 + .25)) * in.shown.x;
        c *= covered(v, cover, s, in.here, in.shown.y);
        if (c < .002) discard_fragment();
        float3 T = normalize(float3(cos(in.bundle.y), sin(in.bundle.y), in.across.w)), L = v.from.xyz, H = normalize(L + float3(0., 0., 1.));
        float tl = dot(T, L), th = dot(T, H), sl = sqrt(max(0., 1. - tl * tl)), sh = sqrt(max(0., 1. - th * th));
        float away = length((in.here - v.lamp.xy) / v.light.z), lit = (v.light.x + v.light.y * exp(-away * away)) * in.bundle.z;
        float deep = mix(.05, 1., smoothstep(-.75, .80, in.bundle.x)), r = in.across.x / max(h, .3), round_ = .55 + .45 * sqrt(max(0., 1. - r * r * .8));
        float3 k = float3(.0040, .0001, .0008) + float3(.150, .0028, .0125) * pow(sl, 1.5) * round_ + float3(.52, .0150, .0310) * pow(sh, 22.) * .80
            + float3(1., .300, .205) * pow(sh, 150.) * .95 * smoothstep(.25, 1., shade);
        k *= deep * lit * (.55 + .75 * shade);
        k += (float3(.60, .075, .05) * pow(sh, 14.) + float3(1., .55, .36) * pow(sh, 110.)) * deep * v.light.w * in.bundle.z * (.5 + .8 * shade);
        if (v.gold.w > 0.) {
            float g = exp(-pow(length(in.here - v.gold.xy) / v.gold.z, 2.) * 1.4) * v.gold.w;
            k += (float3(.42, .135, .030) * pow(sl, 1.2) * round_ + float3(1., .62, .24) * pow(sh, 26.) * .9 + float3(1., .84, .52) * pow(sh, 130.) * 1.5)
                * deep * g * (.35 + .9 * shade);
        }
        k = k / (1. + k * .42) * 1.18;
        return float4(onScreen(k) + (grain(in.here, v.from.w) - .5) / 200., 1.) * c * v.lamp.z;
    }

    vertex Shade silkShade(uint corner [[vertex_id]], constant Values &v [[buffer(0)]], constant WayPoint *way [[buffer(1)]]) {
        int count = int(v.screen.w), i = int(corner / 2), first = int(v.shadowPart.x), last = int(v.shadowPart.y);
        float side = corner % 2 == 0 ? -1. : 1., t = float(i - first) / max(1., float(last - first));
        float4 place = way[i].place, look = way[i].look;
        float2 along = course(way, i, count);
        float wide = (place.z * .5 + place.w) * v.screen.z * v.shadow.z, reach = wide * 1.6 + 2.;
        float2 p = (place.xy + v.shadow.xy) * v.screen.z + float2(along.y, -along.x) * reach * side;
        float ends = smoothstep(0., .12, t) * (1. - smoothstep(.88, 1., t));
        Shade out;
        out.at = clip(p, v.screen.xy);
        out.across = float2(reach * side, max(.5, wide));
        out.here = p;
        out.shown = float2(look.x * ends, look.z);
        return out;
    }

    fragment float4 silkShadePoint(Shade in [[stage_in]], constant Values &v [[buffer(0)]], texture2d<float> cover [[texture(0)]],
                                   sampler s [[sampler(0)]]) {
        float q = in.across.x / in.across.y;
        return float4(0., 0., 0., 1.) * exp(-q * q * 2.2) * in.shown.x * v.shadow.w * covered(v, cover, s, in.here, in.shown.y);
    }
    """
}
#endif
