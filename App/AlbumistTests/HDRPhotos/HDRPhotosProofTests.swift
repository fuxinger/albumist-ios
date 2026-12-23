import AlbumistCore
import CoreImage
import Foundation
import ImageIO
import Photos
import Testing
import UIKit
@testable import Albumist

/// A194: does Photos hand the app HDR pictures at the sizes it draws, in the Mac proof only (`FilmProofGate`; mode film
/// of mac-proof.yml gives the app photo access)?
///
/// Each kind of photo (`HDRSamplePhotos.Kind`) goes into the simulator's Photos and is asked for as the app asks
/// (`ThumbnailRequest`: opportunistic, fast, only what is on the device), today's way and with the HDR options, at the
/// size of the photo view, of a card and of a grid's tile. The log says of each answer whether it is HDR, how bright its
/// brightest pixel really is (in whites), its bytes and the time, and whether our own decoding and redrawing keep it.
@Suite("A194: HDR pictures from Photos (Mac proof only)", .enabled(if: FilmProofGate.isOn), .serialized)
struct HDRPhotosProofTests {
    enum Way: String, CaseIterable {
        case today, prefer
        /// `targetHDRHeadroom`: 0 is „unknown“, what the app asks with; the others a light of so many whites.
        case head0, head2, head4, head8
        /// UIKit from the photo's file, at the size and whole.
        case reader, readerWhole
        /// ImageIO from the file, at the size: as it is, and with the light it may show said.
        case imageIO, imageIOHead4
        /// ImageIO from the file, the picture itself in place of a thumbnail, made smaller by a whole factor.
        case imageIOPicture
        /// Core Image from the file (`expandToHDR`), written into ten bits.
        case coreImage

        var headroom: Double? { [.head0: 0, .head2: 2, .head4: 4, .head8: 8][self] }
    }

    struct Size {
        let name: String
        let pixels: CGSize
        let mode: PHImageContentMode
    }

    /// The photo view on the iPhone 18 Pro (twice the screen), a card across its page, a tile of the grid with three a row.
    static let sizes = [
        Size(name: "view", pixels: CGSize(width: 2412, height: 4800), mode: .aspectFit),
        Size(name: "card", pixels: CGSize(width: 1110, height: 832), mode: .aspectFill),
    ]

    @Test(.timeLimit(.minutes(12)))
    func photosHandsOutHDR() async throws {
        let access = PHPhotoLibrary.authorizationStatus(for: .readWrite)
        print("HDR_START access=\(access.rawValue) system=\(ProcessInfo.processInfo.operatingSystemVersionString)")
        Self.printHeaders()
        await Self.printScreen()
        try #require(access == .authorized, "Mode film of mac-proof.yml gives the app photo access before the tests")
        var bestPeak: [Way: Double] = [:]
        for kind in [HDRSamplePhotos.Kind.ultraHDR, .appleMapHEIC, .pqHEIC] {
            let started = ContinuousClock.now
            guard let data = HDRSamplePhotos.file(kind) else {
                print("HDR_FILE kind=\(kind.rawValue) written=false")
                continue
            }
            print("HDR_FILE kind=\(kind.rawValue) bytes=\(data.count) \(Self.gainMaps(in: data)) "
                  + "headroom=\(CIImage(data: data, options: [.expandToHDR: true])?.contentHeadroom ?? -1) ms=\(Self.ms(since: started))")
            guard let id = try await HDRSamplePhotos.put(data, kind: kind, name: "HDR_\(kind.rawValue).\(kind.type == .jpeg ? "JPG" : "HEIC")"),
                  let asset = PHAsset.fetchAssets(withLocalIdentifiers: [id], options: nil).firstObject else {
                print("HDR_ASSET kind=\(kind.rawValue) found=false")
                continue
            }
            print("HDR_ASSET kind=\(kind.rawValue) says_hdr=\(asset.mediaSubtypes.contains(.photoHDR)) size=\(asset.pixelWidth)x\(asset.pixelHeight)")
            await Self.askTheApp(id, kind: kind)
            for size in Self.sizes {
                for way in Way.allCases {
                    let answer = await Self.ask(ThumbnailRequest.Asset(asset), size: size, way: way)
                    let peak = answer.image.flatMap(Self.peak) ?? -1
                    print("HDR_GET kind=\(kind.rawValue) size=\(size.name) way=\(way.rawValue) ms=\(answer.milliseconds) "
                          + "before=[\(answer.before.joined(separator: ";"))] \(answer.image.map(Self.describe) ?? "none") peak=\(Self.two(peak))")
                    if kind != .standard, kind != .pqHEIC { bestPeak[way] = max(bestPeak[way] ?? 0, peak) }
                    if let image = answer.image, way == .head8 || way == .coreImage {
                        Self.printPrepared(image, "kind=\(kind.rawValue) size=\(size.name) way=\(way.rawValue)")
                    }
                }
            }
        }
        print("HDR_RESULT " + Way.allCases.map { "\($0.rawValue)=\(Self.two(bestPeak[$0] ?? -1))" }.joined(separator: " "))
        #expect(bestPeak.values.contains { $0 > 1.2 }, "No way brings a gain map's light out here")
    }
}

extension HDRPhotosProofTests {
    /// The app's own way (`BrightCopies`), from the photo in Photos to the picture that lies over the ordinary one.
    @MainActor static func askTheApp(_ identifier: String, kind: HDRSamplePhotos.Kind) async {
        let id = AssetID(identifier)
        for size in sizes {
            guard let ordinary = await ThumbnailCache.shared.largeImage(for: id, pixels: size.pixels) else {
                print("HDR_APP kind=\(kind.rawValue) size=\(size.name) no ordinary picture")
                continue
            }
            let started = ContinuousClock.now
            let wish = BrightCopies.Wish(id: id, pixels: size.pixels, fits: size.mode == .aspectFit)
            let picture = await BrightCopies.shared.picture(wish, over: PixelSize(of: ordinary), kind: .cover, rest: .zero, readsFile: true)
            print("HDR_APP kind=\(kind.rawValue) size=\(size.name) ms=\(ms(since: started)) over=\(Int(ordinary.size.width * ordinary.scale)) "
                  + "\(picture.map(describe) ?? "none") peak=\(two(picture.flatMap(peak) ?? -1))")
            // The file's way alone, three times over: what a card would cost. The most memory in between, looked at every 5 ms.
            guard let asset = await ThumbnailCache.shared.asset(for: id) else { continue }
            for round in 1...3 {
                let began = ContinuousClock.now
                let before = FilmMemory.megabytes() ?? 0
                let watch = Task.detached {
                    var most = 0
                    while !Task.isCancelled {
                        most = max(most, FilmMemory.megabytes() ?? 0)
                        try? await Task.sleep(for: .milliseconds(5))
                    }
                    return most
                }
                let found = await PhotoFileLight.look(at: asset, wish)
                let took = ms(since: began)
                watch.cancel()
                let spent = await watch.value - before
                var said = "\(found)".prefix(8).description
                if case .picture(let bright) = found { said = "\(describe(bright)) peak=\(two(peak(bright) ?? -1))" }
                print("HDR_FILEWAY kind=\(kind.rawValue) size=\(size.name) round=\(round) ms=\(took) spent_mb=\(spent) \(said)")
            }
        }
    }

    struct Answer: Sendable {
        var image: UIImage?
        /// The previews Photos handed out first.
        var before: [String] = []
        var milliseconds = 0
    }

    static func ask(_ asset: ThumbnailRequest.Asset, size: Size, way: Way) async -> Answer {
        switch way {
        case .reader, .readerWhole: await readFile(asset, size: size, whole: way == .readerWhole)
        case .imageIO, .imageIOHead4, .imageIOPicture, .coreImage: await decodeFile(asset, size: size, way: way)
        default: await requestImage(asset, size: size, way: way)
        }
    }

    private static func requestImage(_ asset: ThumbnailRequest.Asset, size: Size, way: Way) async -> Answer {
        let options = PHImageRequestOptions()
        options.deliveryMode = .opportunistic
        options.resizeMode = .fast
        options.isNetworkAccessAllowed = false
        // By name only here, so that the proof also builds when the pinned Xcode does not know one of them yet; the
        // header lines in the log say whether it does (`printHeaders`).
        if way != .today { set("preferHDR", NSNumber(value: true), on: options) }
        if let headroom = way.headroom { set("targetHDRHeadroom", NSNumber(value: headroom), on: options) }
        let started = ContinuousClock.now
        let before = LockedBox<[String]>([])
        let done = LockedBox(false)
        let image: UIImage? = await withCheckedContinuation { continuation in
            PHImageManager.default().requestImage(for: asset.value, targetSize: size.pixels, contentMode: size.mode, options: options) { image, info in
                if (info?[PHImageResultIsDegradedKey] as? Bool) == true {
                    let preview = image.map { "\(Int($0.size.width * $0.scale)) wide,hdr=\($0.isHighDynamicRange)" } ?? "none"
                    before.update { $0.append(preview) }
                    return
                }
                var first = false
                done.update { first = !$0; $0 = true }
                if first { continuation.resume(returning: image) }
            }
        }
        return Answer(image: image, before: before.value, milliseconds: ms(since: started))
    }

    /// The way for an iOS whose Photos hands out no HDR picture: the photo's file, read by UIKit.
    private static func readFile(_ asset: ThumbnailRequest.Asset, size: Size, whole: Bool) async -> Answer {
        let options = PHImageRequestOptions()
        options.isNetworkAccessAllowed = false
        options.deliveryMode = .highQualityFormat
        let started = ContinuousClock.now
        let data: Data? = await withCheckedContinuation { continuation in
            PHImageManager.default().requestImageDataAndOrientation(for: asset.value, options: options) { data, _, _, _ in
                continuation.resume(returning: data)
            }
        }
        guard let data else { return Answer(milliseconds: ms(since: started)) }
        var configuration = UIImageReader.Configuration()
        configuration.prefersHighDynamicRange = true
        configuration.preparesImagesForDisplay = true
        if !whole {
            let width = CGFloat(asset.value.pixelWidth), height = CGFloat(asset.value.pixelHeight)
            let x = size.pixels.width / width, y = size.pixels.height / height
            let factor = min(1, size.mode == .aspectFit ? min(x, y) : max(x, y))
            configuration.preferredThumbnailSize = CGSize(width: width * factor, height: height * factor)
        }
        let image = await UIImageReader(configuration: configuration).image(data: data)
        return Answer(image: image, before: ["file=\(data.count)"], milliseconds: ms(since: started))
    }

    /// The photo's file, decoded by ImageIO or Core Image, which can be told what light to bring out.
    private static func decodeFile(_ asset: ThumbnailRequest.Asset, size: Size, way: Way) async -> Answer {
        let options = PHImageRequestOptions()
        options.isNetworkAccessAllowed = false
        options.deliveryMode = .highQualityFormat
        let started = ContinuousClock.now
        let data: Data? = await withCheckedContinuation { continuation in
            PHImageManager.default().requestImageDataAndOrientation(for: asset.value, options: options) { data, _, _, _ in
                continuation.resume(returning: data)
            }
        }
        let width = CGFloat(asset.value.pixelWidth), height = CGFloat(asset.value.pixelHeight)
        let x = size.pixels.width / width, y = size.pixels.height / height
        let factor = min(1, size.mode == .aspectFit ? min(x, y) : max(x, y))
        guard let data, let made = way == .coreImage ? expanded(data, factor) : thumbnail(data, Int(max(width, height) * factor), way) else {
            return Answer(milliseconds: ms(since: started))
        }
        return Answer(image: UIImage(cgImage: made), before: ["file=\(data.count)"], milliseconds: ms(since: started))
    }

    private static func thumbnail(_ data: Data, _ side: Int, _ way: Way) -> CGImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        var options: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
                                        kCGImageSourceShouldCacheImmediately: true, kCGImageSourceThumbnailMaxPixelSize: side,
                                        kCGImageSourceDecodeRequest: kCGImageSourceDecodeToHDR]
        if way == .imageIOHead4 { options[kCGImageSourceDecodeRequestOptions] = ["kCGTargetHeadroom": 4.0] }
        guard way == .imageIOPicture else { return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) }
        let facts = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]
        let long = max(facts?[kCGImagePropertyPixelWidth] as? Int ?? 0, facts?[kCGImagePropertyPixelHeight] as? Int ?? 0)
        let smaller = [8, 4, 2].first { long / $0 >= side } ?? 1
        return CGImageSourceCreateImageAtIndex(source, 0, [kCGImageSourceShouldCacheImmediately: true, kCGImageSourceSubsampleFactor: smaller,
                                                           kCGImageSourceDecodeRequest: kCGImageSourceDecodeToHDR] as CFDictionary)
    }

    private static func expanded(_ data: Data, _ factor: CGFloat) -> CGImage? {
        guard let pq = CGColorSpace(name: CGColorSpace.itur_2100_PQ),
              let bright = CIImage(data: data, options: [.expandToHDR: true, .applyOrientationProperty: true]) else { return nil }
        let small = bright.transformed(by: CGAffineTransform(scaleX: factor, y: factor))
        return CIContext(options: [.workingFormat: CIFormat.RGBAh]).createCGImage(small, from: small.extent, format: .RGB10, colorSpace: pq)
    }

    private static func set(_ key: String, _ value: NSNumber, on options: PHImageRequestOptions) {
        if options.responds(to: NSSelectorFromString(key)) {
            options.setValue(value, forKey: key)
        } else {
            print("HDR_OPTION \(key) unknown")
        }
    }

    /// Whether what the app does with a picture keeps it HDR: decoding, redrawing smaller as today, as Apple says, and
    /// UIKit's own thumbnail.
    static func printPrepared(_ image: UIImage, _ which: String) {
        let half = CGSize(width: image.size.width * image.scale / 2, height: image.size.height * image.scale / 2)
        let standard = UIGraphicsImageRendererFormat.default()
        standard.scale = 1
        let own = image.imageRendererFormat
        own.scale = 1
        func drawn(_ format: UIGraphicsImageRendererFormat) -> UIImage {
            UIGraphicsImageRenderer(size: half, format: format).image { _ in image.draw(in: CGRect(origin: .zero, size: half)) }
        }
        let ways: [(String, () -> UIImage?)] = [
            ("decoded", { image.preparingForDisplay() }),
            ("tenbit", { image.cgImage.flatMap(tenBit).map { UIImage(cgImage: $0) } }),
            ("redrawn_today", { drawn(standard) }),
            ("redrawn_own", { drawn(own) }),
            ("thumbnail", { image.preparingThumbnail(of: half) }),
        ]
        for (name, make) in ways {
            let started = ContinuousClock.now
            let made = make()
            let took = ms(since: started)
            print("HDR_KEEP \(which) \(name) ms=\(took) \(made.map(describe) ?? "none") peak=\(two(made.flatMap(peak) ?? -1))")
        }
    }

    /// Half the bytes: ten bits a channel in PQ instead of sixteen.
    static func tenBit(_ image: CGImage) -> CGImage? {
        guard let pq = CGColorSpace(name: CGColorSpace.itur_2100_PQ) else { return nil }
        let picture = CIImage(cgImage: image)
        return CIContext(options: [.workingFormat: CIFormat.RGBAh]).createCGImage(picture, from: picture.extent, format: .RGB10, colorSpace: pq)
    }

    static func describe(_ image: UIImage) -> String {
        guard let cg = image.cgImage else { return "\(Int(image.size.width))x\(Int(image.size.height)) hdr=\(image.isHighDynamicRange) no_cgimage" }
        let space = (cg.colorSpace?.name as String?) ?? "-"
        return "\(cg.width)x\(cg.height) hdr=\(image.isHighDynamicRange) bits=\(cg.bitsPerComponent)/\(cg.bitsPerPixel) "
            + "space=\(space.replacingOccurrences(of: "kCGColorSpace", with: "")) headroom=\(cg.contentHeadroom) kb=\(bytes(image) / 1024)"
    }

    static func bytes(_ image: UIImage) -> Int {
        image.cgImage.map { $0.bytesPerRow * $0.height } ?? Int(image.size.width * image.scale * image.size.height * image.scale * 4)
    }

    /// The brightest channel of any pixel, in whites (1 is ordinary white).
    static func peak(_ image: UIImage) -> Double? {
        guard let cg = image.cgImage, let linear = CGColorSpace(name: CGColorSpace.extendedLinearSRGB) else { return nil }
        let picture = CIImage(cgImage: cg)
        let context = CIContext(options: [.workingFormat: CIFormat.RGBAh, .workingColorSpace: linear, .cacheIntermediates: false])
        let brightest = picture.applyingFilter("CIAreaMaximum", parameters: [kCIInputExtentKey: CIVector(cgRect: picture.extent)])
        var pixel = [Float](repeating: 0, count: 4)
        context.render(brightest, toBitmap: &pixel, rowBytes: 16, bounds: CGRect(x: 0, y: 0, width: 1, height: 1), format: .RGBAf, colorSpace: linear)
        return Double(max(pixel[0], pixel[1], pixel[2]))
    }

    static func gainMaps(in data: Data) -> String {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return "unreadable" }
        let iso = CGImageSourceCopyAuxiliaryDataInfoAtIndex(source, 0, kCGImageAuxiliaryDataTypeISOGainMap) != nil
        let apple = CGImageSourceCopyAuxiliaryDataInfoAtIndex(source, 0, kCGImageAuxiliaryDataTypeHDRGainMap) != nil
        let notes = (CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [String: Any])?[kCGImagePropertyMakerAppleDictionary as String]
        return "iso_map=\(iso) apple_map=\(apple) notes=\(notes != nil)"
    }

    /// What the pinned Xcode's headers offer (a simulator's app reads the Mac's files): the names the app may use.
    static func printHeaders() {
        let sdk = "/Applications/Xcode_27.2.app/Contents/Developer/Platforms/iPhoneSimulator.platform/Developer/SDKs/iPhoneSimulator.sdk"
            + "/System/Library/Frameworks"
        for header in ["ImageIO.framework/Headers/CGImageSource.h", "ImageIO.framework/Headers/CGImageProperties.h",
                       "ImageIO.framework/Headers/CGImageDestination.h", "UIKit.framework/Headers/UIImageReader.h",
                       "CoreImage.framework/Headers/CIImage.h"] {
            guard let text = try? String(contentsOfFile: "\(sdk)/\(header)", encoding: .utf8) else {
                print("HDR_SDK \(header) unreadable")
                continue
            }
            let lines = text.split(separator: "\n").filter { $0.contains("HDR") || $0.contains("eadroom") }
            print("HDR_SDK \(header) lines=\(lines.count)")
            for line in lines.prefix(24) { print("HDR_SDK   \(line.trimmingCharacters(in: .whitespaces).prefix(220))") }
        }
    }

    @MainActor static func printScreen() {
        let screen = UIApplication.shared.connectedScenes.compactMap { ($0 as? UIWindowScene)?.screen }.first
        print("HDR_SCREEN potential=\(screen?.potentialEDRHeadroom ?? -1) current=\(screen?.currentEDRHeadroom ?? -1)")
    }

    static func ms(since start: ContinuousClock.Instant) -> Int {
        Int(((ContinuousClock.now - start) / .milliseconds(1)).rounded())
    }

    static func two(_ value: Double) -> String { String(format: "%.2f", value) }
}
