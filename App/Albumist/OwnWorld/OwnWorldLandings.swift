#if ALBUMIST_OWNER
import CoreGraphics
import CoreML
import Foundation
import ImageIO
import QuartzCore
import AlbumistMap

/// Finds out for every photo of the landscape's trip how the film may end in it (A272, `LandingJudge`): once, right after the landscape was taken in,
/// on this iPhone alone. The network that says what is where in a photo comes with the landscape's file, not with the app.
struct OwnWorldLandings {
    /// The network in the landscape's file.
    static let network = "netz.mlpackage"

    let files: OwnWorldFiles
    /// Where the network lies once it is made ready for this iPhone; it goes with the landscape.
    let ready: URL
    /// Keeps what an exact ending needs of its photo (`OwnWorldReveal`), so that no network has to look at it again before a film.
    let reveals: OwnWorldReveals

    /// Whether the landscape brings what it takes.
    var isOffered: Bool { files.names.contains(Self.network + "/Manifest.json") }

    @concurrent
    func results(_ package: OwnWorldPackage) async -> LandingResults {
        var results = LandingResults()
        results.before = FilmMemory.megabytes()
        let start = CACurrentMediaTime()
        guard isOffered, let network = await opened() else { return Self.none(.noNetwork) }
        results.opened = Self.since(start)
        let second = CACurrentMediaTime()
        guard let frame = files.bytes(of: "angaben.json").flatMap({ try? JSONDecoder().decode(LandingFrame.self, from: $0) }),
              let ground = self.ground(frame) else { return Self.none(.noHeights) }
        guard Self.isRight(ground, frame, trip: package.trip) else { return Self.none(.wrongHeights) }
        results.heights = Self.since(second)
        let judge = LandingJudge(ground: ground, frame: frame)
        for photo in package.photos where !Task.isCancelled {
            let begun = CACurrentMediaTime()
            guard let data = files.bytes(of: photo.file), let source = CGImageSourceCreateWithData(data as CFData, nil),
                  let said = Self.photo(source) else { continue }
            var took: Int?, picture: LandingPicture?
            let verdict = judge.verdict(said, isNight: said.isNight) {
                let asked = CACurrentMediaTime()
                defer { took = Self.since(asked) }
                picture = autoreleasepool { Self.picture(source, network) }
                return picture
            }
            if verdict.ending == .exact, let picture, let kept = autoreleasepool(invoking: { Self.reveals(source, picture) }) {
                reveals.keep(kept, of: photo.file)
            }
            results.photos[photo.file] = .init(verdict, of: said, network: took, all: Self.since(begun))
            results.most = max(results.most ?? 0, FilmMemory.megabytes() ?? 0)
        }
        return results
    }

    private static func none(_ problem: LandingResults.Problem) -> LandingResults { LandingResults(problem: problem) }

    private static func since(_ start: Double) -> Int { Int((CACurrentMediaTime() - start) * 1_000) }

    // MARK: The network

    /// Made ready once for each landscape: that takes seconds, opening it afterwards does not.
    private func opened() async -> MLModel? {
        let manager = FileManager.default
        if !manager.fileExists(atPath: ready.path) {
            guard let made = try? await MLModel.compileModel(at: files.root.appendingPathComponent(Self.network)) else { return nil }
            try? manager.createDirectory(at: ready.deletingLastPathComponent(), withIntermediateDirectories: true)
            guard (try? manager.moveItem(at: made, to: ready)) != nil else { return nil }
        }
        let wish = MLModelConfiguration()
        // As for the depth of the film's photos (`FilmSwingMaker`): the graphics chip belongs to what is on the screen.
        #if targetEnvironment(simulator)
        wish.computeUnits = .cpuOnly
        #else
        wish.computeUnits = .cpuAndNeuralEngine
        #endif
        return try? MLModel(contentsOf: ready, configuration: wish)
    }

    /// What is where in the photo, and its sky's edge from the photo's own colours.
    private static func picture(_ source: CGImageSource, _ network: MLModel) -> LandingPicture? {
        guard let image = thumbnail(source, 1_600), let grid = LandingGrid(width: image.width, height: image.height) else { return nil }
        guard let square = Self.square(image, grid), let valid = try? MLMultiArray(shape: [1, 25, 25], dataType: .float32) else { return nil }
        for (index, value) in grid.valid.enumerated() { valid[index] = NSNumber(value: value) }
        let input = ["picture": MLFeatureValue(pixelBuffer: square), "valid": MLFeatureValue(multiArray: valid)]
        guard let given = try? MLDictionaryFeatureProvider(dictionary: input),
              let answer = try? network.prediction(from: given), let shares = answer.featureValue(for: "kinds")?.shapedArrayValue(of: Float.self),
              let kinds = grid.kinds(shares.scalars) else { return nil }
        let share = 1_024 / Double(max(image.width, image.height))
        let width = Int((Double(image.width) * share).rounded()), height = Int((Double(image.height) * share).rounded())
        guard let colours = rgba(image, width: width, height: height),
              let photo = LandingSky.Photo(width: width, height: height, colours: colours) else { return nil }
        return LandingPicture(width: width, height: height, sky: LandingSky.mask(photo, kinds: kinds.kinds, kindsWidth: kinds.width), kinds: kinds.kinds,
                              kindsWidth: kinds.width)
    }

    /// The photo as `OwnWorldReveal` takes it.
    private static func reveals(_ source: CGImageSource, _ picture: LandingPicture) -> OwnWorldRevealPhoto? {
        let width = OwnWorldReveal.width
        guard let image = thumbnail(source, 1_024) else { return nil }
        let height = Int((Double(width) * Double(image.height) / Double(image.width)).rounded())
        guard height > 7, let bytes = rgba(image, width: image.width, height: image.height) else { return nil }
        let whole = OwnWorldField(width: image.width, height: image.height, points: (0..<image.width * image.height).map { point in
            SIMD4(Float(bytes[4 * point]), Float(bytes[4 * point + 1]), Float(bytes[4 * point + 2]), 0) / 255
        })
        return OwnWorldRevealPhoto(colours: whole.sized(width, height), picture: picture)
    }

    /// The photo in the network's square (`LandingGrid`).
    private static func square(_ image: CGImage, _ grid: LandingGrid) -> CVPixelBuffer? {
        var made: CVPixelBuffer?
        let side = LandingGrid.side, form = [kCVPixelBufferIOSurfacePropertiesKey: [:] as CFDictionary] as CFDictionary
        guard CVPixelBufferCreate(nil, side, side, kCVPixelFormatType_32BGRA, form, &made) == kCVReturnSuccess, let made,
              CVPixelBufferLockBaseAddress(made, []) == kCVReturnSuccess else { return nil }
        defer { CVPixelBufferUnlockBaseAddress(made, []) }
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data: CVPixelBufferGetBaseAddress(made), width: side, height: side, bitsPerComponent: 8,
                                      bytesPerRow: CVPixelBufferGetBytesPerRow(made), space: space,
                                      bitmapInfo: CGImageAlphaInfo.noneSkipFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue) else { return nil }
        let rest = LandingGrid.rest / 255
        context.setFillColor(red: rest.x, green: rest.y, blue: rest.z, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: side, height: side))
        context.interpolationQuality = .high
        context.draw(image, in: CGRect(x: 0, y: side - grid.height, width: grid.width, height: grid.height))
        return made
    }

    // MARK: Pictures

    private static func photo(_ source: CGImageSource) -> LandingPhoto? {
        guard let all = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [String: Any], let across = (all["PixelWidth"] as? NSNumber)?.intValue,
              let down = (all["PixelHeight"] as? NSNumber)?.intValue else { return nil }
        let lies = (5...8).contains((all["Orientation"] as? NSNumber)?.intValue ?? 1)
        return LandingPhoto(properties: all, width: lies ? down : across, height: lies ? across : down)
    }

    /// Upright.
    private static func thumbnail(_ source: CGImageSource, _ long: Int) -> CGImage? {
        let options: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
                                        kCGImageSourceThumbnailMaxPixelSize: long, kCGImageSourceShouldCacheImmediately: true]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
    }

    private static func rgba(_ image: CGImage, width: Int, height: Int, as space: CGColorSpace? = CGColorSpace(name: CGColorSpace.sRGB)) -> [UInt8]? {
        guard let space, let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4, space: space,
                                                 bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue), let bytes = context.data else { return nil }
        context.interpolationQuality = .high
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        return Array(UnsafeRawBufferPointer(start: bytes, count: width * height * 4))
    }

    // MARK: Heights

    private func ground(_ frame: LandingFrame) -> LandingGround? {
        guard let code = frame.code else { return nil }
        let rings = frame.needed.compactMap { ring -> LandingGround.Layer? in
            // Red and green are one number: in any other colour space than its own the picture would be another landscape.
            guard let source = files.bytes(of: LandingFrame.file(ring)).flatMap({ CGImageSourceCreateWithData($0 as CFData, nil) }),
                  let image = CGImageSourceCreateImageAtIndex(source, 0, nil), image.width == image.height,
                  let rgba = Self.rgba(image, width: image.width, height: image.height, as: image.colorSpace) else { return nil }
            let lie = frame.rings[ring]
            return rgba.withUnsafeBufferPointer { code.layer(rgba: $0, count: image.width, step: lie[2], middle: SIMD2(lie[0], lie[1])) }
        }
        return LandingGround(rings: rings)
    }

    /// The trip says how high its own places lie: heights that were read wrongly do not fit them.
    private static func isRight(_ ground: LandingGround, _ frame: LandingFrame, trip: OwnWorldTrip?) -> Bool {
        guard let places = trip?.places else { return false }
        let off = places.compactMap { place -> Double? in
            let at = frame.metres(latitude: place.at[0], longitude: place.at[1])
            return ground.holds(at) ? abs(ground.near.height(at) - place.height) : nil
        }.sorted()
        return !off.isEmpty && off[off.count / 2] < 25
    }
}
#endif
