import Foundation
import Testing
import AlbumistTestSupport

/// What the open suggestion and the list's cards show and say (review B of design wave 1:
/// findings 5, 6, 7 and 12, and the note on a card's button while the list selects). The views
/// run only on a Mac; these guards read their code.
@Suite("Suggestion page and cards: what they show and say")
struct SuggestionPageWordsTests {
    static let views = "App/Albumist/Views/ProposalViews.swift"
    static let labels = "App/Albumist/Views/Proposal/ProposalCardLabels.swift"

    /// The body of the declarations `path` (outermost first) in `file`, without its comments,
    /// its strings as written.
    static func body(_ path: [String], in file: String) throws -> String {
        let source = try AppSource.read(file)
        let body = try #require(AppSource.body(of: path, in: source), "\(file): no \(path.joined(separator: " › "))")
        return AppSource.code(body, keepStrings: true)
    }

    /// Review B, 5: under a two-line name a card has one line for its status, so the line with
    /// the lock and "Persönlicher Inhalt" comes first and the count below it is what gets cut.
    /// VoiceOver hears the status in words (`ProposalCardText.spokenStatus`), never the lock's
    /// symbol, wherever the line is shown (the cards read "name, status").
    @Test func personalContentIsTheLineThatStays() throws {
        let subtitle = try Self.body(["var styledSubtitle: Text"], in: Self.labels)
        #expect(subtitle.contains(#"let count = Text(verbatim: "\n" + subtitleParts[0])"#), "the count is not on the line below")
        #expect(subtitle.contains(#"shown = Text("\(marked)\(count)")"#), "the lock line is not first")
        #expect(!subtitle.contains(#"Text(verbatim: subtitleParts[0] + "\n")"#), "the count still comes first")
        #expect(subtitle.contains("return shown.accessibilityLabel(Text(verbatim: spokenStatus))"),
                "VoiceOver reads the status line as drawn, with the lock's symbol")
    }

    /// Review B, 6: VoiceOver may read the page's bar before its header (the scroll view is a
    /// container of its own), so each button says what it acts on: its words with the album's
    /// name, as the cards' buttons do. Voice Control knows it by its words too; "Namen
    /// eingeben" names the field it acts on and keeps its words.
    @Test func theBarSaysWhatItActsOn() throws {
        let main = try Self.body(["private func primaryButton("], in: Self.views)
        // Where the preview comes first, it says so with the album's name (A159 point 20), in both bars.
        #expect(main.contains("let named = spokenMain(card)"))
        let spoken = try Self.body(["private func spokenMain("], in: Self.views)
        #expect(spoken.contains(#"previewFirst(card) ? Text("Vorschau für „\(card.title)“ ansehen") : card.spokenMainAction ?? Text(primaryTitle(card))"#))
        let tripBar = try Self.body(["private func tripBar("], in: Self.views)
        #expect(tripBar.contains("TripPageBar(album: tripAlbum(card)"))
        let album = try Self.body(["private func tripAlbum("], in: Self.views)
        #expect(album.contains("spoken: runs ?? spokenMain(card), named: word"), "\(album)")
        #expect(album.contains("opensPreview: runs == nil && previewFirst(card)"), "\(album)")
        #expect(main.contains(".accessibilityLabel(spoken)"))
        #expect(main.contains(".accessibilityInputLabels([Text(word), named])"))
        let notNow = try Self.body(["private func notNowButton("], in: Self.views)
        #expect(notNow.contains(".accessibilityLabel(card.spokenNotNow)"))
        #expect(notNow.contains(#".accessibilityInputLabels([Text("Nicht jetzt"), card.spokenNotNow])"#))

        let words = try Self.body(["var spokenMainAction: Text?"], in: Self.labels)
        let named = [
            #"Text("Album für „\(title)“ auswählen")"#,
            #"Text("Album „\(name)“ anlegen")"#,
            #"Text("„\(name)“ um \(missing) \(missing.formatted()) Fotos ergänzen")"#,
            #"Text("Album „\(name)“ so lassen")"#,
            #"Text("Album „\(from)“ umbenennen")"#,
            #"Text("Album „\(name)“ verschieben")"#,
        ]
        for text in named {
            #expect(words.contains(text), "the main button does not say \(text)")
        }
        let squeezed = words.filter { !$0.isWhitespace }
        #expect(squeezed.contains("case.needsName:returnnil"), "\"Namen eingeben\" got other words")
        let notNowWords = try Self.body(["var spokenNotNow: Text"], in: Self.labels)
        #expect(notNowWords.contains(#"Text("Nicht jetzt: „\(title)“")"#))
    }

    /// The bar's spoken words are in the catalog with English, and "1 Foto" or "12 Fotos" by
    /// plural in both languages.
    @Test func theBarsWordsAreInTheCatalog() throws {
        let catalog = try StringCatalogTests.catalog()
        let keys = ["Album für „%@“ auswählen", "Album „%@“ anlegen", "„%@“ um %lld %@ Fotos ergänzen",
                    "Album „%@“ so lassen", "Album „%@“ umbenennen", "Album „%@“ verschieben", "Nicht jetzt: „%@“"]
        for key in keys {
            let entry = try #require(catalog[key], "\(key) is not in the catalog")
            #expect(StringCatalogTests.localization(entry, "en") != nil, "\(key) has no English")
        }
        let count = try #require(catalog["„%@“ um %lld %@ Fotos ergänzen"])
        for language in ["de", "en"] {
            let substitutions = StringCatalogTests.localization(count, language)?["substitutions"] as? [String: [String: Any]]
            #expect(StringCatalogTests.hasPluralForms(substitutions?["photos"]), "\(language): no plural for the count")
        }
    }

    /// Review B, 7: the button styles grow only with their words, not with the height the bar
    /// offers, so "Nicht jetzt" stayed one line high, at the top, beside "1.354 Fotos ergänzen"
    /// on two lines. Each word is measured and both get the taller one's height; both buttons
    /// sit centred on the bar.
    @Test func bothBarButtonsAreAsTallAsTheTaller() throws {
        let place = try Self.body(["struct ActionBarLayout", "func placeSubviews("], in: Self.views)
        #expect(place.components(separatedBy: "y: bounds.midY), anchor: .leading").count == 3, "the buttons are not centred on the bar")
        #expect(!place.contains(".topLeading"))
        let main = try Self.body(["private func primaryButton("], in: Self.views)
        let notNow = try Self.body(["private func notNowButton("], in: Self.views)
        #expect(main.contains("action: { barWords.main = $0 }"))
        #expect(notNow.contains("action: { barWords.notNow = $0 }"))
        for button in [main, notNow] {
            #expect(button.contains(".frame(minHeight: beside ? barWords.tallest : nil)"))
        }
        // Side by side only: stacked at the accessibility sizes, each keeps its own height.
        let bar = try Self.body(["private func actionBar("], in: Self.views)
        #expect(bar.contains("notNowButton(card, beside: true)") && bar.contains("primaryButton(card, beside: true)"))
        #expect(bar.contains("primaryButton(card, beside: false)") && bar.contains("notNowButton(card, beside: false)"))
    }

    /// At the accessibility text sizes the bar held both buttons, one above the other: on the
    /// small iPhone at the largest size they took 267 of its 667 points, and the page opened
    /// with a strip of its cover and the pill but without the album's name (UI run 44852630315,
    /// "xxxl suggestion detail"). As in the preview's bar (`PlanReviewView.compactBar`, P3-05),
    /// the bar keeps only the main button, in reach without scrolling; "Nicht jetzt" follows
    /// what the page says about the album, before its photos. Where full access is missing, the
    /// bar keeps "Nicht jetzt" alone, as before, and the page has no second one.
    @Test func atTheAccessibilitySizesTheBarHoldsOnlyTheMainButton() throws {
        let bar = try Self.body(["private func actionBar("], in: Self.views)
        let large = try #require(bar.range(of: "} else if typeSize.isAccessibilitySize {"), "no branch for the accessibility sizes")
        let rest = bar[large.upperBound...]
        let branch = String(rest[..<(rest.range(of: "} else {")?.lowerBound ?? rest.endIndex)])
        #expect(branch.contains("primaryButton(card, beside: false)"))
        #expect(!branch.contains("notNowButton("), "both buttons are still in the bar at the accessibility sizes")
        let page = try Self.body(["struct ProposalDetailView", "var body: some View"], in: Self.views)
        // Not while photos are picked: the bar is gone then too.
        let inPage = try #require(page.range(of: "if typeSize.isAccessibilitySize && !needsFullAccess && !selecting {"),
                                  "\"Nicht jetzt\" is not in the page at the accessibility sizes")
        let own = page[inPage.upperBound...].prefix(400)
        #expect(own.contains("if !isTrip {") && own.contains("notNowButton(card, beside: false)"), "\(own)")
        // A trip that plays keeps its film in the bar (`TripPageBar`); its album is here, "Nicht jetzt" in the page's menu.
        #expect(own.contains("} else if playsAsFilm {") && own.contains("tripAlbum(card).inPage"), "\(own)")
        let tripBar = AppSource.code(try AppSource.read("App/Albumist/Views/TripPageBar.swift"), keepStrings: true)
        let alone = try #require(AppSource.body(of: "if plays && typeSize.isAccessibilitySize", in: tripBar), "the film alone in the bar")
        #expect(alone.contains("film") && !alone.contains("TripAlbumButton("), "\(alone)")
        // After what the page says about the album, before its photos.
        let album = try #require(page.range(of: "albumCard"))
        let photos = try #require(page.range(of: "ProposalPhotosView("))
        #expect(album.upperBound < inPage.lowerBound && inPage.upperBound < photos.lowerBound)
    }

    /// After photos were picked and taken out (or "Fertig"), the page's own bar ("Nicht jetzt"
    /// and the filled button) is in reach again: the system's bottom bar that held "N aus
    /// Vorschlag entfernen" is shown only while photos are picked. Without it the empty bar stayed
    /// over the page's bar (UI runs 45567033486 and 45603459548: "Nicht jetzt" there, drawn, and
    /// not hittable).
    @Test func theBottomBarIsShownOnlyWhilePhotosArePicked() throws {
        let page = try Self.body(["struct ProposalDetailView", "var body: some View"], in: Self.views)
        #expect(page.contains(".toolbarVisibility(selecting ? .visible : .hidden, for: .bottomBar)"), "\(page)")
        let inset = try #require(page.range(of: ".safeAreaInset(edge: .bottom, spacing: 0) {"))
        #expect(page[inset.upperBound...].prefix(40).contains("if !selecting {"))
    }

    /// Review B, 12: back from its own preview, the page closes only when that preview's plan
    /// ran, not when any plan ended meanwhile (one started on another tab).
    @Test func onlyItsOwnPreviewsRunClosesThePage() throws {
        let page = try Self.body(["struct ProposalDetailView", "var body: some View"], in: Self.views)
        #expect(!page.contains("if showsDirect && finished != nil { applied = true }"))
        #expect(page.contains("if showsDirect, let finished, finished.id == directPlan?.plan.id { applied = true }"))
    }

    /// While the list selects, a tap ticks the card and its button waits: disabled, so nothing reaches it (review B,
    /// smaller notes). A card the list can tick shows in the button's place whether it is ticked, a sign that takes no
    /// touch and that VoiceOver skips (the tick on the photo ticks); before, the button stood there unseen and left an
    /// empty band under every card (Fuchs' iPhone, 16.12.2026, Z237). The card keeps its size: nothing moves.
    @Test func aCardsButtonWaitsWhileTheListSelects() throws {
        let card = try Self.body(["private struct ProposalListCard", "private var cardAction: some View"], in: Self.views)
        #expect(card.contains("if selectable {"), "\(card)")
        #expect(card.contains("selectionState"), "\(card)")
        #expect(card.contains(".disabled(selecting)"), "\(card)")
        #expect(!card.contains(".opacity("), "the button's place stood empty: \(card)")
        let state = try Self.body(["private struct ProposalListCard", "private var selectionState: some View"], in: Self.views)
        #expect(state.contains(#"Label(isSelected ? "Ausgewählt" : "Auswählen", systemImage: isSelected ? "checkmark.circle.fill" : "circle")"#),
                "\(state)")
        #expect(state.contains(".buttonStyle(CardActionButtonStyle())"), "\(state)")
        #expect(state.contains(".allowsHitTesting(false)") && state.contains(".accessibilityHidden(true)"), "\(state)")
    }
}
