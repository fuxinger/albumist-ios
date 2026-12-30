import Foundation
import AlbumistCore
import AlbumistEngine

/// The places the user is regularly at, found by Albumist itself (`RegularPlace`, A274): what „Dein Zuhause“ and the start page show of them,
/// and the one tap that takes one back.
extension AppModel {
    /// Only in Fuchs' own builds so far, to try it (Fuchs 30.12.2026, E30-235; .github/hidden-switches.json).
    static var findsRegularPlaces: Bool {
        #if ALBUMIST_OWNER
        true
        #else
        false
        #endif
    }

    /// Those the user gave no answer for (an answer of theirs is listed as such), but not the home of today.
    var regularPlaces: [RegularPlace] {
        guard Self.findsRegularPlaces, let found = recurringPlaceReport?.regular else { return [] }
        let home: GeoCoordinate? = switch homeSettings.currentMode {
        case .automatic: detectedHome?.center
        case .confirmed: homeSettings.confirmed?.center
        case .none: nil
        }
        return RecurringPlaceAnswers(places: recurringPlaces.places, regular: found).regularToShow(home: home)
    }

    /// As its album is called, else the town near it; nil while that is worked out, and for a place without a town's name.
    func name(of place: RegularPlace) -> String? {
        let album = RecurringPlaces.proposalID(for: place.id)
        return proposals.first { $0.id == album }?.title ?? townName(place.id, near: place.center)
    }

    /// „Nein, das sind Reisen“: the stays there are trips again, for good, with a note that takes the tap back.
    func callTrips(_ place: RegularPlace) async {
        let name = name(of: place), before = recurringPlaces
        _ = await changeHome(places: { $0.answering(false, at: place.center, name: name, date: .now) })
        // Stored but the suggestions not made again: the answer stands, and so does its way back (as `notATrip`). Not stored: it said why.
        guard let given = recurringPlaces.places.first(where: { !$0.oftenHere && !before.places.contains($0) }) else { return }
        let text = name.map { String(localized: "Besuche in \($0) sind wieder Reisen") } ?? String(localized: "Besuche dort sind wieder Reisen")
        show(ChangeNote(text: text, symbol: "suitcase", undo: .notATrip(given, before: before.places.first { $0.id == given.id })))
    }
}
