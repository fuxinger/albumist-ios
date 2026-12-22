import SwiftUI
import AlbumistCore

/// Under a photo opened from the search: why it was found and in which album it is (Fuchs' iPhone 17.12.2026: "Mehr Infos wenn
/// ich ein Foto nach einer Suche aufrufe"), on the solid ground of the photo view's other notes; the title above says where
/// and when. The search's words as understood ("Hunde · Italien · 2023"), so a corrected typo or "letzte Woche" shows what it
/// became. The text grows up to the first accessibility size, as the bars at the bottom of a page do, so the photo stays in
/// view; a long press shows it large.
struct FoundPhotoNote: View {
    /// The terms every hit matches (`SearchResult.reasons`); none after a search that only leaves photos out ("ohne Hund").
    var reasons: [SearchToken]
    var albums: [String]

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            if !reasons.isEmpty {
                line("magnifyingglass", Text(verbatim: reasons.map(Self.words).joined(separator: " · ")))
            }
            line("rectangle.stack", albumLine)
        }
        .font(.subheadline)
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, Theme.Spacing.l)
        .padding(.vertical, Theme.Spacing.m)
        .floatingPanel(cornerRadius: 22)
        .padding(.horizontal, Theme.Spacing.l)
        .padding(.bottom, Theme.Spacing.s)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spoken)
        .accessibilityShowsLargeContentViewer { spoken }
        .accessibilityIdentifier("viewer.found")
    }

    private func line(_ symbol: String, _ words: Text) -> some View {
        Label {
            words.lineLimit(2)
        } icon: {
            Image(systemName: symbol).foregroundStyle(.noteText)
        }
    }

    private var albumLine: Text {
        albums.isEmpty ? Text("Noch in keinem Album") : Text(verbatim: albums.formatted(.list(type: .and)))
    }

    /// "Gefunden mit Hunde, Italien, 2023. Album: Italien 2023"
    private var spoken: Text {
        let titles = albums.formatted(.list(type: .and))
        let album = albums.isEmpty ? String(localized: "Noch in keinem Album") : String(localized: "Album: \(titles)")
        guard !reasons.isEmpty else { return Text(verbatim: album) }
        let terms = reasons.map(Self.words).joined(separator: ", ")
        let found = String(localized: "Gefunden mit \(terms)")
        return Text(verbatim: found + ". " + album)
    }

    /// The term, with the days a relative date stands for: "letzte Woche (2.–8. Nov. 2026)".
    private static func words(_ token: SearchToken) -> String {
        token.detail.map { "\(token.label) (\($0))" } ?? token.label
    }
}
