import CoreImage
import CoreImage.CIFilterBuiltins
import CoreLocation
import Foundation
import ImageIO
import Photos
import UniformTypeIdentifiers
@testable import Albumist

/// Neutral photos the HDR tests make themselves (A194): a gradient with a fine grain, no picture of anything. Its
/// brightest part is several times as bright as white, as the sky in an iPhone's photo is.
enum HDRSamplePhotos {
    enum Kind: String, CaseIterable, Sendable {
        /// As the iPhone's camera writes a photo: an ordinary picture and beside it the map of its highlights (ISO).
        case gainMapHEIC = "gainmap-heic"
        /// The same with „Maximale Kompatibilität“ in the camera's settings.
        case gainMapJPEG = "gainmap-jpeg"
        /// The same, made by ImageIO itself out of the HDR picture.
        case gainMapImageIO = "gainmap-imageio"
        /// As iPhones wrote it before the ISO map: Apple's own map, its brightness in the camera's notes.
        case appleMapHEIC = "applemap-heic"
        /// A picture that is HDR by itself (ISO, PQ), as other cameras and Lightroom write it.
        case pqHEIC = "pq-heic"
        /// A free photo with an ISO map written by Google's libultrahdr (`sonne-hdr.jpg`, six whites at the sun).
        case ultraHDR = "ultra-hdr"
        /// An ordinary photo beside them.
        case standard = "sdr-heic"

        var type: UTType { self == .gainMapJPEG || self == .ultraHDR ? .jpeg : .heic }
    }

    /// How bright the brightest part is, in whites.
    static let peak: CGFloat = 6

    /// The file of a photo of this kind, `turn` (0..<1) makes photos that differ; nil when this machine cannot write it.
    static func file(_ kind: Kind, width: Int = 4032, height: Int = 3024, turn: Double = 0) -> Data? {
        // The simulator's app reads the Mac's files.
        if kind == .ultraHDR { return try? Data(contentsOf: URL(filePath: #filePath).deletingLastPathComponent().appending(path: "sonne-hdr.jpg")) }
        guard let linear = CGColorSpace(name: CGColorSpace.extendedLinearSRGB), let p3 = CGColorSpace(name: CGColorSpace.displayP3),
              let pq = CGColorSpace(name: CGColorSpace.itur_2100_PQ) else { return nil }
        let context = CIContext(options: [.workingFormat: CIFormat.RGBAh, .workingColorSpace: linear])
        // Without its brightness said, the map is written for a picture as bright as white: the first proof, run 51453267464.
        let bright = picture(width: width, height: height, turn: turn, in: linear).settingContentHeadroom(Float(peak))
        let ordinary = clamped(bright)
        switch kind {
        case .gainMapHEIC:
            return context.heifRepresentation(of: ordinary, format: .RGBA8, colorSpace: p3, options: [.hdrImage: bright])
        case .gainMapJPEG:
            return context.jpegRepresentation(of: ordinary, colorSpace: p3, options: [.hdrImage: bright])
        case .gainMapImageIO:
            return isoMap(context.createCGImage(bright, from: bright.extent, format: .RGB10, colorSpace: pq))
        case .appleMapHEIC:
            // A headroom of 8: "33" at least 1 and "48" at most 0.01 are 3 stops (Apple, "Applying Apple HDR effect to your photos").
            var notes = ordinary.properties
            notes[kCGImagePropertyMakerAppleDictionary as String] = ["33": 1.0, "48": 0.0]
            return context.heifRepresentation(of: ordinary.settingProperties(notes), format: .RGBA8, colorSpace: p3,
                                              options: [.hdrGainMapImage: highlights(of: bright)])
        case .pqHEIC:
            return try? context.heif10Representation(of: bright, colorSpace: pq, options: [:])
        case .standard, .ultraHDR:
            return context.heifRepresentation(of: ordinary, format: .RGBA8, colorSpace: p3, options: [:])
        }
    }

    /// ImageIO's own way to an ordinary picture with a map (WWDC24, "Use HDR for dynamic image experiences in your app").
    private static func isoMap(_ image: CGImage?) -> Data? {
        let data = NSMutableData()
        guard let image, let file = CGImageDestinationCreateWithData(data, UTType.heic.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(file, image, [kCGImageDestinationEncodeRequest: kCGImageDestinationEncodeToISOGainmap] as CFDictionary)
        return CGImageDestinationFinalize(file) ? data as Data : nil
    }

    /// Grey, white where the picture is brightest: the map Apple's own format keeps beside the photo, half as large.
    private static func highlights(of image: CIImage) -> CIImage {
        let grey = CIFilter.colorMatrix()
        grey.inputImage = image
        let share = CIVector(x: 1 / (peak - 1), y: 0, z: 0, w: 0)
        (grey.rVector, grey.gVector, grey.bVector) = (share, share, share)
        let less = -1 / (peak - 1)
        grey.biasVector = CIVector(x: less, y: less, z: less, w: 0)
        return clamped(grey.outputImage ?? image).transformed(by: CGAffineTransform(scaleX: 0.5, y: 0.5))
    }

    private static func picture(width: Int, height: Int, turn: Double, in space: CGColorSpace) -> CIImage {
        let area = CGRect(x: 0, y: 0, width: width, height: height)
        let gradient = CIFilter.linearGradient()
        let angle = turn * 2 * .pi
        let middle = CGPoint(x: area.midX, y: area.midY)
        let reach = CGFloat(min(width, height)) / 2
        gradient.point0 = CGPoint(x: middle.x - cos(angle) * reach, y: middle.y - sin(angle) * reach)
        gradient.point1 = CGPoint(x: middle.x + cos(angle) * reach, y: middle.y + sin(angle) * reach)
        gradient.color0 = CIColor(red: 0.03, green: 0.05, blue: 0.08, colorSpace: space) ?? .black
        gradient.color1 = CIColor(red: peak, green: peak * 0.9, blue: peak * 0.7, colorSpace: space) ?? .white
        let ground = (gradient.outputImage ?? CIImage(color: .gray)).cropped(to: area)
        // A fine grain, so that the file is as large as a photo's and scaling has something to do.
        let grain = CIFilter.colorMatrix()
        grain.inputImage = CIFilter.randomGenerator().outputImage
        grain.rVector = CIVector(x: 0.04, y: 0, z: 0, w: 0)
        grain.gVector = CIVector(x: 0.04, y: 0, z: 0, w: 0)
        grain.bVector = CIVector(x: 0.04, y: 0, z: 0, w: 0)
        grain.aVector = CIVector(x: 0, y: 0, z: 0, w: 0)
        grain.biasVector = CIVector(x: 0, y: 0, z: 0, w: 1)
        let sum = CIFilter.additionCompositing()
        sum.inputImage = grain.outputImage?.cropped(to: area)
        sum.backgroundImage = ground
        return (sum.outputImage ?? ground).cropped(to: area)
    }

    private static func clamped(_ image: CIImage) -> CIImage {
        let clamp = CIFilter.colorClamp()
        clamp.inputImage = image
        clamp.minComponents = CIVector(x: 0, y: 0, z: 0, w: 0)
        clamp.maxComponents = CIVector(x: 1, y: 1, z: 1, w: 1)
        return (clamp.outputImage ?? image).cropped(to: image.extent)
    }

    /// Into the simulator's Photos as an app imports a file; the photo's identifier.
    static func put(_ data: Data, kind: Kind, name: String) async throws -> String? {
        let made = LockedBox<String?>(nil)
        let type = kind.type.identifier
        try await PHPhotoLibrary.shared().performChanges {
            let request = PHAssetCreationRequest.forAsset()
            let options = PHAssetResourceCreationOptions()
            options.originalFilename = name
            options.uniformTypeIdentifier = type
            request.addResource(with: .photo, data: data, options: options)
            made.value = request.placeholderForCreatedAsset?.localIdentifier
        }
        return made.value
    }
}
