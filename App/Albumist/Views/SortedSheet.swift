import SwiftUI
import AlbumistCore
import AlbumistEngine

/// What "sortiert" means, in two lines and in full (decision 8A).
struct WhatSorted {
    var short: Text
    var full: Text

    /// In all the travel albums the photo belongs in while "Reisen" and "Länder und Orte" count
    /// (`SortedCountCard.namesTravelAlbums`), else in all the albums it belongs in that count. Words
    /// checked by a German teacher for Fuchs (Z265, `z265-sortiert/DEUTSCHLEHRER.md`,
    /// `SortedMeaningSourceTests`). Also the screen images' (`ScreenImageTests`, "sorted").
    static func meaning(travel: Bool) -> WhatSorted {
        WhatSorted(
            short: travel ? Text("Sortiert heißt: in allen Reisealben, in die das Foto gehört.")
                : Text("Sortiert heißt: in allen Alben, in die das Foto gehört und die zählen."),
            full: Text("""
                Ein Foto ist sortiert, wenn es in allen Alben liegt, in die es gehört. Ein Foto deiner Romreise 2024 \
                gehört zum Beispiel in die Alben „Rom 2024“ und „Rom“. Liegt es erst in einem davon, ist es teilweise sortiert. \
                Welche Alben zählen, wählst du in den Einstellungen unter „Zählt als sortiert“. \
                Fotos, die in keines dieser Alben gehören, zählen gar nicht mit.
                """))
    }
}

/// The words of the sorted count, for the ring's row in the settings and the sheet "Sortiert" behind it.
@MainActor
struct SortedWords {
    var model: AppModel

    /// What the ring counts (`SortedCountCard.subject`): "Reisefotos sortiert" while only
    /// "Reisen" and "Länder und Orte" count, else "Fotos sortiert"; with the trial year
    /// "Reisefotos aus 2026 sortiert".
    var subject: Text {
        switch SortedCountCard.subject(settings: model.settings, scope: model.analysisScope) {
        case .travelPhotos(let year):
            if let year { return Text("Reisefotos aus \(String(year)) sortiert") }
            return Text("Reisefotos sortiert")
        case .photos(let year):
            if let year { return Text("Fotos aus \(String(year)) sortiert") }
            return Text("Fotos sortiert")
        }
    }

    /// "Was heißt sortiert?" at the ring (decision 8A): two lines, the rest behind "Mehr erfahren".
    var meaning: WhatSorted {
        WhatSorted.meaning(travel: SortedCountCard.namesTravelAlbums(settings: model.settings))
    }

    var areas: String {
        // Quoted, so "Länder und Orte" and "Reisen" do not read as one list of three.
        let open = Locale.current.quotationBeginDelimiter ?? "\"", close = Locale.current.quotationEndDelimiter ?? "\""
        // Only the main areas that are on count (`SortedCountCard.countedAreas`): the start can
        // turn "Länder und Orte" and "Reisen" off while they stay main areas (P3-03).
        let counted = SortedCountCard.countedAreas(model.settings)
        let names = OrganizationArea.available.filter { counted.contains($0) }
            .map { open + String(localized: $0.titleResource) + close }
        // Only photos the main areas apply to count, so the total is smaller than the library
        // (device test 15.11.: "141 von 5.737 sortiert" next to "14.351 von 14.352 Fotos analysiert").
        // The areas by name, no word of their own: the setting is "Zählt als sortiert" (P3-09).
        return String(localized: "Gezählt werden nur Fotos, die zu \(names.formatted(.list(type: .and))) passen.")
    }

    /// Every photo the ring leaves out, each in one group (`SortedCountCard.NotCounted`): with
    /// the ring's total they are the photos of "Alle 246 Fotos analysiert" in the sheet
    /// "Analyse". Before, home and "kein eigenes Album" were said, and the photos without a place
    /// nowhere, so "82 von 176 sortiert" and "57 Fotos von zu Hause" did not add up to 246
    /// (P3-03). Since home no longer counts for "Länder und Orte", the total shrank without a
    /// word (review of the sorted count, 16.11.). In the core's order (`NotCounted.groups`): the
    /// one group said with a relative clause comes last, where the period closes it.
    func notCounted(_ notCounted: SortedCountCard.NotCounted, besidesRing: Bool) -> String? {
        var parts: [String] = []
        for group in notCounted.groups {
            switch group {
            case .home(let n):
                parts.append(String(localized: "\(n) \(n.formatted()) Fotos von zu Hause"))
            case .noMainArea(let n, let isNoPlace):
                // No place, a screenshot; with "Reisen" as the only main area also photos from home.
                if isNoPlace {
                    parts.append(String(localized: "\(n) \(n.formatted()) Fotos ohne Ort"))
                } else {
                    parts.append(String(localized: "\(n) \(n.formatted()) Fotos außerhalb dieser Bereiche"))
                }
            case .ignored(let n):
                // Ignored photos are neither sorted nor open, so they leave the ring (Fuchs 18.11.):
                // said here, so a total that shrinks after "Ignorieren" has its reason on screen.
                // With "Nur 2026" the ring counts the ignored photos of that year only ("Ignoriert"
                // in the library holds all of them).
                if case .year(let year) = model.analysisScope {
                    parts.append(String(localized: "\(n) \(n.formatted()) ignorierte Fotos aus \(String(year))"))
                } else {
                    parts.append(String(localized: "\(n) \(n.formatted()) ignorierte Fotos"))
                }
            case .excluded(let n):
                // Excluded from the analysis (no switch in the app today): only when there are some.
                parts.append(String(localized: "\(n) \(n.formatted()) ausgeschlossene Fotos"))
            case .noAlbum(let n):
                parts.append(String(localized: "\(n) \(n.formatted()) Fotos, für die sich kein eigenes Album lohnt"))
            }
        }
        guard !parts.isEmpty else { return nil }
        let list = parts.formatted(.list(type: .and))
        return besidesRing ? String(localized: "Außerdem nicht mitgezählt: \(list).")
            : String(localized: "Nicht mitgezählt: \(list).")
    }
}

/// "Sortiert" (the ring's row opens it): the ring and its numbers, one line on what "sortiert"
/// means with the rest behind "Mehr erfahren" (the photos sorted in part, the areas that count,
/// every photo the ring leaves out, P3-03; I-02, Fuchs' iPhone 2.12.: "unverständlich und zu
/// viel"), the note on a count made anew, and the way to change what counts (`onChange`: the settings below this sheet).
struct SortedSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @ScaledMetric(relativeTo: .title) private var ringSide: CGFloat = 84
    /// Nil while the number is being counted again (the sheet stays open meanwhile).
    var ring: SortedCountCard.Ring?
    var subject: Text
    var explanation: WhatSorted
    var areas: String
    var notCounted: String?
    /// "Was zählt, ändern": the sheet goes, and the settings show "Zählt als sortiert".
    var onChange: () -> Void

    var body: some View {
        NavigationRoot {
            ScrollView {
                VStack(alignment: .leading, spacing: Theme.Spacing.l) {
                    numbers
                    if let note = model.recountNote {
                        // The hold for the labels ended lower than it held
                        // (`RecountState.LowerNote`): said once, so the lower number is not
                        // read as one going back.
                        VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                            Text("""
                                Neu gezählt: Zuvor waren es \(note.held.formatted()) sortiert. \
                                Die neue Zahl zählt alles, was sich seitdem geändert hat, \
                                etwa Fotos mit Themen oder Dokumenten, die jetzt auch ein passendes Album brauchen.
                                """)
                                .font(.subheadline)
                                .foregroundStyle(.noteText)
                                .monospacedDigit()
                                .fixedSize(horizontal: false, vertical: true)
                                .accessibilityIdentifier("overview.recountNote")
                            Button {
                                model.dismissRecountNote()
                            } label: {
                                // 44 pt to tap on the label, where the button takes the tap;
                                // leading as the note, so nothing moves (review S3 of H14).
                                Text("OK")
                                    .frame(minWidth: 44, minHeight: 44, alignment: .leading)
                                    .contentShape(Rectangle())
                            }
                            .font(.subheadline)
                            .accessibilityLabel("Hinweis zur neuen Zahl ausblenden")
                            .accessibilityIdentifier("overview.recountNote.ok")
                        }
                    }
                    // One line on what "sortiert" means, the numbers behind "Mehr erfahren" (I-02,
                    // Fuchs' iPhone 2.12.: "unverständlich und zu viel"; decision 8A).
                    LearnMore(short: explanation.short, full: explanation.full, title: Text("Was heißt sortiert?"),
                              details: details)
                    if let interrupted = model.interruptedPlan {
                        // The unfinished run counts only once the user has decided on the page
                        // (unknown is not done), so "0 sortiert" next to "39 of 61 steps" is
                        // explained. Named with the card's own words ("Anlegen wurde
                        // unterbrochen", P3-09): in a sheet nothing is "oben" (second review).
                        Group {
                            if interrupted.reverts != nil {
                                Text("Das unterbrochene Rückgängigmachen zählt, sobald du auf der Karte „Rückgängig wurde unterbrochen“ entschieden hast.")
                            } else if !interrupted.removalSources.isEmpty {
                                Text("Das unterbrochene Entfernen zählt, sobald du auf der Karte „Entfernen wurde unterbrochen“ entschieden hast.")
                            } else {
                                Text("Das unterbrochene Anlegen zählt, sobald du auf der Karte „Anlegen wurde unterbrochen“ entschieden hast.")
                            }
                        }
                        .font(.subheadline)
                        .foregroundStyle(.noteText)
                        .fixedSize(horizontal: false, vertical: true)
                    }
                    Button("Was zählt, ändern") {
                        onChange()
                        dismiss()
                    }
                        .buttonStyle(CardActionButtonStyle())
                        .accessibilityIdentifier("sorted.settings")
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, Theme.Spacing.l)
                .padding(.bottom, Theme.Spacing.xl)
            }
            .navigationTitle("Sortiert")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Fertig") { dismiss() }
                        .accessibilityIdentifier("sorted.done")
                }
            }
        }
    }

    /// The numbers behind "Mehr erfahren": the photos sorted in part, the areas that count and
    /// every photo the ring leaves out (P3-03).
    private var details: [Text] {
        var lines: [Text] = []
        if let partially = ring?.partially, partially > 0 {
            // Photos already in a matching album for one main area but not yet for the other
            // count as partly sorted; without this line the ring looked too low (device test
            // 15.11.: 157 sorted, 1,199 partly).
            lines.append(Text("""
                \(partially) \(partially.formatted()) Fotos sind teilweise sortiert: \
                Sie liegen schon in einem passenden Album, aber noch nicht in allen.
                """))
        }
        lines.append(Text(areas))
        if let notCounted { lines.append(Text(notCounted)) }
        return lines
    }

    @ViewBuilder
    private var numbers: some View {
        if let ring {
            AdaptiveStack(verticalAlignment: .center, spacing: Theme.Spacing.l) {
                ProgressRing(fraction: ring.fraction)
                    .frame(width: min(ringSide, 150), height: min(ringSide, 150))
                VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                    Text("\(ring.fully.formatted()) von \(ring.total.formatted())")
                        .font(.title2.weight(.bold))
                        .monospacedDigit()
                    subject
                        .font(.subheadline)
                        .foregroundStyle(.noteText)
                }
                .fixedSize(horizontal: false, vertical: true)
            }
        } else {
            Text("Wird neu gezählt")
                .font(.headline)
        }
    }
}

extension SortedSheet {
    /// With the numbers as they stand (nil ring: counted again just now).
    init(model: AppModel, onChange: @escaping () -> Void) {
        let words = SortedWords(model: model)
        let ring: SortedCountCard.Ring? = if case .ring(let ring) = model.sortedCount { ring } else { nil }
        self.init(ring: ring, subject: words.subject, explanation: words.meaning, areas: words.areas,
                  notCounted: ring.flatMap { words.notCounted($0.notCounted, besidesRing: true) }, onChange: onChange)
    }
}
