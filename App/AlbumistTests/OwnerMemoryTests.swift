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

/// Only for one Mac proof, never merged: who keeps memory or addresses in the big self-test (Build 133, 28.12.2026).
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

    /// Ends by itself after `most` seconds: a run cut off at the job's limit had printed nothing of what it measured.
    nonisolated static func times(_ count: Int, _ what: String, every: Int, most: Double = 40,
                                  _ work: @escaping @Sendable (Int) async throws -> Void) async throws {
        try await Task.detached(priority: .userInitiated) {
            say(what, 0)
            let begun = ContinuousClock.now
            var done = 0
            for index in 1...count where begun.duration(to: .now) < .seconds(most) {
                try await work(index)
                done = index
                if index % every == 0 { say(what, index) }
            }
            if done % every != 0 { say(what, done) }
            print("OWNERMEMORY \(what) took \(begun.duration(to: .now)) for \(done) of \(count)")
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

    /// Everything in one app, one after the other, as the self-test does it; the shortest first.
    @Test func everything() async throws {
        Self.say("start", 0)
        Self.noAddresses()
        Self.say("after the control", 0)
        try await maps()
        try await pictures()
        try await edits()
        try await pages()
        Self.say("end", 0)
    }

    func pictures() async throws {
        let one = Self.picture(0)
        try await Self.times(40, "drawn only", every: 20) { _ = Self.picture($0).cgImage.width }
        try await Self.times(60, "text", every: 10, most: 75) { index in
            let lines = try await VisionAnalyzer.textRequest().perform(on: Self.picture(index).cgImage, orientation: .up)
            if index == 1 { print("OWNERMEMORY text read: \(lines.count) lines, \(lines.first?.topCandidates(1).first?.string.count ?? 0) letters") }
        }
        try await Self.times(200, "eyes, a detector each", every: 10, most: 75) { _ in _ = OwnerPictureReader.eyes(one.cgImage, .up) }
        nonisolated(unsafe) let detector = CIDetector(ofType: CIDetectorTypeFace, context: CIContext(options: [.cacheIntermediates: false]),
                                                      options: [CIDetectorAccuracy: CIDetectorAccuracyHigh])
        try await Self.times(200, "eyes, one detector", every: 10, most: 30) { _ in
            _ = detector?.features(in: CIImage(cgImage: one.cgImage), options: [CIDetectorEyeBlink: true]).count
        }
        try await Self.times(40, "codes", every: 20) { _ = try? await DetectBarcodesRequest().perform(on: Self.picture($0).cgImage, orientation: .up).count }
        try await Self.times(40, "paper", every: 20) { _ = try? await DetectDocumentSegmentationRequest().perform(on: Self.picture($0).cgImage, orientation: .up) }
        try await Self.times(40, "beauty", every: 20) { _ = try? await CalculateImageAestheticsScoresRequest().perform(on: Self.picture($0).cgImage, orientation: .up) }
        try await Self.times(60, "whole reading", every: 10, most: 60) { _ = try? await OwnerPictureReader.read(Self.picture($0)) }
    }

    /// The check of the measuring: with no large piece of addresses left, is one of 10 MB refused? The free ones are taken without writing to them, from
    /// the largest piece down to 10 MB; smaller ones stay free, so the rest of the app goes on.
    static func noAddresses() {
        var taken: [(vm_address_t, vm_size_t)] = [], piece = vm_size_t(1) << 46, sum: UInt64 = 0
        while piece >= 10_000_000, taken.count < 4_000 {
            var address = vm_address_t(0)
            if vm_allocate(mach_task_self_, &address, piece, VM_FLAGS_ANYWHERE) == KERN_SUCCESS {
                taken.append((address, piece))
                sum += UInt64(piece)
            } else { piece /= 2 }
        }
        let refused = malloc(10_270_000), small = malloc(1_000)
        let says = "10 MB \(refused == nil ? "refused" : "given"), 1 KB \(small == nil ? "refused" : "given")"
        free(refused)
        free(small)
        taken.forEach { vm_deallocate(mach_task_self_, $0.0, $0.1) }
        let again = malloc(10_270_000)
        print("OWNERMEMORY control: \(sum >> 20) MB of free addresses in \(taken.count) pieces; all taken: \(says); given back: \(again == nil ? "refused" : "given")")
        free(again)
    }

    func edits() async throws {
        let model = try await OwnerCheckTests.analysedModel(), store = try #require(model.store), pipeline = try #require(model.pipeline)
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("owner-memory", isDirectory: true)
        let trips = try #require(try await pipeline.latestProposals()).proposals.filter { $0.kind == .trip }.compactMap(\.assetIDs.first)
        let copy = try await OwnerCopy(of: store, in: folder, setting: .init(settings: model.settings, trips: trips))
        defer { copy.remove() }
        try await Self.times(20, "edits", every: 5, most: 60) { seed in
            let (faults, edits) = await OwnerEdits.sequence(seed, on: copy)
            if seed % 10 == 0 { print("OWNERMEMORY edits of \(seed): \(edits), \(faults.count) faults") }
        }
    }

    private func window() throws -> UIWindow {
        let window = UIWindow(windowScene: try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first))
        window.windowLevel = .alert + 1
        window.rootViewController = UIViewController()
        window.isHidden = false
        return window
    }

    func pages() async throws {
        let window = try window(), root = try #require(window.rootViewController?.view)
        defer { window.isHidden = true }
        Self.say("web page", 0)
        for index in 1...3 {
            let page = WKWebView(frame: root.bounds)
            root.addSubview(page)
            page.loadHTMLString("<canvas id=c width=1200 height=2600></canvas><script>const g=c.getContext('webgl2');g&&g.clear(16384)</script>", baseURL: nil)
            try await Task.sleep(for: .seconds(3))
            Self.say("web page there", index)
            page.removeFromSuperview()
            try await Task.sleep(for: .seconds(1))
            Self.say("web page gone", index)
        }
    }

    func maps() async throws {
        let window = try window(), root = try #require(window.rootViewController?.view)
        defer { window.isHidden = true }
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
