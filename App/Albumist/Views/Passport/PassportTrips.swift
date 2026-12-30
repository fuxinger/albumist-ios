import SwiftUI
import AlbumistCore
import AlbumistMap

/// A counted trip as the passport's lists and shelves show it: with the words and the photo of its suggestion, as on the start
/// page, and without one (dismissed, or its album made long ago) with what the count knows of it.
struct PassportTrip: Identifiable {
    var id: AlbumistID
    /// The place alone (`TripWords.name`), as on the start page.
    var title: String
    /// When it was and how many photos it has, as under its card on the start page.
    var line: String
    /// `line` shorter and shorter, for a card of single lines (`TripWords.lines`).
    var lines: [String]
    /// The whole name, which tells two trips to one place apart, for its film's button; and all of it for VoiceOver.
    var fullTitle: String
    var spoken: Text
    var covers: [AssetID]
    var hidesPreview: Bool
    /// Its page, where there is one.
    var proposal: AlbumProposal?

    /// The names of `trips` as their cards show them, for the overview's fields.
    @MainActor
    static func names(_ trips: [TravelCount.CountedTrip], model: AppModel) -> [AlbumistID: String] {
        Dictionary(make(trips, model: model).map { ($0.id, $0.title) }, uniquingKeysWith: { first, _ in first })
    }

    /// Name and time of a trip the user dismissed, as its card showed them: it is still on the map and in the count.
    @MainActor
    private static func words(of proposal: AlbumProposal, _ trip: TravelCount.CountedTrip, model: AppModel) -> (name: String, when: String) {
        let title = model.name(of: proposal), isOwn = model.userTitles[proposal.id] == nil && title == proposal.title
        return TripTime.apart(from: trip.firstDay, to: trip.lastDay, title: title, ownName: isOwn)
    }

    @MainActor
    static func make(_ trips: [TravelCount.CountedTrip], model: AppModel) -> [PassportTrip] {
        let proposals = Dictionary(model.proposals.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        var aside: [AlbumistID: AlbumProposal]?
        return trips.map { trip in
            guard let proposal = proposals[trip.id] else {
                let photos = String(localized: "\(trip.photoCount) \(trip.photoCount.formatted()) Fotos")
                let known = aside ?? Dictionary((model.snapshot?.dismissed ?? []).map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
                aside = known
                let words = known[trip.id].map { words(of: $0, trip, model: model) }
                let place = words?.name ?? trip.mainPlace ?? trip.areaName ?? trip.mainCountry.map(PassportStyle.countryName) ?? String(localized: "Reise")
                let when = words?.when ?? TripTime.words(from: trip.firstDay, to: trip.lastDay, title: place)
                let line = Counted.join([when, photos].filter { !$0.isEmpty })
                return PassportTrip(id: trip.id, title: place, line: line, lines: when.isEmpty ? [line] : [line, when], fullTitle: place,
                                    spoken: Text(verbatim: "\(place), \(line)"),
                                    covers: trip.covers.values.max().map { [$0.id] } ?? [], hidesPreview: false)
            }
            let text = model.proposalCard(for: proposal), words = model.tripWords(for: proposal, card: text)
            return PassportTrip(id: trip.id, title: words.name, line: words.line, lines: words.lines, fullTitle: text.title,
                                spoken: words.spoken(title: text.title),
                                covers: text.hidesPreview ? [] : model.proposalCoverIDs(for: proposal), hidesPreview: text.hidesPreview, proposal: proposal)
        }
    }
}

/// Trips side by side as on the start page: the photo opens the trip, „▶“ plays its film.
struct PassportTripShelf: View {
    var trips: [PassportTrip]
    var travel: StartTravel
    var onOpen: (AlbumistID) -> Void
    var onPlay: (AlbumistID) -> Void

    var body: some View {
        // One trip alone takes the whole width.
        let share: CGFloat = trips.count == 1 ? 1 : 0.72
        CardShelf(share: share) {
            ForEach(trips) { trip in card(trip) }
        }
    }

    private func card(_ trip: PassportTrip) -> some View {
        let shape: CGFloat = trips.count == 1 ? 16.0 / 9.0 : 4.0 / 3.0
        var open: (@MainActor () -> Void)?
        if trip.proposal != nil { open = { onOpen(trip.id) } }
        return PhotoCard(coverIDs: trip.covers, title: Text(verbatim: trip.title), subtitle: Text(verbatim: trip.line), hidesPreview: trip.hidesPreview,
                         aspectRatio: shape, style: .compact, placeholderSymbol: OrganizationArea.trips.symbol, onOpen: open)
            .singleLines(trip.lines, spoken: trip.spoken)
            .coverAccessory(play(trip))
            .accessibilityIdentifier("passport.trip")
    }

    private func play(_ trip: PassportTrip) -> AnyView? {
        guard travel.plays(trip.id) else { return nil }
        return AnyView(TripPlayButton(title: trip.fullTitle, free: travel.freeFilm(trip.id)) { onPlay(trip.id) })
    }
}

/// A trip as a row of a list.
struct PassportTripRow: View {
    var trip: PassportTrip

    var body: some View {
        HStack(spacing: Theme.Spacing.m) {
            PassportThumbnail(id: CoverLoader.choices.shown(of: trip.covers), symbol: OrganizationArea.trips.symbol)
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: trip.title).font(.headline)
                Text(verbatim: trip.line)
                    .font(.subheadline).foregroundStyle(.noteText)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

/// A small square photo at the start of a row; a symbol where none may be shown.
struct PassportThumbnail: View {
    var id: AssetID?
    var symbol: String

    var body: some View {
        Group {
            if let id {
                AssetThumbnail(id: id, side: 56).environment(\.thumbnailShowsVideoLength, false)
            } else {
                Image(systemName: symbol).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Color(uiColor: .tertiarySystemFill))
            }
        }
        .frame(width: 56, height: 56)
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .accessibilityHidden(true)
    }
}
