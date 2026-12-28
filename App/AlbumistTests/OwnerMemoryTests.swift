#if ALBUMIST_OWNER
import CoreImage
import Foundation
import MapKit
import Testing
import UIKit
import Vision
import WebKit
import AlbumistCore
import AlbumistEngine
import AlbumistStore
import AlbumistTestSupport
@testable import Albumist

/// SCRATCH, for one Mac proof: who keeps memory or addresses in the big self-test (Build 133, 28.12.2026).
@MainActor @Suite("Owner memory", .serialized)
struct OwnerMemoryTests {
    nonisolated static func say(_ what: String, _ count: Int) {
        var info = task_vm_info_data_t(), size = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)
        let result = withUnsafeMutablePointer(to: &info) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: Int(size)) { task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &size) }
        }
        guard result == KERN_SUCCESS else { return print("OWNERMEMORY \(what) no answer") }
        print("OWNERMEMORY \(what) \(count): used \(info.phys_footprint / 1_048_576) MB, addresses \(info.virtual_size / 1_048_576) MB, regions \(info.region_count)")
    }

    nonisolated static func times(_ count: Int, _ what: String, every: Int = 10, _ work: @escaping @Sendable (Int) async throws -> Void) async throws {
        try await Task.detached(priority: .utility) {
            say(what, 0)
            let begun = ContinuousClock.now
            for index in 1...count {
                try await work(index)
                if index % every == 0 { say(what, index) }
            }
            print("OWNERMEMORY \(what) took \(begun.duration(to: .now))")
        }.value
    }

    nonisolated static func picture(_ index: Int) -> LoadedImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return LoadedImage(UIGraphicsImageRenderer(size: CGSize(width: 2_400, height: 1_800), format: format).image { context in
            for row in 0..<60 {
                UIColor(hue: Double((row * 7 + index) % 60) / 60, saturation: 0.6, brightness: 0.8, alpha: 1).setFill()
                context.fill(CGRect(x: 0, y: row * 30, width: 2_400, height: 30))
            }
            ("Foto \(index)" as NSString).draw(at: CGPoint(x: 200, y: 300), withAttributes: [.font: UIFont.systemFont(ofSize: 90)])
        })!
    }

    @Test func pictures() async throws {
        try await Self.times(30, "drawn only") { _ = Self.picture($0).cgImage.width }
        try await Self.times(30, "eyes, a detector each") { _ = OwnerPictureReader.eyes(Self.picture($0).cgImage, .up) }
        nonisolated(unsafe) let one = CIDetector(ofType: CIDetectorTypeFace, context: CIContext(options: [.cacheIntermediates: false]),
                                                 options: [CIDetectorAccuracy: CIDetectorAccuracyHigh])
        try await Self.times(30, "eyes, one detector") { index in
            autoreleasepool { _ = one?.features(in: CIImage(cgImage: Self.picture(index).cgImage), options: [CIDetectorEyeBlink: true]).count }
        }
        try await Self.times(20, "text") { _ = try await VisionAnalyzer.textRequest().perform(on: Self.picture($0).cgImage, orientation: .up).count }
        try await Self.times(20, "codes") { _ = try await DetectBarcodesRequest().perform(on: Self.picture($0).cgImage, orientation: .up).count }
        try await Self.times(20, "paper") { _ = try? await DetectDocumentSegmentationRequest().perform(on: Self.picture($0).cgImage, orientation: .up) }
        try await Self.times(20, "beauty") { _ = try? await CalculateImageAestheticsScoresRequest().perform(on: Self.picture($0).cgImage, orientation: .up) }
        try await Self.times(20, "whole reading") { _ = try await OwnerPictureReader.read(Self.picture($0)) }
    }

    @Test func edits() async throws {
        let model = try await OwnerCheckTests.analysedModel(), store = try #require(model.store), pipeline = try #require(model.pipeline)
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("owner-memory", isDirectory: true)
        let trips = try #require(try await pipeline.latestProposals()).proposals.filter { $0.kind == .trip }.compactMap(\.assetIDs.first)
        let copy = try await OwnerCopy(of: store, in: folder, setting: .init(settings: model.settings, trips: trips))
        defer { copy.remove() }
        try await Self.times(20, "edits") { seed in
            let (faults, edits) = await OwnerEdits.sequence(seed, on: copy)
            if seed % 5 == 0 { print("OWNERMEMORY edits of \(seed): \(edits), \(faults.count) faults") }
        }
    }

    @Test func pages() async throws {
        let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.windowLevel = .alert + 1
        window.rootViewController = UIViewController()
        window.isHidden = false
        defer { window.isHidden = true }
        let root = try #require(window.rootViewController?.view)
        Self.say("web page", 0)
        for index in 1...4 {
            let page = WKWebView(frame: root.bounds)
            root.addSubview(page)
            page.loadHTMLString("<canvas id=c width=1200 height=2600></canvas><script>const g=c.getContext('webgl2');g&&g.clear(16384)</script>", baseURL: nil)
            try await Task.sleep(for: .seconds(3))
            Self.say("web page there", index)
            page.removeFromSuperview()
            try await Task.sleep(for: .seconds(1))
            Self.say("web page gone", index)
        }
        Self.say("map", 0)
        for index in 1...4 {
            let map = MKMapView(frame: root.bounds)
            map.preferredConfiguration = MKImageryMapConfiguration(elevationStyle: .realistic)
            root.addSubview(map)
            try await Task.sleep(for: .seconds(4))
            Self.say("map there", index)
            map.removeFromSuperview()
            try await Task.sleep(for: .seconds(1))
            Self.say("map gone", index)
        }
    }
}
#endif
