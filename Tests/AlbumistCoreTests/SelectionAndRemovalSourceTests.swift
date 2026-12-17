import AlbumistTestSupport
import Foundation
import Testing

/// Two of Fuchs' findings on his iPhone, 17.12.2026 (A160), that the tests had let through: they checked that the buttons
/// do what the code says, not that a person understands them.
///
/// - F2: in "Alle Vorschläge" he ticked 72 suggestions with "Alle auswählen" and tapped "Fertig": nothing was made and the
///   ticks were gone („Wenn ich oben recht auf auswähle klicke und dann auf fetig passiert garnichts“). The button that
///   ends a selection drops the ticks, so it says "Abbrechen"; what is done with them is in the bar below.
/// - F3: a former home could only be taken out with a swipe („Früheres Zuhause lässt sich mit wischen löschen, muss man
///   aber erstmal drauf kommen“), the places beside it too. Every removal that a swipe offers has a visible way as well.
@Suite struct SelectionAndRemovalSourceTests {
    /// The app's own Swift files, comments and strings blanked unless `keepStrings`.
    private static func appFiles(keepStrings: Bool) throws -> [(path: String, code: String)] {
        try AppSource.swiftFiles(under: "App/Albumist").map { path in
            (path, AppSource.code(try AppSource.read(path), keepStrings: keepStrings))
        }
    }

    /// The word of each selection's ending button, by file and line: `selecting ? "…" : "Auswählen"`.
    static func selectionEndings(in files: [(path: String, code: String)]) throws -> [String: String] {
        let pattern = try Regex(#"selecting\s*\?\s*"([^"]*)"\s*:\s*"Auswählen""#)
        var found: [String: String] = [:]
        for file in files {
            for match in file.code.matches(of: pattern) {
                let line = file.code[..<match.range.lowerBound].reduce(1) { $1 == "\n" ? $0 + 1 : $0 }
                found["\(file.path):\(line)"] = match.output[1].substring.map(String.init) ?? ""
            }
        }
        return found
    }

    @Test func everySelectionEndsWithAbbrechen() throws {
        let endings = try Self.selectionEndings(in: Self.appFiles(keepStrings: true))
        // "Alle Vorschläge", a suggestion's photos, "Unsortiert".
        #expect(endings.count >= 3, "fewer selections found than the three known ones: \(endings)")
        for (place, word) in endings.sorted(by: { $0.key < $1.key }) {
            #expect(word == "Abbrechen", "\(place) ends its selection with „\(word)“: it drops the ticks, so it says „Abbrechen“ (A160 F2)")
        }
    }

    /// The check sees a "Fertig" where one is (the red case of the rule above).
    @Test func theCheckSeesAFertig() throws {
        let code = AppSource.code(#"Button(selecting ? "Fertig" : "Auswählen") { selecting.toggle() }"#, keepStrings: true)
        let endings = try Self.selectionEndings(in: [("Sample.swift", code)])
        #expect(endings == ["Sample.swift:1": "Fertig"])
    }

    /// Files whose swipe has a visible way elsewhere, with where it is.
    static let visibleElsewhere: [String: String] = [
        "App/Albumist/Views/SettingsView.swift": "history: „Rückgängig machen“ at the end of each receipt (PlanReceiptView) and on the row's long press",
    ]

    @Test func noRemovalIsOnlyASwipe() throws {
        let files = try Self.appFiles(keepStrings: false)
        var swiping: [String] = []
        for file in files where file.code.contains(".onDelete") || file.code.contains(".swipeActions") {
            swiping.append(file.path)
            let visible = file.code.contains("EditButton()") || Self.visibleElsewhere[file.path] != nil
            #expect(visible, "\(file.path) offers something only by a swipe: give it \"Bearbeiten\" (EditButton) or a visible button (A160 F3)")
        }
        #expect(swiping.contains("App/Albumist/Views/HomeSettingsView.swift"), "the check no longer sees the swipes of „Dein Zuhause“: \(swiping)")
        for path in Self.visibleElsewhere.keys {
            #expect(swiping.contains(path), "\(path) has no swipe any more: drop it from the list")
        }
    }

    /// "Dein Zuhause": "Bearbeiten" while something can be taken out, and while editing, so editing can always end;
    /// the places take part in it with the swipe's question.
    @Test func homeSettingsCanBeEditedInTheOpen() throws {
        let source = AppSource.code(try AppSource.read("App/Albumist/Views/HomeSettingsView.swift"))
        let squeezed = source.filter { !$0.isWhitespace }
        #expect(squeezed.contains("ifhasRemovable||editing.isEditing{ToolbarItem(placement:.topBarTrailing){EditButton()"))
        #expect(squeezed.contains(".disabled(!model.canChangeHome&&!editing.isEditing)"))
        #expect(squeezed.contains(".environment(\\.editMode,$editing)"))
        #expect(squeezed.contains("if!removable{editing=.inactive}"))
        #expect(squeezed.contains("ifletindex=offsets.first,model.personalPlaces.indices.contains(index){removingPlace=model.personalPlaces[index]}"))
    }
}
