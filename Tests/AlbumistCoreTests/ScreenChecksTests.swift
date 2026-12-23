import Foundation
#if canImport(CoreGraphics)
import CoreGraphics
#endif
import Testing
import AlbumistTestSupport

/// The rules of the image tests (`ScreenChecks`, rebuild stage S5): each one fails on the broken
/// input it is there for and passes the screen as it should be. The frames are those of the small
/// iPhone (375 × 667). On a Mac `ScreenImageTests` applies the same rules to the elements the
/// drawn screens read back, and proves there that broken views fail them.
@Suite("Screen checks of the image tests")
struct ScreenChecksTests {
    let screen = CGRect(x: 0, y: 0, width: 375, height: 667)

    /// Text styles with 10 pt per character at body size, larger styles wider in proportion.
    static func fonts(scale: Double = 1) -> [ScreenChecks.LineFont] {
        [("caption2", 13.0), ("footnote", 16), ("subheadline", 20), ("body", 22), ("title2", 28), ("largeTitle", 41)].map { name, line in
            let height = line * scale
            return ScreenChecks.LineFont(name: name, lineHeight: height) { Double($0.count) * 10 * height / 22 }
        }
    }

    func findings(_ elements: [ScreenChecks.Element], english: Bool = false, shelves: [CGRect] = []) -> [ScreenChecks.Problem] {
        ScreenChecks.findings(in: elements, screen: screen, english: english, shelves: shelves, fonts: Self.fonts()).map(\.problem)
    }

    // MARK: Labels

    @Test func aButtonWithoutALabelFails() {
        let frame = CGRect(x: 300, y: 60, width: 44, height: 44)
        #expect(findings([.init(.button, "", frame: frame)]) == [.noLabel])
        #expect(findings([.init(.link, "-", frame: frame)]) == [.noLabel])
        #expect(findings([.init(.button, "Einstellungen", frame: frame)]).isEmpty)
        // An image's empty label is the audit's to judge (the tree also lists hidden thumbnails).
        #expect(findings([.init(.image, "", frame: frame)]).isEmpty)
    }

    @Test func aSymbolNameAsLabelFails() {
        let frame = CGRect(x: 300, y: 60, width: 44, height: 44)
        #expect(findings([.init(.button, "chevron.right", frame: frame)]) == [.symbolName])
        #expect(findings([.init(.button, "square.and.arrow.up", frame: frame)]) == [.symbolName])
        for fine in ["Teilen", "Version 1.2", "www", "Dr. Who", "Fotos"] {
            #expect(!ScreenChecks.looksLikeSymbolName(fine), "\(fine)")
        }
        // A web name in lower case reads like a symbol name too, as in the UI walk before.
        #expect(ScreenChecks.looksLikeSymbolName("albumist.app"))
    }

    @Test func aFormatPlaceholderFailsInEveryLanguage() {
        let frame = CGRect(x: 16, y: 200, width: 200, height: 22)
        for broken in ["%lld Fotos", "%@ von %@", "Seit %1$@", "%ld photos"] {
            #expect(findings([.init(.text, broken, frame: frame)], english: broken.hasSuffix("photos")) == [.placeholder], "\(broken)")
        }
        for fine in ["12 Fotos", "50 % der Welt", "100%", "3 von 7"] {
            #expect(ScreenChecks.placeholder(in: fine) == nil, "\(fine)")
        }
    }

    @Test func aGermanWordFailsOnlyInEnglish() {
        let frame = CGRect(x: 16, y: 200, width: 300, height: 22)
        #expect(findings([.init(.text, "Alle Fotos ansehen", frame: frame)], english: true) == [.germanWord])
        #expect(findings([.init(.button, "Fertig", frame: frame)], english: true) == [.germanWord])
        #expect(findings([.init(.text, "Alle Fotos ansehen", frame: frame)]).isEmpty)
        #expect(findings([.init(.text, "See All Photos", frame: frame)], english: true).isEmpty)
        // Folder names from the library are data.
        #expect(ScreenChecks.germanWord(in: "Folder, Länder") == nil)
        #expect(ScreenChecks.germanWord(in: "Albumist › Reisen › 2024") == nil)
        #expect(ScreenChecks.germanWord(in: "Trips, Reisen werden angelegt") == "Reisen")
    }

    /// A German picture showing English (a `String(localized:)` text in a run in English) fails.
    @Test func anEnglishWordFailsOnlyInGerman() {
        let frame = CGRect(x: 16, y: 200, width: 300, height: 22)
        #expect(findings([.init(.text, "See all photos", frame: frame)]) == [.englishWord])
        #expect(findings([.init(.button, "Settings", frame: frame)]) == [.englishWord])
        #expect(findings([.init(.text, "See all photos", frame: frame)], english: true).isEmpty)
        for fine in ["Alle Fotos ansehen", "Roma 2024", "København 2025", "Albumist", "Albumist › Reisen › Trips"] {
            #expect(ScreenChecks.englishWord(in: fine) == nil, "\(fine)")
        }
        // In a system bar too: the bar's words are the run's language.
        let bar = CGRect(x: 0, y: 584, width: 375, height: 83)
        let tab = ScreenChecks.Element(.button, "Suggestions", frame: CGRect(x: 10, y: 600, width: 80, height: 44))
        #expect(ScreenChecks.findings(in: [tab], screen: screen, english: false, bars: [bar]).map(\.problem) == [.englishWord])
    }

    /// The system's bars: their buttons and titles are the system's, but a placeholder or a German
    /// word in them still fails.
    @Test func whatIsInASystemBarIsCheckedOnlyForItsWords() {
        let bar = CGRect(x: 0, y: 584, width: 375, height: 83)
        let unlabeled = ScreenChecks.Element(.button, "", frame: CGRect(x: 300, y: 600, width: 44, height: 44))
        let wide = ScreenChecks.Element(.text, "Suggestions and more and more", frame: CGRect(x: 300, y: 600, width: 120, height: 22))
        let german = ScreenChecks.Element(.button, "Vorschläge", frame: CGRect(x: 10, y: 600, width: 80, height: 44))
        let found = ScreenChecks.findings(in: [unlabeled, wide, german], screen: screen, english: true, bars: [bar], fonts: Self.fonts())
        #expect(found.map(\.problem) == [.germanWord])
        #expect(findings([unlabeled]) == [.noLabel])
    }

    // MARK: Layout

    /// The third album of "Von Albumist" peeks in at x 366 (UI run 44852630315): in its shelf it
    /// passes; the same text on the page fails.
    @Test func textOffTheSideFailsUnlessInAShelf() {
        let peeking = CGRect(x: 366, y: 380, width: 140, height: 22)
        let shelf = CGRect(x: 0, y: 208, width: 375, height: 220)
        #expect(findings([.init(.text, "Roma", frame: peeking)]) == [.offSide])
        #expect(findings([.init(.text, "Roma", frame: peeking)], shelves: [shelf]).isEmpty)
        #expect(findings([.init(.text, "Roma", frame: peeking)], shelves: [CGRect(x: 0, y: 500, width: 375, height: 100)]) == [.offSide])
        // Wider than the screen from its left edge.
        #expect(findings([.init(.text, "Eine Zeile breiter als der Bildschirm", frame: CGRect(x: 16, y: 300, width: 420, height: 22))]) == [.offSide])
        // Off screen altogether (scrolled away) is no finding.
        #expect(findings([.init(.text, "Roma", frame: CGRect(x: 400, y: 300, width: 80, height: 22))]).isEmpty)
    }

    /// "Ordner für neue Al…" (P3-17): one body line, 120 pt wide for a text of 210 pt.
    @Test func textCutOnOneLineFails() {
        let label = "Ordner für neue Alben"  // 21 characters: 210 pt in the fake body style, 191 in subheadline
        #expect(findings([.init(.text, label, frame: CGRect(x: 16, y: 300, width: 120, height: 22))]) == [.cutOnOneLine])
        // Shown in full, or a little narrower (rounding, a slightly narrower real font).
        #expect(findings([.init(.text, label, frame: CGRect(x: 16, y: 300, width: 212, height: 22))]).isEmpty)
        #expect(findings([.init(.text, label, frame: CGRect(x: 16, y: 300, width: 190, height: 22))]).isEmpty)
        // Wrapped onto two body lines: not cut.
        #expect(findings([.init(.text, label, frame: CGRect(x: 16, y: 300, width: 120, height: 44))]).isEmpty)
        // A combined element ("Name, 2013") or a height of no style: not judged.
        #expect(findings([.init(.text, "Vereinigte Staaten, 2011", frame: CGRect(x: 16, y: 300, width: 60, height: 22))]).isEmpty)
        #expect(findings([.init(.text, label, frame: CGRect(x: 16, y: 300, width: 60, height: 35))]).isEmpty)
        // A button's frame is its padded capsule: the one-line rule is for texts only.
        #expect(findings([.init(.button, label, frame: CGRect(x: 16, y: 300, width: 120, height: 22))]).isEmpty)
        let cut = ScreenChecks.cutOnOneLine(label, frame: CGRect(x: 16, y: 300, width: 120, height: 22), fonts: Self.fonts())
        // The narrowest style one line high decides (subheadline here, 191 pt): a fair doubt passes.
        #expect(cut == "needs 191 pt in subheadline on one line, has 120")
    }

    /// "Das hat Albumist geändert" over the receipt's changes (PR #53, core run 46393720937): the
    /// header's frame is its padded row, 343 x 40, near one largeTitle line; the picture showed it whole.
    @Test func aSectionHeaderIsNotJudgedByItsRowHeight() {
        let row = CGRect(x: 16, y: 271, width: 343, height: 40)
        let label = "Das hat Albumist geändert"  // 25 characters: 466 pt in the fake largeTitle
        #expect(findings([.init(.header, label, frame: row)]).isEmpty)
        #expect(findings([.init(.text, label, frame: row)]) == [.cutOnOneLine])
        // Off the side is still a finding, and so is a German word in English.
        #expect(findings([.init(.header, "Roma", frame: CGRect(x: 366, y: 271, width: 140, height: 40))]) == [.offSide])
        #expect(findings([.init(.header, label, frame: row)], english: true).contains(.germanWord))
    }

    /// At the largest size the lines are taller; a two-line caption is no single title line.
    @Test func theOneLineCheckFollowsTheTextSize() {
        let fonts = Self.fonts(scale: 2.9)
        let body = 22 * 2.9
        let label = "Ordner für neue Alben"
        #expect(ScreenChecks.cutOnOneLine(label, frame: CGRect(x: 16, y: 0, width: 300, height: body), fonts: fonts) != nil)
        #expect(ScreenChecks.cutOnOneLine(label, frame: CGRect(x: 16, y: 0, width: 300, height: 3 * body), fonts: fonts) == nil)
        #expect(ScreenChecks.cutOnOneLine(label, frame: CGRect(x: 16, y: 0, width: 620, height: body), fonts: fonts) == nil)
    }

    /// A text of a bar pinned to the bottom stops growing at the first accessibility size
    /// (`pinnedBarTexts`, `pinnedBar()` in the app). PR #68, CI run 46729447483: the hint over
    /// "Continue" on two footnote lines of that size was as high as one footnote line of the
    /// largest size, and measured with the screen's styles it was "cut" to a third. Measured at
    /// its own size it is two lines; cut on one line of its own size it fails, which no line of
    /// the largest size showed.
    @Test func aPinnedBarTextIsMeasuredAtItsOwnSize() {
        let screenFonts = Self.fonts(scale: 2.9), pinnedFonts = Self.fonts(scale: 1.5)
        let hint = "First choose how precise your places should be."  // 48 characters: 524 pt in the pinned footnote
        let twoLines = CGRect(x: 30, y: 600, width: 300, height: 2 * 16 * 1.5)
        func found(_ element: ScreenChecks.Element, pinned: Bool) -> [ScreenChecks.Problem] {
            ScreenChecks.findings(in: [element], screen: CGRect(x: 0, y: 0, width: 375, height: 12_000), english: true,
                                  fonts: screenFonts, pinnedFonts: pinned ? pinnedFonts : [],
                                  pinnedTexts: ["bar.hint", "bar.failure"]).map(\.problem)
        }
        let wrapped = ScreenChecks.Element(.text, hint, identifier: "bar.hint", frame: twoLines)
        #expect(found(wrapped, pinned: false) == [.cutOnOneLine])  // the red run's reading
        #expect(found(wrapped, pinned: true).isEmpty)
        // A text not in a pinned bar keeps the screen's styles.
        #expect(found(.init(.text, hint, identifier: "suggestion.note", frame: twoLines), pinned: true) == [.cutOnOneLine])
        // Cut on one line of its own size: caught at that size, missed at the screen's.
        let saved = "Your choice could not be saved. Free up some storage and try again."
        let cut = ScreenChecks.Element(.text, saved, identifier: "bar.failure", frame: CGRect(x: 30, y: 600, width: 200, height: 16 * 1.5))
        #expect(found(cut, pinned: true) == [.cutOnOneLine])
        #expect(found(cut, pinned: false).isEmpty)
    }

    /// The folder label (P3-17), as `checkFullyShown` measured it.
    @Test func theFolderLabelIsShownInFull() {
        #expect(!ScreenChecks.labelShownInFull(width: 120, height: 22, needed: 175, lineHeight: 22))
        #expect(ScreenChecks.labelShownInFull(width: 174, height: 22, needed: 175, lineHeight: 22))
        #expect(ScreenChecks.labelShownInFull(width: 120, height: 44, needed: 175, lineHeight: 22))
    }

    /// "Vereinigte Staaten" over six lines (P3-11): two words may take three.
    @Test func aCountryRowBrokenMidWordIsTooTall() {
        let allowed = ScreenChecks.countryRowAllowedHeight(label: "Vereinigte Staaten, Mai 2011", nameLine: 64, stamp: 48, underneath: 58)
        #expect(allowed == 48 + 3 * 64 + 58 + 16)
        #expect(48 + 6 * 64 + 58 > allowed && 48 + 2 * 64 + 58 < allowed)
        #expect(ScreenChecks.countryRowAllowedHeight(label: "Italien, Mai 2013", nameLine: 64, stamp: 48, underneath: 58) == 48 + 2 * 64 + 58 + 16)
    }

    /// The passport's overview as the Mac drew it (run 51079186577): the way to the home country lay on the number of continents.
    @Test func textsOnOneAnotherAreFound() {
        let home = ScreenChecks.Element(.button, "Zuhause: Deutschland", frame: CGRect(x: 154, y: 207, width: 181, height: 44))
        let continents = ScreenChecks.Element(.button, "Kontinente, 3 von 7", frame: CGRect(x: 183, y: 220, width: 143, height: 48))
        #expect(ScreenChecks.overlaps(in: [home, continents], screen: screen).count == 1)
        // Where the draft has it: the areas a finger may tap touch, the words do not.
        var there = home
        there.frame.origin.y = 179
        #expect(ScreenChecks.overlaps(in: [there, continents], screen: screen).isEmpty)
        // A button on its card belongs there.
        let card = ScreenChecks.Element(.button, "Italien", frame: CGRect(x: 0, y: 200, width: 375, height: 200))
        #expect(ScreenChecks.overlaps(in: [card, continents], screen: screen).isEmpty)
        // Also when rounding lets it stand out by a third of a point.
        let badge = ScreenChecks.Element(.button, "Film", frame: CGRect(x: 0, y: 199.67, width: 60, height: 44))
        #expect(ScreenChecks.overlaps(in: [card, badge], screen: screen).isEmpty)
        // "9 von 195" stood in the English passport.
        #expect(ScreenChecks.germanWord(in: "Countries of the world, 9 von 195") == "von")
    }

    /// Two lines of small text on each other: what a finger may share, words may not (second check of 238222f, K1).
    @Test(arguments: [0.0, 4, 10])
    func aTextOnATextIsFound(_ away: Double) {
        let one = ScreenChecks.Element(.text, "Seit 2011 unterwegs", frame: CGRect(x: 40, y: 300, width: 180, height: 16))
        let other = ScreenChecks.Element(.text, "9 Länder", frame: CGRect(x: 60, y: 300 + away, width: 70, height: 16))
        let between = ScreenChecks.Element(.text, "Italien", frame: CGRect(x: 40, y: 500, width: 80, height: 16))
        #expect(ScreenChecks.overlaps(in: [one, between, other], screen: screen).count == 1)
    }

    /// Lines right under each other, whose frames touch by a point or two.
    @Test func linesUnderEachOtherAreFine() {
        let one = ScreenChecks.Element(.header, "Italien", frame: CGRect(x: 40, y: 300, width: 180, height: 24))
        let under = ScreenChecks.Element(.text, "3 Reisen", frame: CGRect(x: 40, y: 322, width: 70, height: 16))
        #expect(ScreenChecks.overlaps(in: [one, under], screen: screen).isEmpty)
    }

    /// The walk through the app in English knows the same German words as the screen images do.
    @Test func bothListsOfGermanWordsAreTheSame() throws {
        func words(_ path: String) throws -> Set<String> {
            let source = try ChangeCoversSourceTests.code(path)
            let list = try #require(source.range(of: "germanWords: Set<String> = [").map { source[$0.upperBound...].prefix { $0 != "]" } })
            return Set(list.split(separator: "\"").map(String.init).filter { $0.contains(where: \.isLetter) })
        }
        let walk = try words("App/AlbumistUITests/AccessibilityUITests.swift")
        #expect(walk == (try words("Sources/AlbumistTestSupport/ScreenChecks.swift")))
        #expect(walk.contains("von"))
    }

    /// "+…" instead of "+24" (P3-18): a count narrower than it needs even at half its size.
    @Test func theMosaicsCountIsShownInFull() {
        #expect(!ScreenChecks.countShownInFull(width: 18, neededAtHalfSize: 30))
        #expect(ScreenChecks.countShownInFull(width: 28, neededAtHalfSize: 30))
    }

    /// "Animation überspringen" below the visible part of the small iPhone (P3-18).
    @Test func theSkipButtonIsInReach() {
        let bar = CGRect(x: 0, y: 0, width: 375, height: 96)
        let tabs = CGRect(x: 0, y: 584, width: 375, height: 83)
        #expect(ScreenChecks.inReach(CGRect(x: 16, y: 500, width: 343, height: 60), screen: screen, topBar: bar, bottomBar: tabs))
        #expect(!ScreenChecks.inReach(CGRect(x: 16, y: 560, width: 343, height: 60), screen: screen, topBar: bar, bottomBar: tabs))
        #expect(!ScreenChecks.inReach(CGRect(x: 16, y: 700, width: 343, height: 60), screen: screen))
        #expect(!ScreenChecks.inReach(CGRect(x: 16, y: 60, width: 343, height: 60), screen: screen, topBar: bar))
        #expect(!ScreenChecks.inReach(.zero, screen: screen))
    }

    /// The landscape walk (AccessibilityUITests test4 until S5) proved that the app does not turn:
    /// iPhone only, portrait only (Fuchs 15.11.2026). The app's Info.plist says so; an added
    /// orientation fails here and needs screens drawn in landscape first.
    @Test func theAppIsPortraitOnlyOnIPhone() throws {
        let project = try AppSource.read("App/project.yml")
        let list = try #require(project.range(of: "        UISupportedInterfaceOrientations:\n"), "orientations in the Info.plist")
        let entries = project[list.upperBound...].split(separator: "\n", omittingEmptySubsequences: false)
            .prefix { $0.hasPrefix("          - ") }.map { $0.trimmingCharacters(in: .whitespaces) }
        #expect(entries == ["- UIInterfaceOrientationPortrait"])
        #expect(!project.contains("UISupportedInterfaceOrientations~ipad"))
        #expect(project.contains("TARGETED_DEVICE_FAMILY: \"1\""))
    }
}
