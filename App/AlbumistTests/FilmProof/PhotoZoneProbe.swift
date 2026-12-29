import AVFoundation
import CoreLocation
import ImageIO
import Photos
import Testing
import UIKit
import UniformTypeIdentifiers
@testable import Albumist

/// A263 (29.12.2026), Mac proof only (`FilmProofGate`, mode film gives photo access): what `PHAsset.extendedMetadata`
/// of iOS 27.3 says about the time zone of a photo, for made-up files with and without a place or an offset, and what
/// reading the file name costs over `PHAssetResource` and over the new way. Prints only, changes nothing in the app.
@Suite("A263: a photo's own time zone (Mac proof only)", .enabled(if: FilmProofGate.isOn))
struct PhotoZoneProbe {
    struct Case: Sendable {
        let name: String
        var offset: String?
        var place: (latitude: Double, longitude: Double)?
        var png = false
        var exifTime = true
        /// Place and time given by the importing app instead of the file.
        var appPlace: (latitude: Double, longitude: Double)?
        var appTime = false
    }

    static let tokyo = (latitude: 35.68, longitude: 139.76)
    static let cases: [Case] = [
        Case(name: "nothing"),
        Case(name: "offset_plus9", offset: "+09:00"),
        Case(name: "offset_minus330", offset: "-03:30"),
        Case(name: "offset_zero", offset: "+00:00"),
        Case(name: "place_tokyo", place: tokyo),
        Case(name: "place_tokyo_offset_plus2", offset: "+02:00", place: tokyo),
        Case(name: "place_tokyo_offset_plus9", offset: "+09:00", place: tokyo),
        Case(name: "png_no_exif", png: true, exifTime: false),
        Case(name: "jpeg_no_time", exifTime: false),
        Case(name: "app_gives_place", appPlace: tokyo),
        Case(name: "app_gives_time", exifTime: false, appTime: true),
        Case(name: "app_gives_time_and_place", exifTime: false, appPlace: tokyo, appTime: true)
    ]

    @Test(.timeLimit(.minutes(15)))
    func zonesAndNames() async throws {
        let access = PHPhotoLibrary.authorizationStatus(for: .readWrite)
        print("A263_START access=\(access.rawValue) device_zone=\(TimeZone.current.identifier) offset=\(TimeZone.current.secondsFromGMT())")
        try #require(access == .authorized)
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("a263-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        guard #available(iOS 27.3, *) else {
            print("A263_OLD")
            return
        }
        for one in Self.cases {
            let file = folder.appendingPathComponent("\(one.name).\(one.png ? "png" : "jpg")")
            guard Self.write(one, to: file) else {
                print("A263_ZONE case=\(one.name) written=false")
                continue
            }
            try await Self.report(one.name, id: Self.put(file, kind: .photo, one: one))
        }
        let videos: [(String, String?)] = [("video_offset_plus9", "2024-05-01T14:00:00+0900"), ("video_no_offset", nil)]
        for (name, text) in videos {
            let file = folder.appendingPathComponent("\(name).mov")
            let made = await Self.writeVideo(to: file, creationDate: text)
            guard made else {
                print("A263_ZONE case=\(name) written=false")
                continue
            }
            try await Self.report(name, id: Self.put(file, kind: .video, one: Case(name: name)))
        }
        try await Self.names(folder: folder)
    }

    @available(iOS 27.3, *)
    static func report(_ name: String, id: String?) async throws {
        let id = try #require(id)
        for round in 1...2 {
            guard let asset = PHAsset.fetchAssets(withLocalIdentifiers: [id], options: nil).firstObject else {
                print("A263_ZONE case=\(name) found=false")
                return
            }
            let zone = asset.extendedMetadata.timeZone
            print("A263_ZONE case=\(name) round=\(round) zone=\(zone?.identifier ?? "nil") "
                  + "seconds=\(asset.creationDate.flatMap { zone?.secondsFromGMT(for: $0) }.map { "\($0)" } ?? "-") "
                  + "utc=\(asset.creationDate.map { $0.ISO8601Format() } ?? "-") place=\(asset.location != nil) "
                  + "file=\(asset.extendedMetadata.originalFilename ?? "-")")
            if round == 1 { try await Task.sleep(for: .seconds(2)) }
        }
    }

    /// The file name of 1,000 photos: today's way (one resource list per photo), the new way on demand and prefetched.
    /// Twice in opposite order, so that a cache the first round fills shows.
    @available(iOS 27.3, *)
    static func names(folder: URL) async throws {
        let file = folder.appendingPathComponent("many.jpg")
        #expect(write(Case(name: "many", offset: "+09:00"), to: file))
        let started = Date()
        for _ in 0..<10 {
            try await PHPhotoLibrary.shared().performChanges {
                for _ in 0..<100 {
                    PHAssetCreationRequest.forAsset().addResource(with: .photo, fileURL: file, options: nil)
                }
            }
        }
        print("A263_MANY seconds=\(seconds(started))")
        for round in ["resources", "demand", "prefetch", "prefetch", "demand", "resources"] {
            let options = PHFetchOptions()
            options.prefetchAssetExtendedMetadata = round == "prefetch"
            let began = Date()
            let assets = PHAsset.fetchAssets(with: options)
            var named = 0
            var zoned = 0
            assets.enumerateObjects { asset, _, _ in
                if round == "resources" {
                    if PHAssetResource.assetResources(for: asset).first?.originalFilename != nil { named += 1 }
                } else {
                    let more = asset.extendedMetadata
                    if more.originalFilename != nil { named += 1 }
                    if more.timeZone != nil { zoned += 1 }
                }
            }
            print("A263_NAMES way=\(round) photos=\(assets.count) named=\(named) zoned=\(zoned) seconds=\(seconds(began))")
        }
    }

    static func seconds(_ since: Date) -> String { String(format: "%.3f", Date().timeIntervalSince(since)) }

    static func put(_ file: URL, kind: PHAssetResourceType, one: Case) async throws -> String? {
        let made = LockedBox<String?>(nil)
        try await PHPhotoLibrary.shared().performChanges {
            let request = PHAssetCreationRequest.forAsset()
            request.addResource(with: kind, fileURL: file, options: nil)
            if let place = one.appPlace { request.location = CLLocation(latitude: place.latitude, longitude: place.longitude) }
            if one.appTime { request.creationDate = Date(timeIntervalSince1970: 1_714_539_600) }
            made.value = request.placeholderForCreatedAsset?.localIdentifier
        }
        return made.value
    }

    static func write(_ one: Case, to file: URL) -> Bool {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let picture = UIGraphicsImageRenderer(size: CGSize(width: 64, height: 48), format: format).image { context in
            UIColor(hue: CGFloat.random(in: 0...1), saturation: 0.6, brightness: 0.8, alpha: 1).setFill()
            context.fill(CGRect(x: 0, y: 0, width: 64, height: 48))
        }
        let type = one.png ? UTType.png : UTType.jpeg
        guard let image = picture.cgImage,
              let target = CGImageDestinationCreateWithURL(file as CFURL, type.identifier as CFString, 1, nil) else { return false }
        var facts: [CFString: Any] = [:]
        if one.exifTime {
            var exif: [CFString: Any] = [kCGImagePropertyExifDateTimeOriginal: "2024:05:01 14:00:00"]
            if let offset = one.offset { exif[kCGImagePropertyExifOffsetTimeOriginal] = offset }
            facts[kCGImagePropertyExifDictionary] = exif
        }
        if let place = one.place {
            facts[kCGImagePropertyGPSDictionary] = [
                kCGImagePropertyGPSLatitude: abs(place.latitude), kCGImagePropertyGPSLatitudeRef: place.latitude < 0 ? "S" : "N",
                kCGImagePropertyGPSLongitude: abs(place.longitude), kCGImagePropertyGPSLongitudeRef: place.longitude < 0 ? "W" : "E"
            ] as [CFString: Any]
        }
        CGImageDestinationAddImage(target, image, facts as CFDictionary)
        return CGImageDestinationFinalize(target)
    }

    static func writeVideo(to file: URL, creationDate: String?) async -> Bool {
        guard let writer = try? AVAssetWriter(outputURL: file, fileType: .mov) else { return false }
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: 64, AVVideoHeightKey: 48
        ])
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey as String: 64, kCVPixelBufferHeightKey as String: 48
        ])
        if let creationDate {
            let item = AVMutableMetadataItem()
            item.identifier = .quickTimeMetadataCreationDate
            item.dataType = kCMMetadataBaseDataType_UTF8 as String
            item.value = creationDate as NSString
            writer.metadata = [item]
        }
        writer.add(input)
        guard writer.startWriting() else { return false }
        writer.startSession(atSourceTime: .zero)
        for frame in 0..<10 {
            var buffer: CVPixelBuffer?
            CVPixelBufferCreate(nil, 64, 48, kCVPixelFormatType_32BGRA, nil, &buffer)
            guard let buffer else { return false }
            while !input.isReadyForMoreMediaData { try? await Task.sleep(for: .milliseconds(5)) }
            guard adaptor.append(buffer, withPresentationTime: CMTime(value: Int64(frame), timescale: 10)) else { return false }
        }
        input.markAsFinished()
        await writer.finishWriting()
        return writer.status == .completed
    }
}
