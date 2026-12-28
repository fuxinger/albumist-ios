import SwiftUI
import AlbumistCore
import AlbumistMap

/// A trip's words on the start page and on its own page (A144 version 2, M6, K2, K3): its time, then its days, places and
/// photos. On the cards the place and its time stand apart (`name`, `when`); beside the whole name the time stands only where
/// the name does not say it, the month alone where the name says the year ("Roma 2024": "Oktober"). A number and its word
/// never part (a fixed space).
struct TripWords: Equatable {
    /// The place alone, "Kyoto" of "Kyoto, Oktober 2024" (`TripTime.apart`; Fuchs 23.12.2026, E30-138, E30-139): what the big
    /// trip and the cards show large. The album in Photos keeps its whole name, and so do the trip's page and VoiceOver.
    var name: String
    /// Over or under `name`: "Oktober 2024", "September – Oktober 2024"; empty where a name of the user says it.
    var when: String
    /// Beside the whole name: "Oktober 2024", "Oktober" where it says the year; empty where it says the month too.
    var whenBesideTitle: String
    /// "3 Tage", "2 Orte", "14 Fotos"; empty where there is nothing to say. One place is none: the name says it already (E30-138).
    var days: String
    var places: String
    var photos: String
    /// The numbers in them, nil where there are none: "Reise anpassen" says the same days, and `TripFigures` compares them.
    var dayCount: Int?
    var placeCount: Int?
    var photoCount: Int?

    /// "3 Tage · 2 Orte · 14 Fotos".
    var rest: String { Self.line([days, places, photos]) }

    /// The one line under `name`: "Oktober 2024 · 3 Tage · 2 Orte · 14 Fotos".
    var line: String { Self.line([when, rest]) }

    /// The one line under the whole name, as the trip's page and VoiceOver have it: "3 Tage · 2 Orte · 14 Fotos".
    var lineBesideTitle: String { Self.line([whenBesideTitle, rest]) }

    /// A card's words for VoiceOver, with the whole name: "Kyoto, Oktober 2024, 3 Tage · 2 Orte · 14 Fotos".
    func spoken(title: String) -> Text { Text(verbatim: Counted.join([title, lineBesideTitle].filter { !$0.isEmpty }, separator: ", ")) }

    /// `line` on one line of a card, shorter and shorter where it does not fit: first without the places, then without the
    /// photos, then the time alone (E30-139).
    var lines: [String] {
        let all = [line, Self.line([when, days, photos]), Self.line([when, days]), when].filter { !$0.isEmpty }
        return all.enumerated().filter { $0.offset == 0 || $0.element != all[$0.offset - 1] }.map(\.element)
    }

    private static func line(_ parts: [String]) -> String { Counted.join(parts.filter { !$0.isEmpty }) }
}

extension StartTravel {
    /// The words of a trip, all by the clocks where its photos were taken (`TripTime`): with the map its days as the map
    /// and its film have them and its places as its film counts them (`FilmJourney.countedPlaces`); before the map is made, or
    /// without it, the days of its photos (`FactsByID.tripDays`) and no places. `card`: its card's words, for its name and
    /// its photos as every other place counts them (a photo taken out of the suggestion is not counted). `days`: the first
    /// and the last day of its photos (`AppModel.factsByID`), asked for only without the map. `named`: the user gave the name,
    /// which stays whole.
    func words(for proposal: AlbumProposal, card: ProposalCardText, days: @autoclosure () -> ClosedRange<Int>?, named: Bool) -> TripWords {
        let span: (first: LocalDay, last: LocalDay)? = if let geometry = map?.trip(proposal.id)?.geometry {
            (geometry.firstDay, geometry.lastDay)
        } else if let days = days() {
            (LocalDay(wallDay: days.lowerBound), LocalDay(wallDay: days.upperBound))
        } else {
            nil
        }
        let apart = span.map { TripTime.apart(from: $0.first, to: $0.last, title: card.title, ownName: !named && card.title == proposal.title) }
        let count = places[proposal.id]?.count, photos = card.photoCount, length = span.map { $0.first.days(to: $0.last) + 1 }
        // No line breaks inside "3 Tage".
        func whole(_ words: String?) -> String { (words ?? "").replacingOccurrences(of: " ", with: "\u{00A0}") }
        return TripWords(name: apart?.name ?? card.title, when: apart?.when ?? "",
                         whenBesideTitle: span.map { TripTime.words(from: $0.first, to: $0.last, title: card.title) } ?? "",
                         days: whole(length.map { String(localized: "\($0) Tage") }),
                         places: whole(count.flatMap { $0 > 1 ? String(localized: "\($0) \($0.formatted()) Orte") : nil }),
                         photos: whole(photos > 0 ? String(localized: "\(photos) \(photos.formatted()) Fotos") : nil),
                         dayCount: length, placeCount: count, photoCount: photos)
    }
}

/// Plays a trip's film from its page or its unfolded card on the globe, as the start page does (`StartFilm`, through the free films' gate `FilmStarter`): set
/// `playing` to the trip; nothing plays where the trip has no film.
struct TripPageFilm: ViewModifier {
    @Binding var playing: AlbumistID?
    /// The film covers the page, or is gone again.
    var onCover: (Bool) -> Void = { _ in }
    @Environment(AppModel.self) private var model
    @Environment(Purchases.self) private var purchases
    @State private var films = FilmStarter()
    @State private var film: FilmRequest?

    func body(content: Content) -> some View {
        content
            .onChange(of: playing) { _, id in
                guard let id else { return }
                playing = nil
                films.start({ await model.travel.film(id, in: model) }, purchases: purchases, play: { film = $0 })
            }
            .onChange(of: film != nil) { _, shows in onCover(shows) }
            .filmGate(films) { film = $0 }
            .fullScreenCover(item: $film) { request in
                StartFilm(request: request, again: { model.travel.film($0, home: model.homes) }, onClose: { film = nil })
            }
    }
}
