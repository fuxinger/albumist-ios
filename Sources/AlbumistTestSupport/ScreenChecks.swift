import Foundation
#if canImport(CoreGraphics)
// CGRect is Equatable only through CoreGraphics' own module on Apple platforms, which Foundation
// alone does not make visible to SwiftPM's macOS build (CI 44862185266, as in SideShelfCheck).
import CoreGraphics
#endif

/// The checks of a drawn screen that need no person (rebuild stage S5, 29.11.2026): the image
/// tests of the app (`App/AlbumistTests/ScreenImageTests.swift`) draw each main screen in the
/// test host and read its accessibility elements back; these rules decide what fails. Plain
/// Foundation, so Linux proves each rule on broken input (`ScreenChecksTests`).
///
/// They are the checks of our own that the accessibility walk (`AccessibilityUITests`) made on
/// the simulator's accessibility tree, now made in seconds instead of in 25-45 Mac minutes:
/// - a button or link without a label, or labelled "-" or with an SF Symbol name ("chevron.right")
/// - a format placeholder ("%lld", "%@") anywhere, a German interface word in English and an
///   English one in German (a picture in the wrong language never passes quietly)
/// - text running off the side of the screen, unless it lies in a shelf that scrolls sideways
/// - text cut on one line: its frame is one line high and narrower than the text needs; a text
///   of a bar pinned to the bottom at the size that bar stops growing at (`pinnedBarTexts`)
/// - the known single-line labels and rows: the folder label of the settings (P3-17), a country
///   row of the atlas at the largest size (P3-11), the mosaic's "+N" (P3-18) and "Animation
///   überspringen" in reach (P3-18)
public enum ScreenChecks {
    /// What an element of the accessibility tree is, from its traits.
    public enum Kind: String, Sendable {
        /// A section header: its frame is the header's row with padding (343 x 40 on a small
        /// iPhone, PR #53 core run 46393720937), not one line of its text.
        case text, header, button, link, image, other
    }

    /// One element of the accessibility tree: what VoiceOver reads and where it is on the screen.
    public struct Element: Equatable, Sendable {
        public var kind: Kind
        public var label: String
        public var identifier: String
        public var frame: CGRect

        public init(_ kind: Kind, _ label: String, identifier: String = "", frame: CGRect) {
            self.kind = kind
            self.label = label
            self.identifier = identifier
            self.frame = frame
        }
    }

    public enum Problem: String, Sendable {
        case noLabel = "no VoiceOver label"
        case symbolName = "SF Symbol name as label"
        case placeholder = "format placeholder"
        case germanWord = "German word in English"
        case englishWord = "English word in German"
        case offSide = "text runs off the side of the screen"
        case cutOnOneLine = "text cut on one line"
    }

    public struct Finding: Equatable, Sendable, CustomStringConvertible {
        public var problem: Problem
        public var label: String
        public var frame: CGRect
        public var detail: String

        public var description: String {
            let place = "\(Int(frame.minX)),\(Int(frame.minY)) \(Int(frame.width))x\(Int(frame.height))"
            return "\(problem.rawValue) '\(label.prefix(60))' at \(place)" + (detail.isEmpty ? "" : ": \(detail)")
        }
    }

    /// One text style at the size the screen was drawn with: the height of its single line and
    /// the width a text needs in it, in its regular weight (bold and semibold need more, so a
    /// text that does not fit in regular does not fit at all).
    public struct LineFont {
        public var name: String
        public var lineHeight: Double
        public var width: (String) -> Double

        public init(name: String, lineHeight: Double, width: @escaping (String) -> Double) {
            self.name = name
            self.lineHeight = lineHeight
            self.width = width
        }
    }

    /// Every finding on one screen. `screen`: the window's bounds; `shelves`: the frames of the
    /// views that scroll sideways (a card of a shelf peeks in from the side by design, as in
    /// Photos: two cards and the edge of the third); `bars`: the system's bars (navigation bar,
    /// tab bar, toolbar), whose own buttons and titles are the system's (the UI walk left them to
    /// Apple's audit too; placeholders and German words count there as well); `fonts`: the text
    /// styles at the screen's text size, for the one-line check (none: not checked); `pinnedFonts`:
    /// the styles at the size the pinned bars stop growing at, for their texts (`pinnedTexts`; none: the
    /// screen's).
    public static func findings(in elements: [Element], screen: CGRect, english: Bool, shelves: [CGRect] = [],
                                bars: [CGRect] = [], fonts: [LineFont] = [], pinnedFonts: [LineFont] = [],
                                pinnedTexts: Set<String> = pinnedBarTexts) -> [Finding] {
        elements.flatMap { element -> [Finding] in
            let frame = element.frame
            guard !frame.isEmpty, frame.intersects(screen) else { return [] }
            let label = element.label.trimmingCharacters(in: .whitespacesAndNewlines)
            var problems = wordProblems(in: label, english: english)
            if !bars.contains(where: { $0.intersects(frame) }) {
                let styles = !pinnedFonts.isEmpty && pinnedTexts.contains(element.identifier) ? pinnedFonts : fonts
                problems += kindProblems(of: element, label: label, screen: screen, shelves: shelves, fonts: styles)
            }
            return problems.map { Finding(problem: $0.problem, label: label, frame: frame, detail: $0.detail) }
        }
    }

    private typealias Found = (problem: Problem, detail: String)

    /// Placeholders and words of the other language, which count in the system's bars too.
    private static func wordProblems(in label: String, english: Bool) -> [Found] {
        var problems: [Found] = []
        if let token = placeholder(in: label) { problems.append((.placeholder, token)) }
        if english, let word = germanWord(in: label) { problems.append((.germanWord, word)) }
        if !english, !looksLikeSymbolName(label), let word = englishWord(in: label) { problems.append((.englishWord, word)) }
        return problems
    }

    /// A button without a label or with a symbol name; a text that runs off the side or is cut on one line.
    private static func kindProblems(of element: Element, label: String, screen: CGRect, shelves: [CGRect],
                                     fonts: [LineFont]) -> [Found] {
        switch element.kind {
        case .button, .link:
            if label.isEmpty || label == "-" {
                let kind = element.kind.rawValue
                return [(.noLabel, element.identifier.isEmpty ? kind : "\(kind) '\(element.identifier)'")]
            }
            return looksLikeSymbolName(label) ? [(.symbolName, "")] : []
        case .text:
            if runsOffSide(element.frame, screen: screen, shelves: shelves) {
                return [(.offSide, "screen \(Int(screen.minX))-\(Int(screen.maxX))")]
            }
            return cutOnOneLine(label, frame: element.frame, fonts: fonts).map { [(.cutOnOneLine, $0)] } ?? []
        case .header:
            // A section header wraps; its frame's height names no text style, so no one-line check.
            return runsOffSide(element.frame, screen: screen, shelves: shelves) ? [(.offSide, "screen \(Int(screen.minX))-\(Int(screen.maxX))")] : []
        case .image, .other:
            return []
        }
    }

    /// The texts of the bars pinned to the bottom of a page (`pinnedBar()` in the app), which grow
    /// at most to the first accessibility size (`DynamicTypeSize.accessibility1`) and show the
    /// large content viewer beyond it. At the largest size the one-line check measures them with
    /// the styles of that size (`pinnedFonts`): with the screen's, two lines of theirs are one line
    /// of a style twice as large. A hint over "Continue" (two footnote lines of 23 pt, 55 pt high) read
    /// as one footnote line of 44 pt (52.5 pt) cut to a third (PR #68, CI run 46729447483); and a pinned
    /// text cut on one line of its own size (27 pt) was no line of the largest size, so it passed.
    /// By identifier, as the accessibility tree does not say which bar an element is in. None since
    /// the access page asks nothing about places (E30-98): the pinned bars hold buttons only.
    public static let pinnedBarTexts: Set<String> = []

    // MARK: Labels

    /// "chevron.right", "square.and.arrow.up": a symbol name read out instead of a label.
    public static func looksLikeSymbolName(_ label: String) -> Bool {
        guard label.contains("."), !label.contains(" "), label == label.lowercased() else { return false }
        let parts = label.split(separator: ".", omittingEmptySubsequences: false)
        let plain = parts.allSatisfy { part in !part.isEmpty && part.allSatisfy { $0.isLetter || $0.isNumber } }
        return parts.count >= 2 && plain && label.contains(where: \.isLetter)
    }

    /// A format placeholder left in a text ("%lld Fotos", "%@ von %@", "%1$@"), nil if none.
    public static func placeholder(in label: String) -> String? {
        label.firstMatch(of: /%(?:[0-9]+\$)?(?:lld|llu|ld|lu|@)/).map { String($0.output) }
    }

    /// Top folders the German first run creates in the library: data, not interface, wherever
    /// they show (the UI walk met them in the English run after the German one).
    public static let germanFolderNames: Set<String> = ["Länder", "Reisen", "Orte", "Länder und Orte", "Themen", "Dokumente"]

    /// Words that only a German interface shows (the English rendering must show none of them).
    public static let germanWords: Set<String> = [
        "und", "oder", "nicht", "der", "die", "das", "Der", "Die", "Das", "dein", "deine", "deinen", "deiner", "deinem",
        "Dein", "Deine", "mit", "für", "Alle", "alle",
        "werden", "wird", "ist", "sind", "jetzt", "noch", "von", "Fotos", "Alben", "Aufnahmen", "Vorschläge", "Vorschlag",
        "Einstellungen", "Übersicht", "Mediathek", "Unsortiert", "Startpaket", "Reisen", "Länder", "Orte", "Städte", "anlegen", "prüfen",
        "Zurück", "Fertig", "Weiter", "Abbrechen", "Schließen", "Analyse", "sortiert", "Sortiert", "Jahre", "Tage",
    ]

    /// The first German interface word of a label, nil if none. Folder paths ("Albumist › Reisen
    /// › 2024") and a top folder standing alone as a value ("Ordner, Länder") are names of folders
    /// in the library: data.
    public static func germanWord(in label: String) -> String? {
        let interface = label.components(separatedBy: ", ")
            .filter { !$0.contains("›") && !germanFolderNames.contains($0) }.joined(separator: " ")
        let words = interface.components(separatedBy: CharacterSet.letters.inverted).filter { !$0.isEmpty }
        return words.first(where: germanWords.contains)
    }

    /// Words that only an English interface shows (the German rendering must show none of them:
    /// a text made with `String(localized:)` follows the language of the test run, not the
    /// locale of the view, and was English in German pictures before the German run, S5).
    public static let englishWords: Set<String> = [
        "the", "and", "with", "your", "Your", "you", "You", "Suggestions", "Suggestion", "Unsorted", "Albums",
        "Settings", "Search", "Done", "Cancel", "Close", "Back", "Undo", "photos", "Photos", "Create",
        "Continue", "Skip", "History", "Changes", "Preview",
    ]

    /// The first English interface word of a label, nil if none; folder names as in `germanWord(in:)`.
    public static func englishWord(in label: String) -> String? {
        let interface = label.components(separatedBy: ", ").filter { !$0.contains("›") }.joined(separator: " ")
        let words = interface.components(separatedBy: CharacterSet.letters.inverted).filter { !$0.isEmpty }
        return words.first(where: englishWords.contains)
    }

    // MARK: Layout

    /// Texts and buttons that lie on one another by more than `slack` points both ways, neither inside the other: „Zuhause: Deutschland“
    /// lay on „Kontinente“ in the passport (Mac run 51079186577), and nothing else here noticed. `slack` is for the areas a finger may
    /// tap; two texts share a quarter of a line at most, and one text is never inside another. For pages whose parts have fixed places.
    public static func overlaps(in elements: [Element], screen: CGRect, slack: Double = 12) -> [String] {
        let shown = elements.filter { [.text, .header, .button, .link].contains($0.kind) && !$0.frame.isEmpty && $0.frame.intersects(screen) }
        return shown.indices.flatMap { first in
            shown[(first + 1)...].compactMap { other -> String? in
                let one = shown[first], both = one.frame.intersection(other.frame)
                let areTexts = [one, other].allSatisfy { $0.kind == .text || $0.kind == .header }
                let most = areTexts ? min(slack, Double(min(one.frame.height, other.frame.height)) / 4) : slack
                guard !both.isNull, Double(both.width) > most, Double(both.height) > most else { return nil }
                // A button on its card, a text in its button: with a point to spare, frames are rounded.
                if !areTexts, one.frame.insetBy(dx: -1, dy: -1).contains(other.frame) || other.frame.insetBy(dx: -1, dy: -1).contains(one.frame) { return nil }
                return "'\(one.label.prefix(40))' and '\(other.label.prefix(40))' share \(Int(both.width)) x \(Int(both.height)) pt"
            }
        }
    }

    /// Runs off the left or right side of the screen by more than a point, and is not in a view
    /// that scrolls sideways (its middle within the shelf's height).
    public static func runsOffSide(_ frame: CGRect, screen: CGRect, shelves: [CGRect] = []) -> Bool {
        guard frame.minX < screen.minX - 1 || frame.maxX > screen.maxX + 1 else { return false }
        return !shelves.contains { $0.intersects(frame) && frame.midY >= $0.minY && frame.midY <= $0.maxY }
    }

    /// A text whose frame is one line high in some text style and narrower than the text needs in
    /// every such style, by more than `margin` (12 %) and 2 pt: cut ("Ordner für neue Al…").
    /// Never for a text that can be wrapped text of two or more lines in a style it needs to wrap
    /// in, for a combined element ("Name, 2013") or a label of several lines: the frame alone
    /// cannot tell those apart, and a check that cannot tell must not fail a screen. Nil when the
    /// text fits, else what it needs.
    public static func cutOnOneLine(_ label: String, frame: CGRect, fonts: [LineFont], margin: Double = 0.12) -> String? {
        guard label.count >= 2, !label.contains("\n"), !label.contains(", "), frame.height > 0, !fonts.isEmpty else { return nil }
        let height = Double(frame.height), width = Double(frame.width)
        func near(_ value: Double, _ target: Double) -> Bool { abs(value - target) <= max(2, 0.08 * target) }
        for font in fonts {
            let needed = font.width(label)
            // Wrapped in this style: two or more of its lines, and the text needs more than one.
            for lines in 2...8 where near(height, Double(lines) * font.lineHeight) {
                if needed > width * 0.9 && needed <= Double(lines) * width * 1.15 { return nil }
            }
        }
        let single = fonts.filter { near(height, $0.lineHeight) }
        guard let narrowest = single.map({ (font: $0, needed: $0.width(label)) }).min(by: { $0.needed < $1.needed }),
              narrowest.needed > width * (1 + margin) + 2 else { return nil }
        return "needs \(Int(narrowest.needed.rounded(.up))) pt in \(narrowest.font.name) on one line, has \(Int(width))"
    }

    /// The folder label of the settings (P3-17): shown in full on one line (as wide as the text
    /// needs, 2 pt of rounding), or wrapped onto two lines or more.
    public static func labelShownInFull(width: Double, height: Double, needed: Double, lineHeight: Double) -> Bool {
        width + 2 >= needed || height >= 1.8 * lineHeight
    }

    /// A row of the passport's „Alle Länder“ at the largest text size (P3-11 / G3-01): at most the stamp, one line per word of the
    /// name and one more (a single word wider than the small iPhone may still break once), the line under it at the height it
    /// needs, and the space between them. A name broken into syllables needs more ("Ver-ei-nig-te Sta-a-ten" over six lines).
    /// `label`: "Vereinigte Staaten, seit Mai 2011 · 2 Reisen", the name first.
    public static func countryRowAllowedHeight(label: String, nameLine: Double, stamp: Double, underneath: Double) -> Double {
        let name = label.components(separatedBy: ", ").first ?? label
        let words = max(1, name.split(whereSeparator: { $0 == " " || $0 == "-" }).count)
        return stamp + Double(words + 1) * nameLine + underneath + 2 * 8
    }

    /// The mosaic's "+N" (P3-18): its width holds the whole count at half the size its line's
    /// height shows, the smallest it may shrink to (`minimumScaleFactor(0.5)`), 3 pt of rounding.
    public static func countShownInFull(width: Double, neededAtHalfSize: Double) -> Bool {
        width + 3 >= neededAtHalfSize
    }

    /// A button in reach without scrolling ("Zum Ergebnis" during the sorting show,
    /// P3-18): wholly on screen, below the navigation bar and above the tab bar (a point of
    /// rounding each).
    public static func inReach(_ button: CGRect, screen: CGRect, topBar: CGRect? = nil, bottomBar: CGRect? = nil) -> Bool {
        !button.isEmpty && screen.insetBy(dx: -1, dy: -1).contains(button)
            && (topBar.map { button.minY >= $0.maxY - 1 } ?? true)
            && (bottomBar.map { button.maxY <= $0.minY + 1 } ?? true)
    }
}
