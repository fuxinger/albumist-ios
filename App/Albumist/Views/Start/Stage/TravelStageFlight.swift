import Observation
import SwiftUI
import UIKit
import AlbumistCore
import AlbumistMap

/// The way from the start page's stage into the trip's film and back (A204): what the page's parts do meanwhile. At rest the page is as
/// `StartSections` draws it; the stage and the page's sheet only read these values, each in a small modifier of its own, for they change
/// with every picture of the way.
@MainActor @Observable
final class TravelStageFlight {
    /// The words, the button and their shade on the photo: 1 as they stand, 0 gone.
    private(set) var words = 1.0
    /// How far the page's sheet is down: 0 as it lies, 1 wholly under the screen's lower edge.
    private(set) var sheet = 0.0
    /// The tab bar, the gear and the veil under the clock are away.
    private(set) var hidesBars = false
    /// From the tap on "Film abspielen" until the page lies there again: nothing else on it answers, and no moment comes over it.
    private(set) var isBusy = false
    /// The button was tapped and the film is not there yet.
    private(set) var isPressed = false
    /// ... for so long that the page says "Der Film lädt noch …".
    private(set) var isLoading = false

    /// The page tells it: the title photo stands as it was taken (the show is over, or settled after a touch or the tap).
    @ObservationIgnored var isAtRest = true
    /// The page brings itself to its top, and returns once it stands there.
    @ObservationIgnored var toTop: (@MainActor () async -> Void)?

    /// The stage's title photo was made, changed, or went away (nil): the album is made ready behind it. `screen`: in points.
    func stands(_ photo: TravelStagePhoto?, trip: AlbumistID?, screen: CGSize) {}

    /// "Film abspielen" on the stage: through the gate of the free films (`FilmStarter`), then on the way.
    func play(_ trip: AlbumistID, model: AppModel, purchases: Purchases) {}
}

/// The album's canvas on the page, over the stage's photo and under the words and the sheet; as large as the screen, from its upper edge.
struct TravelStageSlotView: View {
    let flight: TravelStageFlight
    var body: some View { Color.clear.allowsHitTesting(false) }
}

/// The photo that grows back out of the film's closing row, over the slot and under the words and the sheet; as large as the screen.
struct TravelStageGrowthView: View {
    let flight: TravelStageFlight
    var body: some View { Color.clear.allowsHitTesting(false) }
}

extension View {
    /// The trip's film over the start page: from the stage without a cut, from everywhere else as before.
    func travelStageFilm(_ flight: TravelStageFlight, film: Binding<FilmRequest?>, again: @escaping (AlbumistID) -> FilmRequest?) -> some View {
        fullScreenCover(item: film) { request in
            StartFilm(request: request, again: again, onClose: { film.wrappedValue = nil })
        }
    }
}
