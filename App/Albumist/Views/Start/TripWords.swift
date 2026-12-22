import SwiftUI
import AlbumistCore
import AlbumistMap

/// A trip's words on the start page and on its own page (A144 version 2, M6, K2, K3): its time, then its days, places and
/// photos. The time only where the name does not say it, the month alone where the name says the year ("Roma 2024":
/// "Oktober"); a number and its word never part (a fixed space).
struct TripWords: Equatable {
    /// "Oktober", "Oktober 2024", "September – Oktober 2024"; empty where the name says it.
    var when: String
    /// "3 Tage · 1 Ort · 14 Fotos".
    var rest: String

    /// The one line: "Oktober · 3 Tage · 1 Ort · 14 Fotos".
    var line: String { Counted.join([when, rest].filter { !$0.isEmpty }) }
}

extension StartTravel {
    /// The words of a trip, all by the clocks where its photos were taken (`TripTime`): with the map its days as the map
    /// and its film have them and its places as its film counts them (`FilmJourney.placeCount`); before the map is made, or
    /// without it, the days of its photos (`FactsByID.tripDays`) and no places. `card`: its card's words, for its name and
    /// its photos as every other place counts them (a photo taken out of the suggestion is not counted). `days`: the first
    /// and the last day of its photos (`AppModel.factsByID`).
    func words(for proposal: AlbumProposal, card: ProposalCardText, days: ClosedRange<Int>?) -> TripWords {
        let span: (first: LocalDay, last: LocalDay)? = if let geometry = map?.trip(proposal.id)?.geometry {
            (geometry.firstDay, geometry.lastDay)
        } else if let days {
            (LocalDay(wallDay: days.lowerBound), LocalDay(wallDay: days.upperBound))
        } else {
            nil
        }
        var parts: [String] = []
        if let span { parts.append(String(localized: "\(span.first.days(to: span.last) + 1) Tage")) }
        if let count = places[proposal.id], count > 0 { parts.append(String(localized: "\(count) \(count.formatted()) Orte")) }
        let photos = card.photoCount
        if photos > 0 { parts.append(String(localized: "\(photos) \(photos.formatted()) Fotos")) }
        return TripWords(when: span.map { TripTime.words(from: $0.first, to: $0.last, title: card.title) } ?? "",
                         rest: Counted.join(parts.map { $0.replacingOccurrences(of: " ", with: "\u{00A0}") }))
    }
}

/// Plays a trip's film from its page, as the start page does (`StartFilm`, through the free films' gate `FilmStarter`): set
/// `playing` to the trip; nothing plays where the trip has no film.
struct TripPageFilm: ViewModifier {
    @Binding var playing: AlbumistID?
    @Environment(AppModel.self) private var model
    @Environment(Purchases.self) private var purchases
    @State private var films = FilmStarter()
    @State private var film: FilmRequest?

    func body(content: Content) -> some View {
        content
            .onChange(of: playing) { _, id in
                guard let id else { return }
                playing = nil
                guard let request = model.travel.film(id, home: model.homeSettings) else { return }
                films.start(request, purchases: purchases) { film = $0 }
            }
            .filmGate(films) { film = $0 }
            .fullScreenCover(item: $film) { request in
                StartFilm(request: request, again: { model.travel.film($0, home: model.homeSettings) }, onClose: { film = nil })
            }
    }
}
