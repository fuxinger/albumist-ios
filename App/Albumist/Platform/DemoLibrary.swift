#if targetEnvironment(simulator)
import AlbumistCore
import AVFoundation
import CoreLocation
import ImageIO
import Photos
import SwiftUI
import UIKit
import UniformTypeIdentifiers

/// Simulator only (browser testing on Appetize, App Store screenshots): fills the empty
/// simulator library with a realistic example library. Travel photos are crops of the
/// simulator's own sample photos with dates and GPS of real trips; screenshots and
/// paper documents are rendered text; one short video at home (`clip`). Never part of a
/// device build.
@MainActor
@Observable
final class DemoLibrary {
    static let shared = DemoLibrary()

    private(set) var isSeeding = false
    private(set) var created = 0
    private(set) var total = 0
    private(set) var isDone = UserDefaults.standard.bool(forKey: "demo.seeded")

    // The plan of the library lives in `DemoLibraryPlan` (built on Linux too, rebuild stage S4).
    typealias Spot = DemoLibraryPlan.Spot
    typealias Trip = DemoLibraryPlan.Trip
    typealias Spec = DemoLibraryPlan.Spec
    static let home = DemoLibraryPlan.home
    static let grandma = DemoLibraryPlan.grandma
    static let trips = DemoLibraryPlan.trips
    static let screenshots = DemoLibraryPlan.screenshots
    static let documents = DemoLibraryPlan.documents

    var expectedCount: Int {
        Self.trips.reduce(0) { $0 + $1.photos } + 45 + 12 + Self.screenshots.count + Self.documents.count + 1 // the video
    }


    /// Creates the example library and starts the analysis.
    func seed(then model: AppModel) async {
        guard !isSeeding else { return }
        isSeeding = true
        defer { isSeeding = false }
        created = 0
        // The plan (names, dates, places), then the drawing goes on with its generator.
        let (specs, first) = DemoLibraryPlan.plan()
        var rng = first
        // The photos, then one video (`clip`).
        total = specs.count + 1

        let sources = SourceImages(images: await Self.sampleImages())
        for start in stride(from: 0, to: specs.count, by: 15) {
            // Cropping, drawing and JPEG encoding take seconds per batch. Off the main actor,
            // so the app stays responsive while the demo library is written: on the main actor
            // the UI tests' accessibility queries timed out at the largest text size ("Failed
            // to get matching snapshots: Timed out while evaluating UI query", run 43856872524).
            // The random generator is handed through each batch in order, so the library stays
            // the same every time.
            let part = Array(specs[start..<min(start + 15, specs.count)])
            // Off the main actor (drawing a batch takes seconds). No priority of its own: the
            // task is awaited right here, which raises it to the priority of this task anyway.
            let made = await Task.detached { [rng] in
                Self.items(part, sources: sources, rng: rng)
            }.value
            rng = made.rng
            let items = made.items
            do {
                try await Self.save(items)
                created += items.count
            } catch {
                model.message = .failure(error.localizedDescription)
                return
            }
            await Task.yield()
        }
        // One short video at home on a day of its own (design wave 3, DS-16): the grids show its
        // length, the photo view plays it, and the UI tests and screenshots have a video too.
        // Written off the main actor. A simulator that cannot encode it leaves the library
        // without it, as before.
        if let clip = await Task.detached(operation: { await Self.clip(from: sources) }).value {
            do {
                try await Self.save(video: clip, date: DemoLibraryPlan.date(2021, 3, 14, hour: 16, minute: 20), at: Self.home)
                created += 1
            } catch {
                try? FileManager.default.removeItem(at: clip)
            }
        }
        // Every photo is written: a launch after a kill during the check below finds the library
        // seeded and never writes it twice (second check of Z20).
        UserDefaults.standard.set(true, forKey: "demo.seeded")
        // In the UI test's watch file (`UITestLifecycle.demoSteps`): when every photo was written.
        MainThreadWatch.shared.noteLoadStep("demo-written")
        #if DEBUG
        // The analysed library of the UI tests (rebuild stage S4): what was written against the
        // table of the fixed results, before any of them is used. A drift ends the app (red).
        // Before `isDone`, so the seed shows as running until the analysis starts (BEFUNDE Z20:
        // after it the UI tests found the seed done and the analysis of the 6 photos before it
        // at rest, and went on while the check ran and the demo library was not analysed yet).
        // Once per run, in the launches that ask for it (A100 1a, `UITestSupport.checksDemoLibrary`).
        if UITestSupport.checksDemoLibrary { await AnalysedLibraryCheck.run(Self.analysisTable()) }
        #endif
        isDone = true
        model.startAnalysis(cause: .tap)
        #if DEBUG
        // The other launches with the analysed library count the photos only (K5 of its second review),
        // once the analysis runs and without waiting for the count: it only reports, and its time under
        // load is not measured, so nothing stands between the seed and the analysis (BEFUNDE Z44;
        // second review of 1a-1c, round 2, N1).
        if UITestSupport.analysedLibrary, !UITestSupport.checksDemoLibrary { Task { await AnalysedLibraryCheck.count(Self.analysisTable()) } }
        #endif
    }

    #if DEBUG
    /// The fixed analysis results' table of the UI tests, from the plan `seed` writes
    /// (`DemoLibraryPlan.analysisTable`, `DemoAnalysis`).
    static func analysisTable() -> DemoAnalysis.Table {
        DemoLibraryPlan.analysisTable()
    }
    #endif

    /// Nonisolated on purpose: PhotoKit runs the change block on its own queue, and a
    /// main-actor closure there traps at runtime (Swift 6 isolation check).
    nonisolated static func save(_ items: [Item]) async throws {
        try await PHPhotoLibrary.shared().performChanges {
            for item in items {
                let request = PHAssetCreationRequest.forAsset()
                let options = PHAssetResourceCreationOptions()
                options.originalFilename = item.name
                options.uniformTypeIdentifier = item.type.identifier
                request.addResource(with: .photo, data: item.data, options: options)
                request.creationDate = item.date
                request.location = item.location
            }
        }
    }

    /// The video into the library as the camera saves one: its file moves into Photos.
    /// Nonisolated for the same reason as `save(_:)`.
    nonisolated static func save(video url: URL, date: Date, at spot: Spot) async throws {
        let latitude = spot.lat, longitude = spot.lon
        try await PHPhotoLibrary.shared().performChanges {
            let request = PHAssetCreationRequest.forAsset()
            let options = PHAssetResourceCreationOptions()
            options.originalFilename = "IMG_2000.MOV"
            options.uniformTypeIdentifier = UTType.quickTimeMovie.identifier
            options.shouldMoveFile = true
            request.addResource(with: .video, fileURL: url, options: options)
            request.creationDate = date
            request.location = CLLocation(latitude: latitude, longitude: longitude)
        }
    }

    /// Nonisolated for the same reason: the result handler may arrive on a background queue.
    nonisolated static func requestImage(_ identifier: String, side: CGFloat) async -> UIImage? {
        guard let asset = PHAsset.fetchAssets(withLocalIdentifiers: [identifier], options: nil).firstObject else { return nil }
        let options = PHImageRequestOptions()
        options.deliveryMode = .highQualityFormat
        options.isNetworkAccessAllowed = false
        return await withCheckedContinuation { continuation in
            PHImageManager.default().requestImage(for: asset, targetSize: CGSize(width: side, height: side),
                                                  contentMode: .aspectFit, options: options) { image, _ in
                continuation.resume(returning: image)
            }
        }
    }

    struct Item: @unchecked Sendable {
        var data: Data
        var type: UTType
        var name: String
        var date: Date
        var location: CLLocation?
    }
}

/// Card in the overview and in settings (simulator only).
struct DemoLibraryCard: View {
    @Environment(AppModel.self) private var model
    @State private var demo = DemoLibrary.shared

    var body: some View {
        Card {
            Label("Demo", systemImage: "wand.and.stars").font(.headline)
            if demo.isDone {
                Text("Beispiel-Mediathek ist angelegt.").font(.subheadline).foregroundStyle(.noteText)
            } else if demo.isSeeding {
                ProgressView(value: Double(demo.created), total: Double(max(demo.total, 1)))
                Text("Beispielfotos werden angelegt: \(demo.created) von \(demo.total)")
                    .font(.subheadline).foregroundStyle(.noteText).monospacedDigit()
            } else {
                Text("Legt etwa \(demo.expectedCount) Beispielfotos mit Reisen, Screenshots und Dokumenten an. Nur im Simulator.")
                    .font(.subheadline).foregroundStyle(.noteText)
                Button {
                    Task { await demo.seed(then: model) }
                } label: {
                    Text("Beispiel-Mediathek anlegen").onAccentLabel()
                }
                .buttonStyle(.borderedProminent)
                .disabled(!model.access.canRead)
            }
        }
    }
}
#endif
