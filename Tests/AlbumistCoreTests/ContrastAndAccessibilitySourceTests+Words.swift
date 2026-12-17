import Foundation
import Testing
@testable import AlbumistCore
import AlbumistTestSupport

/// Design review A144, B1: the words of buttons, rows and the share picture, and what VoiceOver, Voice Control and
/// the largest text sizes get of them (`ContrastAndAccessibilitySourceTests`).
extension ContrastAndAccessibilitySourceTests {
    // MARK: D-67 Voice Control

    /// A button VoiceOver names otherwise than it reads ("<Reise> abspielen" for "Abspielen") is known to Voice Control
    /// by the words it shows: "Tippe auf Abspielen" (A144, D-67, as the start page's buttons already were).
    @Test func playButtonsAreKnownByTheirVisibleWords() throws {
        var found = 0
        for file in Self.appFiles {
            let code = try Self.code(file, keepStrings: true)
            for match in code.matches(of: /\.accessibilityLabel\([^\n]*abspielen/) {
                found += 1
                let chain = Self.chain(at: match.range.lowerBound, in: code)
                #expect(chain.contains(".accessibilityInputLabels(["), "\(file), line \(Self.line(of: match.range.lowerBound, in: code))")
            }
        }
        #expect(found >= 4, "\(found)")
        let play = try Self.code("App/Albumist/Map/World/WorldMapSheet+Play.swift", keepStrings: true)
        #expect(try Self.body(["func playButton("], in: play).contains(".accessibilityInputLabels([Text(\"Reise abspielen\")])"))
        #expect(try Self.body(["func rowPlayButton("], in: play)
            .contains(".accessibilityInputLabels([Text(\"Abspielen\"), Text(\"\\(trip.title) abspielen\")])"))
    }

    // MARK: D-68 Words broken inside

    /// At the accessibility sizes a button's symbol stands above its words, which then have the whole width and break
    /// only between words ("Film abspie-len", "Alle Län-der als Liste" before), and the atlas puts the word under its
    /// number where both do not fit in one line ("23 Coun-tries").
    @Test func wordsAreNotBrokenInsideAtTheLargestSizes() throws {
        let theme = try Self.code("App/Albumist/DesignSystem/Theme.swift")
        let label = try Self.body(["private struct WholeWordsLabel", "var body: some View"], in: theme)
        let stacked = /if\s+typeSize\.isAccessibilitySize\s*\{\s*VStack\(alignment: alignment, spacing: Theme\.Spacing\.xs\)\s*\{/
        #expect(label.contains(stacked) && label.contains(/configuration\.icon\s+configuration\.title\s*\}/), "\(label)")
        #expect(label.contains("Label(configuration)"), "\(label)")
        let travel = try Self.code("App/Albumist/Views/Start/StartTravel.swift", keepStrings: true)
        let play = try Self.body(["struct TravelHeroCard", "private func playButton("], in: travel)
        #expect(play.contains("Label { Text(\"Film abspielen\") } icon: { FilmPlayGlyph(locked: locked) }.labelStyle(WholeWordsLabelStyle())"),
                "\(play)")
        let sheet = try Self.code("App/Albumist/Map/World/WorldMapSheet.swift", keepStrings: true)
        let list = try #require(sheet.firstRange(of: "Label(\"Alle Länder als Liste\""))
        #expect(Self.chain(at: list.lowerBound, in: sheet).contains(".labelStyle(WholeWordsLabelStyle())"))
        // The main button with a symbol of its own (`FilmPlayGlyph`, A159 point 10); the one with a symbol's name hands on to it.
        let main = try Self.body(["func mainButton<Icon: View>("], in: try Self.code("App/Albumist/Map/World/WorldMapSheet+Play.swift"))
        #expect(main.contains(".labelStyle(WholeWordsLabelStyle())"), "\(main)")
        let atlas = try Self.code("App/Albumist/Views/Atlas.swift", keepStrings: true)
        let content = try Self.body(["struct AtlasContent", "var body: some View"], in: atlas)
        let oneLine = /HStack\([^)]*\)\s*\{\s*countryCount\(shown\.count\)\s*\}/
        let twoLines = /VStack\([^)]*\)\s*\{\s*countryCount\(shown\.count\)\s*\}/
        let fits = try #require(content.firstRange(of: "ViewThatFits(in: .horizontal) {"), "\(content)")
        let choices = String(content[fits.upperBound...])
        let first = try #require(choices.firstRange(of: oneLine), "\(choices)")
        let second = try #require(choices.firstRange(of: twoLines), "\(choices)")
        #expect(first.lowerBound < second.lowerBound, "\(choices)")
        let count = try Self.body(["struct AtlasContent", "private func countryCount("], in: atlas)
        #expect(count.contains(".lineLimit(1)"), "\(count)")
    }

    // MARK: D-69 Rows at the largest sizes

    /// The rows of "Alben" ("Verlauf und Rückgängig") start their lines at the leading edge: in the row's button they
    /// took its centred lines at the largest sizes (A144, D-69).
    @Test func albumRowsStartAtTheLeadingEdge() throws {
        let rows = try Self.code("App/Albumist/Views/Albums/AlbumRowsCard.swift")
        let words = try Self.body(["private func words("], in: rows)
        #expect(words.contains(".multilineTextAlignment(.leading)"), "\(words)")
    }

    // MARK: D-37 The share picture's preview

    static func atlas(year: Int? = nil, new: Set<String> = []) -> TravelAtlas {
        var atlas = TravelAtlas()
        atlas.countryCodes = ["IT", "FR", "ES", "JP", "US"]
        atlas.cityCount = 61
        atlas.tripCount = 48
        atlas.longestTripDays = 16
        atlas.favoriteTripCity = "Rom"
        atlas.year = year
        atlas.newCountryCodes = new
        return atlas
    }

    /// VoiceOver hears what would be shared, from the numbers the card shows, not only "Vorschau des Teilen-Bilds".
    @Test func thePreviewSaysWhatIsShared() {
        let german = Self.atlas().spokenShare(sortedPhotos: 1234, words: .german)
        #expect(german.hasPrefix("Mein Reise-Atlas: 5 Länder, "), "\(german)")
        for part in ["der Welt", "3 von 7 Kontinenten", "61 Städte", "48 Reisen", "16 Tage am Stück", "Lieblingsziel: Rom"] {
            #expect(german.contains(part), "\(part): \(german)")
        }
        let english = Self.atlas().spokenShare(sortedPhotos: 1234, words: .english)
        #expect(english.hasPrefix("My Travel Atlas: 5 Countries, "), "\(english)")
        for part in ["of the world", "3 of 7 continents", "61 Cities", "48 Trips", "16 days in a row", "Favorite destination: Rom"] {
            #expect(english.contains(part), "\(part): \(english)")
        }
        let year = Self.atlas(year: 2024, new: ["JP", "US"]).spokenShare(sortedPhotos: 0, words: .german)
        #expect(year.hasPrefix("Mein Reisejahr 2024: 5 Länder, davon 2 zum ersten Mal, "), "\(year)")
        #expect(!year.contains("der Welt"), "\(year)")
        var one = TravelAtlas()
        one.countryCodes = ["IT"]
        one.cityCount = 1
        one.tripCount = 1
        one.longestTripDays = 1
        let share = one.worldShare.formatted(TravelAtlas.worldShareStyle.locale(ProposalWords.german.locale))
        let spoken = one.spokenShare(sortedPhotos: 3, words: .german)
        #expect(spoken == "Mein Reise-Atlas: 1 Land, \(share) der Welt, 1 von 7 Kontinenten, 1 Stadt, 1 Reise", "\(spoken)")
        #expect(TravelAtlas().spokenShare(sortedPhotos: 1234, words: .german) == "Mein Reise-Atlas: 1.234 Fotos sortiert")
        #expect(TravelAtlas().spokenShare(sortedPhotos: 1234, words: .english) == "My Travel Atlas: 1,234 Photos sorted")
    }

    /// The preview keeps its name and says the numbers as its value, in the App's words.
    @Test func thePreviewOfTheSheetSaysTheNumbers() throws {
        let atlas = try Self.code("App/Albumist/Views/Atlas.swift", keepStrings: true)
        let sheet = try Self.body(["struct ShareCardSheet", "var body: some View"], in: atlas)
        #expect(sheet.contains(".accessibilityLabel(Text(\"Vorschau des Teilen-Bilds\"))"), "\(sheet)")
        #expect(sheet.contains(".accessibilityValue(Text(verbatim: atlas.spokenShare(sortedPhotos: sortedPhotos, words: Self.words)))"),
                "\(sheet)")
    }

    /// The words of the sentence are the card's, word for word in both languages (the catalog's English).
    @Test func thePreviewsWordsAreTheCatalogs() throws {
        let data = try Data(contentsOf: AppSource.root.appendingPathComponent("App/Albumist/Resources/Localizable.xcstrings"))
        let strings = try #require((try JSONSerialization.jsonObject(with: data) as? [String: Any])?["strings"] as? [String: Any])
        func english(_ key: String) -> String? {
            let entry = strings[key] as? [String: Any]
            let unit = ((entry?["localizations"] as? [String: Any])?["en"] as? [String: Any])?["stringUnit"] as? [String: Any]
            return unit?["value"] as? String
        }
        let pairs = ["Mein Reise-Atlas": "My Travel Atlas", "Mein Reisejahr %@": "My Travel Year %@", "Land": "Country",
                     "Länder": "Countries", "Stadt": "City", "Städte": "Cities", "Reise": "Trip", "Reisen": "Trips",
                     "Tage am Stück": "days in a row", "Lieblingsziel: %@": "Favorite destination: %@",
                     "Fotos sortiert": "Photos sorted"]
        for (german, words) in pairs {
            #expect(english(german) == words, "\(german)")
        }
    }

    // MARK: D-65 What it costs and what stays safe

    /// The sentences that say what something costs or that the photos stay safe stand at the text's own size and in
    /// its colour, not as small grey footnotes (A144, D-65; "Mit 62 brauche ich dafür die Brille").
    @Test func costAndSafetySentencesAreNotGreyFootnotes() throws {
        let review = try Self.code("App/Albumist/Views/PlanReviewView.swift", keepStrings: true)
        let free = try Self.body(["private func freeAlbumNote("], in: review)
        let promise = try Self.body(["private func promise("], in: review)
        let notes = try Self.body(["func applyNotes("], in: review)
        let travel = try Self.code("App/Albumist/Views/Start/StartTravel.swift", keepStrings: true)
        let films = try Self.body(["struct TravelHeroCard", "private func footLine("], in: travel)
        let overview = try Self.code("App/Albumist/Views/OverviewView.swift", keepStrings: true)
        let kept = try #require(overview.firstRange(of: "Text(\"Deine Fotos bleiben in jedem Fall unverändert.\")"))
        let fixed = try #require(overview[kept.upperBound...].firstRange(of: ".fixedSize("))
        let interrupted = String(overview[kept.lowerBound..<fixed.lowerBound])
        for (name, text) in [("free albums", free), ("promise", promise), ("free films", films), ("interrupted plan", interrupted)] {
            #expect(text.contains(".font(.subheadline)"), "\(name): \(text)")
            #expect(!text.contains(".font(.footnote)") && !text.contains(".noteText") && !text.contains(".secondary"), "\(name): \(text)")
        }
        // The two choices of place names at the first start: what each sends to Apple, and what it leaves out.
        let onboarding = try Self.code("App/Albumist/Views/OnboardingView.swift")
        let row = try Self.body(["private struct PlaceNamesChoice", "private func row("], in: onboarding)
        let note = try #require(row.firstRange(of: "Text(note)").map { Self.chain(at: $0.lowerBound, in: row) }, "\(row)")
        #expect(note.contains(".font(.subheadline)") && !note.contains(".footnote") && !note.contains(".noteText"), "\(note)")
        let question = try #require(notes.firstRange(of: "DeleteQuestionNote.text").map { String(notes[$0.lowerBound...].prefix(120)) })
        #expect(question.contains(".font(.subheadline)") && !question.contains(".noteText"), "\(question)")
        #expect(films.contains(".foregroundStyle(onPhoto ? Color.white : Color.primary)"), "\(films)")
    }
}
