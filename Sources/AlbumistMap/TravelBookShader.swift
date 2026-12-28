/// What the graphics chip draws the travel album with. The two parts here (`scene`, `veil`) are written once: Metal compiles them behind
/// `TravelBookShader.metal` and `metalVeil`, and the preview on Linux with a few words of its own in front, so the album is looked at
/// there, picture by picture, before a Mac is needed. Only what both languages know is used: no `static`, no `constexpr`, no `&`;
/// `WITH` hands the pictures on, `V` are the numbers (`TravelBookValues`), `SEE` reads a picture that repeats, `HOLD` one that does not,
/// `LEVEL` one from a vertex, `SLICE` one of the finer pictures, `SHADE` the sun's shadow, `DROP` leaves a point out.
/// Everything is worked out in sRGB's colours. An iPhone's photos have stronger ones (Display P3), and the screen shows them: the cover's photo
/// comes with them (`NARROW` gives its colours in sRGB's numbers, below 0 or over 1 where they are stronger) and the last step writes them
/// (`WIDE`), so that the photo keeps its colours when the start page's photo becomes the cover (A204).
public enum TravelBookShader {
    /// Metal's own beginning of `scene`: the same groups of four as `TravelBookValues`, `TravelBookItem` and `TravelBookCorner`.
    public static let metal = """
    #include <metal_stdlib>
    using namespace metal;
    struct Values {
        float4x4 sight, sunlight;
        float4 eye, sun, wind, land, way, place, sidesA, sidesB, tear, dust;
        float4x4 film;
        float4 rim, cover;
    };
    struct Item { float4x4 place; float4 colour, how, part; };
    struct Corner { float4 place, normal; };
    struct Kit {
        constant Values *v;
        texture2d<float> wood, woodN, paper, leaves, title, ground, way, relief, picture, film, photo;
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
    #define NARROW(colour) narrowed(colour)
    static float3 narrowed(float3 c) {
        return float3(1.2249402 * c.x - 0.2249402 * c.y, 1.0420570 * c.y - 0.0420570 * c.x, 1.0982736 * c.z - 0.0196376 * c.x - 0.0786360 * c.y);
    }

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
        texture2d<float> photo [[texture(12)]];
    };
    static Kit kitOf(Pictures p, constant Values &v) {
        Kit kit;
        kit.v = &v;
        kit.wood = p.wood; kit.woodN = p.woodN; kit.paper = p.paper; kit.leaves = p.leaves; kit.title = p.title; kit.ground = p.ground;
        kit.way = p.way; kit.relief = p.relief; kit.picture = p.picture; kit.film = p.film; kit.near = p.near; kit.shadow = p.shadow;
        kit.photo = p.photo;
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
}
