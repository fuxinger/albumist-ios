import SwiftUI
import AlbumistCore
import AlbumistEngine
import AlbumistMap

/// A trip of the shelf "Deine Reisen" as a photo card (Entwurf A „Plakat“, E30-100; E1 of A144, D-2; design rule 1: the
/// name and the line below the photo, never on it): it shows the trip, not an album's order. The place alone on one line,
/// under it when it was and its facts ("Juli 2025 · 12 Tage · 9 Orte · 214 Fotos"; E30-139), so all cards stand on one base
/// line; "▶" on the photo's upper corner when it plays as a film (K6: the tab bar's glass never lies over it on the iPhone
/// SE), and no button of its own; tapping the card opens the trip, whose page has its album. A long press makes the album
/// from here too; meanwhile a turning ring stands where "▶" was. The card is the container the UI tests find by its
/// identifier.
struct StartTripCard: View {
    var trip: AlbumProposal
    var text: ProposalCardText
    var words: TripWords
    var covers: [AssetID]
    /// The photo's shape (4:3 on the shelf).
    var aspectRatio: CGFloat
    /// Its album was made in this visit or is in Photos already.
    var made: Bool
    /// Its album is being made, or the preview of what would change.
    var working: Bool
    /// Another trip's album is being made: this one's menu waits.
    var waits: Bool
    /// It plays as a film, and how the free films count it (`StartTravel`).
    var plays: Bool
    var free: FreeFilm?
    /// The country it brought into the passport.
    var country: Passport.Country?
    var onOpen: () -> Void
    var onPlay: () -> Void
    var onCountry: () -> Void
    /// The first item of the long press's menu ("Anlegen", "Ergänzen …"): what the album needs.
    var onAlbum: () -> Void
    /// For the long press's menu and the body's actions, which read the model in their own
    /// bodies, not in the card's (`SuggestionMenuItems`).
    @Environment(AppModel.self) private var model
    @Environment(\.openSuggestionMenuFlow) private var openFlow

    // Built from small parts, each with its own type: Xcode gave up on one expression with a
    // condition and several trailing closures in the list's card (CI 44847306162).
    var body: some View {
        photoCard
            .accessibilityIdentifier(identifier)
    }

    /// The card with the long press's menu, which lifts the card itself: the photo it shows, what it hides hidden, in its
    /// shape (review C of design wave 2, M2). No menu once its album is made or while it works.
    private var photoCard: some View {
        PhotoCard(coverIDs: covers, title: Text(verbatim: words.name), subtitle: Text(verbatim: words.line),
                  hidesPreview: text.hidesPreview, aspectRatio: aspectRatio, style: .compact,
                  placeholderSymbol: OrganizationArea.trips.symbol, onOpen: onOpen) {
            EmptyView()
        } menu: {
            menuItems
        }
        .menuOffered(SuggestionMenu.isOffered(made: made, working: working, selecting: false))
        .singleLines(words.lines, spoken: words.spoken(title: text.title))
        .menuAccessibilityActions(voiceOverItems)
        .coverAccessory(corner)
        .coverStamp(country.map { AnyView(TripStamp(country: $0, action: onCountry)) })
    }

    /// For UI tests: `suggestion.card.create` (`add`, `name`, `look`), `suggestion.card.made`.
    private var identifier: String {
        "suggestion.card.\(made ? "made" : text.action.kind)"
    }

    /// The long press (design wave 2, DS-06a; draft E4): what the album needs first, then what the open suggestion's "…"
    /// offers. A typed property of its own, so Xcode type-checks the card at once.
    private var menuItems: SuggestionMenuItems {
        SuggestionMenuItems(model: model, openFlow: openFlow, proposal: trip, card: text, made: made,
                            working: working, waits: waits, act: onAlbum)
    }

    /// The same items as actions of the card's body, "Anlegen" too: the card has no button for it.
    private var voiceOverItems: SuggestionMenuItems {
        SuggestionMenuItems(model: model, openFlow: openFlow, proposal: trip, card: text, made: made,
                            working: working, waits: waits, forVoiceOver: true, cardHasButton: false, act: onAlbum)
    }

    /// "▶", or the ring while the album is made.
    private var corner: AnyView? {
        if working { return AnyView(TripWorkingRing(spoken: workingLabel)) }
        return plays ? AnyView(TripPlayButton(title: text.title, free: free, action: onPlay)) : nil
    }

    /// While the album is made ("Anlegen") or the preview prepared ("Ergänzen …"): the words the suggestion list says then
    /// (review A of design wave 1).
    private var workingLabel: Text {
        switch text.action {
        case .create: Text("Album wird angelegt")
        case .add, .name, .look: Text("Wird vorbereitet")
        }
    }
}

/// The turning ring on a trip's photo while its album is made: on the dark glass of "▶", so it shows on any photo.
private struct TripWorkingRing: View {
    var spoken: Text

    var body: some View {
        ProgressView()
            .tint(.white)
            .accessibilityHidden(true)
            .frame(width: 34, height: 34)
            .background(Theme.OnPhoto.circle, in: Circle())
            .frame(minWidth: 44, minHeight: 44)
            .accessibilityElement()
            .accessibilityLabel(spoken)
    }
}
