import SwiftUI
import AlbumistCore
import AlbumistMap

/// A counted trip as the passport's lists and shelves show it: with the words and the photo of its suggestion, as on the start
/// page, and without one (dismissed, or its album made long ago) with what the count knows of it.
struct PassportTrip: Identifiable {
    var id: AlbumistID
    var title: String
    /// When it was and how many photos it has, as under its card on the start page.
    var line: String
    var covers: [AssetID]
    var hidesPreview: Bool
    /// Its page, where there is one.
    var proposal: AlbumProposal?

    @MainActor
    static func make(_ trips: [TravelCount.CountedTrip], model: AppModel) -> [PassportTrip] {
        let proposals = Dictionary(model.proposals.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        return trips.map { trip in
            guard let proposal = proposals[trip.id] else {
                let photos = String(localized: "\(trip.photoCount) \(trip.photoCount.formatted()) Fotos")
                let month = trip.start.formatted(.dateTime.month(.wide).year())
                let place = trip.mainPlace ?? trip.areaName ?? trip.mainCountry.map(PassportStyle.countryName) ?? String(localized: "Reise")
                return PassportTrip(id: trip.id, title: place, line: [month, photos].joined(separator: " · "),
                                    covers: trip.covers.values.max().map { [$0.id] } ?? [], hidesPreview: false)
            }
            let text = model.proposalCard(for: proposal)
            return PassportTrip(id: trip.id, title: text.title, line: model.tripWords(for: proposal, card: text).line,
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
            .coverAccessory(play(trip))
            .accessibilityIdentifier("passport.trip")
    }

    private func play(_ trip: PassportTrip) -> AnyView? {
        guard travel.plays(trip.id) else { return nil }
        return AnyView(TripPlayButton(title: trip.title, free: travel.freeFilm(trip.id)) { onPlay(trip.id) })
    }
}

/// A trip as a row of a list.
struct PassportTripRow: View {
    var trip: PassportTrip

    var body: some View {
        HStack(spacing: Theme.Spacing.m) {
            PassportThumbnail(id: trip.covers.first, symbol: OrganizationArea.trips.symbol)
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
