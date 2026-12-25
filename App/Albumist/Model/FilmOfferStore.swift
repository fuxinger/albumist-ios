import Foundation
import Observation
import AlbumistCore

/// The film offer of the start page "Reisen" on this iPhone (`FilmOffer`, A92): kept in the user defaults, never
/// inside the album count. The start page asks whether it may show and begins it when the user sees it there
/// (`FilmOfferSeen`); the app says when it opens (`AlbumistApp`), and every film that starts ends it
/// (`TripFlightView`), whichever trip and wherever.
@MainActor @Observable
final class FilmOfferStore {
    static let shared = FilmOfferStore()

    private static let key = "start.filmOffer"
    /// The start page's other memory: the offline note was hidden (`StartOfflineNote`).
    static let offlineNoteHiddenKey = "start.offlineNoteHidden"
    private(set) var offer: FilmOffer
    /// The stored value is of a later version, which this one cannot read: the offer counts as over here, and the
    /// value stays as the later version left it.
    @ObservationIgnored private let foreign: Bool

    private init() {
        let stored = UserDefaults.standard.data(forKey: Self.key)
        if let stored, let offer = FilmOffer.decode(stored) {
            self.offer = offer
            foreign = false
        } else if stored != nil {
            var over = FilmOffer()
            over.filmPlayed()
            offer = over
            foreign = true
        } else {
            offer = FilmOffer()
            foreign = false
        }
    }

    /// UI runs only, at every launch (`UITestSupport.prepareLaunch`): the start page begins without the offer's
    /// state and with the offline note shown, so one test does not change what the next one finds on it.
    static func forgetForUITests() {
        guard UITestSupport.isRunning else { return }
        UserDefaults.standard.removeObject(forKey: key)
        UserDefaults.standard.removeObject(forKey: offlineNoteHiddenKey)
        UserDefaults.standard.removeObject(forKey: TravelStageDay.key)
    }

    /// The start page may show the offer: it is not over (`FilmOffer.mayShow`).
    var mayShow: Bool { offer.mayShow }

    /// The user saw the start page `page` (`FilmOfferSeen`): its big trip the offer, it begins (`FilmOffer.saw`).
    func saw(_ page: StartPage) { change { $0.saw(page) } }

    /// The app opened: launched, or back from the background.
    func appOpened() { change { $0.appOpened() } }

    /// A film started.
    func filmPlayed() {
        change { $0.filmPlayed() }
        TripReminderStore.shared.playedAFilm()
    }

    private func change(_ step: (inout FilmOffer) -> Void) {
        guard !foreign else { return }
        var next = offer
        step(&next)
        guard next != offer else { return }
        offer = next
        if let data = next.encoded() { UserDefaults.standard.set(data, forKey: Self.key) }
    }
}
