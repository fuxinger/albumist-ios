import CoreGraphics
import ImageIO
import UIKit
import UniformTypeIdentifiers
import XCTest
import AlbumistMap
@testable import Albumist

extension FilmProofTests {
    /// AP-2 Zwischenabnahme (Gate G2): Prüft Tiefenkarten, Polarität, Vordergrund-Segmentierung,
    /// Push-Pull-Inpainting und RAM-Freigabe auf den 4 Toskana-PoC-Originalbildern.
    func testCinemaPoCSpatialContactSheet() throws {
        try FilmProofGate.require()

        let baseDir = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        // Wie `testCinemaPoCToskana`: das Modell neben dieser Datei oder, vom Lauf gesetzt, unter TEST_RUNNER_CINEMA_POC_MODEL.
        let modelURL = ProcessInfo.processInfo.environment["CINEMA_POC_MODEL"].flatMap { $0.isEmpty ? nil : URL(fileURLWithPath: $0) }
            ?? baseDir.appendingPathComponent("Models/DepthAnythingV2SmallF16.mlpackage")
        try XCTSkipUnless(
            FileManager.default.fileExists(atPath: modelURL.path),
            "DepthAnythingV2SmallF16.mlpackage fehlt unter \(modelURL.path)"
        )

        let inputs: [CinemaSpatialInput] = [
            .init(stopIndex: 0, slot: .primary,   imageName: "montepulciano.jpg",         imageURL: baseDir.appendingPathComponent("montepulciano.jpg")),
            .init(stopIndex: 1, slot: .primary,   imageName: "san-quirico.jpg",           imageURL: baseDir.appendingPathComponent("san-quirico.jpg")),
            .init(stopIndex: 1, slot: .secondary, imageName: "san-quirico-zypressen.jpg",
                  imageURL: baseDir.appendingPathComponent("san-quirico-zypressen.jpg")),
            .init(stopIndex: 2, slot: .primary,   imageName: "montalcino.jpg",            imageURL: baseDir.appendingPathComponent("montalcino.jpg")),
        ]

        let outputDir: URL = if let envOut = ProcessInfo.processInfo.environment["CINEMA_POC_OUT"], !envOut.isEmpty {
            URL(fileURLWithPath: envOut, isDirectory: true)
        } else {
            URL(fileURLWithPath: NSTemporaryDirectory())
                .appendingPathComponent("albumist-cinema-ap2-\(UUID().uuidString)", isDirectory: true)
        }
        try FileManager.default.createDirectory(at: outputDir, withIntermediateDirectories: true)
        let cacheDir = outputDir.appendingPathComponent("ldi-cache", isDirectory: true)

        let spatializer = try PhotoSpatializer()
        let report = try spatializer.prepareBatch(inputs: inputs, modelURL: modelURL, cacheDir: cacheDir)

        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let jsonURL = outputDir.appendingPathComponent("poc-cinema-spatial-diagnostics.json")
        try encoder.encode(report).write(to: jsonURL)

        let sheetURL = outputDir.appendingPathComponent("poc-cinema-spatial-contact-sheet.png")
        try Self.renderSpatialContactSheet(inputs: inputs, assets: report.assets, cacheDir: cacheDir, to: sheetURL)

        add(XCTAttachment(contentsOfFile: sheetURL))
        add(XCTAttachment(contentsOfFile: jsonURL))

        XCTAssertEqual(report.assets.count, 4)
        for asset in report.assets {
            XCTAssertTrue((0.35...1.0).contains(asset.parallaxSafetyScore))
            XCTAssertLessThan(asset.disocclusionPercent, 65.0, "Übermäßige Vordergrund-Maske bei \(asset.imageName)")
            XCTAssertTrue(FileManager.default.fileExists(atPath: cacheDir.appendingPathComponent(asset.fgColorFile).path))
            XCTAssertTrue(FileManager.default.fileExists(atPath: cacheDir.appendingPathComponent(asset.bgColorFile).path))
            XCTAssertTrue(FileManager.default.fileExists(atPath: cacheDir.appendingPathComponent(asset.fgDepthFile).path))
            XCTAssertTrue(FileManager.default.fileExists(atPath: cacheDir.appendingPathComponent(asset.bgDepthFile).path))
        }
    }

    private static func renderSpatialContactSheet(
        inputs: [CinemaSpatialInput],
        assets: [CinemaSpatialAsset],
        cacheDir: URL,
        to url: URL
    ) throws {
        let tileW = 480, tileH = 320, pad = 12
        let cols = 4, rows = assets.count
        let sheetW = cols * tileW + (cols + 1) * pad
        let sheetH = rows * tileH + (rows + 1) * pad

        let cs = CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: nil, width: sheetW, height: sheetH, bitsPerComponent: 8, bytesPerRow: sheetW * 4,
            space: cs, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { throw PhotoSpatializerError.textureCreationFailed }

        ctx.setFillColor(CGColor(red: 0.08, green: 0.08, blue: 0.09, alpha: 1.0))
        ctx.fill(CGRect(x: 0, y: 0, width: sheetW, height: sheetH))

        for (row, (input, asset)) in zip(inputs, assets).enumerated() {
            let yTop = sheetH - pad - (row + 1) * tileH - row * pad
            let rects = (0..<4).map { col in
                CGRect(x: pad + col * (tileW + pad), y: yTop, width: tileW, height: tileH)
            }

            if let orig = UIImage(contentsOfFile: input.imageURL.path)?.cgImage {
                ctx.draw(orig, in: rects[0])
            }
            if let depthPNG = UIImage(contentsOfFile: cacheDir.appendingPathComponent(asset.fgDepthFile).path)?.cgImage,
               let heatmap = colorizeDepth(depthPNG) {
                ctx.draw(heatmap, in: rects[1])
            }
            drawCheckerboard(in: ctx, rect: rects[2])
            if let fg = UIImage(contentsOfFile: cacheDir.appendingPathComponent(asset.fgColorFile).path)?.cgImage {
                ctx.draw(fg, in: rects[2])
            }
            if let bg = UIImage(contentsOfFile: cacheDir.appendingPathComponent(asset.bgColorFile).path)?.cgImage {
                ctx.draw(bg, in: rects[3])
            }
        }

        guard let outImage = ctx.makeImage(),
              let dest = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil)
        else { throw PhotoSpatializerError.textureCreationFailed }
        CGImageDestinationAddImage(dest, outImage, nil)
        CGImageDestinationFinalize(dest)
    }

    private static func drawCheckerboard(in ctx: CGContext, rect: CGRect) {
        ctx.saveGState()
        ctx.clip(to: rect)
        let step: CGFloat = 16
        for y in stride(from: rect.minY, to: rect.maxY, by: step) {
            for x in stride(from: rect.minX, to: rect.maxX, by: step) {
                let even = (Int((x - rect.minX) / step) + Int((y - rect.minY) / step)) % 2 == 0
                ctx.setFillColor(even ? CGColor(gray: 0.16, alpha: 1) : CGColor(gray: 0.24, alpha: 1))
                ctx.fill(CGRect(x: x, y: y, width: step, height: step))
            }
        }
        ctx.restoreGState()
    }

    private static func colorizeDepth(_ gray: CGImage) -> CGImage? {
        let w = gray.width, h = gray.height
        var src = [UInt8](repeating: 0, count: w * h)
        guard let gCtx = CGContext(
            data: &src, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w,
            space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue
        ) else { return nil }
        gCtx.draw(gray, in: CGRect(x: 0, y: 0, width: w, height: h))

        var rgba = [UInt8](repeating: 255, count: w * h * 4)
        for i in 0..<(w * h) {
            let t = Double(src[i]) / 255.0
            let r = min(max(1.5 * t, 0), 1)
            let g = min(max(1.6 * t - 0.55, 0), 1)
            let b = min(max(0.65 * sin(t * .pi) + 0.15 * (1 - t), 0), 1)
            rgba[i * 4]     = UInt8((r * 255).rounded())
            rgba[i * 4 + 1] = UInt8((g * 255).rounded())
            rgba[i * 4 + 2] = UInt8((b * 255).rounded())
        }
        guard let provider = CGDataProvider(data: Data(rgba) as CFData) else { return nil }
        return CGImage(
            width: w, height: h, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: w * 4,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue),
            provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent
        )
    }
}
