import CoreLocation
import ImageIO
import Photos
import Testing
import UIKit
import UniformTypeIdentifiers
@testable import Albumist

/// A263 (29.12.2026), Mac proof only (`FilmProofGate`, mode film gives photo access): whether `PHAsset.location` hands on the
/// height, the speed and the direction that stand in a photo's file, for made-up files. Prints only, changes nothing in the app.
@Suite("A263: height, speed and direction of a photo (Mac proof only)", .enabled(if: FilmProofGate.isOn))
struct PhotoHeightProbe {
    struct Case: Sendable {
        let name: String
        var height: Double?
        var below = false
        /// Kilometres per hour, as the iPhone writes it.
        var speed: Double?
        var heading: Double?
        var course: Double?
        var accuracy: Double?
    }

    static let cases: [Case] = [
        Case(name: "place_only"),
        Case(name: "height_10600", height: 10_600),
        Case(name: "height_minus12", height: 12, below: true),
        Case(name: "height_zero", height: 0),
        Case(name: "speed_850", speed: 850),
        Case(name: "heading_123", heading: 123.5),
        Case(name: "course_77", course: 77),
        Case(name: "all", height: 10_600, speed: 850, heading: 123.5, course: 77, accuracy: 9)
    ]

    @Test(.timeLimit(.minutes(5)))
    func whatThePlaceKnows() async throws {
        let access = PHPhotoLibrary.authorizationStatus(for: .readWrite)
        print("A263_HEIGHT_START access=\(access.rawValue)")
        try #require(access == .authorized)
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("a263h-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        for one in Self.cases {
            let file = folder.appendingPathComponent("\(one.name).jpg")
            guard Self.write(one, to: file) else {
                print("A263_HEIGHT case=\(one.name) written=false")
                continue
            }
            let id = try #require(try await PhotoZoneProbe.put(file, kind: .photo, one: PhotoZoneProbe.Case(name: one.name)))
            guard let place = PHAsset.fetchAssets(withLocalIdentifiers: [id], options: nil).firstObject?.location else {
                print("A263_HEIGHT case=\(one.name) place=nil")
                continue
            }
            print("A263_HEIGHT case=\(one.name) altitude=\(place.altitude) vertical=\(place.verticalAccuracy) speed=\(place.speed) "
                  + "course=\(place.course) horizontal=\(place.horizontalAccuracy)")
        }
    }

    static func write(_ one: Case, to file: URL, north: Double = 47, east: Double = 8, date: String = "2024:05:01 14:00:00") -> Bool {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let picture = UIGraphicsImageRenderer(size: CGSize(width: 64, height: 48), format: format).image { context in
            UIColor(hue: CGFloat.random(in: 0...1), saturation: 0.6, brightness: 0.8, alpha: 1).setFill()
            context.fill(CGRect(x: 0, y: 0, width: 64, height: 48))
        }
        guard let image = picture.cgImage,
              let target = CGImageDestinationCreateWithURL(file as CFURL, UTType.jpeg.identifier as CFString, 1, nil) else { return false }
        var place: [CFString: Any] = [
            kCGImagePropertyGPSLatitude: abs(north), kCGImagePropertyGPSLatitudeRef: north < 0 ? "S" : "N",
            kCGImagePropertyGPSLongitude: abs(east), kCGImagePropertyGPSLongitudeRef: east < 0 ? "W" : "E"
        ]
        if let height = one.height {
            place[kCGImagePropertyGPSAltitude] = height
            place[kCGImagePropertyGPSAltitudeRef] = one.below ? 1 : 0
        }
        if let speed = one.speed {
            place[kCGImagePropertyGPSSpeed] = speed
            place[kCGImagePropertyGPSSpeedRef] = "K"
        }
        if let heading = one.heading {
            place[kCGImagePropertyGPSImgDirection] = heading
            place[kCGImagePropertyGPSImgDirectionRef] = "T"
        }
        if let course = one.course {
            place[kCGImagePropertyGPSTrack] = course
            place[kCGImagePropertyGPSTrackRef] = "T"
        }
        if let accuracy = one.accuracy { place[kCGImagePropertyGPSHPositioningError] = accuracy }
        let facts: [CFString: Any] = [
            kCGImagePropertyExifDictionary: [kCGImagePropertyExifDateTimeOriginal: date] as [CFString: Any],
            kCGImagePropertyGPSDictionary: place
        ]
        CGImageDestinationAddImage(target, image, facts as CFDictionary)
        return CGImageDestinationFinalize(target)
    }
}
