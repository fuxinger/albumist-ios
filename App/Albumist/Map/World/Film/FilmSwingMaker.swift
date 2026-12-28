import Accelerate
import CoreGraphics
import CoreML
import CoreVideo
import Foundation
import UIKit
import AlbumistMap

/// Finds out how near each thing in a photo is, with Apple's Core ML version of Depth Anything V2 Small (Apache 2.0, in the app,
/// `Resources/Models`), and takes the photo apart by it (`FilmSwingLayers`). All of it on this iPhone, one photo after the other
/// beside the film's other work on photos (`FilmImagePipeline`), which must not wait for it.
actor FilmSwingMaker {
    static let shared = FilmSwingMaker()
    static let modelName = "DepthAnythingV2SmallF16P6"
    #if DEBUG
    /// Off in the app's tests: built without optimization, one photo would keep a processor busy for minutes. The Mac proof's
    /// recording, built with it, turns it on.
    @MainActor static var isOn = false
    #else
    @MainActor static let isOn = true
    #endif

    private var model: MLModel?
    /// The model is not there or does not load: it is not tried again for every photo.
    private var isMissing = false

    /// The model takes some of the memory, so it stays only while a film needs it.
    /// The model may have found no memory for a moment: the next film tries again (finding Z624).
    func rest() { (model, isMissing) = (nil, false) }

    /// `window`, `focus`: the part of the photo on its card and what it is about, in shares of the whole photo. `wanted`: a landing that
    /// takes its time.
    func make(_ photo: UIImage, window: PhotoPair.Rect, focus: (x: Double, y: Double), for wanted: FilmShowcaseWanted?) -> FilmSwingAnswer {
        let clock = ContinuousClock(), start = clock.now
        let made = work(photo, window: window, focus: focus, for: wanted)
        return FilmSwingAnswer(pictures: made.pictures, seconds: (clock.now - start) / .seconds(1), note: made.note)
    }

    private func work(_ photo: UIImage, window: PhotoPair.Rect, focus: (x: Double, y: Double),
                      for wanted: FilmShowcaseWanted?) -> (pictures: FilmSwingPictures?, note: String) {
        guard !Task.isCancelled, let pipeline = FilmSwingPipeline.shared, let image = photo.cgImage else { return (nil, "cannot be drawn") }
        let clock = ContinuousClock(), start = clock.now
        guard let (small, raw) = depth(of: photo) else { return (nil, "no depth") }
        let seen = clock.now
        let near = FilmDepthWindows.stretched(raw), cutout = wanted == nil ? nil : FilmCutoutPictures.cutout(photo)
        let subject = cutout?.share(width: small.width, height: small.height)
        guard !Task.isCancelled, let layers = FilmSwingLayers(photo: small, depth: near, subject: subject), !Task.isCancelled else {
            return (nil, "no layers")
        }
        let apart = clock.now, people = FilmDepthExtractor.analyzeScene(image).faces.count, quality = layers.quality
        let note = String(format: "depth=%.1f layers=%.1f faces=%.1f hidden=%.3f edges=%.3f busy=%.4f people=%ld", (seen - start) / .seconds(1),
                          (apart - seen) / .seconds(1), (clock.now - apart) / .seconds(1), quality.hidden, quality.edges, quality.busy, people)
        guard let swing = FilmSwing(layers, depth: raw, people: people),
              let textures = FilmSwingTextures(layers, photo: photo, on: pipeline.device) else { return (nil, note) }
        var made = FilmSwingPictures(swing: swing, textures: textures, window: window, focus: focus)
        if let wanted, let cutout, let subject {
            // Where the name could stand behind it: the subject in the photo's upper half.
            let upper = stride(from: 0, to: near.count / 2, by: 5).filter { subject[$0] > 200 }.map { near[$0] }.sorted()
            made.near = upper.isEmpty ? 0.5 : Double(upper[upper.count / 2])
            made.stage = FilmDepthStage(cutout: cutout, focus: focus, on: wanted.screen, words: wanted.words,
                                        swing: .init(zoom: swing.zoom, aside: swing.goes(made.near)))
            made.shadow = FilmCutoutPictures.shadow(of: cutout)
        }
        return (made, note)
    }

    /// The photo as large as it is taken apart, and how near each of its points is; nil without the model or an answer from it.
    func depth(of photo: UIImage) -> (small: FilmPixels, near: [Float])? {
        guard let image = photo.cgImage, let small = FilmCutoutPictures.pixels(photo, longest: CGFloat(FilmSwingLayers.longSide)),
              let model = loaded() else { return nil }
        let width = small.width, height = small.height, parts = FilmDepthWindows(width: width, height: height)
        var seen: [[Float]] = []
        for window in parts.windows {
            let values = autoreleasepool { Self.look(at: window, of: image, width: width, height: height, with: model) }
            guard let values, !Task.isCancelled else { return nil }
            seen.append(values)
        }
        return parts.joined(seen).map { (small, $0) }
    }

    private func loaded() -> MLModel? {
        if let model { return model }
        guard !isMissing else { return nil }
        let wish = MLModelConfiguration()
        #if targetEnvironment(simulator)
        wish.computeUnits = .cpuOnly
        #else
        wish.computeUnits = .cpuAndNeuralEngine
        #endif
        model = Bundle.main.url(forResource: Self.modelName, withExtension: "mlmodelc").flatMap { try? MLModel(contentsOf: $0, configuration: wish) }
        isMissing = model == nil
        return model
    }

    /// What the model says about one part of the photo.
    private static func look(at window: FilmDepthWindows.Window, of image: CGImage, width: Int, height: Int, with model: MLModel) -> [Float]? {
        guard let picture = picture(of: window, of: image, width: width, height: height),
              let input = try? MLDictionaryFeatureProvider(dictionary: ["image": MLFeatureValue(pixelBuffer: picture)]),
              let found = try? model.prediction(from: input).featureValue(for: "depth")?.imageBufferValue else { return nil }
        return values(of: found)
    }

    /// The part `window` of the photo, which is `width` x `height` of the window's points, as large as the model looks at it.
    private static func picture(of window: FilmDepthWindows.Window, of image: CGImage, width: Int, height: Int) -> CVPixelBuffer? {
        let wide = FilmDepthWindows.modelWidth, high = FilmDepthWindows.modelHeight
        var made: CVPixelBuffer?
        let form = [kCVPixelBufferIOSurfacePropertiesKey: [:] as CFDictionary] as CFDictionary
        guard CVPixelBufferCreate(nil, wide, high, kCVPixelFormatType_32BGRA, form, &made) == kCVReturnSuccess, let made,
              CVPixelBufferLockBaseAddress(made, []) == kCVReturnSuccess else { return nil }
        defer { CVPixelBufferUnlockBaseAddress(made, []) }
        guard let context = CGContext(data: CVPixelBufferGetBaseAddress(made), width: wide, height: high, bitsPerComponent: 8,
                                      bytesPerRow: CVPixelBufferGetBytesPerRow(made), space: FilmCutoutPictures.colors,
                                      bitmapInfo: CGImageAlphaInfo.noneSkipFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue) else { return nil }
        let across = CGFloat(wide) / CGFloat(window.width), down = CGFloat(high) / CGFloat(window.height)
        context.interpolationQuality = .high
        // Its lower left corner is where a context begins.
        context.draw(image, in: CGRect(x: -CGFloat(window.x) * across, y: CGFloat(high) - CGFloat(height - window.y) * down,
                                       width: CGFloat(width) * across, height: CGFloat(height) * down))
        return made
    }

    /// The model's answer, half as precise numbers, as whole ones.
    private static func values(of answer: CVPixelBuffer) -> [Float]? {
        let width = CVPixelBufferGetWidth(answer), height = CVPixelBufferGetHeight(answer)
        guard CVPixelBufferGetPixelFormatType(answer) == kCVPixelFormatType_OneComponent16Half,
              CVPixelBufferLockBaseAddress(answer, .readOnly) == kCVReturnSuccess else { return nil }
        defer { CVPixelBufferUnlockBaseAddress(answer, .readOnly) }
        guard let base = CVPixelBufferGetBaseAddress(answer) else { return nil }
        var out = [Float](repeating: 0, count: width * height)
        let done = out.withUnsafeMutableBytes { room -> Bool in
            var half = vImage_Buffer(data: base, height: vImagePixelCount(height), width: vImagePixelCount(width),
                                     rowBytes: CVPixelBufferGetBytesPerRow(answer))
            var full = vImage_Buffer(data: room.baseAddress, height: vImagePixelCount(height), width: vImagePixelCount(width), rowBytes: width * 4)
            return vImageConvert_Planar16FtoPlanarF(&half, &full, 0) == kvImageNoError
        }
        return done ? out : nil
    }
}
