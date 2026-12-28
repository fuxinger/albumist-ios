import AlbumistCore
import Foundation
import Vision

extension VisionAnalyzer {
    /// Below this many pixels on its longer side a preview says nothing about small print: the photo stays hidden.
    static let smallestReadablePreview = 300

    func previewShowsNoText(_ asset: AssetSnapshot) async throws -> Bool {
        guard let image = try await ImageLoader.image(for: asset.id, quality: .storedPreview, allowNetwork: false) else {
            throw AnalysisError.unreadable
        }
        return try await Self.showsNoText(image)
    }

    /// Whether nothing is written on the preview and no code is on it.
    static func showsNoText(_ image: LoadedImage) async throws -> Bool {
        guard max(image.cgImage.width, image.cgImage.height) >= smallestReadablePreview else {
            ImageLoadStats.note("stored preview too small")
            throw AnalysisError.unreadable
        }
        guard try await textRequest().perform(on: image.cgImage, orientation: image.orientation).isEmpty else { return false }
        let codes = try? await DetectBarcodesRequest().perform(on: image.cgImage, orientation: image.orientation)
        // Stopped meanwhile: no answer, the photo is looked at again. A check that failed is one: something may stand there.
        try Task.checkCancellation()
        return codes?.isEmpty == true
    }

    /// The text and the codes on a picture.
    static func text(on image: LoadedImage, source: AnalysisImageSource) async throws -> TextAnalysis {
        let lines = try await textRequest().perform(on: image.cgImage, orientation: image.orientation)
            .compactMap { $0.topCandidates(1).first?.string }
        let codes = try? await DetectBarcodesRequest().perform(on: image.cgImage, orientation: image.orientation)
        try Task.checkCancellation() // Stopped meanwhile: no answer, and no failed look for codes (Z595).
        return TextAnalysis(text: lines.joined(separator: "\n"), codes: codes.map { $0.map(\.payloadString) }, source: source)
    }

    /// How the app reads text, on an original and on a preview.
    static func textRequest() -> RecognizeTextRequest {
        var request = RecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = true
        request.recognitionLanguages = [Locale.Language(identifier: "de-DE"), Locale.Language(identifier: "en-US")]
        return request
    }
}
