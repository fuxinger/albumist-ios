#if ALBUMIST_OWNER
import CoreImage
import Foundation
import UIKit
import Vision
import AlbumistCore
import AlbumistMap

/// Reads a photo that Albumist shows by itself once more, large, with Apple's own reading on the iPhone (`OwnerPicture`): text, bar codes,
/// the outline of a paper, how good it is, eyes. What the text says is asked one question and forgotten.
enum OwnerPictureReader {
    /// The photo in the size the analysis reads papers in, never fetched from iCloud; a photo that is not on the iPhone as its stored
    /// preview; nil: neither could be had. Throws only when it was stopped.
    static func look(_ photo: AssetID) async throws -> OwnerPicture.Look? {
        let memory = OwnerMemoryWatch.shared
        var image = try? await memory.measures("loading") { try await ImageLoader.image(for: photo, quality: .original, allowNetwork: false) }
        try Task.checkCancellation()
        if image == nil { image = try? await ImageLoader.image(for: photo, quality: .localPreview, allowNetwork: false) }
        try Task.checkCancellation()
        guard let image, let look = try? await read(image) else {
            try Task.checkCancellation()
            return nil
        }
        return look
    }

    static func read(_ image: LoadedImage) async throws -> OwnerPicture.Look {
        let picture = image.cgImage, orientation = image.orientation, memory = OwnerMemoryWatch.shared
        var look = OwnerPicture.Look(pixels: max(picture.width, picture.height))
        let lines = try await memory.measures("text") { try await VisionAnalyzer.textRequest().perform(on: picture, orientation: orientation) }
        look.lines = lines.count
        look.textShare = hundredths(lines.reduce(0) { $0 + $1.boundingBox.width * $1.boundingBox.height })
        look.isSecret = TextMinimizer.looksSensitive(lines.compactMap { $0.topCandidates(1).first?.string }.joined(separator: "\n"))
        look.codes = (try? await memory.measures("codes") { try await DetectBarcodesRequest().perform(on: picture, orientation: orientation).count }) ?? 0
        let paper = try? await memory.measures("paper") { try await DetectDocumentSegmentationRequest().perform(on: picture, orientation: orientation) }
        if let paper, paper.confidence >= surePaper { look.paper = hundredths(paper.boundingBox.width * paper.boundingBox.height) }
        let rating = try? await memory.measures("beauty") {
            try await CalculateImageAestheticsScoresRequest().perform(on: picture, orientation: orientation)
        }
        look.beauty = rating.map { Double($0.overallScore) }
        look.isUtility = rating?.isUtility ?? false
        (look.faces, look.eyesClosed) = await memory.measures("eyes") { eyes(picture, orientation) }
        try Task.checkCancellation()
        return look
    }

    /// What the analysis reads on a paper made up for the check (`VisionAnalyzer.recognizeText`).
    static func text(on paper: OwnerPaper) async throws -> String {
        guard let image = LoadedImage(draw(paper)) else { throw AnalysisError.unreadable }
        let lines = try await VisionAnalyzer.textRequest().perform(on: image.cgImage, orientation: image.orientation)
        try Task.checkCancellation()
        return lines.compactMap { $0.topCandidates(1).first?.string }.joined(separator: "\n")
    }

    /// The paper white on a grey table.
    static func draw(_ paper: OwnerPaper) -> UIImage {
        let size = CGSize(width: OwnerPaper.picture.width, height: OwnerPaper.picture.height), format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: size, format: format).image { context in
            UIColor(white: 0.45, alpha: 1).setFill()
            context.fill(CGRect(origin: .zero, size: size))
            context.cgContext.translateBy(x: size.width / 2, y: size.height / 2)
            context.cgContext.rotate(by: paper.pose.degrees * .pi / 180)
            context.cgContext.scaleBy(x: paper.pose.squeeze, y: 1)
            context.cgContext.translateBy(x: -paper.width / 2, y: -paper.height / 2)
            UIColor.white.setFill()
            context.fill(CGRect(x: 0, y: 0, width: paper.width, height: paper.height))
            let font = paper.kind == .zone ? UIFont.monospacedSystemFont(ofSize: paper.pose.letters, weight: .regular)
                : UIFont.systemFont(ofSize: paper.pose.letters)
            for (index, line) in paper.kind.lines.enumerated() {
                (line as NSString).draw(at: CGPoint(x: paper.pose.letters, y: paper.lineHeight * Double(index + 1)),
                                        withAttributes: [.font: font, .foregroundColor: UIColor.black])
            }
        }
    }

    private static let surePaper: Float = 0.8
    /// A face smaller than this part of the picture's width is too small to see its eyes.
    private static let leastFace = 0.08

    /// The large faces, and those of them with both eyes closed.
    static func eyes(_ picture: CGImage, _ orientation: CGImagePropertyOrientation) -> (faces: Int, closed: Int) {
        let detector = CIDetector(ofType: CIDetectorTypeFace, context: nil, options: [CIDetectorAccuracy: CIDetectorAccuracyHigh])
        let image = CIImage(cgImage: picture).oriented(orientation)
        let faces = (detector?.features(in: image, options: [CIDetectorEyeBlink: true]) ?? []).compactMap { $0 as? CIFaceFeature }
            .filter { $0.bounds.width >= image.extent.width * leastFace }
        return (faces.count, faces.count { $0.leftEyeClosed && $0.rightEyeClosed })
    }

    private static func hundredths(_ share: CGFloat) -> Int { Int((min(max(share, 0), 1) * 100).rounded()) }
}

extension OwnerPictures {
    /// Every photo a card shows large, and those of each trip's film, as both choose them now.
    @MainActor
    static func shown(_ model: AppModel) async -> [OwnerPicture.Shown] {
        await model.travel.load(model, for: model.startTravelKey)
        var shown = model.proposals.compactMap { suggestion in
            CoverLoader.choices.shown(of: model.proposalCoverIDs(for: suggestion)).map {
                OwnerPicture.Shown(photo: $0, suggestion: suggestion.id, place: .cover)
            }
        }
        guard let map = model.travel.map else { return shown }
        for trip in model.proposals where trip.kind == .trip && model.travel.plays(trip.id) {
            guard let one = map.trip(trip.id) else { continue }
            let film = FilmJourney(geometry: one.geometry, photos: map.lookedPhotos(one), choices: FilmPictures.choices)
            shown += Set(film.shownPhotos).map { .init(photo: $0, suggestion: trip.id, place: .film) }
            // Hundreds of trips: the page stays alive meanwhile.
            await Task.yield()
        }
        return shown
    }
}
#endif
