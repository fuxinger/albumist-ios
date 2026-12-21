import SwiftUI
import AlbumistCore
import AlbumistEngine

// The cards of "Alben in Fotos" under the trips (`StartSections`): "Deine ersten Alben", the calm card when nothing is
// open, and the one line "Weitere Alben".

/// "Deine ersten Alben" (draft E1; Entwurf A, E30-100): the photos of its albums, one each, instead of their number (A159,
/// point 1: „Das Startpaket zeigt seine 10 Titelbilder statt einer Zahl“), what happens, and its button, tinted as the
/// cards' (the page's main button is the big trip's, or what needs the user first). Its preview shows every album before
/// anything is made.
struct StarterSetCard: View {
    @Environment(AppModel.self) private var model
    @Environment(\.colorSchemeContrast) private var contrast
    var set: [AlbumProposal]
    var onStart: () -> Void

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Theme.Radius.largeCard, style: .continuous)
        VStack(alignment: .leading, spacing: 0) {
            StarterSetMosaic(albums: StarterCovers.make(set.map { model.proposalCoverIDs(for: $0) }))
                .padding(.horizontal, Theme.Spacing.m)
                .padding(.top, Theme.Spacing.m)
            VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                Text("Deine ersten Alben")
                    .font(.title3.weight(.bold))
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
                Text("Du siehst vorher jedes Album und kannst alles rückgängig machen.")
                    .font(.subheadline)
                    .foregroundStyle(.noteText)
                    .fixedSize(horizontal: false, vertical: true)
                // The preview comes first: "ansehen" with its arrow (A159 point 20); its button says what is free
                // ("Die ersten 3 jetzt kostenlos anlegen"). VoiceOver says how many the photos above show.
                Button(action: onStart) {
                    HStack(spacing: Theme.Spacing.xs) {
                        Text("Alben ansehen")
                        Image(systemName: "chevron.right")
                            .font(.footnote.weight(.semibold))
                            .accessibilityHidden(true)
                    }
                }
                .buttonStyle(CardActionButtonStyle())
                .environment(\.cardActionFillsWidth, true)
                .padding(.top, Theme.Spacing.s)
                .accessibilityLabel(Text("\(set.count) \(set.count.formatted()) Alben ansehen"))
                .accessibilityInputLabels([Text("Alben ansehen")])
                .accessibilityIdentifier("starterSet.create")
            }
            .padding(.horizontal, Theme.Spacing.l)
            .padding(.top, Theme.Spacing.m)
            .padding(.bottom, Theme.Spacing.l)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.card, in: shape)
        // White on light grey is only 1.1:1; with Increase Contrast the card gets an edge (as `Card`).
        .overlay {
            if contrast == .increased {
                shape.strokeBorder(Color(uiColor: .separator), lineWidth: 1)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("startPage.starterSet")
    }
}

/// Nothing is open: one calm card that says why instead of empty rows ("Alles erledigt", "Wird
/// neu berechnet", "Noch keine Vorschläge"). Read as one element; the way to what is decided is
/// "Weitere Alben" under it.
struct StartQuietCard: View {
    var title: Text
    var symbol: String
    var text: Text

    var body: some View {
        Card {
            Label { title } icon: { Image(systemName: symbol) }
                .font(.headline)
            text
                .font(.subheadline)
                .foregroundStyle(.noteText)
                .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
    }
}

/// "Weitere Alben": the one line to every suggestion the page does not show itself (A159, point 2), with how many of them
/// are open, the only number of suggestions on the page (point 1). Countries, places, months, screenshots and the other
/// areas are in its list, also what is decided or set aside with "Nicht jetzt". A row like the system's lists: the symbol,
/// the words, the number at the end, the chevron; at the accessibility text sizes the words go below.
struct StartMoreAlbumsRow: View {
    var more: StartPage.MoreAlbums
    var onOpen: () -> Void
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous)
        Button(action: onOpen) {
            Group {
                if typeSize.isAccessibilitySize {
                    VStack(alignment: .leading, spacing: Theme.Spacing.s) {
                        HStack {
                            IconTile(systemName: "rectangle.stack", tint: Theme.accent)
                            Spacer(minLength: Theme.Spacing.s)
                            count
                            chevron
                        }
                        words
                    }
                } else {
                    HStack(spacing: Theme.Spacing.m) {
                        IconTile(systemName: "rectangle.stack", tint: Theme.accent)
                        words
                        Spacer(minLength: Theme.Spacing.s)
                        count
                        chevron
                    }
                }
            }
            .padding(.horizontal, Theme.Spacing.l)
            .padding(.vertical, Theme.Spacing.m)
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            .contentShape(shape)
        }
        .buttonStyle(RingCardRowButtonStyle())
        .background(Theme.card, in: shape)
        .clipShape(shape)
        // White on light grey is only 1.1:1; with Increase Contrast the row gets an edge (as `Card`).
        .overlay {
            if contrast == .increased {
                shape.strokeBorder(Color(uiColor: .separator), lineWidth: 1)
                    .allowsHitTesting(false)
            }
        }
        // "Weitere Alben, 24 Vorschläge"; Voice Control knows the line by its words.
        .accessibilityLabel(spoken)
        .accessibilityInputLabels([Text("Weitere Alben")])
        .accessibilityIdentifier("startPage.all.more")
    }

    private var spoken: Text {
        let name = Text("Weitere Alben")
        if more.rebuilding {
            let now = Text("Wird neu berechnet")
            return Text("\(name), \(now)")
        }
        return more.openCount > 0 ? Text("\(name), \(more.openCount) \(more.openCount.formatted()) Vorschläge") : name
    }

    private var words: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("Weitere Alben")
                .font(.body.weight(.semibold))
                .foregroundStyle(Color.primary)
            if more.rebuilding {
                Text("Wird neu berechnet")
                    .font(.footnote)
                    .foregroundStyle(.noteText)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    @ViewBuilder
    private var count: some View {
        if more.openCount > 0 {
            Text(more.openCount.formatted())
                .font(.body)
                .foregroundStyle(.noteText)
                .monospacedDigit()
        }
    }

    private var chevron: some View {
        Image(systemName: "chevron.right")
            .font(.footnote.weight(.semibold))
            .foregroundStyle(.tertiary)
            .accessibilityHidden(true)
    }
}
