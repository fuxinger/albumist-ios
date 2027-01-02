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
    /// Between which points of the way it lies, and how much of the other cover counts.
    var shadowPart = SIMD4<Float>()
    /// Every how many points of the way a fibre's place is looked up, the screen's colours (0 the usual ones, 1 the wide ones), how much of the hard
    /// gleam is gone.
    var table = SIMD4<Float>(Float(SilkYarn.steps), Float(SilkYarn.places), 0, 0)
    /// Its own light: how much of it is seen in the fibres, how much right around them; and whether that covers what lies there.
    var glow = SIMD4<Float>(0.75, 0.019, 0, 0)
}

/// The silk as Metal draws it: every fibre a narrow strip, lit as a hair is (light runs along it), behind it soft shadows. The look and every
/// number are the draft's (A289). Where each fibre lies comes from the one table for all threads (`SilkYarn`): a thread has as many fibres as it is
/// thick, and they go round each other as often as its way is long, so nothing of it is worked out anew while it moves.
enum SilkShader {
    static let common = """
    #include <metal_stdlib>
    using namespace metal;
    static float grain(float2 p, float k) { return fract(52.9829189 * fract(dot(floor(p), float2(.06711056, .00583715)) + k * .61803)); }
    static float3 onScreen(float3 c) { return max(1.055 * pow(max(c, 0.), float3(.41666)) - .055, 0.); }
    static float4 clip(float2 p, float2 size) { return float4(p.x / size.x * 2. - 1., 1. - p.y / size.y * 2., 0., 1.); }
    static float3 wide(float3 c, float much) {
        return mix(c, float3(dot(c, float3(.8225, .1774, 0.)), dot(c, float3(.0332, .9669, 0.)), dot(c, float3(.0171, .0724, .9108))), much);
    }
    // The colour of the silk's light: crimson where there is little of it, warm gold where there is much.
    static float3 glowing(float e) { return e * mix(float3(1., .075, .085), float3(1., .46, .24), saturate((e - .35) * .55)); }

    """

    static let metal = """
    struct Values { float4 screen, light, lamp, from, gold, coverPlace, coverPart, shadow, shadowPart, table, glow; };
    struct WayPoint { float4 place, look, under; };
    struct Fibre { float4 at [[position]]; float4 across, bundle; float2 here; float4 shown; };
    struct Shade { float4 at [[position]]; float2 across; float2 here; float2 shown; };

    static float covered(constant Values &v, texture2d<float> cover, texture2d<float> other, sampler s, float2 p, float hidden) {
        if (v.lamp.w < .5 || hidden <= 0.) return 1.;
        float2 z = (p - v.coverPlace.xy) / v.coverPlace.zw;
        if (any(z <= 0.) || any(z >= 1.)) return 1.;
        float2 at = v.coverPart.xy + z * v.coverPart.zw;
        return 1. - saturate(hidden) * mix(cover.sample(s, at).r, other.sample(s, at).r, v.shadowPart.z);
    }
    static float2 course(const device WayPoint *way, int i, int count) {
        float2 d = way[min(i + 1, count - 1)].place.xy - way[max(i - 1, 0)].place.xy;
        float l = length(d);
        return l > 1e-5 ? d / l : float2(1., 0.);
    }
    // The same three rules as in SilkYarn: how close by, how many fibres, and those that stand off only where the thread is thick.
    static float closeBy(float wide) { return smoothstep(3.5, 13., wide); }
    static float sharpFibres(float wide) { return clamp(20. + wide * 13., 30., 300.); }
    static float fibres(float wide, float blur) { float n = sharpFibres(wide); return blur > 0. ? min(n, max(44., 7. * wide / blur)) : n; }
    static float there(float4 place, int fibre, float4 kind) {
        return saturate((fibres(place.z, place.w) - float(fibre)) / 6.) * (kind.z < 0. ? smoothstep(4.5, 7.5, place.z) : 1.);
    }

    vertex Fibre silkFibre(uint corner [[vertex_id]], uint rank [[instance_id]], constant Values &v [[buffer(0)]],
                           const device WayPoint *way [[buffer(1)]], const device float4 *table [[buffer(2)]], const device float4 *kinds [[buffer(3)]],
                           const device ushort *order [[buffer(4)]]) {
        int count = int(v.screen.w), from = int(corner / 6), c = int(corner % 6), i = from + ((c == 2 || c == 3 || c == 5) ? 1 : 0), places = int(v.table.y);
        float side = (c == 0 || c == 2 || c == 3) ? -1. : 1., whole = v.table.y;
        float middle = (way[from].look.w + way[from + 1].look.w) * .5 * v.table.x;
        int fibre = int(order[int(rank) * places + clamp(int(middle - whole * floor(middle / whole)), 0, places - 1)]);
        float4 place = way[i].place, look = way[i].look, kind = kinds[fibre];
        Fibre out;
        out.across = out.bundle = float4(0.);
        out.here = float2(0.);
        out.shown = float4(0.);
        out.at = float4(2., 2., 0., 1.);
        if (there(way[from].place, fibre, kind) <= 0. && there(way[from + 1].place, fibre, kind) <= 0.) return out;
        float at = look.w * v.table.x;
        at -= whole * floor(at / whole);
        int first = min(int(at), places - 1);
        float4 lies = mix(table[fibre * places + first], table[fibre * places + (first + 1) % places], at - float(first));
        float close = closeBy(place.z), ply = mix(.17, .37, close), ring = 1. + (.37 - ply) * .55, turned = 2. * M_PI_F * (look.w + kind.w);
        float tight = 1. / (34. - 21. * close);
        float across = ply * sin(turned) + ring * lies.x, deep = ply * cos(turned) + ring * lies.y;
        float aside = (ply * 2. * M_PI_F * cos(turned) + ring * lies.z) * tight, back = (ring * lies.w - ply * 2. * M_PI_F * sin(turned)) * tight;
        float2 along = course(way, i, count), beside = float2(along.y, -along.x), own = normalize(along + beside * aside);
        float radius = place.z * .5, fuller = clamp(4.4 / max(place.z, .1), 1., 2.6) * min(3., sharpFibres(place.z) / fibres(place.z, place.w));
        float half_ = max(.24, radius * kind.x * fuller * v.screen.z), blur = place.w * v.screen.z, reach = half_ + blur + 1.2;
        float2 p = (place.xy + beside * across * radius) * v.screen.z + float2(own.y, -own.x) * reach * side;
        out.at = clip(p, v.screen.xy);
        out.across = float4(reach * side, half_, blur, back);
        out.bundle = float4(deep, atan2(own.y, own.x), look.y, kind.y);
        out.here = p;
        out.shown = float4(look.x * there(place, fibre, kind), look.z, way[i].under.w, close);
        return out;
    }

    fragment float4 silkFibrePoint(Fibre in [[stage_in]], constant Values &v [[buffer(0)]], texture2d<float> cover [[texture(0)]],
                                   texture2d<float> other [[texture(1)]], sampler s [[sampler(0)]]) {
        float h = in.across.y, b = in.across.z, aa = .6, shade = in.bundle.w;
        float c = (1. - smoothstep(h - aa - b, h + aa + b, abs(in.across.x))) * min(1., (h + .25) / (h + b * .85 + .25)) * in.shown.x;
        c *= covered(v, cover, other, s, in.here, in.shown.y);
        if (c < .002) discard_fragment();
        float3 T = normalize(float3(cos(in.bundle.y), sin(in.bundle.y), in.across.w)), L = v.from.xyz, H = normalize(L + float3(0., 0., 1.));
        float tl = dot(T, L), th = dot(T, H), sl = sqrt(max(0., 1. - tl * tl)), sh = sqrt(max(0., 1. - th * th));
        float away = length((in.here - v.lamp.xy) / v.light.z), lit = (v.light.x + v.light.y * exp(-away * away)) * in.bundle.z;
        float deep = mix(.05, 1., smoothstep(-.75, .80, in.bundle.x)), r = in.across.x / max(h, .3), round_ = .55 + .45 * sqrt(max(0., 1. - r * r * .8));
        float hard = 1. - v.table.w;
        float3 k = float3(.0040, .0001, .0008) + float3(.150, .0028, .0125) * (1. + .9 * v.table.w) * pow(sl, 1.5) * round_
            + (float3(.52, .0150, .0310) * pow(sh, 22.) * .80 + float3(1., .300, .205) * pow(sh, 150.) * .95 * smoothstep(.25, 1., shade)) * hard;
        k *= deep * lit * (.55 + .75 * shade);
        k += (float3(.60, .075, .05) * pow(sh, 14.) + float3(1., .55, .36) * pow(sh, 110.)) * deep * v.light.w * in.bundle.z * (.5 + .8 * shade);
        // Its own light comes from within: a faint red everywhere, and gold where a brighter one runs along it. Close to the eye single fibres carry that,
        // each as bright as it is, like threads of glass: all of them alike would be one flat ribbon.
        float shine = in.shown.z, close = in.shown.w;
        float core = mix(.35 + .65 * deep, (.06 + 1.15 * deep * deep * deep) * (.30 + 1.25 * shade * shade), close);
        k += v.glow.x * round_ * (float3(.30, .012, .020) * shine * (.25 + .75 * deep)
            + glowing(max(0., shine - 1.05)) * mix(float3(.9, .8, .7), float3(1., 1.05, .72), close * shade) * core);
        if (v.gold.w > 0.) {
            float g = exp(-pow(length(in.here - v.gold.xy) / v.gold.z, 2.) * 1.4) * v.gold.w;
            k += (float3(.42, .135, .030) * pow(sl, 1.2) * round_ + float3(1., .62, .24) * pow(sh, 26.) * .9 + float3(1., .84, .52) * pow(sh, 130.) * 1.5)
                * deep * g * (.35 + .9 * shade);
        }
        k = wide(k / (1. + k * .42) * 1.18, v.table.z);
        return float4(onScreen(k) + (grain(in.here, v.from.w) - .5) / 200., 1.) * c * v.lamp.z;
    }

    vertex Shade silkShade(uint corner [[vertex_id]], constant Values &v [[buffer(0)]], const device WayPoint *way [[buffer(1)]]) {
        int count = int(v.screen.w), i = int(corner / 2), first = int(v.shadowPart.x), last = int(v.shadowPart.y);
        float side = corner % 2 == 0 ? -1. : 1., t = float(i - first) / max(1., float(last - first));
        float4 place = way[i].place, look = way[i].look, under = way[i].under;
        float2 along = course(way, i, count);
        float wide = ((place.z * .5 + place.w) * v.shadow.z + under.y) * v.screen.z, reach = wide * 1.6 + 2.;
        float2 p = (place.xy + v.shadow.xy * under.x) * v.screen.z + float2(along.y, -along.x) * reach * side;
        float ends = smoothstep(0., .12, t) * (1. - smoothstep(.88, 1., t));
        Shade out;
        out.at = clip(p, v.screen.xy);
        out.across = float2(reach * side, max(.5, wide));
        out.here = p;
        out.shown = float2(look.x * ends * under.z, look.z);
        return out;
    }

    fragment float4 silkShadePoint(Shade in [[stage_in]], constant Values &v [[buffer(0)]], texture2d<float> cover [[texture(0)]],
                                   texture2d<float> other [[texture(1)]], sampler s [[sampler(0)]]) {
        float q = in.across.x / in.across.y;
        return float4(0., 0., 0., 1.) * exp(-q * q * 2.2) * in.shown.x * v.shadow.w * covered(v, cover, other, s, in.here, in.shown.y);
    }

    """
}
#endif
