/// What the graphics chip draws the travel album with. The two parts here (`scene`, `veil`) are written once: Metal compiles them behind
/// `TravelBookShader.metal` and `metalVeil`, and the preview on Linux with a few words of its own in front, so the album is looked at
/// there, picture by picture, before a Mac is needed. Only what both languages know is used: no `static`, no `constexpr`, no `&`;
/// `WITH` hands the pictures on, `V` are the numbers (`TravelBookValues`), `SEE` reads a picture that repeats, `HOLD` one that does not,
/// `LEVEL` one from a vertex, `SLICE` one of the finer pictures, `SHADE` the sun's shadow, `DROP` leaves a point out.
public enum TravelBookShader {
    /// Metal's own beginning of `scene`: the same groups of four as `TravelBookValues`, `TravelBookItem` and `TravelBookCorner`.
    public static let metal = """
    #include <metal_stdlib>
    using namespace metal;
    struct Values {
        float4x4 sight, sunlight;
        float4 eye, sun, wind, land, way, place, sidesA, sidesB, tear, dust;
        float4x4 film;
        float4 rim;
    };
    struct Item { float4x4 place; float4 colour, how, part; };
    struct Corner { float4 place, normal; };
    struct Kit {
        constant Values *v;
        texture2d<float> wood, woodN, paper, leaves, title, ground, way, relief, picture, film;
        texture2d_array<float> near;
        depth2d<float> shadow;
    };
    constexpr sampler roundly(filter::linear, mip_filter::linear, address::repeat, max_anisotropy(4));
    constexpr sampler edgewise(filter::linear, mip_filter::linear, address::clamp_to_edge, max_anisotropy(4));
    constexpr sampler darker(filter::linear, address::clamp_to_edge, compare_func::less_equal);
    #define WITH thread const Kit &kit
    #define V (*kit.v)
    #define SEE(name, uv) kit.name.sample(roundly, uv)
    #define HOLD(name, uv) kit.name.sample(edgewise, uv)
    #define LEVEL(name, uv) kit.name.sample(edgewise, uv, level(0.0))
    #define SLICE(name, uv, index, dx, dy) kit.name.sample(edgewise, uv, index, gradient2d(dx, dy))
    #define SHADE(uv, depth) kit.shadow.sample_compare(darker, float2((uv).x * 0.5 + 0.5, 0.5 - (uv).y * 0.5), depth)
    #define DROP discard_fragment()

    """

    /// Metal's own end of `scene`: the vertices, the shadows and what a point becomes.
    public static let metalEnd = """

    struct Out {
        float4 at [[position]];
        float3 world, local, normal;
        float2 uv;
        float4 colour [[flat]];
        float4 how [[flat]];
        float4 part [[flat]];
    };
    struct Pictures {
        texture2d<float> wood [[texture(0)]], woodN [[texture(1)]], paper [[texture(2)]], leaves [[texture(3)]], title [[texture(4)]];
        texture2d<float> ground [[texture(5)]], way [[texture(6)]], relief [[texture(7)]], picture [[texture(8)]], film [[texture(9)]];
        texture2d_array<float> near [[texture(10)]];
        depth2d<float> shadow [[texture(11)]];
    };
    static Kit kitOf(Pictures p, constant Values &v) {
        Kit kit;
        kit.v = &v;
        kit.wood = p.wood; kit.woodN = p.woodN; kit.paper = p.paper; kit.leaves = p.leaves; kit.title = p.title; kit.ground = p.ground;
        kit.way = p.way; kit.relief = p.relief; kit.picture = p.picture; kit.film = p.film; kit.near = p.near; kit.shadow = p.shadow;
        return kit;
    }
    static Out outOf(Seen seen, Item item, float4x4 sight) {
        Out out;
        out.at = sight * float4(seen.world, 1.0);
        out.world = seen.world; out.local = seen.local; out.normal = seen.normal; out.uv = seen.uv;
        out.colour = item.colour; out.how = item.how; out.part = item.part;
        return out;
    }
    vertex Out bookThing(uint id [[vertex_id]], uint number [[instance_id]], constant Corner *corners [[buffer(0)]], constant Values &v [[buffer(1)]],
                         constant Item *items [[buffer(2)]]) {
        return outOf(stand(corners[id].place, corners[id].normal, items[number].place, items[number].how), items[number], v.sight);
    }
    vertex Out bookLand(uint id [[vertex_id]], constant Values &v [[buffer(1)]], texture2d<float> relief [[texture(7)]]) {
        Kit kit;
        kit.v = &v; kit.relief = relief;
        Item item;
        item.place = float4x4(1.0); item.colour = float4(1.0); item.how = float4(0.0); item.part = float4(0.0);
        return outOf(risen(kit, gridPoint(id)), item, v.sight);
    }
    vertex Out bookThingDark(uint id [[vertex_id]], uint number [[instance_id]], constant Corner *corners [[buffer(0)]],
                             constant Values &v [[buffer(1)]], constant Item *items [[buffer(2)]]) {
        return outOf(stand(corners[id].place, corners[id].normal, items[number].place, items[number].how), items[number], v.sunlight);
    }
    vertex Out bookLandDark(uint id [[vertex_id]], constant Values &v [[buffer(1)]], texture2d<float> relief [[texture(7)]]) {
        Kit kit;
        kit.v = &v; kit.relief = relief;
        Item item;
        item.place = float4x4(1.0); item.colour = float4(1.0); item.how = float4(0.0); item.part = float4(0.0);
        return outOf(risen(kit, gridPoint(id)), item, v.sunlight);
    }
    fragment float4 bookPoint(Out in [[stage_in]], bool front [[front_facing]], Pictures p, constant Values &v [[buffer(1)]]) {
        return thing(kitOf(p, v), in.world, in.local, in.normal, in.uv, in.colour, in.how, in.part, front);
    }
    fragment float4 bookShown(Out in [[stage_in]], Pictures p, constant Values &v [[buffer(1)]]) {
        return shown(kitOf(p, v), in.world, in.normal, in.uv, in.how, in.part);
    }
    fragment float4 bookOver(Out in [[stage_in]], Pictures p, constant Values &v [[buffer(1)]]) {
        return over(kitOf(p, v), in.world, in.local, in.normal, in.uv, in.colour, in.how, in.part);
    }
    fragment float4 bookLandPoint(Out in [[stage_in]], Pictures p, constant Values &v [[buffer(1)]]) {
        return country(kitOf(p, v), in.world, in.local.xz);
    }
    fragment void bookPointDark(Out in [[stage_in]], Pictures p, constant Values &v [[buffer(1)]]) {
        shadowed(kitOf(p, v), in.world, in.uv, in.how, in.part);
    }
    """

    /// The album, its things and the country: colours on linear light, and in the alpha how far a point is from the eye (`far`).
    public static let scene = """
    struct Seen { float3 world, local, normal; float2 uv; };
    struct Face { float3 colour, normal; float rough, metal; };

    float saturated(float x) { return clamp(x, 0.0, 1.0); }

    // The eye's distance for the soft edge of the picture (`veil`): always 1 or more, so that a letter's edge can use what lies below.
    float farAway(WITH, float3 world) { return 1.0 + distance(world, V.eye.xyz) / 1024.0; }

    float2 gridPoint(uint id) {
        uint wide = uint(311);
        return float2(float(id % wide) - 155.0, float(id / wide) - 112.5) * 4.0;
    }

    Seen stand(float4 corner, float4 normal, float4x4 place, float4 how) {
        Seen seen;
        // A piece in the air flutters: it bends across its middle.
        if (int(how.x + 0.5) == 8) {
            corner.y += how.w * (abs(corner.x) * 2.0 - 0.45);
            normal.xyz = float3(-2.0 * how.w * sign(corner.x), 1.0, 0.0);
        }
        float3 size = float3(length(place[0].xyz), length(place[1].xyz), length(place[2].xyz));
        seen.world = (place * float4(corner.xyz, 1.0)).xyz;
        seen.local = corner.xyz * size;
        float3 n = normal.xyz / max(size * size, float3(0.000001));
        seen.normal = place[0].xyz * n.x + place[1].xyz * n.y + place[2].xyz * n.z;
        seen.uv = float2(corner.w, normal.w);
        return seen;
    }

    // Paper that springs up (`TravelBook.spring`), from the fold outwards.
    float spring(float x) { return x <= 0.0 ? 0.0 : 1.0 - exp(-x * 4.6) * cos(x * 8.5); }

    float high(WITH, float2 at) { return LEVEL(relief, (at / 2.0 + float2(310.5, 225.5)) / float2(621.0, 451.0)).x * 128.0; }

    // How much of its height the paper has there by now; at the page's edge it stays down.
    float up(WITH, float2 at) {
        float rim = smoothstep(0.0, 14.0, 620.0 - abs(at.x)) * smoothstep(0.0, 14.0, 450.0 - abs(at.y));
        return V.land.y * spring(V.land.x - abs(at.x) / 620.0 * 0.42) * rim;
    }

    Seen risen(WITH, float2 given) {
        Seen seen;
        // While leaves still lie on the right, the left half is not there yet.
        float2 at = clamp(float2(V.way.z > 0.5 ? max(given.x, 0.0) : given.x, given.y), float2(-620.0, -450.0), float2(620.0, 450.0));
        seen.world = float3(at.x, high(kit, at) * up(kit, at), at.y);
        seen.local = seen.world;
        seen.normal = float3(0.0, 1.0, 0.0);
        // The left half closes over the spine.
        if (at.x < 0.0 && V.tear.z > 0.0) {
            float c = cos(V.tear.z), s = sin(V.tear.z), y = seen.world.y - 0.6;
            seen.world = float3(at.x * c + y * s, 0.6 - at.x * s + y * c, at.y);
        }
        seen.uv = at / float2(1240.0, 900.0) + 0.5;
        return seen;
    }

    // Light of the room: a bright ceiling, two windows, the warm floor. Gold and lacquer show it.
    float3 room(float3 to, float rough) {
        float soft = mix(0.05, 0.8, rough);
        float3 light = mix(float3(0.20, 0.13, 0.08), float3(0.62, 0.60, 0.58), smoothstep(-0.4, 0.9, to.y));
        light += float3(3.4, 3.2, 2.9) * smoothstep(0.90 - soft, 1.0, dot(to, normalize(float3(-0.35, 0.85, -0.40)))) * (1.0 - 0.75 * rough);
        light += float3(2.0, 2.1, 2.3) * smoothstep(0.86 - soft, 1.0, dot(to, normalize(float3(0.75, 0.55, 0.35)))) * (1.0 - 0.8 * rough);
        return light;
    }

    // The sun is no point: the higher something stands over what it shades, the softer the edge of its shadow. How high it stands is asked
    // at four heights around the point, and only at an edge the sun's disc is asked at sixteen points of it.
    float sunny(WITH, float3 world, float3 normal) {
        float4 at = V.sunlight * float4(world + normal * 1.6, 1.0);
        if (max(abs(at.x), abs(at.y)) > 0.995) { return 1.0; }
        float point = length(float3(V.sunlight[0].x, V.sunlight[1].x, V.sunlight[2].x)), depth = 1.0 / 3700.0;
        float shaded = 0.0, high = 0.0, before = 0.0;
        for (int i = 0; i < 4; i++) {
            float asked = i == 0 ? 3.4 : (i == 1 ? 40.0 : (i == 2 ? 120.0 : 270.0)), hidden = 0.0;
            for (int k = 0; k < 5; k++) {
                float2 aside = k == 4 ? float2(0.0) : float2(k < 2 ? -1.0 : 1.0, k == 0 || k == 2 ? -1.0 : 1.0) * 12.0;
                hidden += 1.0 - SHADE(at.xy + aside * point, at.z - asked * depth);
            }
            if (i == 0) {
                if (hidden < 0.01) { return 1.0; }
                shaded = hidden;
            }
            high += (asked - before) * hidden;
            before = asked;
        }
        float wide = clamp(high / shaded * 0.075, 1.2, 20.0) * point, sum = 0.0;
        float turned = fract(sin(dot(floor(world.xz * 2.0), float2(12.9898, 78.233))) * 43758.5453) * 6.2832;
        for (int k = 0; k < 16; k++) {
            float angle = turned + float(k) * 2.39996, out_ = sqrt((float(k) + 0.5) / 16.0);
            sum += SHADE(at.xy + float2(cos(angle), sin(angle)) * out_ * wide, at.z - (3.4 + out_ * wide / point * 0.9) * depth);
        }
        return sum / 16.0;
    }

    // Sunlight through leaves moves over everything, softly; it is gone where the pictures keep their own colours.
    float leafy(WITH, float3 world) {
        float light = SEE(leaves, (world.xz + world.y * float2(-1.1, 0.9) + V.wind.xy) / 760.0 + 0.37).x;
        return mix(1.0, mix(0.42, 1.08, light), V.sun.w * (1.0 - V.wind.z));
    }

    float3 lit(WITH, Face face, float3 world) {
        float3 n = normalize(face.normal), to = normalize(V.eye.xyz - world), sun = V.sun.xyz, between = normalize(sun + to);
        float nl = saturated(dot(n, sun)), nv = max(dot(n, to), 0.02), nh = saturated(dot(n, between)), a = face.rough * face.rough;
        float3 own = face.colour * (1.0 - face.metal), shine = mix(float3(0.04), face.colour, face.metal), sunlight = float3(1.973, 1.369, 0.773);
        float shade = nl > 0.0 ? sunny(kit, world, n) : 0.0;
        float d = nh * nh * (a * a - 1.0) + 1.0, spread = a * a / (d * d * 4.0 * mix(2.0 * nl * nv, nl + nv, a) + 0.0001) * 2.0;
        float3 fresnel = shine + (1.0 - shine) * pow(1.0 - saturated(dot(to, between)), 5.0);
        float3 light = (own + fresnel * spread) * sunlight * nl * shade;
        light += own * (0.42 * float3(1.0, 0.97, 0.93) + 0.245 * mix(float3(0.147, 0.069, 0.03), float3(0.624, 0.745, 1.0), n.y * 0.5 + 0.5));
        light += (shine + (1.0 - face.rough) * 0.3 * pow(1.0 - nv, 5.0)) * room(reflect(-to, n), face.rough) * 0.34;
        return light * leafy(kit, world);
    }

    // A picture's colour that comes out as it is once the last step (`veil`) has darkened it.
    float3 kept(float3 colour) { return -log(1.0 - min(colour, float3(0.985))); }

    float3 linen(WITH, float2 at, float3 world, float3 colour) {
        float g = SEE(paper, world.xz / 170.0).z, a = sin(at.x * 2.9 + g * 2.0) * 0.5 + 0.5, b = sin(at.y * 2.9 + g * 3.0) * 0.5 + 0.5;
        // From afar the threads are finer than a point: only their middle is left.
        float near = smoothstep(1.4, 0.5, max(fwidth(at.x), fwidth(at.y)));
        return colour * (0.62 + 0.45 * mix(0.75, max(a, b), near) + 0.35 * g);
    }

    float3 threads(WITH, float2 at, float3 normal) {
        float near = smoothstep(1.4, 0.5, max(fwidth(at.x), fwidth(at.y)));
        return normal + float3(cos(at.x * 2.9), 0.0, cos(at.y * 2.9)) * 0.30 * near;
    }

    // The gold on the cover: two fine frames, and the title out of its picture (430 by 106 points around 65 above the middle).
    float gold(WITH, float2 at) {
        float2 uv = (at + float2(215.0, 118.0)) / float2(430.0, 144.0), q = abs(at) - float2(274.0, 408.0);
        float inside = step(0.0, uv.x) * step(uv.x, 1.0) * step(0.0, uv.y) * step(uv.y, 1.0);
        float word = smoothstep(0.25, 0.75, HOLD(title, clamp(uv, 0.0, 1.0)).x) * inside, frame = max(q.x, q.y), soft = max(fwidth(frame), 0.01);
        return max(word, max(smoothstep(1.0 + soft, 1.0 - soft, abs(frame)), smoothstep(0.65 + soft, 0.65 - soft, abs(frame + 7.0))));
    }

    Face cover(WITH, float3 world, float3 local, float3 normal, float3 colour) {
        Face face;
        face.colour = linen(kit, local.xz, world, colour);
        face.normal = threads(kit, local.xz, normal);
        face.rough = 0.85;
        face.metal = 0.0;
        // Inside it is lined with paper.
        if (local.y < -2.0) { face.colour = float3(0.80, 0.74, 0.62) * (0.97 + 0.03 * SEE(paper, world.xz / 170.0).z); face.normal = normal; }
        if (local.y > 2.0) {
            float mark = gold(kit, local.xz), glint = exp(-pow((dot(local.xz, float2(0.8, 0.6)) - V.tear.y) / 70.0, 2.0));
            face.colour = mix(face.colour, float3(1.15, 0.805, 0.345) * (1.0 + 1.6 * glint), mark);
            face.rough = mix(face.rough, 0.26 + 0.2 * SEE(paper, world.xz / 40.0).z, mark);
            face.metal = mark;
            face.normal = mix(face.normal, normal, mark);
        }
        return face;
    }

    float3 bare(WITH, float2 at) { return float3(0.86, 0.79, 0.67) * (0.93 + 0.10 * SEE(paper, at / 110.0).z); }

    // When a piece of the closed book flies off, counted from the first (`TravelBookFarewell.starts`).
    float flownAfter(float2 at) {
        float2 cell = floor(clamp((at - float2(0.0, -462.0)) / float2(63.2, 66.0), float2(0.0), float2(9.0, 13.0)));
        float2 uv = (cell + 0.5) / float2(10.0, 14.0);
        return 1.35 * pow(((1.0 - uv.x) * 0.55 + (1.0 - uv.y) * 0.75) / 1.3, 1.15) + 0.16 * fract(cell.x * 0.618 + cell.y * 0.382);
    }

    // The film's last picture still lies over everything where it was, and shrinks with an uneven, softly glowing rim into the page.
    float3 filmed(WITH, float3 light, float3 world) {
        if (V.rim.x < 0.5) { return light; }
        float4 there = V.film * float4(world, 1.0);
        float2 uv = float2(there.x / there.w * 0.5 + 0.5, 0.5 - there.y / there.w * 0.5), rim = min(uv, 1.0 - uv), q = world.xz + float2(201.0, 437.0);
        float2 out_ = abs(world.xz) - float2(620.0, 450.0);
        float far = max(out_.x, out_.y) + 34.0 * sin(q.x * 0.0071 + 1.3 + sin(q.y * 0.006) * 0.8) + 20.0 * sin(q.x * 0.0163 - q.y * 0.011)
            + 9.0 * sin(q.x * 0.041 + q.y * 0.033 + 0.7);
        float whole = smoothstep(0.0, 0.035, min(rim.x, rim.y) + 0.045 * V.rim.z), glow = exp(-pow((far - V.rim.y) / 34.0, 2.0)) * 0.32 * whole;
        light = mix(light, kept(HOLD(film, uv).xyz), smoothstep(V.rim.y + 46.0, V.rim.y - 46.0, far) * whole);
        return light + float3(1.0, 0.70, 0.36) * glow;
    }

    float4 thing(WITH, float3 world, float3 local, float3 normalGiven, float2 uv, float4 colour, float4 how, float4 part, bool front) {
        int made = int(how.x + 0.5);
        float3 normal = normalize(normalGiven);
        Face face;
        face.colour = colour.xyz; face.normal = normal; face.rough = how.y; face.metal = 0.0;
        float itself = colour.w, alpha = farAway(kit, world);
        if (made >= 2 && made <= 4 && V.tear.x > 0.0 && V.tear.x > flownAfter(world.xz)) { DROP; }
        if (made == 1) {
            face.colour = SEE(wood, world.zx / 980.0).xyz * 0.9;
            float3 n = SEE(woodN, world.zx / 980.0).xyz * 2.0 - 1.0;
            face.normal = float3(n.y * 0.7, n.z, n.x * 0.7);
        } else if (made == 2) {
            face.colour = linen(kit, local.xz, world, colour.xyz);
            face.normal = threads(kit, local.xz, normal);
        } else if (made == 3) {
            face = cover(kit, world, local, normal, colour.xyz);
        } else if (made == 4) {
            face.colour = colour.xyz * (0.80 + 0.20 * sin(world.y * 5.5) * sin(world.y * 2.3 + 1.0));
        } else if (made == 5) {
            bool back = how.z > 0.5;
            float2 at = float2(back ? 1.0 - uv.x : uv.x, uv.y);
            face.colour = how.w > 0.5 ? bare(kit, world.xz) : HOLD(picture, at).xyz;
            float fold = uv.x * 620.0;
            face.colour *= mix(1.0 - 0.36 * saturated(1.0 - fold / 85.0), 1.0 - 0.42 * exp(-fold * fold / 70.0), how.w);
            face.normal = back ? -normal : normal;
            float3 n = SEE(paper, world.xz / 110.0).xyz * 2.0 - 1.0;
            face.normal += float3(n.x, 0.0, n.y) * 0.10;
        } else if (made == 6) {
            face.colour = HOLD(picture, part.xy + uv * part.zw).xyz;
        } else if (made == 7) {
            float shape = HOLD(picture, part.xy + uv * part.zw).x, soft = max(fwidth(shape), 0.001);
            float edge = saturated((shape - 0.5) / soft + 0.5);
            if (edge < 0.02) { DROP; }
            if (edge < 0.98) { alpha = edge; }
        } else if (made == 8) {
            // A piece of the album in the air: the cover's linen and gold on its upper side, a photo with a white rim on the other.
            float2 at = float2(front ? uv.x : 1.0 - uv.x, uv.y), inner = (at - 0.5) / 0.90 + 0.5;
            if (front && how.z < 0.5) {
                float2 on = part.zw + (uv - 0.5) * float2(63.2, 66.0);
                float mark = gold(kit, on);
                face.colour = mix(linen(kit, on, world, colour.xyz), float3(1.15, 0.805, 0.345), mark);
                face.rough = mix(0.85, 0.3, mark);
                face.metal = mark;
                itself = 0.0;
            } else {
                float number = front ? fmod(part.x * 7.0 + 5.0 + how.z * 13.0, part.y) : part.x;
                float2 cell = float2(fmod(number, 8.0), floor(number / 8.0));
                float isIn = step(0.0, min(min(inner.x, 1.0 - inner.x), min(inner.y, 1.0 - inner.y)));
                face.colour = mix(float3(0.93, 0.90, 0.84), HOLD(picture, (cell + clamp(inner, 0.02, 0.98)) / 8.0).xyz, isIn);
                itself = front ? 0.25 : 0.86;
            }
            if (!front) { face.normal = -normal; }
        }
        float3 light = lit(kit, face, world);
        if (made == 1) {
            // The table is lost in the dark far away.
            light = mix(light, float3(0.0060, 0.0037, 0.0024), smoothstep(3800.0, 8200.0, distance(world, V.eye.xyz)));
        } else if (made == 0 || made == 6 || made == 7) {
            light += face.colour * itself;
        } else if (made == 8) {
            light = mix(light, kept(face.colour), itself);
            light = mix(light, kept(V.dust.xyz * 0.85), V.dust.w * (1.0 - exp(-max(0.0, distance(world, V.eye.xyz) - 2200.0) / 9000.0)));
        }
        if (made <= 4) { light = filmed(kit, light, world); }
        return float4(light, alpha);
    }

    // The things of the ending that are pictures more than paper: a big photo with its rim, and the evening behind everything.
    float4 shown(WITH, float3 world, float3 normalGiven, float2 uv, float4 how, float4 part) {
        float2 inner = (uv - 0.5) / (1.0 - 2.0 * part.xy) + 0.5;
        float isIn = step(0.0, min(min(inner.x, 1.0 - inner.x), min(inner.y, 1.0 - inner.y)));
        if (int(how.x + 0.5) == 10) {
            Face face;
            face.colour = mix(float3(0.93, 0.89, 0.81), HOLD(picture, inner).xyz, isIn);
            face.normal = normalGiven; face.rough = how.y; face.metal = 0.0;
            return float4(mix(lit(kit, face, world), kept(face.colour), 0.92), farAway(kit, world));
        }
        float rim = 0.022 * how.w;
        inner = (uv - 0.5) / (1.0 - rim * float2(2.0 / part.y, 2.0)) + 0.5;
        isIn = step(0.0, min(min(inner.x, 1.0 - inner.x), min(inner.y, 1.0 - inner.y)));
        float2 at = (inner - float2(0.52, 0.58)) / (1.0 + part.x) + float2(0.52, 0.58);
        float3 colour = HOLD(picture, at).xyz;
        if (how.z > 0.5) {
            // No evening photo of the trip: a painted sky, from the last light up into the blue, with a few long clouds.
            float2 drift = float2(at.x * 0.35 + V.eye.w * 0.002, at.y * 1.1);
            float cloud = smoothstep(0.35, 0.75, SEE(leaves, drift).x * 0.6 + SEE(leaves, drift * 2.3 + 0.31).x * 0.4) * smoothstep(0.05, 0.4, at.y);
            colour = mix(float3(0.05, 0.07, 0.20), float3(0.30, 0.17, 0.33), smoothstep(0.0, 0.42, at.y));
            colour = mix(colour, float3(0.95, 0.42, 0.22), smoothstep(0.34, 0.74, at.y));
            colour = mix(colour, mix(float3(0.42, 0.20, 0.32), float3(1.0, 0.55, 0.36), smoothstep(0.2, 0.7, at.y)), cloud * 0.55);
        }
        return float4(kept(mix(float3(0.93, 0.90, 0.84), colour, isIn)) * part.z, farAway(kit, world));
    }

    // A photo that has come alive: over its place on the page, a little larger while it lives (`how.w`: how much it is there).
    // `near`: how far aside the photo is looked at, and from how near.
    float4 living(WITH, float3 world, float3 normalGiven, float2 uv, float3 near, float4 how, float4 part) {
        float2 at = (float2(how.z > 0.5 ? 1.0 - uv.x : uv.x, uv.y) - part.xy) * float2(1240.0, 1800.0);
        float turn = how.y, lift = 1.0 + 0.055 * how.w;
        float2 on = float2(at.x * cos(turn) + at.y * sin(turn), at.y * cos(turn) - at.x * sin(turn)) / lift;
        float2 half_ = part.zw * float2(620.0, 900.0), out_ = abs(on) - half_;
        float rim = max(out_.x, out_.y) - 24.0;
        float2 under = max(abs(on - float2(0.0, 14.0 * how.w)) - half_ - 24.0, 0.0);
        float shadow = 0.40 * exp(-dot(under, under) / 260.0);
        Face face;
        face.colour = max(out_.x, out_.y) > 0.0 ? float3(0.965, 0.935, 0.875) : HOLD(picture, on / (2.0 * half_ * near.z) + 0.5 + near.xy).xyz;
        face.normal = how.z > 0.5 ? -normalize(normalGiven) : normalize(normalGiven);
        face.rough = 0.6; face.metal = 0.0;
        float soft = max(fwidth(rim), 0.01), inside = smoothstep(soft, -soft, rim), alpha = inside + (1.0 - inside) * shadow;
        if (alpha < 0.004) { DROP; }
        float3 light = lit(kit, face, world) * (1.0 + 0.10 * how.w);
        return float4(light * inside, alpha) * how.w;
    }

    // Light behind the evening photo while it comes, and the photos that come back, with round corners and a soft shadow under them.
    float4 over(WITH, float3 world, float3 local, float3 normal, float2 uv, float4 colour, float4 how, float4 part) {
        int made = int(how.x + 0.5);
        if (made == 9) { return living(kit, world, normal, uv, colour.xyz, how, part); }
        if (made == 12) {
            float2 at = uv - 0.5;
            float d = dot(at, at) * 4.0, soft = (exp(-d * 9.0) * 0.75 + exp(-d * 3.0) * 0.25) * (1.0 - smoothstep(0.6, 1.0, d));
            return float4(colour.xyz * colour.w * soft, 0.0);
        }
        float2 at = (uv - 0.5) * part.xy, half_ = part.zw * 0.5, rim = abs(at) - (half_ - 6.0), low = abs(at - float2(0.0, 3.0)) - (half_ - 6.0);
        float edge = length(max(rim, 0.0)) + min(max(rim.x, rim.y), 0.0) - 6.0, under = max(length(max(low, 0.0)) - 6.0, 0.0);
        float inside = smoothstep(0.4, -0.4, edge), shadow = 0.42 * exp(-under * under / 42.0) * (1.0 - inside);
        float3 photo = kept(HOLD(picture, clamp(at / part.zw + 0.5, 0.0, 1.0)).xyz);
        return float4(photo * inside, inside + shadow) * how.z;
    }

    float3 finer(WITH, float2 at, float3 colour) {
        float2 dx = dfdx(at), dy = dfdy(at);
        int count = int(V.place.z + 0.5);
        for (int i = 0; i < 8; i++) {
            float side = i < 4 ? V.sidesA[i] : V.sidesB[i - 4], shown = smoothstep(float(i) * 0.42, float(i) * 0.42 + 0.5, V.land.w);
            float2 uv = (at - V.place.xy) / max(side, 0.001) + 0.5, rim = min(uv, 1.0 - uv);
            if (i < count && shown > 0.0 && min(rim.x, rim.y) > 0.0) {
                float edge = i == 0 || min(rim.x, rim.y) < 0.08 ? smoothstep(0.0, 0.08, min(rim.x, rim.y)) : 1.0;
                colour = mix(colour, SLICE(near, uv, i, dx / side, dy / side).xyz, edge * shown);
            }
        }
        return colour;
    }

    // The double page: bare paper, out of which the country comes in its own colours, from the middle outwards.
    // The double page. `at`: the point on it; `world`: where that is by now.
    float4 country(WITH, float3 world, float2 at) {
        float2 uv = at / float2(1240.0, 900.0) + 0.5;
        float a = high(kit, at + float2(2.0, 0.0)) - high(kit, at - float2(2.0, 0.0)), b = high(kit, at + float2(0.0, 2.0)) - high(kit, at - float2(0.0, 2.0));
        float3 normal = normalize(float3(-a * up(kit, at), 4.0, -b * up(kit, at)));
        float4 grain = SEE(paper, at / 110.0);
        float3 paper = float3(0.86, 0.79, 0.67) * (0.93 + 0.10 * grain.z), own = paper;
        float water = 0.0, coloured = V.land.z;
        if (V.place.w > 0.5) {
            own = finer(kit, at, HOLD(ground, uv).xyz);
            water = smoothstep(0.02, 0.10, own.z - own.x);
            float light = dot(own, float3(0.3, 0.6, 0.1));
            float3 tinted = min(mix(float3(0.80, 0.70, 0.54) * (0.55 + 1.9 * light), float3(0.56, 0.60, 0.56), water * 0.8), float3(0.9));
            float far = length(at / float2(620.0, 520.0)), front = smoothstep(-0.12, 0.12, coloured * 1.80 - 0.30 - far + (grain.z - 0.5) * 0.25);
            paper = mix(mix(paper, tinted, 0.62 * smoothstep(0.0, 0.22, coloured)), own * 1.08, front);
            water *= front;
        } else {
            // Without a picture the country stays paper: greener below, warmer and lighter above.
            float tall = saturated(high(kit, at) / 56.0);
            float3 above = mix(float3(0.72, 0.58, 0.38), float3(0.90, 0.86, 0.78), smoothstep(0.45, 1.0, tall));
            float3 tinted = mix(float3(0.46, 0.52, 0.33), above, smoothstep(0.02, 0.5, tall));
            paper = mix(paper, tinted * (0.90 + 0.14 * grain.z), 0.75 * coloured);
            own = paper;
        }
        float fold = exp(-at.x * at.x / 70.0) * V.way.w;
        Face face;
        face.colour = paper * (1.0 - 0.42 * fold);
        if (at.x < 0.0 && V.tear.z > 0.0) {
            float c = cos(V.tear.z), s = sin(V.tear.z);
            normal = float3(normal.x * c + normal.y * s, normal.y * c - normal.x * s, normal.z);
        }
        face.normal = normal + float3(grain.x * 2.0 - 1.0, 0.0, grain.y * 2.0 - 1.0) * 0.10 * V.way.w;
        face.rough = mix(0.92, 0.46, water);
        face.metal = 0.0;
        float3 light = filmed(kit, mix(lit(kit, face, world), kept(own), V.wind.z), world);
        float2 line = HOLD(way, uv).xy;
        float d = line.x * 26.0;
        if (line.x < 0.995 && V.way.x > 0.0 && V.way.y > 0.0) {
            float drawn = smoothstep(V.way.x, V.way.x - 0.004, line.y), head = exp(-pow((line.y - V.way.x) / 0.02, 2.0)) * step(line.y, V.way.x);
            float edge = smoothstep(26.0, 20.0, d);
            float3 glow = float3(1.0, 0.86, 0.6) * (smoothstep(2.0, 1.0, d) * 1.6 + exp(-d * d / 16.0) * 0.6 + exp(-d / 9.0) * 0.22 * (1.0 - V.wind.z));
            light += (glow + float3(1.0, 0.8, 0.5) * head * exp(-d * d / 40.0) * 2.0) * drawn * edge * V.way.y;
        }
        return float4(light, farAway(kit, world));
    }

    // What throws a shadow: everything but the empty parts of letters and the pieces that have flown off.
    void shadowed(WITH, float3 world, float2 uv, float4 how, float4 part) {
        int made = int(how.x + 0.5);
        if (made == 7 && HOLD(picture, part.xy + uv * part.zw).x < 0.5) { DROP; }
        if (made >= 2 && made <= 4 && V.tear.x > 0.0 && V.tear.x > flownAfter(world.xz)) { DROP; }
    }
    """

    // MARK: The last step

    /// Metal's own beginning and end of `veil`.
    public static let metalVeil = """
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

    """

    public static let metalVeilEnd = """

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
    public static let veil = """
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
        float3 colour = 1.0 - exp(-light);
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
            made = made * (1.0 - above.w) + above;
        }
        float grain = fract(sin(dot(point + V.tone.w, float2(12.9898, 78.233))) * 43758.5453) - 0.5;
        made.xyz += grain * 0.012 * max(V.tone.x, 0.3) * made.w;
        return made;
    }
    """
}
