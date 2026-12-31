#if ALBUMIST_OWNER
import Metal
import UIKit
import AlbumistCore
import AlbumistMap

/// The earth under the photo as one picture shows it (A299): how it is turned, the thread on it, the countries that shine.
struct VoyageEarthScene: Sendable {
    /// In points of the picture.
    var globe: VoyageGlobe
    var web: VoyageWeb
    var countries: [String]
    var highContrast: Bool
    /// The picture's size in points, and the pixels of one.
    var size: CGSize
    var scale: Double
}

/// What it is drawn with: the pictures and the program of the app's own globe, untouched (`EarthImages`, `EarthRenderer.pipeline`), and on it the
/// silk and the knots. Made off the main thread; one after the other draws with it, never two at once.
struct VoyageEarthBrush: @unchecked Sendable {
    let textures: EarthTextures
    let machine: SilkMachine
    private let earth, knots: any MTLRenderPipelineState
    private let inks: any MTLBuffer

    /// `width`: of the earth's pictures; the globe's whole ones take about 170 MB, half as wide a quarter of it.
    init?(width: Int, countries: [String], on machine: SilkMachine) {
        let box = EarthDevice(device: machine.device)
        guard case .success(let textures) = EarthImages.load(box, width: width), case .success(let built) = EarthRenderer.pipeline(box),
              let knots = try? Self.knots(on: machine.device),
              let inks = machine.device.makeBuffer(length: MemoryLayout<EarthRenderer.Ink>.stride * EarthRenderer.countries, options: .storageModeShared)
        else { return nil }
        let table = inks.contents().bindMemory(to: EarthRenderer.Ink.self, capacity: EarthRenderer.countries)
        for number in 0..<EarthRenderer.countries { table[number] = EarthRenderer.Ink() }
        for code in countries { if let number = EarthCountries.numbers[code] { table[number].level.x = 1 } }
        (self.textures, self.machine, earth, self.knots, self.inks) = (textures, machine, built.state, knots, inks)
    }

    /// The fibres of the thread on the earth: they stay while it turns.
    func bundles(_ scene: VoyageEarthScene) -> [SilkBundle?] {
        scene.web.thread.map { SilkBundle(SilkYarn(along: scene.globe.way(of: $0), spin: .init(width: 2.8)), on: machine) }
    }

    func draw(_ scene: VoyageEarthScene, _ bundles: [SilkBundle?], with pen: any MTLRenderCommandEncoder) {
        let globe = scene.globe, centre = EarthView.Point(x: globe.centre.x, y: globe.centre.y)
        var values = EarthRenderer.Uniforms(EarthView(middle: globe.middle, radius: globe.radius, centre: centre), size: scene.size, scale: scene.scale,
                                            isDark: true, highContrast: scene.highContrast)
        pen.setRenderPipelineState(earth)
        pen.setFragmentBytes(&values, length: MemoryLayout<EarthRenderer.Uniforms>.stride, index: 0)
        pen.setFragmentBuffer(inks, offset: 0, index: 1)
        pen.setFragmentTextures(textures.all, range: 0..<textures.all.count)
        pen.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        // The knots under the thread: it is tied to them.
        let marks = globe.knots(of: scene.web).prefix(200).map {
            SIMD4(Float($0.x), Float($0.y), Float(6 * (0.55 + 0.45 * $0.front)), Float(VoyageGlobe.smooth($0.front, 0.05, 0.3)))
        }
        if !marks.isEmpty {
            var size = SIMD2(Float(scene.size.width), Float(scene.size.height))
            pen.setRenderPipelineState(knots)
            pen.setVertexBytes(marks, length: MemoryLayout<SIMD4<Float>>.stride * marks.count, index: 0)
            pen.setVertexBytes(&size, length: MemoryLayout<SIMD2<Float>>.stride, index: 1)
            pen.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4, instanceCount: marks.count)
        }
        let spot = scene.web.stops.first.map { globe.sight(on: $0) }
        let light = SilkLight(around: 0.95, lamp: 0.5, place: SIMD2(spot?.x ?? centre.x, spot?.y ?? centre.y), reach: 120)
        let strands = zip(scene.web.thread, bundles).compactMap { thread, bundle in
            bundle.map { SilkStrand(way: globe.way(of: thread), bundle: $0, light: light, shadows: [SilkShadow(beside: SIMD2(0, 2), spread: 1.5, dark: 0.5)]) }
        }
        machine.draw(strands, SilkScreen(width: scene.size.width, height: scene.size.height, scale: scene.scale), with: pen)
    }

    /// The whole picture in memory.
    func picture(_ scene: VoyageEarthScene) -> CGImage? {
        let bundles = bundles(scene)
        return EarthStill.picture(width: Int((scene.size.width * scene.scale).rounded()), height: Int((scene.size.height * scene.scale).rounded()),
                                  queue: machine.queue) { pen in
            draw(scene, bundles, with: pen)
            pen.endEncoding()
        }
    }

    /// A small red knot with its gleam.
    private static func knots(on device: any MTLDevice) throws -> any MTLRenderPipelineState {
        let library = try device.makeLibrary(source: """
        #include <metal_stdlib>
        using namespace metal;
        struct Knot { float4 place [[position]]; float2 at; float share; };
        vertex Knot knotCorner(uint corner [[vertex_id]], uint number [[instance_id]], constant float4 *knots [[buffer(0)]],
                               constant float2 &size [[buffer(1)]]) {
            float2 at = float2(corner & 1, corner >> 1) * 2 - 1, place = knots[number].xy + at * knots[number].z;
            return { float4(place.x / size.x * 2 - 1, 1 - place.y / size.y * 2, 0, 1), at, knots[number].w };
        }
        fragment float4 knotPoint(Knot in [[stage_in]]) {
            float far = length(in.at) * 6;
            float core = 1 - smoothstep(0.6, 1.7, far), body = 1 - smoothstep(1.4, 2.6, far), gleam = 0.26 * (1 - smoothstep(1.5, 6.0, far));
            float share = max(body * 0.9, gleam);
            float3 colour = mix(float3(0.80, 0.09, 0.17), float3(1.0, 0.80, 0.76), core);
            return float4(colour * share, share) * in.share;
        }
        """, options: nil)
        let asked = MTLRenderPipelineDescriptor()
        (asked.vertexFunction, asked.fragmentFunction) = (library.makeFunction(name: "knotCorner"), library.makeFunction(name: "knotPoint"))
        guard let colour = asked.colorAttachments[0] else { throw SilkMachine.Missing() }
        colour.pixelFormat = SilkMachine.format
        colour.isBlendingEnabled = true
        (colour.sourceRGBBlendFactor, colour.destinationRGBBlendFactor) = (.one, .oneMinusSourceAlpha)
        (colour.sourceAlphaBlendFactor, colour.destinationAlphaBlendFactor) = (.one, .oneMinusSourceAlpha)
        return try device.makeRenderPipelineState(descriptor: asked)
    }
}
#endif
