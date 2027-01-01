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
        let hero = try Self.code("App/Albumist/Views/Start/Stage/TravelStageLargeWords.swift", keepStrings: true)
        let play = try Self.body(["struct TravelStageLargeWords", "private var mainButton: some View"], in: hero)
        #expect(play.contains("icon: { FilmPlayGlyph(locked: locked) }.labelStyle(WholeWordsLabelStyle())"), "\(play)")
        let sheet = try Self.code("App/Albumist/Map/World/WorldMapSheet.swift", keepStrings: true)
        let list = try #require(sheet.firstRange(of: "Label(\"Alle Länder als Liste\""))
        #expect(Self.chain(at: list.lowerBound, in: sheet).contains(".labelStyle(WholeWordsLabelStyle())"))
        // The main button with a symbol of its own (`FilmPlayGlyph`, A159 point 10); the one with a symbol's name hands on to it.
        let main = try Self.body(["func mainButton<Icon: View>("], in: try Self.code("App/Albumist/Map/World/WorldMapSheet+Play.swift"))
        #expect(main.contains(".labelStyle(WholeWordsLabelStyle())"), "\(main)")
    }

    // MARK: D-69 Rows at the largest sizes

    /// The rows of "Alben" ("Verlauf und Rückgängig") start their lines at the leading edge: in the row's button they
    /// took its centred lines at the largest sizes (A144, D-69).
    @Test func albumRowsStartAtTheLeadingEdge() throws {
        let rows = try Self.code("App/Albumist/Views/Albums/AlbumRowsCard.swift")
        let words = try Self.body(["private func words("], in: rows)
        #expect(words.contains(".multilineTextAlignment(.leading)"), "\(words)")
    }

    /// The rows of every list and form (`onPageGround`, `everyListStandsOnThePagesGround`) have their symbol above the words at the accessibility
    /// sizes. Beside it 16 texts of the settings and of „Selbsttest“ were cut to a letter and „…“ (BEFUNDE Z701, Mac run 52244255655), which
    /// no test here can measure: `OwnerScreensTests` reads the pages at the largest size on the Mac. A symbol that only keeps its room free
    /// is no empty line above the words.
    @Test func rowsWithASymbolAreNotCutAtTheLargestSizes() throws {
        let edge = try Self.code("App/Albumist/DesignSystem/CardEdge.swift")
        #expect(try Self.body(["func onPageGround("], in: edge).contains("symbolAboveRowWords()"))
        #expect(try Self.body(["func symbolAboveRowWords("], in: edge).contains("labelStyle(WholeWordsLabelStyle(alignment: .leading))"))
        var hidden = 0
        for file in Self.appFiles where try Self.code(file).contains(".onPageGround()") {
            let code = try Self.code(file)
            for (number, line) in code.split(separator: "\n", omittingEmptySubsequences: false).enumerated()
            where line.contains(/Image\(systemName: [^\n]*\)\.hidden\(\)/) {
                hidden += 1
                #expect(line.contains("if !typeSize.isAccessibilitySize {"), "\(file), line \(number + 1): \(line)")
            }
        }
        #expect(hidden == 2, "\(hidden)")
    }

    /// The list's label style does not reach the label of a switch, of a row with a value or of one that opens: the system gives it its own
    /// look again (Mac run 52281241222: 11 texts of the settings were still cut, on „Selbsttest“, whose labels are the rows, none). There
    /// the `Label` itself says it.
    @Test func aLabelInARowWithAControlHasItsSymbolAboveItsWords() throws {
        let holders = /^\s*(Toggle|LabeledContent|DisclosureGroup|Stepper)(\(| \{)/
        var found: [String] = []
        for file in Self.appFiles {
            let lines = try Self.code(file).split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
            for (number, line) in lines.enumerated() where line.contains(holders) {
                // The row ends with the first line at its own depth that opens nothing more.
                let margin = line.prefix { $0 == " " }
                let row = line.hasSuffix("{")
                    ? lines[number...].prefix { $0 != margin + "}" && !$0.hasPrefix(margin + "}.") }.joined(separator: "\n") : line
                let labels = row.matches(of: /\bLabel(\(| \{)/).count
                guard labels > 0 else { continue }
                found.append("\(file):\(number + 1)")
                #expect(row.matches(of: /\.symbolAboveRowWords\(\)/).count == labels, "\(file), line \(number + 1):\n\(row)")
            }
        }
        // The eighth is „Neue Startseite (Test)“, only in Fuchs' own builds (A299).
        #expect(found.count == 8, "\(found)")
    }

    // MARK: Menus

    /// A menu that looks like a button has its look on its label. With `menuStyle(.button)` and a button style the system put a second button
    /// without a name into it (the globe's years, accessibility audit, Mac run 51212782050); the passport's years were made the same way.
    @Test func menusHaveTheirLookOnTheirLabel() throws {
        for file in Self.appFiles {
            #expect(!(try Self.code(file)).contains(".menuStyle(.button)"), "\(file)")
        }
        for (file, years) in [("App/Albumist/Map/Earth/EarthTools.swift", "func year("),
                              ("App/Albumist/Views/Passport/PassportYearMenu.swift", "var body: some View")] {
            let menu = try Self.body([years], in: Self.code(file, keepStrings: true))
            #expect(menu.contains(".accessibilityLabel(Text(\"Jahr\"))") && !menu.contains(".buttonStyle("), "\(file)")
        }
    }

    // MARK: D-37 The share picture's preview

    /// VoiceOver hears which page would be shared and what stands on it, not only "Vorschau des Teilen-Bilds" (the passport's sheet,
    /// E30-109; the words: `PassportListTests.thePreviewSaysWhatIsShared`).
    @Test func thePreviewOfTheSheetSaysThePage() throws {
        let share = try Self.code("App/Albumist/Views/Passport/PassportShareView.swift", keepStrings: true)
        #expect(share.contains(".accessibilityLabel(Text(\"Vorschau des Teilen-Bilds\"))"), "\(share)")
        #expect(share.contains(".accessibilityValue(Text(verbatim: \"\\(name(shared)): \" + passport.spokenShare(shared, year: year, "), "\(share)")
    }

    // MARK: D-65 What it costs and what stays safe

    /// The sentences that say what something costs or that the photos stay safe stand at the text's own size and in
    /// its colour, not as small grey footnotes (A144, D-65; "Mit 62 brauche ich dafür die Brille"). The free films' line on the start
    /// page is grey since its stage, as Fuchs saw it in the draft and said „So bauen“ (A204, E30-142), but still no footnote: the text's
    /// own size, and the grey that reads 4.6:1 and more everywhere (`Theme.noteText`).
    @Test func costAndSafetySentencesAreNotGreyFootnotes() throws {
        let review = try Self.code("App/Albumist/Views/PlanReviewView.swift", keepStrings: true)
        let free = try Self.body(["private func freeAlbumNote("], in: review)
        let promise = try Self.body(["private func promise("], in: review)
        let notes = try Self.body(["func applyNotes("], in: review)
        let line = try Self.code("App/Albumist/Views/Start/StartFreeFilmsLine.swift", keepStrings: true)
        let films = try Self.body(["struct StartFreeFilmsLine", "var body: some View"], in: line)
        let overview = try Self.code("App/Albumist/Views/OverviewView.swift", keepStrings: true)
        let kept = try #require(overview.firstRange(of: "Text(\"Deine Fotos bleiben in jedem Fall unverändert.\")"))
        let fixed = try #require(overview[kept.upperBound...].firstRange(of: ".fixedSize("))
        let interrupted = String(overview[kept.lowerBound..<fixed.lowerBound])
        for (name, text) in [("free albums", free), ("promise", promise), ("interrupted plan", interrupted)] {
            #expect(text.contains(".font(.subheadline)"), "\(name): \(text)")
            #expect(!text.contains(".font(.footnote)") && !text.contains(".noteText") && !text.contains(".secondary"), "\(name): \(text)")
        }
        let question = try #require(notes.firstRange(of: "DeleteQuestionNote.text").map { String(notes[$0.lowerBound...].prefix(120)) })
        #expect(question.contains(".font(.subheadline)") && !question.contains(".noteText"), "\(question)")
        #expect(films.contains(".font(.subheadline)") && films.contains(".foregroundStyle(.noteText)"), "\(films)")
        #expect(films.contains(".fixedSize(horizontal: false, vertical: true)") && !films.contains("lineLimit("), "\(films)")
    }
}
