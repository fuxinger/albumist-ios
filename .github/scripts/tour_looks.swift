// What Apple's Vision says about the photos of the review's walk (A219, only on this branch), asked on the Mac itself with the app's own
// requests (VisionAnalyzer.swift): the simulator has no answer for how good a photo is. tour_looks <folder with the photos> <looks.json>
import CoreGraphics
import Foundation
import ImageIO
import Vision

@main struct TourLooks {
    static func small(_ path: String) -> CGImage? {
        guard let source = CGImageSourceCreateWithURL(URL(fileURLWithPath: path) as CFURL, nil) else { return nil }
        return CGImageSourceCreateThumbnailAtIndex(source, 0, [kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true, kCGImageSourceThumbnailMaxPixelSize: 512] as CFDictionary)
    }

    static func main() async throws {
        let folder = CommandLine.arguments[1], out = CommandLine.arguments[2]
        let names = try FileManager.default.contentsOfDirectory(atPath: folder).filter { $0.hasSuffix(".jpg") }.sorted()
        var looks: [String: Any] = [:], failed = 0, usable = 0
        for name in names {
            guard let image = small("\(folder)/\(name)") else { failed += 1; continue }
            do {
                let seen = try await ClassifyImageRequest().perform(on: image, orientation: .up)
                let beauty = try await CalculateImageAestheticsScoresRequest().perform(on: image, orientation: .up)
                let labels: [[String: Any]] = seen.compactMap {
                    let precise = $0.hasMinimumRecall(0.01, forPrecision: 0.9)
                    guard $0.confidence >= 0.1 || precise else { return nil }
                    return ["id": $0.identifier, "confidence": Double($0.confidence), "precise": precise]
                }
                looks[name] = ["labels": labels, "score": Double(beauty.overallScore), "utility": beauty.isUtility]
                if beauty.overallScore >= -0.5, !beauty.isUtility { usable += 1 }
            } catch { failed += 1; print("TOUR_LOOKS failed", name, error) }
        }
        try JSONSerialization.data(withJSONObject: looks, options: [.sortedKeys]).write(to: URL(fileURLWithPath: out))
        print("TOUR_LOOKS photos=\(names.count) looks=\(looks.count) failed=\(failed) usable=\(usable)",
              ProcessInfo.processInfo.operatingSystemVersionString)
        exit(looks.isEmpty ? 1 : 0)
    }
}
