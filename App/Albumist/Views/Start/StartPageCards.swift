import SwiftUI
import AlbumistCore
import AlbumistEngine

// The start page's cards beside the suggestions' own (`StartSections`): the title of "Vorschläge", "Dein
// Startpaket", the areas as lines, the calm card when nothing is open, and the row "Alle Vorschläge" at the end.

/// The title of the part "Vorschläge" under the trips (draft 1 of A95): what the albums are for, since the page above
/// is about the trips.
struct StartSuggestionsHeader: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            // Draft A „Plakat“ (E30-84, critique 1, D-17): the albums as one block "Alben in Fotos" under the trips.
            if DesignDraftStore.shared.current == .a {
                StartSectionHeader(title: Text("Alben in Fotos"))
            } else {
                StartSectionHeader(title: Text("Vorschläge"))
                Text("Alben für alles andere: Orte, Monate, Screenshots und mehr")
                    .font(.subheadline)
                    .foregroundStyle(.noteText)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
        .accessibilityIdentifier("startPage.suggestions")
    }
}

/// Every area besides the trips and "Länder und Orte" as one line of a list (draft 1 of A95, critique 1, M6): its
/// symbol, its name, the number of its open suggestions and the chevron; a line opens the area's list, as "Alle
/// anzeigen" of its row did. The part stays as high whatever the number of suggestions. At the accessibility text
/// sizes the number goes under the name.
struct StartAreaLines: View {
    var lines: [StartPage.AreaLine]
    var identifier: (OrganizationArea) -> String
    var onOpen: (OrganizationArea) -> Void
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous)
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(lines.enumerated()), id: \.element.area) { index, line in
                if index > 0 {
                    Divider().padding(.leading, Theme.Spacing.l + 36 + Theme.Spacing.m)
                }
                row(line)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.card, in: shape)
        .clipShape(shape)
        // White on light grey is only 1.1:1; with Increase Contrast the list gets an edge (as `Card`).
        .overlay {
            if contrast == .increased {
                shape.strokeBorder(Color(uiColor: .separator), lineWidth: 1)
                    .allowsHitTesting(false)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("startPage.areaLines")
    }

    private func row(_ line: StartPage.AreaLine) -> some View {
        Button { onOpen(line.area) } label: {
            HStack(spacing: Theme.Spacing.m) {
                IconTile(systemName: line.area.symbol, tint: line.area.tint)
                if typeSize.isAccessibilitySize {
                    VStack(alignment: .leading, spacing: 2) {
                        name(line)
                        count(line)
                    }
                    Spacer(minLength: Theme.Spacing.s)
                } else {
                    name(line)
                    Spacer(minLength: Theme.Spacing.s)
                    count(line)
                }
                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.tertiary)
                    .accessibilityHidden(true)
            }
            .padding(.horizontal, Theme.Spacing.l)
            .padding(.vertical, Theme.Spacing.s)
            .frame(maxWidth: .infinity, minHeight: 52, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(RingCardRowButtonStyle())
        // "Jahre und Monate, 24 Vorschläge"; Voice Control knows the line by its name.
        .accessibilityLabel(Text("\(Text(line.area.title)), \(line.openCount) \(line.openCount.formatted()) Vorschläge"))
        .accessibilityInputLabels([Text(line.area.title)])
        .accessibilityIdentifier(identifier(line.area))
    }

    private func name(_ line: StartPage.AreaLine) -> some View {
        Text(line.area.title)
            .font(.body)
            .foregroundStyle(Color.primary)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func count(_ line: StartPage.AreaLine) -> some View {
        Text(line.openCount.formatted())
            .font(.body)
            .foregroundStyle(.noteText)
            .monospacedDigit()
    }
}

/// "Dein Startpaket" (draft E1): the photos of its best albums, what it is, and its button, tinted as the cards'
/// (draft 1 of A95: the page's main button is "Film abspielen" on the big trip, or what needs the user first). Its
/// preview shows every album before anything is made.
struct StarterSetCard: View {
    @Environment(AppModel.self) private var model
    @Environment(\.colorSchemeContrast) private var contrast
    var set: [AlbumProposal]
    var onStart: () -> Void

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Theme.Radius.largeCard, style: .continuous)
        VStack(alignment: .leading, spacing: 0) {
            // One cover per album, best first; tiles whose photo is not sharp try the ones after.
            StarterSetMosaic(ids: set.compactMap { model.proposalCoverIDs(for: $0).first })
                .padding(.horizontal, Theme.Spacing.m)
                .padding(.top, Theme.Spacing.m)
            VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                // Draft A „Plakat“ (E30-84, critique 1, K8): what the albums are made of, and that each shows first.
                let poster = DesignDraftStore.shared.current == .a
                (poster ? Text("Deine ersten Alben") : Text("Dein Startpaket"))
                    .font(.title3.weight(.bold))
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
                (poster ? posterSentence : Text("Die \(set.count) besten Alben aus deiner Mediathek. Du siehst vorher genau, was passiert."))
                    .font(.subheadline)
                    .foregroundStyle(.noteText)
                    .fixedSize(horizontal: false, vertical: true)
                // The preview comes first: "ansehen" with its arrow (A159 point 20); its button says what is free
                // ("Die ersten 3 jetzt kostenlos anlegen").
                Button(action: onStart) {
                    HStack(spacing: Theme.Spacing.xs) {
                        Text("\(set.count) \(set.count.formatted()) Alben ansehen")
                        Image(systemName: "chevron.right")
                            .font(.footnote.weight(.semibold))
                            .accessibilityHidden(true)
                    }
                }
                .buttonStyle(CardActionButtonStyle())
                .environment(\.cardActionFillsWidth, true)
                .padding(.top, Theme.Spacing.s)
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

    /// Draft A „Plakat“ (E30-84, critique 1, K8): what the albums are made of where the set holds only trips and places,
    /// else today's words (`AppModel.starterSet` fills up with the other areas).
    private var posterSentence: Text {
        guard set.allSatisfy({ $0.kind.area == .trips || $0.kind.area == .places }) else {
            return Text("Die \(set.count) besten Alben aus deiner Mediathek. Du siehst vorher genau, was passiert.")
        }
        return Text("Aus deinen besten Reisen und Orten werden \(set.count) Alben in Fotos. Du siehst vorher jedes Album und kannst alles rückgängig machen.")
    }
}

/// Nothing is open: one calm card that says why instead of empty rows ("Alles erledigt", "Wird
/// neu berechnet", "Noch keine Vorschläge"). Read as one element; the way to every suggestion is
/// "Alle Vorschläge" at the end of the page.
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

/// "Alle Vorschläge" at the end of the page (second review of the start page): the way to every
/// suggestion, also those of an area without an open one, a single one and those set aside with
/// "Nicht jetzt"; with their number and what the area list said before ("12 davon in deinen
/// Alben", "Wird neu berechnet"). A row like the system's lists: the symbol, the words, the
/// number at the end, the chevron; at the accessibility text sizes the words go below.
struct StartAllSuggestionsRow: View {
    var all: StartPage.AllSuggestions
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
        .accessibilityIdentifier("startPage.allSuggestions")
    }

    private var words: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("Alle Vorschläge")
                .font(.body.weight(.semibold))
                .foregroundStyle(Color.primary)
            Group {
                if all.rebuilding {
                    Text("Wird neu berechnet")
                } else if all.inYourAlbums > 0 {
                    // The area list's words before design wave 1.
                    Text("\(all.inYourAlbums) davon in deinen Alben")
                }
            }
            .font(.footnote)
            .foregroundStyle(.noteText)
            .monospacedDigit()
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private var count: some View {
        Text(all.total.formatted())
            .font(.body)
            .foregroundStyle(.noteText)
            .monospacedDigit()
    }

    private var chevron: some View {
        Image(systemName: "chevron.right")
            .font(.footnote.weight(.semibold))
            .foregroundStyle(.tertiary)
            .accessibilityHidden(true)
    }
}
