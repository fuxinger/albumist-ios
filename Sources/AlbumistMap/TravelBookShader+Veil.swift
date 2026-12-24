/// The last step over the whole picture: the blur, the clouds and the film's look (`TravelBookShader`).
public extension TravelBookShader {
    /// Metal's own beginning and end of `veil`.
    static let metalVeil = """
    #include <metal_stdlib>
    using namespace metal;
    struct Values { float4 clouds, tone, focus, night; };
    struct Kit {
        constant Values *v;
        texture2d<float> sharp, soft, sky;
    };
    constexpr sampler edgewise(filter::linear, address::clamp_to_edge);
    #define WITH thread const Kit &kit
    #define V (*kit.v)
    #define HOLD(name, uv) kit.name.sample(edgewise, uv)
    #define WIDE(colour) widened(colour)
    static float3 widened(float3 c) {
        return float3(0.8224620 * c.x + 0.1775380 * c.y, 0.0331942 * c.x + 0.9668058 * c.y, 0.0170826 * c.x + 0.0723974 * c.y + 0.9105199 * c.z);
    }

    """

    static let metalVeilEnd = """

    struct Out { float4 at [[position]]; float2 uv; };
    vertex Out veilCorner(uint id [[vertex_id]]) {
        Out out;
        out.uv = float2(id == 1 ? 2.0 : 0.0, id == 2 ? 2.0 : 0.0);
        out.at = float4(out.uv.x * 2.0 - 1.0, 1.0 - out.uv.y * 2.0, 0.0, 1.0);
        return out;
    }
    fragment float4 veilSoft(Out in [[stage_in]], constant Values &v [[buffer(1)]], texture2d<float> sharp [[texture(0)]]) {
        Kit kit;
        kit.v = &v; kit.sharp = sharp;
        return softened(kit, in.uv);
    }
    fragment float4 veilClouds(Out in [[stage_in]], constant Values &v [[buffer(1)]]) {
        Kit kit;
        kit.v = &v;
        return cloudy(kit, in.uv);
    }
    fragment float4 veilPoint(Out in [[stage_in]], constant Values &v [[buffer(1)]], texture2d<float> sharp [[texture(0)]],
                              texture2d<float> soft [[texture(1)]], texture2d<float> sky [[texture(2)]]) {
        Kit kit;
        kit.v = &v; kit.sharp = sharp; kit.soft = soft; kit.sky = sky;
        return finished(kit, in.uv, in.at.xy);
    }
    """

    /// What lies over the whole picture: a lens' soft far and near, darker edges, the light's falling off as on film, grain, and clouds.
    static let veil = """
    // How large a point `away` from the eye becomes outside the sharp distance, as a share of the picture's height.
    float blurred(WITH, float away) {
        float to = max((away - 1.0) * 1024.0, 1.0);
        return min(V.focus.x * abs(to - V.focus.y) / (to * max(V.focus.z, 1.0)) * 0.5, 0.012);
    }

    // Drawn at half the size: each point's surroundings as wide as it is out of focus.
    float4 softened(WITH, float2 uv) {
        float4 middle = HOLD(sharp, uv);
        float wide = blurred(kit, middle.w), all = 1.0;
        float3 sum = min(middle.xyz, float3(12.0));
        for (int i = 1; i < 16; i++) {
            float turn = float(i) * 2.399963, away = sqrt(float(i) / 15.0) * max(wide, 0.0015);
            float4 there = HOLD(sharp, uv + float2(cos(turn) * V.tone.z, sin(turn)) * away);
            float part = smoothstep(away * 0.4, away, blurred(kit, there.w)) + 0.02;
            sum += min(there.xyz, float3(12.0)) * part;
            all += part;
        }
        return float4(sum / all, wide);
    }

    float chance(float2 at) {
        float2 p = fract(at * float2(0.1031, 0.1030));
        p += dot(p, p.yx + 33.33);
        return fract((p.x + p.y) * p.x);
    }

    float wavy(float2 at) {
        float2 i = floor(at), f = fract(at);
        f = f * f * (3.0 - 2.0 * f);
        return mix(mix(chance(i), chance(i + float2(1.0, 0.0)), f.x), mix(chance(i + float2(0.0, 1.0)), chance(i + float2(1.0, 1.0)), f.x), f.y);
    }

    float billows(float2 at) {
        float sum = 0.0, part = 0.5;
        for (int i = 0; i < 5; i++) {
            sum += part * wavy(at);
            at = float2(1.6 * at.x - 1.2 * at.y, 1.2 * at.x + 1.6 * at.y) + 7.3;
            part *= 0.5;
        }
        return sum;
    }

    // Six layers of clouds one behind the other, flown through; drawn at half the size.
    float4 cloudy(WITH, float2 uv) {
        float2 p = float2(uv.x - 0.5, 0.511 - uv.y) * float2(V.tone.z, 1.0);
        float way = V.clouds.y * 6.0, along = fract(way), first = floor(way);
        float4 sum = float4(0.0);
        for (int i = 0; i < 6; i++) {
            float near = (float(i) + along) / 6.0, number = first - float(i), size = mix(7.5, 0.75, pow(near, 0.55));
            float2 at = p * size + float2(chance(float2(number, 3.1)), chance(float2(number, 9.7))) * 57.0;
            float thick = billows(at), light = billows(at + float2(0.16, -0.20) / max(size * 0.35, 0.7));
            float there = smoothstep(0.40, 0.74, thick + 0.10 * V.clouds.x) * smoothstep(0.0, 0.25, near) * smoothstep(1.0, 0.72, near) * V.clouds.x;
            there *= mix(1.0, smoothstep(0.02, 0.42, length(p) + near * 0.12), V.clouds.z);
            there = clamp(there * 1.15, 0.0, 1.0);
            float3 own = mix(float3(0.66, 0.74, 0.86), float3(1.0, 0.985, 0.955), clamp(0.62 + (thick - light) * 3.2, 0.0, 1.0));
            sum = sum * (1.0 - there) + float4(own * there, there);
        }
        return sum;
    }

    float3 onScreen(float3 light) {
        float3 colour = WIDE(1.0 - exp(-light));
        return mix(colour * 12.92, 1.055 * pow(max(colour, float3(0.0)), float3(1.0 / 2.4)) - 0.055, step(float3(0.0031308), colour));
    }

    float4 finished(WITH, float2 uv, float2 point) {
        float4 made = float4(0.0);
        if (V.clouds.w > 0.0) {
            float4 there = HOLD(sharp, uv);
            float3 light = mix(there.xyz, HOLD(soft, uv).xyz, smoothstep(0.0005, 0.0018, blurred(kit, there.w)));
            float2 q = (uv - 0.5) * float2(0.8, 1.15);
            light *= mix(1.0, 1.0 - 0.72 * smoothstep(0.12, 0.75, dot(q, q) * 1.9), V.tone.x) * V.tone.y;
            made = float4(onScreen(light) * (1.0 - V.night.x * smoothstep(V.night.y, V.night.z, uv.y)) * V.clouds.w, V.clouds.w);
        }
        if (V.clouds.x > 0.0) {
            float4 above = HOLD(sky, uv);
            made = made * (1.0 - above.w) + float4(WIDE(above.xyz), above.w);
        }
        float grain = fract(sin(dot(point + V.tone.w, float2(12.9898, 78.233))) * 43758.5453) - 0.5;
        made.xyz += grain * 0.012 * max(V.tone.x, 0.3) * made.w;
        return made;
    }
    """
}
