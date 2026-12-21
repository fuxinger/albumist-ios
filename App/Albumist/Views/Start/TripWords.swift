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

    /// The time of a trip from `start` to its last moment `last`, as the name `title` leaves it to say.
    static func when(start: Date, last: Date, title: String, calendar: Calendar) -> String {
        let first = (year: calendar.component(.year, from: start), month: calendar.component(.month, from: start))
        let end = (year: calendar.component(.year, from: last), month: calendar.component(.month, from: last))
        let startFull = start.formatted(.dateTime.month(.wide).year())
        let lastFull = last.formatted(.dateTime.month(.wide).year())
        let said = NameSaysWhen.check(title, months: NameSaysWhen.months(from: first, to: end))
            || title.localizedStandardContains(startFull) || title.localizedStandardContains(lastFull)
        guard !said else { return "" }
        let startMonth = start.formatted(.dateTime.month(.wide))
        let lastMonth = last.formatted(.dateTime.month(.wide))
        let yearSaid = title.contains(String(first.year)) && title.contains(String(end.year))
        if first == end { return yearSaid ? startMonth : startFull }
        if first.year == end.year { return yearSaid ? "\(startMonth) – \(lastMonth)" : "\(startMonth) – \(lastFull)" }
        return "\(startFull) – \(lastFull)"
    }
}

extension StartTravel {
    /// The words of a trip: its days and places as its film counts them (`FilmFacts`); without the map the days of its
    /// photos and no places. `card`: its card's words, for its name and its photos as every other place counts them (a photo
    /// taken out of the suggestion is not counted).
    func words(for proposal: AlbumProposal, card: ProposalCardText) -> TripWords {
        let calendar = Calendar.current
        var when = ""
        var parts: [String] = []
        if let range = proposal.dateRange {
            let last = max(range.start, range.end.addingTimeInterval(-1))
            when = TripWords.when(start: range.start, last: last, title: card.title, calendar: calendar)
        }
        if let map, let trip = map.trip(proposal.id) {
            let facts = FilmFacts(trip: trip, film: map.film(trip))
            if facts.days > 0 { parts.append(String(localized: "\(facts.days) Tage")) }
            if facts.places > 0 { parts.append(String(localized: "\(facts.places) \(facts.places.formatted()) Orte")) }
        } else if let range = proposal.dateRange {
            // From its first to its last day on the wall clock, at least one: an evening flight home still counts.
            let last = max(range.start, range.end.addingTimeInterval(-1))
            let days = max(1, LocalTime.days(from: range.start, to: last, in: calendar.timeZone) + 1)
            parts.append(String(localized: "\(days) Tage"))
        }
        let photos = card.photoCount
        if photos > 0 { parts.append(String(localized: "\(photos) \(photos.formatted()) Fotos")) }
        return TripWords(when: when, rest: Counted.join(parts.map { $0.replacingOccurrences(of: " ", with: "\u{00A0}") }))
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
                guard let request = model.travel.film(id) else { return }
                films.start(request, purchases: purchases) { film = $0 }
            }
            .filmGate(films) { film = $0 }
            .fullScreenCover(item: $film) { request in
                StartFilm(request: request, again: { model.travel.film($0) }, onClose: { film = nil })
            }
    }
}
