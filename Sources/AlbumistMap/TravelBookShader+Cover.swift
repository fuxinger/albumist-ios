/// The album's cover as the scene draws it (`scene`, which it is a part of): gold on linen, and the trip's photo (`TravelBookCover`).
extension TravelBookShader {
    static let cover = """
    // The gold on the cover: two fine frames, and the title out of its picture (430 by 144 points, a little above the middle; under a photo).
    float gold(WITH, float2 at) {
        float2 uv = (at + float2(215.0, 118.0 - 319.0 * V.cover.x)) / float2(430.0, 144.0), q = abs(at) - float2(274.0, 408.0);
        float inside = step(0.0, uv.x) * step(uv.x, 1.0) * step(0.0, uv.y) * step(uv.y, 1.0);
        float word = smoothstep(0.25, 0.75, HOLD(title, clamp(uv, 0.0, 1.0)).x) * inside, frame = max(q.x, q.y), soft = max(fwidth(frame), 0.01);
        return max(word, max(smoothstep(1.0 + soft, 1.0 - soft, abs(frame)), smoothstep(0.65 + soft, 0.65 - soft, abs(frame + 7.0))));
    }

    // The photo on the cover (`TravelBookCover`): how far inside its edge a point lies, and its colour there.
    float inPhoto(WITH, float2 at) {
        float2 rim = float2(200.0, 249.75) - abs(at + float2(0.0, 84.25));
        return min(rim.x, rim.y);
    }

    float3 photoAt(WITH, float2 at) { return NARROW(HOLD(photo, (at + float2(200.0, 334.0)) / float2(400.0, V.cover.w)).xyz); }

    float photoShare(WITH, float2 at) {
        float inside = inPhoto(kit, at), soft = max(fwidth(inside), 0.01);
        return V.cover.x * smoothstep(-soft, 0.0, inside);
    }

    // It lies a little deeper than the linen: the light comes from above on the left, so that edge throws a shadow on it and the other shines.
    Face framed(WITH, Face face, float2 at) {
        float2 rim = float2(200.0, 249.75) - abs(at + float2(0.0, 84.25)), from = at + float2(200.0, 334.0);
        float inside = min(rim.x, rim.y), share = photoShare(kit, at), light = (rim.x < rim.y ? at.x : at.y + 84.25) > 0.0 ? 0.75 : -0.52;
        float edge = smoothstep(-5.5, -3.2, inside) * light - 0.55 * smoothstep(-1.4, -0.4, inside);
        float shade = 0.50 * exp(-max(min(from.x, from.y * 1.25), 0.0) / 2.2) + 0.24 * exp(-max(min(from.x * 0.8, from.y), 0.0) / 9.0);
        face.colour = mix(face.colour * (1.0 + V.cover.y * edge), photoAt(kit, at) * (1.0 - V.cover.y * shade), share);
        face.rough = mix(face.rough, 0.62, share);
        return face;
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
            if (V.cover.x > 0.5) {
                face.normal = mix(face.normal, normal, photoShare(kit, local.xz));
                face = framed(kit, face, local.xz);
            }
        }
        return face;
    }
    """
}
