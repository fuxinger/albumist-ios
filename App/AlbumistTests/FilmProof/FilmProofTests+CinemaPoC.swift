import Metal
import XCTest
import AlbumistCore
import AlbumistMap
@testable import Albumist

private struct CinemaPoCCombinedDiagnostics: Codable, Sendable {
    let spatialPrep: CinemaSpatialBatchReport
    let render: CinemaRenderReport
}

extension FilmProofTests {
    /// End-to-End PoC-Lauf (AP 1 + AP 2 + AP 3) für den 24-Sekunden-Toskana-Vergleich
    /// gegen `testGesamtfilm` und `testGesamtfilmSatellit` aus Build 73.
    func testCinemaPoCToskana() async throws {
        try FilmProofGate.require()

        let baseDir = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        // Modell und Geodaten neben dieser Datei oder, vom Lauf gesetzt, außerhalb des Quellordners (TEST_RUNNER_CINEMA_POC_MODEL,
        // TEST_RUNNER_CINEMA_POC_DEM): was beim Erzeugen des Projekts im Ordner AlbumistTests liegt, nimmt XcodeGen ins Test-Ziel auf.
        let env = ProcessInfo.processInfo.environment
        let modelURL = env["CINEMA_POC_MODEL"].flatMap { $0.isEmpty ? nil : URL(fileURLWithPath: $0) }
            ?? baseDir.appendingPathComponent("Models/DepthAnythingV2SmallF16.mlpackage")
        let demURL = env["CINEMA_POC_DEM"].flatMap { $0.isEmpty ? nil : URL(fileURLWithPath: $0, isDirectory: true) }
            ?? baseDir.appendingPathComponent("Data/tuscany_poc.albdem")

        try XCTSkipUnless(FileManager.default.fileExists(atPath: modelURL.path), "Core-ML-Modell fehlt: \(modelURL.path)")
        try XCTSkipUnless(FileManager.default.fileExists(atPath: demURL.path), "Terrain-Bundle fehlt: \(demURL.path)")
        guard let device = MTLCreateSystemDefaultDevice() else {
            throw XCTSkip("Kein Metal-Device auf diesem Runner verfügbar.")
        }

        let outDir: URL = if let envOut = ProcessInfo.processInfo.environment["CINEMA_POC_OUT"], !envOut.isEmpty {
            URL(fileURLWithPath: envOut, isDirectory: true)
        } else {
            URL(fileURLWithPath: NSTemporaryDirectory())
                .appendingPathComponent("albumist-cinema-poc-\(UUID().uuidString)", isDirectory: true)
        }
        try FileManager.default.createDirectory(at: outDir, withIntermediateDirectories: true)
        let cacheDir = outDir.appendingPathComponent("ldi-cache", isDirectory: true)

        // 1. AP 2: Sequenzielle Spatial-Aufbereitung (entlädt Core-ML-Modell vor Rückkehr)
        let inputs: [CinemaSpatialInput] = [
            .init(stopIndex: 0, slot: .primary,   imageName: "montepulciano.jpg",         imageURL: baseDir.appendingPathComponent("montepulciano.jpg")),
            .init(stopIndex: 1, slot: .primary,   imageName: "san-quirico.jpg",           imageURL: baseDir.appendingPathComponent("san-quirico.jpg")),
            .init(stopIndex: 1, slot: .secondary, imageName: "san-quirico-zypressen.jpg",
                  imageURL: baseDir.appendingPathComponent("san-quirico-zypressen.jpg")),
            .init(stopIndex: 2, slot: .primary,   imageName: "montalcino.jpg",            imageURL: baseDir.appendingPathComponent("montalcino.jpg")),
        ]
        let spatializer = try PhotoSpatializer(device: device)
        let prepReport = try spatializer.prepareBatch(inputs: inputs, modelURL: modelURL, cacheDir: cacheDir)

        // 2. AP 1 + AP 3: Terrain laden & linearisierte Foto-Lichtprofile in die Timeline speisen
        let terrain = try CinemaTerrainPackage(bundleURL: demURL, device: device)
        var baseTimeline = CinemaTimeline.tuscanyPoC(elevation: terrain.elevationSampler)
        var coupledStops = baseTimeline.stops
        for asset in prepReport.assets where asset.slot == .primary && coupledStops.indices.contains(asset.stopIndex) {
            coupledStops[asset.stopIndex].light = asset.extractedLight
        }
        baseTimeline = CinemaTimeline(
            title: baseTimeline.title,
            when: baseTimeline.when,
            frame: baseTimeline.frame,
            stops: coupledStops,
            elevation: terrain.elevationSampler
        )

        // 3. AP 3: 6-Pass-HDR-Metal-Stage & deterministischer 60-fps-MP4-Export
        let stage = try CinemaMetalStage(
            device: device,
            terrain: terrain,
            assets: prepReport.assets,
            cacheDir: cacheDir,
            width: 1080,
            height: 1920
        )
        let recorder = CinemaProofRecorder(stage: stage)

        let mp4URL = outDir.appendingPathComponent("poc-cinema-toskana-24s.mp4")
        let stripURL = outDir.appendingPathComponent("poc-cinema-debug-strip.png")
        let diagURL = outDir.appendingPathComponent("poc-cinema-diagnostics.json")

        let renderReport = try await recorder.record(
            timeline: baseTimeline,
            fps: 60,
            outputMP4: mp4URL,
            keyframeStripPNG: stripURL
        )

        let combined = CinemaPoCCombinedDiagnostics(spatialPrep: prepReport, render: renderReport)
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        try enc.encode(combined).write(to: diagURL)

        add(XCTAttachment(contentsOfFile: mp4URL))
        add(XCTAttachment(contentsOfFile: stripURL))
        add(XCTAttachment(contentsOfFile: diagURL))

        XCTAssertTrue(FileManager.default.fileExists(atPath: mp4URL.path))
        let mp4Size = (try FileManager.default.attributesOfItem(atPath: mp4URL.path)[.size] as? Int) ?? 0
        XCTAssertGreaterThan(mp4Size, 500_000, "Exportiertes MP4 ist unerwartet klein (\(mp4Size) Bytes).")
        XCTAssertEqual(renderReport.totalFrames, 1440)
    }
}
