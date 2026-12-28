#if ALBUMIST_OWNER
import CoreImage
import Foundation
import Vision
import AlbumistCore
import AlbumistMap

/// Reads a photo that Albumist shows by itself once more, large, with Apple's own reading on the iPhone (`OwnerPicture`): text, bar codes,
/// the outline of a paper, how good it is, eyes. What the text says is asked one question and forgotten.
enum OwnerPictureReader {
    /// The photo in the size the analysis reads papers in, never fetched from iCloud; a photo that is not on the iPhone as its stored
    /// preview; nil: neither could be had. Throws only when it was stopped.
    static func look(_ photo: AssetID) async throws -> OwnerPicture.Look? {
        var image = try? await ImageLoader.image(for: photo, quality: .original, allowNetwork: false)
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
        let picture = image.cgImage, orientation = image.orientation
        var look = OwnerPicture.Look(pixels: max(picture.width, picture.height))
        let lines = try await VisionAnalyzer.textRequest().perform(on: picture, orientation: orientation)
        look.lines = lines.count
        look.textShare = hundredths(lines.reduce(0) { $0 + $1.boundingBox.width * $1.boundingBox.height })
        look.isSecret = TextMinimizer.looksSensitive(lines.compactMap { $0.topCandidates(1).first?.string }.joined(separator: "\n"))
        look.codes = (try? await DetectBarcodesRequest().perform(on: picture, orientation: orientation).count) ?? 0
        let paper = try? await DetectDocumentSegmentationRequest().perform(on: picture, orientation: orientation)
        if let paper, paper.confidence >= surePaper { look.paper = hundredths(paper.boundingBox.width * paper.boundingBox.height) }
        let rating = try? await CalculateImageAestheticsScoresRequest().perform(on: picture, orientation: orientation)
        look.beauty = rating.map { Double($0.overallScore) }
        look.isUtility = rating?.isUtility ?? false
        (look.faces, look.eyesClosed) = eyes(picture, orientation)
        try Task.checkCancellation()
        return look
    }

    private static let surePaper: Float = 0.8
    /// A face smaller than this part of the picture's width is too small to see its eyes.
    private static let leastFace = 0.08

    /// The large faces, and those of them with both eyes closed.
    private static func eyes(_ picture: CGImage, _ orientation: CGImagePropertyOrientation) -> (faces: Int, closed: Int) {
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
