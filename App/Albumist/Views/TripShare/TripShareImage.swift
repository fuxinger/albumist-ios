import SwiftUI
import UIKit
import UniformTypeIdentifiers
import AlbumistCore
import AlbumistMap

/// The picture of a trip as the file that is shared, drawn only when the user shares: a JPEG of 1215 by 1620 pixels of exactly what the preview
/// shows. It is drawn anew, so nothing a photo's file knows is in it: no place, no time, no camera (`TripShareFileTests` reads the finished file).
struct TripShareImage: Transferable {
    var page: TripSharePage
    var photo: TripSharePhoto?
    /// What the diagnostic report keeps of it: counts only.
    var measured = TripPictureMeasurement()

    static var transferRepresentation: some TransferRepresentation {
        DataRepresentation(exportedContentType: .jpeg) { try await $0.jpeg() }
            .suggestedFileName("Albumist.jpg")
    }

    @MainActor
    func jpeg() throws -> Data {
        let clock = ContinuousClock(), start = clock.now
        let renderer = ImageRenderer(content: TripShareCard(page: page, photo: photo))
        renderer.scale = TripPictureLayout.scale
        renderer.isOpaque = true
        let data = MainThreadWatch.shared.section("trip picture") { renderer.uiImage?.jpegData(compressionQuality: 0.9) }
        guard let data else { throw CocoaError(.fileWriteUnknown) }
        var measured = measured
        measured.milliseconds = Int((clock.now - start) / .milliseconds(1))
        measured.kilobytes = data.count / 1_024
        WorldMapDiagnostics.store(picture: measured)
        return data
    }
}
