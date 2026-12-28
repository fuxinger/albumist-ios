import Foundation
import Testing
import AlbumistTestSupport

/// English texts that said something else than the German ones (English review of all 1,345 texts, 23.12.2026, A191): words
/// that look like the German word and mean another thing, in the texts about access, deleting and what goes to Apple. Single
/// words that are wrong everywhere stand in `CatalogWordingTests.forbiddenEnglish`; here what is wrong only beside its German.
@Suite("English says what the German says")
struct EnglishMeaningTests {
    /// Every English form of a text, with its German key.
    static func english(where german: (String) -> Bool) throws -> [(key: String, text: String)] {
        try StringCatalogTests.catalog().filter { german($0.key) }.flatMap { key, entry in
            CatalogWordingTests.english(entry).map { (key, $0) }
        }
    }

    /// „Fotos freigeben“ is giving an app access. "Share photos" is sending them to somebody, against "No photo is ever
    /// uploaded". iOS says "access" and "select".
    @Test func givingAccessIsNotSharing() throws {
        let texts = try Self.english { CatalogWordingTests.matches($0, "\\bfreigeb|\\bfreigegeben|\\bfreigibst|\\b(gib|gibt)\\b[^.]*\\bfrei\\b") }
        #expect(texts.count >= 8, "the texts about access are not found: \(texts.map(\.key))")
        for (key, text) in texts { #expect(!CatalogWordingTests.matches(text, "\\bshar(e|es|ed|ing)\\b"), "\(key): \(text)") }
    }

    /// „Gemeinsame Fotos“ are in both albums. "Shared photos" are those of a shared album.
    @Test func photosInCommonAreNotSharedPhotos() throws {
        let texts = try Self.english { $0.contains("gemeinsame Fotos") }
        #expect(texts.contains { $0.text.contains("photos in common") } && texts.contains { $0.text.contains("photo in common") })
        for (key, text) in texts { #expect(!text.contains("shared"), "\(key): \(text)") }
    }

    /// What iOS asks before an album is removed, and what "Undo" takes out: nobody may read that photos are deleted.
    @Test func removingAnAlbumDoesNotSoundLikeDeletingPhotos() throws {
        for (key, text) in try Self.english(where: { $0.hasPrefix("iOS fragt nur, ob") }) { #expect(text.hasSuffix("not your photos."), "\(key): \(text)") }
        for (key, text) in try Self.english(where: { $0.contains("Albumists Fotos heraus") }) {
            #expect(CatalogWordingTests.matches(text, "takes out only the photos albumist added\\."), "\(key): \(text)")
        }
    }

    /// The only switch over what goes to Apple has one name, in the app and in the note for App Review.
    @Test func thePlacesSwitchHasOneName() throws {
        let german = "Orte online genauer bestimmen", name = "Look up places online"
        #expect(try Self.english { $0 == german }.map(\.text) == [name])
        let texts = try Self.english { $0.contains(german) }
        #expect(texts.count >= 8)
        for (key, text) in texts { #expect(text.contains(name), "\(key): \(text)") }
        let notes = try PromiseWordingTests.flat("docs/launch/APP_REVIEW_NOTES.md")
        #expect(notes.contains("“\(name)”") && !notes.contains("Refine places online"))
    }

    /// A text that names a button writes it as it stands on the button: “Keep Only What’s Done”, not “Keep only what’s done”
    /// (package #277 brought one, 28.12.2026). German has no such trap, English buttons are in title case.
    @Test func namedButtonsAreWrittenAsOnTheButton() throws {
        let texts = try Self.english { _ in true }
        let known = Set(texts.map(\.text))
        let written = Dictionary(texts.map { ($0.text.lowercased(), $0.text) }) { first, _ in first }
        var named = 0
        for (key, text) in texts {
            for match in text.matches(of: /“([^”%]+)”/) {
                let name = String(match.1)
                if known.contains(name) { named += 1; continue }
                #expect(written[name.lowercased()] == nil, "\(key): “\(name)” is “\(written[name.lowercased()] ?? "")” on the button")
            }
        }
        #expect(named >= 20, "the names of buttons are not found: \(named)")
    }

    /// Text of documents is left out only where the analysis knows them (docs/KNOWN_LIMITATIONS.md), so no "never"; and
    /// „Ausweise“ are passports too, which "ID cards" leaves out.
    @Test func sensitiveDocumentsPromiseNoMoreThanTheGerman() throws {
        let texts = try Self.english { $0.hasPrefix("Ausweise und medizinische Dokumente") }
        #expect(!texts.isEmpty)
        for (key, text) in texts {
            #expect(!text.contains("never") && text.contains("passports"), "\(key): \(text)")
            #expect(key.contains("die Albumist erkennt") && text.contains("recognizes"), "\(key): \(text)")
        }
    }

    /// What goes to Apple is said where the analysis runs: "Everything happens on your iPhone" and "only for city names" beside
    /// it said two things at once, and left out that coordinates go out.
    @Test func theProgressCardNamesWhatGoesToApple() throws {
        let card = try PromiseWordingTests.flat("App/Albumist/Views/AnalysisProgressCard.swift")
        let german = "Die Analyse läuft auf deinem iPhone. Nur für Ortsnamen gehen Koordinaten an Apple, nie ein Foto."
        #expect(card.contains(german))
        let english = "The analysis runs on your iPhone. Only coordinates go to Apple, for place names, never a photo."
        #expect(try Self.english { $0 == german }.map(\.text) == [english])
    }

    /// The passport counts countries. "The 195 states" are federal states to an American.
    @Test func thePassportCountsCountriesNotStates() throws {
        let texts = try Self.english { $0.contains("Staaten") }
        #expect(!texts.isEmpty)
        for (key, text) in texts { #expect(text.contains("countries") && !CatalogWordingTests.matches(text, "\\bstates\\b"), "\(key): \(text)") }
    }
}
