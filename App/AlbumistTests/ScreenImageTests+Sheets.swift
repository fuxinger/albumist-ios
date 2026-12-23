import SwiftUI
import Testing
import AlbumistCore
import AlbumistEngine
@testable import Albumist

/// The sheets of Fuchs' iPhone findings, drawn as the other screens are (`ScreenImageTests`,
/// second check of A101, K13): "Anpassen" of a suggestion (I-03) and "Sortiert" of the start
/// page (I-02), in every look the screens are drawn in (light, dark, largest text, English, the
/// small and the largest iPhone, more contrast).
extension ScreenImageTests {
    static func sheetView(_ screen: Screen, model: AppModel) throws -> AnyView {
        switch screen {
        case .adjust:
            // As "Anpassen" on a trip opens it: on its new album, the name right under it.
            let proposal = try #require(model.proposals.first, "the fixture has no suggestion")
            return AnyView(NavigationRoot { AdjustProposalView(proposal: proposal) })
        case .sorted:
            // As the ring in the settings opens it, with photos sorted in part and some left out.
            let notCounted = SortedCountCard.NotCounted(home: 312, noAlbum: 41, noMainArea: 18)
            let ring = SortedCountCard.Ring(fully: 495, total: 3_114, partially: 1_199, notCounted: notCounted)
            return AnyView(SortedSheet(ring: ring, subject: Text("Reisefotos sortiert"), explanation: .meaning(travel: true),
                                       areas: "„Reisen“, „Länder und Orte“", notCounted: nil, onChange: {}))
        default:
            preconditionFailure("\(screen) is not a sheet of I-02 or I-03")
        }
    }
}
