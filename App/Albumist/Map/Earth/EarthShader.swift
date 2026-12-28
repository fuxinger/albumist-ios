import Foundation

/// The one shader of „Deine Welt“ (E30-111, draft 1): the earth as a circle on the screen, worked out for each pixel, so its edge and
/// every border are sharp at any size. Land nobody visited is printed relief on paper; visited land has its colours by day (light
/// appearance) or its lights by night (dark appearance). Compiled from source when the earth first appears, like the film's shaders.
///
/// The numbers are those of the accepted draft (`sortly-app/entwuerfe/weltkugel-2026-12-22`, `globe.js`) and work on the pictures'
/// own values, not on linear light: the pictures and the drawable are plain `Unorm`, never sRGB formats.
///
/// `small`: the globe on the start page's tile (A197, `EarthStill`, the draft's switch `klein`): whiter paper, a light blue sea and visited
/// land in one green by day; warmly lit land and gold in the evening; no air around it. The large globe is drawn as before.
///
/// Home is coloured too, for there every trip begins, but it is no visited country (P4-R4): in a colour of its own, sand by day and slate by
/// night, so that nine green countries never stand over „8 Länder“ (A229).
///
/// `EarthUniforms` must match `EarthRenderer.Uniforms`, `EarthInk` its `Ink`, field by field.
enum EarthShader {
    static let source = """
    #include <metal_stdlib>
    using namespace metal;

    struct EarthUniforms {
        float4 right;      // xyz: the direction of the globe's space to the right of the screen
        float4 up;         // xyz: up
        float4 back;       // xyz: out of the screen
        float2 size;       // the view, in points
        float2 middle;     // the earth's middle, in points, y down
        float radius;      // in points
        float scale;       // pixels per point
        float dark;        // 1: night
        float contrast;    // 1: Increase Contrast
        float appear;      // 0 to 1
        float rolled;      // how far the ground is rolled out to the flat map, 0 to 1 (EarthView.flat)
        float longitude;   // of the middle, in radians
        float small;       // 1: the colours of the start page's tile, 0: the opened globe's
        float4 sheet;      // the flat map: how wide a radian is, how far up the middle lies; cosine and sine of the heading
    };

    struct EarthInk {
        float4 start;      // xyz: where the colour starts; w: how far it has come (radians), 9 for the whole country
        float4 level;      // x: coloured (0 to 1); y: 1 the country of the trip in front, 2 the one just tapped; z: 1 the home country
    };

    struct EarthOut {
        float4 position [[position]];
        float2 q;
    };

    vertex EarthOut earthVertex(uint vid [[vertex_id]]) {
        float2 p = float2(vid == 1 ? 3.0 : -1.0, vid == 2 ? 3.0 : -1.0);
        EarthOut out;
        out.position = float4(p, 0.0, 1.0);
        out.q = p;
        return out;
    }

    static float grain(float2 p) { return fract(sin(dot(p, float2(12.9898, 78.233))) * 43758.5453); }

    fragment float4 earthFragment(EarthOut in [[stage_in]],
                                  constant EarthUniforms &u [[buffer(0)]],
                                  constant EarthInk *inks [[buffer(1)]],
                                  texture2d<float> day [[texture(0)]],
                                  texture2d<float> relief [[texture(1)]],
                                  texture2d<float> lights [[texture(2)]],
                                  texture2d<float> shallows [[texture(3)]],
                                  texture2d<float> border [[texture(4)]],
                                  texture2d<float> country [[texture(5)]],
                                  texture2d<float> coverage [[texture(6)]]) {
        constexpr sampler s(filter::linear, mip_filter::linear, s_address::repeat, t_address::clamp_to_edge, max_anisotropy(4));
        float2 px = float2(in.q.x, -in.q.y) * u.size * 0.5 + u.size * 0.5;
        float2 d = (px - u.middle) / u.radius;
        d.y = -d.y;
        if (u.rolled > 0.0) {
            // Where the ball shows what the flat map shows here (EarthView.onBall): the two cover each other where Apple's map comes.
            float2 ground = float2(d.x * u.sheet.z + d.y * u.sheet.w, d.y * u.sheet.z - d.x * u.sheet.w) / u.sheet.x;
            float east = u.longitude + ground.x, north = u.sheet.y + ground.y;
            float3 place = float3(sin(east), sinh(north), cos(east)) / cosh(north);
            d += u.rolled * (float2(dot(place, u.right.xyz), dot(place, u.up.xyz)) - d);
        }
        float r = length(d);
        float aa = 1.2 / (u.radius * u.scale);
        bool night = u.dark > 0.5;
        float4 air = float4(0.0);
        if (r > 1.0 - aa) {
            float h = (r - 1.0) * u.radius;
            if (night) {
                float g = exp(-h / 11.0) * 0.5 + exp(-h / 46.0) * 0.17;
                float side = 0.55 + 0.45 * dot(normalize(d), float2(-0.55, 0.83));
                air = float4(float3(0.42, 0.66, 0.86) * g * side, g * side * 0.55);
            } else {
                float g = exp(-h / 7.0) * 0.34;
                air = float4(float3(g), g);
            }
            air *= 1.0 - u.small;                                      // on the tile it lies on the drawn table
            if (r > 1.0 + aa) { return air * u.appear; }
        }
        float z = sqrt(max(0.0, 1.0 - min(r, 1.0) * min(r, 1.0)));
        float3 v = float3(d, z);
        float3 n = u.right.xyz * v.x + u.up.xyz * v.y + u.back.xyz * v.z;
        float latitude = asin(clamp(n.y, -1.0, 1.0)), longitude = atan2(n.x, n.z);
        float2 uv = float2(longitude / (2.0 * M_PI_F) + 0.5, 0.5 - latitude / M_PI_F);
        // At the date line the longitude jumps: the way of its shifted twin is the true one there.
        float2 shifted = float2(fract(uv.x + 0.5), uv.y);
        float2 gx = dfdx(uv), gy = dfdy(uv), hx = dfdx(shifted), hy = dfdy(shifted);
        if (dot(hx, hx) < dot(gx, gx)) { gx = hx; }
        if (dot(hy, hy) < dot(gy, gy)) { gy = hy; }
        gx = clamp(gx, -0.02, 0.02);
        gy = clamp(gy, -0.02, 0.02);
        gradient2d way(gx, gy);
        float3 c = day.sample(s, uv, way).rgb;
        float raised = relief.sample(s, uv, way).r, shallow = shallows.sample(s, uv, way).r;
        float away = border.sample(s, uv, way).r, solid = coverage.sample(s, uv, way).r;

        // The countries' numbers do not blend, and seen from near their squares would be steps along a border. So the four squares round
        // the point say together how much of it is coloured, and the colour ends where that is one half.
        float perPixel = 6371.0 / (u.radius * u.scale) / max(z, 0.12);
        int2 cells = int2(country.get_width(), country.get_height());
        float2 at = float2(fract(uv.x), clamp(uv.y, 0.0, 0.9999)) * float2(cells) - 0.5, corner = floor(at), part = at - corner;
        uint id = 0;
        float share = 0.0, most = -1.0;
        for (int k = 0; k < 4; k++) {
            int2 offset = int2(k & 1, k >> 1), cell = int2(corner) + offset;
            uint here = uint(country.read(uint2((cell.x + cells.x) % cells.x, clamp(cell.y, 0, cells.y - 1))).r * 255.0 + 0.5);
            float weight = (offset.x == 1 ? part.x : 1.0 - part.x) * (offset.y == 1 ? part.y : 1.0 - part.y);
            float coloured = inks[here].level.x > 0.0 ? 1.0 : 0.0;
            share += weight * coloured;
            if (weight + coloured * 2.0 > most) { most = weight + coloured * 2.0; id = here; }
        }
        float soft = clamp(perPixel / 9.8, 0.05, 0.5);
        EarthInk ink = inks[id];
        float on = ink.level.x * smoothstep(0.5 - soft, 0.5 + soft, share);
        float front = min(ink.level.y, 1.0), tapped = step(1.5, ink.level.y), home = ink.level.z, wet = 0.0;
        if (ink.start.w < 8.0) {
            // The colour runs over the country from where the first trip was, its edge uneven like ink on paper.
            float a = acos(clamp(dot(n, ink.start.xyz), -1.0, 1.0)) * (1.0 + (raised - 0.5) * 0.5);
            float f = 1.0 - smoothstep(ink.start.w * 0.80, ink.start.w, a);
            wet = f * (1.0 - f) * 4.0 * step(0.5, on);
            on *= f;
        }
        float km = (away * 255.0 - 128.0) / 4.0 * 4.89;                // to the border, more inside
        float land = smoothstep(-0.7, 0.7, km / perPixel);
        if (km > -1.0 && solid > 0.5) { land = max(land, smoothstep(0.35, 0.65, solid)); }
        float inside = smoothstep(0.4, 1.8, km / perPixel);            // the border itself stays paper
        float3 toLight = normalize(float3(-0.46, 0.62, 0.72));
        float lit = dot(v, toLight);
        float height = (raised - 0.5) * 2.0;
        float3 color = float3(0.0), tile = float3(0.0);
        if (u.small > 0.0) {
            // The tile colours the visited countries alone (`StartGlobe`): out of it home gets its colour on the way.
            float seen = on * (1.0 - home);
            float deep = 1.0 - smoothstep(0.35, 0.95, shallow), low = clamp(km / perPixel, -20.0, 20.0);
            float edge = (1.0 - seen) * (1.0 - smoothstep(0.4, 1.5, low));
            // Increase Contrast: a dark line around the visited countries.
            float line = u.contrast * seen * (1.0 - smoothstep(1.0, 2.2, low));
            if (!night) {
                float shade = 0.93 + 0.09 * smoothstep(-0.5, 0.7, lit);
                float3 sea = mix(float3(0.846, 0.884, 0.882), float3(0.728, 0.800, 0.812), deep);
                if (km < 0.0) { sea = mix(sea, float3(0.905, 0.932, 0.924), exp(km / (18.0 + perPixel * 2.0)) * 0.75); }
                sea = mix(sea * float3(0.95, 0.98, 0.985), mix(float3(0.770, 0.868, 0.915), float3(0.690, 0.815, 0.880), deep), 0.85);
                float3 g = mix(float3(dot(c, float3(0.3, 0.59, 0.11))), c, 1.10);
                g = pow(max(g, 0.0), float3(0.60)) * 1.17 * float3(1.08, 1.03, 0.90) * (1.0 + height * 0.44);
                g = mix(g, float3(0.230, 0.545, 0.330) * (1.0 + height * 0.5), 0.92);
                float3 ground = mix(float3(0.985, 0.968, 0.930) * (1.0 + height * 0.22), g, seen);
                ground = mix(ground, float3(0.80, 0.77, 0.70), edge * 0.55 * step(0.2, land));
                ground = mix(ground, float3(0.03, 0.24, 0.12), line);
                if (km < 0.0) {
                    float3 ring = mix(float3(0.190, 0.480, 0.290), float3(0.03, 0.24, 0.12), u.contrast);
                    sea = mix(sea, ring, seen * exp(km / (1.5 * perPixel)) * smoothstep(-150.0, -90.0, km));
                }
                tile = mix(sea, ground, land) * shade;
                tile = mix(tile, float3(0.93, 0.95, 0.94), pow(1.0 - z, 3.2) * 0.62);
                float3 between = normalize(toLight + float3(0.0, 0.0, 1.0));
                tile += pow(max(dot(v, between), 0.0), 46.0) * 0.096 * (1.0 - land * 0.55);
            } else {
                float shade = 0.78 + 0.27 * z;
                float3 sea = mix(float3(0.185, 0.300, 0.375), float3(0.130, 0.225, 0.300), deep);
                float3 g = float3(1.02, 0.640, 0.200) * (1.0 + height * 0.4);
                float3 ground = mix(float3(0.800, 0.735, 0.610) * (1.0 + height * 0.35), g, seen);
                ground = mix(ground, float3(0.25, 0.25, 0.24), edge * 0.5);
                ground = mix(ground, float3(1.0, 0.80, 0.50), seen * (1.0 - u.contrast) * (1.0 - smoothstep(0.4, 1.9, low)) * 0.62);
                ground = mix(ground, float3(0.22, 0.10, 0.0), line);
                if (km < 0.0) { sea += float3(1.0, 0.66, 0.30) * seen * exp(km / (5.0 * perPixel)) * 0.24 * smoothstep(-150.0, -70.0, km); }
                tile = mix(sea, ground, land) * shade;
                tile = mix(tile, float3(0.30, 0.50, 0.68), pow(1.0 - z, 2.6) * 0.55 * (0.45 + 0.55 * smoothstep(-0.6, 0.9, lit)));
            }
        }
        if (u.small < 1.0) {
            if (!night) {
                float shade = 0.80 + 0.26 * smoothstep(-0.35, 0.95, lit);
                float3 paper = float3(0.957, 0.937, 0.892) * (1.0 + height * 0.34);
                float deep = 1.0 - smoothstep(0.35, 0.95, shallow);
                float3 sea = mix(float3(0.846, 0.884, 0.882), float3(0.728, 0.800, 0.812), deep);
                if (km < 0.0) { sea = mix(sea, float3(0.905, 0.932, 0.924), exp(km / (18.0 + perPixel * 2.0)) * 0.75); }
                float3 g = mix(float3(dot(c, float3(0.3, 0.59, 0.11))), c, 1.10);
                g = pow(max(g, 0.0), float3(0.60)) * 1.17 * float3(1.08, 1.03, 0.90) * (1.0 + height * 0.44);
                // Home is no visited country (P4-R4): warm sand, neither the paper of the others nor the green of the visited ones.
                g = mix(g, float3(0.858, 0.768, 0.602) * (1.0 + height * 0.40), home * 0.88);
                float3 ground = mix(paper, g, on * inside);
                ground = mix(ground, float3(0.80, 0.77, 0.70), (1.0 - on) * (1.0 - smoothstep(0.4, 1.5, km / perPixel)) * 0.55 * step(0.2, land));
                ground = mix(ground, float3(1.0, 0.990, 0.950), on * (1.0 - smoothstep(0.5, 2.2 + u.contrast * 1.4, km / perPixel)) * 0.9);
                if (km < 0.0) {
                    float ring = exp(km / (3.2 * perPixel));
                    sea = mix(sea, mix(float3(1.0), float3(0.03, 0.36, 0.42), u.contrast), on * ring * 0.85 * smoothstep(-150.0, -90.0, km));
                }
                ground = mix(ground, float3(0.04, 0.43, 0.48), tapped * (1.0 - smoothstep(2.4, 3.6, km / perPixel)));
                ground = mix(ground, ground * 1.07 + 0.015, front * 0.8);
                ground = mix(ground, float3(1.0, 0.97, 0.86), wet * 0.35);
                color = mix(sea, ground, land) * shade;
                color = mix(color, float3(0.93, 0.95, 0.94), pow(1.0 - z, 3.2) * 0.62);
                float3 between = normalize(toLight + float3(0.0, 0.0, 1.0));
                color += pow(max(dot(v, between), 0.0), 46.0) * 0.075 * (1.0 - land * 0.55);
            } else {
                float shade = 0.62 + 0.52 * smoothstep(-0.4, 0.95, lit);
                float3 paper = float3(0.105, 0.135, 0.162) * (1.0 + height * 0.75);
                float3 sea = mix(float3(0.030, 0.055, 0.082), float3(0.017, 0.032, 0.054), 1.0 - smoothstep(0.35, 0.95, shallow));
                float3 g = mix(float3(dot(c, float3(0.3, 0.59, 0.11))), c, 1.15) * float3(0.72, 0.92, 1.08) * 0.62 + float3(0.050, 0.085, 0.105);
                g *= 1.0 + height * 0.75;
                float light = lights.sample(s, uv, way).r, around = lights.sample(s, uv, level(3.2)).r;
                float far = smoothstep(3.0, 10.0, perPixel);
                float3 glow = float3(1.0, 0.74, 0.38) * pow(light, 1.05) * 1.75 + float3(1.0, 0.93, 0.78) * pow(light, 3.0) * 1.1;
                glow += float3(1.0, 0.60, 0.24) * around * (0.42 + 0.55 * far);
                g *= 1.0 + 0.5 * far;
                // Home by night: a quiet slate with a few lights; the bright ones are where one travelled.
                g = mix(g, float3(0.225, 0.285, 0.330) * (1.0 + height * 0.60), home);
                glow *= 1.0 - home * 0.80;
                float3 ground = mix(paper, g + glow, on * inside);
                ground = mix(ground, float3(0.20, 0.25, 0.29), (1.0 - on) * (1.0 - smoothstep(0.4, 1.5, km / perPixel)) * 0.5);
                float3 edge = mix(float3(1.0, 0.80, 0.50), float3(0.62, 0.72, 0.78), home);
                ground = mix(ground, edge, on * (1.0 - smoothstep(0.4, 1.9 + u.contrast * 1.4, km / perPixel)) * 0.62);
                float shore = on * (1.0 - home) * smoothstep(-150.0, -70.0, km);
                if (km < 0.0) { sea += float3(1.0, 0.66, 0.30) * exp(km / (5.0 * perPixel)) * 0.24 * shore; }
                ground = mix(ground, float3(0.32, 0.86, 0.90), tapped * (1.0 - smoothstep(2.4, 3.6, km / perPixel)));
                ground = ground * (1.0 + front * 0.22) + float3(1.0, 0.72, 0.36) * wet * 0.35;
                color = mix(sea, ground, land) * shade;
                color = mix(color, float3(0.30, 0.50, 0.68), pow(1.0 - z, 2.6) * 0.55 * (0.45 + 0.55 * smoothstep(-0.6, 0.9, lit)));
            }
        }
        color = mix(color, tile, u.small);
        float cover = 1.0 - smoothstep(1.0 - aa, 1.0 + aa, r);
        color += (grain(px) - 0.5) / 255.0;                            // no bands in the calm sea
        return (float4(saturate(color) * cover, cover) + air * (1.0 - cover)) * u.appear;
    }
    """
}
