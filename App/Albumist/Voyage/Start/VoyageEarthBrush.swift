#if ALBUMIST_OWNER
import Metal
import UIKit
import AlbumistCore
import AlbumistMap

/// The earth under the photo as one picture shows it (A299): how it is turned, the places on it, the countries that shine. The thread on it is the
/// photo's own and lies over the page (`VoyageSink`).
struct VoyageEarthScene: Sendable {
    /// In points of the picture, which is the whole page.
    var globe: VoyageGlobe
    /// Its places are small lights.
    var web: VoyageWeb
    var countries: [String]
    var highContrast: Bool
    /// The picture's size in points, and the pixels of one.
    var size: CGSize
    var scale: Double
    /// So much of the glow of the air is taken away: over the whole page it would be the brightest thing there.
    var calm = 0.0
    /// How much is there of the lights on it: under the photo one sees only the rim, and nothing shines there.
    var tied = 1.0
    /// From there on it comes out of the dark, in points from above (`VoyageEarthBrush.duskHeight`).
    var dusk = 0.0
}

/// What it is drawn with: the pictures and the program of the app's own globe, untouched (`EarthImages`, `EarthRenderer.pipeline`), and on it the
/// lights of the places. Made off the main thread; one after the other draws with it, never two at once.
struct VoyageEarthBrush: @unchecked Sendable {
    let textures: EarthTextures
    let machine: SilkMachine
    private let earth, lights, dusk, ring, ball: any MTLRenderPipelineState
    private let inks: any MTLBuffer

    /// `width`: of the earth's pictures; the globe's whole ones take about 170 MB, half as wide a quarter of it.
    init?(width: Int, countries: [String], on machine: SilkMachine) {
        let box = EarthDevice(device: machine.device)
        guard case .success(let textures) = EarthImages.load(box, width: width), case .success(let built) = EarthRenderer.pipeline(box),
              let own = try? Self.programs(on: machine.device),
              let inks = machine.device.makeBuffer(length: MemoryLayout<EarthRenderer.Ink>.stride * EarthRenderer.countries, options: .storageModeShared)
        else { return nil }
        let table = inks.contents().bindMemory(to: EarthRenderer.Ink.self, capacity: EarthRenderer.countries)
        for number in 0..<EarthRenderer.countries { table[number] = EarthRenderer.Ink() }
        for code in countries { if let number = EarthCountries.numbers[code] { table[number].level.x = 1 } }
        (self.textures, self.machine, self.inks) = (textures, machine, inks)
        (earth, lights, dusk, ring, ball) = (built.state, own.lights, own.dusk, own.ring, own.ball)
    }

    func draw(_ scene: VoyageEarthScene, with pen: any MTLRenderCommandEncoder) {
        let globe = scene.globe, centre = EarthView.Point(x: globe.centre.x, y: globe.centre.y)
        var values = EarthRenderer.Uniforms(EarthView(middle: globe.middle, radius: globe.radius, centre: centre), size: scene.size, scale: scene.scale,
                                            isDark: true, highContrast: scene.highContrast)
        pen.setRenderPipelineState(earth)
        pen.setFragmentBytes(&values, length: MemoryLayout<EarthRenderer.Uniforms>.stride, index: 0)
        pen.setFragmentBuffer(inks, offset: 0, index: 1)
        pen.setFragmentTextures(textures.all, range: 0..<textures.all.count)
        pen.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        if scene.calm > 0.001 {
            var air = SIMD4(Float(centre.x * scene.scale), Float(centre.y * scene.scale), Float(globe.radius * scene.scale), Float(scene.calm))
            pen.setRenderPipelineState(ring)
            pen.setFragmentBytes(&air, length: MemoryLayout<SIMD4<Float>>.stride, index: 0)
            pen.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        }
        let shining = scene.tied < 0.01 ? [] : Self.lights(globe, scene.web, scene.tied)
        if !shining.isEmpty {
            var size = SIMD2(Float(scene.size.width), Float(scene.size.height))
            pen.setRenderPipelineState(lights)
            pen.setVertexBytes(shining, length: MemoryLayout<SIMD4<Float>>.stride * shining.count, index: 0)
            pen.setVertexBytes(&size, length: MemoryLayout<SIMD2<Float>>.stride, index: 1)
            pen.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4, instanceCount: shining.count)
        }
        // The glow ends in the dark, not at an edge.
        var high = SIMD2(Float(scene.dusk * scene.scale), Float(Self.duskHeight * scene.scale))
        pen.setRenderPipelineState(dusk)
        pen.setFragmentBytes(&high, length: MemoryLayout<SIMD2<Float>>.stride, index: 0)
        pen.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
    }

    /// A small warm light for each place: where it stands, how far it reaches, in points, and how bright it is. The last places shine most, towards the
    /// rim they fade.
    private static func lights(_ globe: VoyageGlobe, _ web: VoyageWeb, _ tied: Double) -> [SIMD4<Float>] {
        globe.lights(of: web).prefix(200).map { place in
            let much = place.light * tied * min((place.sight.front - 0.05) / 0.25, 1)
            return SIMD4(Float(place.sight.x), Float(place.sight.y), Float(15 * (0.6 + 0.4 * place.sight.front)), Float(much))
        }
    }

    /// Over so many points from its upper edge the picture comes out of the dark.
    static let duskHeight = 44.0

    /// The whole picture in memory.
    func picture(_ scene: VoyageEarthScene) -> CGImage? {
        EarthStill.picture(width: Int((scene.size.width * scene.scale).rounded()), height: Int((scene.size.height * scene.scale).rounded()),
                           queue: machine.queue) { pen in
            draw(scene, with: pen)
            pen.endEncoding()
        }
    }

    // MARK: The round button's

    /// So large it is, in points, and the pixels of one: a little more than any screen has.
    static let small = (size: 30.0, scale: 4.4)

    /// The earth by day, as large as a fingertip, seen from over the newest trip, and the person's thread as it comes there.
    func small(_ places: [GeoCoordinate]) -> CGImage? {
        let (size, scale) = Self.small, place = places.last ?? GeoCoordinate(latitude: 46, longitude: 9), web = VoyageWeb(through: places)
        let middle = GeoCoordinate(latitude: min(max(place.latitude - 8, -50), 50), longitude: remainder(place.longitude - 4, 360))
        let globe = VoyageGlobe(middle: middle, radius: size / 2 - 0.3, centre: SIMD2(size / 2, size / 2))
        let centre = EarthView.Point(x: globe.centre.x, y: globe.centre.y)
        let view = EarthRenderer.Uniforms(EarthView(middle: middle, radius: globe.radius, centre: centre), size: CGSize(width: size, height: size),
                                          scale: scale, isDark: false, highContrast: false)
        let wide = Double(textures.day.width) / (2 * .pi * globe.radius * scale)
        let values = [view.right, view.up, view.back, SIMD4(Float(size * scale), Float(globe.radius * scale), Float(max(log2(wide), 0)), 0)]
        let pixels = Int((size * scale).rounded()), light = SilkLight(around: 1.15, lamp: 0, place: globe.centre, reach: 30)
        return EarthStill.picture(width: pixels, height: pixels, queue: machine.queue) { pen in
            pen.setRenderPipelineState(ball)
            pen.setFragmentBytes(values, length: MemoryLayout<SIMD4<Float>>.stride * values.count, index: 0)
            pen.setFragmentTextures([textures.day, textures.coverage], range: 0..<2)
            pen.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
            let thread = VoyagePicture.Thread(way: globe.way(of: web.comes, width: 1.15).shimmering(), light: light)
            machine.draw([thread], SilkScreen(width: size, height: size, scale: scale), with: pen)
            pen.endEncoding()
        }
    }

    // MARK: The programs

    private struct Programs {
        let lights, dusk, ring, ball: any MTLRenderPipelineState
    }

    /// A small light with its glow, which only adds to what is drawn; the dusk above the earth and the one on the air over its rim, which only take from
    /// it; and the small earth by day.
    private static func programs(on device: any MTLDevice) throws -> Programs {
        let library = try device.makeLibrary(source: """
        #include <metal_stdlib>
        using namespace metal;
        struct Light { float4 place [[position]]; float2 at; float much; };
        vertex Light lightCorner(uint corner [[vertex_id]], uint number [[instance_id]], constant float4 *lights [[buffer(0)]],
                                 constant float2 &size [[buffer(1)]]) {
            float2 at = float2(corner & 1, corner >> 1) * 2 - 1, place = lights[number].xy + at * lights[number].z;
            return { float4(place.x / size.x * 2 - 1, 1 - place.y / size.y * 2, 0, 1), at, lights[number].w };
        }
        fragment float4 lightPoint(Light in [[stage_in]]) {
            float far = dot(in.at, in.at), left = max(0.0, 1 - far);
            float3 c = 0.95 * exp(-far / 0.0072) * float3(1.0, 0.80, 0.56) + 0.16 * pow(1 + far / 0.03, -1.5) * left * float3(1.0, 0.42, 0.22);
            return float4(max(1.055 * pow(in.much * c, float3(0.41666)) - 0.055, 0.0), 0);
        }
        vertex float4 duskCorner(uint corner [[vertex_id]]) { return float4(corner == 1 ? 3 : -1, corner == 2 ? 3 : -1, 0, 1); }
        // high: from where on, and over how much of it, in pixels.
        fragment float4 duskPoint(float4 place [[position]], constant float2 &high [[buffer(0)]]) {
            return float4(0, 0, 0, smoothstep(0.0, high.y, place.y - 0.5 - high.x));
        }
        vertex float4 ringCorner(uint corner [[vertex_id]]) { return float4(corner == 1 ? 3 : -1, corner == 2 ? 3 : -1, 0, 1); }
        // air: the earth's middle and its radius in pixels, how much is taken.
        fragment float4 ringPoint(float4 place [[position]], constant float4 &air [[buffer(0)]]) {
            return float4(0, 0, 0, 1 - air.w * smoothstep(0.94, 1.0, length(place.xy - air.xy) / air.z));
        }
        vertex float4 ballCorner(uint corner [[vertex_id]]) { return float4(corner == 1 ? 3 : -1, corner == 2 ? 3 : -1, 0, 1); }
        // v: how it is turned (right, up, back); its picture's size and its radius in pixels, how small a copy of the earth's picture does.
        fragment float4 ballPoint(float4 place [[position]], constant float4 *v [[buffer(0)]], texture2d<float> day [[texture(0)]],
                                  texture2d<float> ground [[texture(1)]]) {
            constexpr sampler s(filter::linear, mip_filter::linear, s_address::repeat, t_address::clamp_to_edge);
            float2 at = (place.xy - v[3].x * 0.5) / v[3].y;
            at.y = -at.y;
            float far = length(at), high = sqrt(max(1 - min(far, 1.0) * min(far, 1.0), 0.0));
            float3 n = normalize(v[0].xyz * at.x + v[1].xyz * at.y + v[2].xyz * high);
            float2 uv = float2(atan2(n.x, n.z) / (2 * M_PI_F) + 0.5, 0.5 - asin(clamp(n.y, -1.0, 1.0)) / M_PI_F);
            float3 c = pow(day.sample(s, uv, level(v[3].z)).rgb, float3(2.2)) * 1.55;
            c = mix(float3(0.017, 0.053, 0.136), c, smoothstep(0.3, 0.7, ground.sample(s, uv, level(v[3].z)).r));
            // The sun from the left, its far side in the dusk, a breath of air at the rim.
            float light = saturate(dot(float3(at, high), normalize(float3(-0.40, 0.50, 0.77))));
            c = min(c, float3(1.0)) * (0.24 + 1.16 * pow(light, 0.85));
            c += pow(1 - high, 2.6) * saturate(light * 1.4 + 0.1) * float3(0.136, 0.289, 0.527);
            float cover = 1 - smoothstep(-0.7, 0.7, (far - 1) * v[3].y);
            return float4(pow(saturate(c), float3(1 / 2.2)) * cover, cover);
        }
        """, options: nil)
        return Programs(lights: try program("light", in: library, (.one, .one)), dusk: try program("dusk", in: library, (.zero, .sourceAlpha)),
                        ring: try program("ring", in: library, (.zero, .sourceAlpha)),
                        ball: try program("ball", in: library, (.one, .oneMinusSourceAlpha)))
    }

    private static func program(_ name: String, in library: any MTLLibrary,
                                _ mixed: (new: MTLBlendFactor, old: MTLBlendFactor)) throws -> any MTLRenderPipelineState {
        let asked = MTLRenderPipelineDescriptor()
        (asked.vertexFunction, asked.fragmentFunction) = (library.makeFunction(name: name + "Corner"), library.makeFunction(name: name + "Point"))
        guard let colour = asked.colorAttachments[0] else { throw SilkMachine.Missing() }
        colour.pixelFormat = SilkMachine.format
        colour.isBlendingEnabled = true
        (colour.sourceRGBBlendFactor, colour.destinationRGBBlendFactor) = mixed
        (colour.sourceAlphaBlendFactor, colour.destinationAlphaBlendFactor) = mixed
        return try library.device.makeRenderPipelineState(descriptor: asked)
    }
}
#endif
