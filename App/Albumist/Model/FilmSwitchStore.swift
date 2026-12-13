import Foundation
import Observation
import AlbumistMap

/// Which trip film plays on this iPhone (Fuchs 4.12.2026, E30-42: „gemessen wird mit einem Build nur für Fuchs, in dem der
/// neue Film hinter einem versteckten Schalter steckt, der bisherige Film bleibt Standard“): today's film, or the new
/// film with its map (`FilmSwitch`). Set only in the settings' hidden section „Reisefilm (Test)“ (`SettingsView`), kept
/// in the user defaults on this iPhone; the diagnostic report names only the edition and map of the last film played
/// (`FilmMeasurement`), never a place, a name or a photo. A UI run takes `-AlbumistUITestNewFilm` instead
/// (`UITestSupport.newFilm`) and never reads or keeps what is stored, so one run never reaches the next.
@MainActor @Observable
final class FilmSwitchStore {
    static let shared = FilmSwitchStore()

    static let editionKey = "film.edition"
    static let mapKey = "film.map"
    private(set) var current: FilmSwitch
    /// The version row was held (`FilmSwitchHold`): the hidden section shows until the app quits. Never kept.
    var revealed = false
    @ObservationIgnored private let keeps: Bool

    private init() {
        if UITestSupport.isRunning {
            current = UITestSupport.newFilm ? FilmSwitch(edition: .journey, map: .drawn) : .standard
            keeps = false
        } else {
            let defaults = UserDefaults.standard
            current = FilmSwitch(storedEdition: defaults.string(forKey: Self.editionKey), storedMap: defaults.string(forKey: Self.mapKey))
            keeps = true
        }
    }

    /// The new film plays (the switch „Neuer Film“).
    var newFilm: Bool {
        get { current.edition == .journey }
        set { change(FilmSwitch(edition: newValue ? .journey : .today, map: current.map)) }
    }

    /// The new film's map (the picker „Karte“): drawn or satellite. Today's film keeps its satellite map.
    var map: FilmMapLook {
        get { current.map }
        set { change(FilmSwitch(edition: current.edition, map: newValue)) }
    }

    private func change(_ next: FilmSwitch) {
        guard next != current else { return }
        current = next
        guard keeps else { return }
        UserDefaults.standard.set(next.edition.rawValue, forKey: Self.editionKey)
        UserDefaults.standard.set(next.map.rawValue, forKey: Self.mapKey)
    }
}
