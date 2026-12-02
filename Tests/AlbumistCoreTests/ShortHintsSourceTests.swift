import Foundation
import Testing
@testable import AlbumistCore
import AlbumistTestSupport

/// Fuchs' iPhone, 2.12.2026: the hint under "Datenschutz" (I-01) and the sheet "Sortiert" (I-02)
/// were "zu lang und unverständlich". Decision 8A holds for them again: one or two lines, the rest
/// one tap away behind "Mehr erfahren" (`LearnMore`). Test gap: no test looked at how long a hint
/// is. Now `check_strings.py` stops every long footer and note (LONG_NOTE, its exceptions in
/// `.github/long-notes.json`), and these tests keep the two places Fuchs saw, read from the app's
/// source (Linux does not build the app).
@Suite("Short hints with the rest behind \"Mehr erfahren\" (I-01, I-02)")
struct ShortHintsSourceTests {
    static func code(_ path: String) throws -> String {
        AppSource.code(try AppSource.read(path), keepStrings: true)
    }

    /// `text` without any white space outside the words, so a check does not depend on how a line
    /// is broken: spaces only where a string needs them.
    static func squeezed(_ text: String) -> String {
        SearchStartingPointsSourceTests.squeezed(text)
    }

    /// One line of a footer on the smallest iPhone at the standard text size: about 311 pt at
    /// 13 pt, some 6.5 pt a character (the second check of A101 measured 63 characters at about
    /// 390 pt, two lines on every iPhone, M2).
    static let oneFooterLine = 45

    @Test func thePrivacyFooterIsOneLineAndTheSentenceIsBehindMehrErfahren() throws {
        let settings = try Self.code("App/Albumist/Views/SettingsView.swift")
        let full = "Die Analyse läuft immer auf deinem Gerät. \(PromiseWordingTests.placeNamesAppDE), nie ein Foto. "
            + LaunchTextsTests.mapImagesDE
        #expect(settings.contains("LearnMore(short: Text(\"Kein Foto wird hochgeladen.\"),"))
        #expect(settings.contains("full: Text(\"\(full)\"),"))
        #expect(Self.squeezed(settings).contains("title:Text(\"Datenschutz\"))"))
        // The long sentence is no footer of its own any more.
        #expect(!Self.squeezed(settings).contains("footer:{Text(\"DieAnalyse"))
        // The short text as the app has it, not as this test says it.
        let after = try #require(settings.components(separatedBy: "LearnMore(short: Text(\"").dropFirst().first)
        let short = try #require(after.components(separatedBy: "\")").first)
        #expect(short.count <= Self.oneFooterLine, "\(short.count) characters, more than one line: \(short)")
    }

    @Test func theSheetSortiertSaysOneLineAndKeepsTheNumbersBehindMehrErfahren() throws {
        let overview = try Self.code("App/Albumist/Views/OverviewView.swift")
        let sheet = try #require(AppSource.body(of: ["struct SortedSheet", "var body"], in: overview))
        let squeezed = Self.squeezed(sheet)
        #expect(squeezed.contains("LearnMore(short:explanation.short,full:explanation.full,title:Text(\"Washeißtsortiert?\"),details:details)"))
        #expect(!squeezed.contains("explanation.full.font"), "the long paragraph stands on the sheet again")
        #expect(!squeezed.contains("Text(areas)"), "the areas stand on the sheet again, not behind \"Mehr erfahren\"")
        #expect(!squeezed.contains("Text(notCounted)"), "the photos left out stand on the sheet again")
        #expect(squeezed.contains("Button(\"Waszählt,ändern\")"))
        // Behind "Mehr erfahren": the photos sorted in part, the areas, every photo left out.
        let details = Self.squeezed(try #require(AppSource.body(of: ["struct SortedSheet", "private var details"], in: overview)))
        // A literal over two lines of code (SwiftLint's line_length): the catalog's key is the joined line.
        #expect(details.contains("Fotossindteilweisesortiert:\\SieliegenschonineinempassendenAlbum,abernochnichtinallen."))
        #expect(details.contains("lines.append(Text(areas))"))
        #expect(details.contains("ifletnotCounted{lines.append(Text(notCounted))}"))
        let numbers = Self.squeezed(try #require(AppSource.body(of: ["struct SortedSheet", "private var numbers"], in: overview)))
        #expect(!numbers.contains("teilweise"), "\"teilweise sortiert\" stands under the ring again")
    }

    /// `LearnMore` shows the numbers under the full text, in the note grey, each its own line.
    @Test func learnMoreShowsItsNumbersUnderTheText() throws {
        let learnMore = try Self.code("App/Albumist/DesignSystem/LearnMore.swift")
        let squeezed = Self.squeezed(learnMore)
        #expect(squeezed.contains("init(short:Text,full:Text,title:Text,details:[Text]=[])"))
        #expect(squeezed.contains("LearnMoreSheet(title:title,full:full,details:details)"))
        #expect(squeezed.contains("ForEach(details.indices,id:\\.self){details[$0]}"))
        #expect(squeezed.contains(".font(.subheadline).foregroundStyle(.noteText).monospacedDigit().fixedSize(horizontal:false,vertical:true)"
                                  + ".accessibilityIdentifier(\"learnMore.details\")"))
    }
}
