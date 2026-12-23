import Foundation
import Testing
@testable import AlbumistCore

/// The launch texts against App Store Connect's field limits and against what the app does
/// (findings of the reviews of 30.11.2026, A82, Texte: R-04, R-06, V-05, V-09, V-10, F-02, F-03,
/// F-09). The sentences that must read the same everywhere are in `PromiseWordingTests`; this
/// file holds the checks that came with the A82 text pull request.
@Suite("Launch texts")
struct LaunchTextsTests {
    static func text(_ path: String) throws -> String { try PromiseWordingTests.text(path) }
    static func flat(_ path: String) throws -> String { try PromiseWordingTests.flat(path) }

    /// The text of the first fenced block after `heading` (the lines between the two fences).
    static func block(after heading: String, in path: String) throws -> String {
        let source = try text(path)
        let start = try #require(source.range(of: heading), "\(path): \(heading) not found")
        let rest = source[start.upperBound...]
        let open = try #require(rest.range(of: "```"), "\(path): no block after \(heading)")
        let body = rest[open.upperBound...].drop { $0 != "\n" }.dropFirst()
        let close = try #require(body.range(of: "\n```"), "\(path): block after \(heading) not closed")
        return String(body[..<close.lowerBound])
    }

    /// R-06: the notes field takes 4,000. Whether App Store Connect counts characters or bytes is
    /// not documented, and the typographic quotes are three bytes each, so the block stays within
    /// 4,000 bytes. The video goes as an attachment, so no link is left to add.
    @Test func reviewNotesFitTheField() throws {
        let notes = try Self.block(after: "## English (paste this block)", in: "docs/launch/APP_REVIEW_NOTES.md")
        #expect(notes.utf8.count <= 4000, "\(notes.utf8.count) bytes")
        #expect(notes.hasPrefix("Albumist finds"))
        #expect(!notes.contains("[LINK-VIDEO]"))
        #expect(!notes.contains("60-second"), "the screen recording is about 70 seconds (R-06)")
    }

    /// Store rules review 23.12.2026 (A191, W2; App Review Guidelines 2.3.1(a), 5.1.2(i)): the notes said "no photos, album
    /// names, or trips are sent", while the film asks Apple for the ways between a trip's places and for Look Around
    /// (`FilmRoads`, `FilmSnapshotGround`). They name what goes out, and the pages and the switch as the app calls them.
    @Test func reviewNotesSayWhatGoesToApple() throws {
        let notes = try Self.block(after: "## English (paste this block)", in: "docs/launch/APP_REVIEW_NOTES.md")
        let german = try Self.flat("docs/launch/APP_REVIEW_NOTES.md")
        for said in ["the roads between the trip’s places and for Look Around", "it sends photo coordinates, never photos or names", "sample trip movies never count",
                     "the start page (“Trips”)", "“Globe”", "Map images come from Apple"] {
            #expect(notes.contains(said), "missing: \(said)")
        }
        for wrong in ["or trips are sent", "(“Suggestions”)"] { #expect(!notes.contains(wrong), "\(wrong)") }
        #expect(german.contains("nach den Straßen zwischen den Orten der Reise") && !german.contains("Albumnamen und Reisen gehen nicht dorthin"))
    }

    /// Store rules review 23.12.2026 (A191, W1; App Review Guideline 2.3.2): the store texts advertised the film and said only
    /// that 10 albums are free. Description, launch-week text and in-app purchase name films and albums, with the numbers the
    /// app counts to, and fit App Store Connect's fields.
    @Test func storeTextsNameTheFreeMovies() throws {
        let films = FreeFilmLedger.limit
        #expect(try Self.text("App/Albumist/Platform/Purchases.swift").contains("static let freeAlbumLimit = 10"))
        let store = [("docs/launch/APP_STORE_DE.md", "**Beschreibung**", "Die ersten \(films) Reisen als Film und die ersten 10 Alben sind kostenlos.",
                      "beliebig viele Reise-Filme und Alben", "- Startwoche: `", "- Beschreibung (max. 45): `", "Filme und Alben",
                      "Mitgezählt werden auch eigene Alben, die Albumist ergänzt."),
                     ("docs/launch/APP_STORE_EN.md", "**Description**", "Play your first \(films) trips as movies and create your first 10 albums for free.",
                      "unlimited trip movies and albums", "- Launch week: `", "- Description (max 45): `", "movies and albums",
                      "Adding to an album you already have counts, too.")]
        for (path, heading, free, unlocked, launchWeek, purchase, both, counts) in store {
            let description = try Self.block(after: heading, in: path)
            #expect(description.count <= 4000, "\(path): \(description.count)")
            #expect(description.contains(free) && description.contains(unlocked), "\(path) does not say what is free")
            // An album of the user's that Albumist adds to takes a free slot as well (`FreeAlbumLedger.cost(of:)`).
            #expect(description.contains(counts), "\(path) does not say that added-to albums count")
            for (field, limit) in [(launchWeek, 170), (purchase, 45)] {
                let rest = try #require(try Self.text(path).components(separatedBy: field).dropFirst().first, "\(path): \(field)")
                let value = rest.prefix { $0 != "`" }
                #expect(value.count <= limit && value.contains(both), "\(path): \(value) (\(value.count) of \(limit))")
            }
        }
    }

    /// The most the personal sentence of the nomination may take (recommendation B + C, about
    /// 240 characters), so the details still fit with it.
    static let personalSentenceRoom = 260

    /// F-02: Apple's nomination template limits the name to 60, the description to 1,000 and
    /// "Helpful Details" to 500 characters; the details keep room for the personal sentence.
    @Test func featuringFieldsFitApplesLimits() throws {
        let path = "docs/launch/FEATURING_NOMINATION.md"
        let name = try Self.block(after: "**Nomination Name**", in: path)
        let description = try Self.block(after: "**Description**", in: path)
        let details = try Self.block(after: "**Helpful Details**", in: path)
        #expect(name.count <= 60, "name: \(name.count)")
        #expect(description.count <= 1000, "description: \(description.count)")
        // While the placeholder stands, the rest keeps room for the sentence; once Fuchs put his
        // sentence in, the whole field must fit.
        if details.hasPrefix("[PERSONAL SENTENCE] ") {
            let withoutSentence = details.replacingOccurrences(of: "[PERSONAL SENTENCE] ", with: "")
            #expect(withoutSentence.count + 1 + Self.personalSentenceRoom <= 500, "details: \(withoutSentence.count)")
        } else {
            #expect(details.count <= 500, "details: \(details.count)")
        }
        let text = try Self.flat(path)
        #expect(!text.contains("Apple nennt für keines der Felder eine Zeichengrenze"))
    }

    /// F-03: one sentence of the nomination said every trip plays as a film (a trip in one place
    /// is a photo story), one said every TestFlight build passes the stress test and the audit
    /// (the fast gate runs neither). F-09: the app says "movie", so the English texts do too.
    @Test func featuringSaysOnlyWhatHolds() throws {
        let text = try Self.flat("docs/launch/FEATURING_NOMINATION.md")
        for wrong in ["plays any trip", "Before any TestFlight build goes out"] {
            #expect(!text.contains(wrong), "\(wrong)")
        }
        for path in ["docs/launch/PRESS_KIT.md", "docs/launch/SCREENSHOTS_VIDEO_PLAN.md"] {
            let other = try Self.flat(path)
            for wrong in ["jede Reise lässt sich als ruhiger Film", "Erlebe jede Reise", "Relive every trip"] {
                #expect(!other.contains(wrong), "\(path): \(wrong)")
            }
        }
        #expect(text.contains("Every build for testers and the App Store must pass"))
        for path in ["docs/launch/APP_STORE_EN.md", "docs/launch/PRESS_KIT.md", "docs/launch/FEATURING_NOMINATION.md"] {
            #expect(!(try Self.flat(path)).contains("calm film"), "\(path): film, not movie")
        }
    }

    /// V-09, V-10: undo takes back what Albumist created and changed and names what it leaves
    /// (`UndoRemainder`): albums taken over after an interruption, albums the user put photos in
    /// or renamed again. So no outside text promises that everything is as it was.
    @Test func noTextPromisesThatEverythingIsUndone() throws {
        let paths = ["docs/launch/APP_STORE_DE.md", "docs/launch/APP_STORE_EN.md", "docs/launch/PRESS_KIT.md",
                     "docs/launch/FEATURING_NOMINATION.md", "docs/launch/APP_REVIEW_NOTES.md",
                     "docs/launch/SCREENSHOTS_VIDEO_PLAN.md", "website/pages/de/index.html", "website/pages/en/index.html",
                     "website/pages/de/support.html", "website/pages/en/support.html"]
        let wrong = ["ist alles wieder wie vorher", "puts everything back the way it was", "Everything can be undone",
                     "reverts everything", "nimmt alles zurück", "und alles lässt sich rückgängig machen",
                     "and everything can be undone", "kannst alles rückgängig machen", "you can undo everything",
                     "jede Änderung in der App rückgängig", "undo every change", "legt nur Alben und Ordner",
                     "only creates albums and folders", "Jede Änderung vorher sichtbar und rückgängig",
                     "Every change is previewed and can be undone", "Jede Änderung lässt sich rückgängig machen",
                     "Every change can be undone", "Nichts ist endgültig", "Undo it all"]
        for path in paths {
            let text = try Self.flat(path)
            for sentence in wrong {
                #expect(!text.contains(sentence), "\(path): \(sentence)")
            }
        }
        #expect(try Self.flat("website/pages/de/support.html").contains("benennt es auch deine eigenen Alben um oder verschiebt sie"))
        #expect(try Self.flat("website/pages/en/support.html").contains("it also renames or moves your own albums"))
    }

    /// V-05: every way something leaves through sharing is named, in PRIVACY.md and on the
    /// website, and the start page no longer says the originals are never copied (sharing a
    /// photo writes it to the app's temporary folder for the share sheet).
    @Test func sharingNamesEveryWay() throws {
        let privacy = try Self.flat("docs/PRIVACY.md")
        for way in ["Eine Seite des Reisepasses als Bild", "„Liste teilen“", "Ein Foto", "Kurzbefehl „Offene Vorschläge“", "Diagnose"] {
            #expect(privacy.contains(way), "PRIVACY.md: \(way)")
        }
        // "Deine Foto-Geschichte" and its "Text teilen" left 1.0 (Fuchs 16.12.2026, E30-70). The website still names
        // them until its next publication, which needs Fuchs' word (E30-63); a way less is no promise broken. The same goes
        // for the atlas picture: the passport's page took its place (E30-109) and says less (no town, no photo).
        #expect(!privacy.contains("Foto-Geschichte") && !privacy.contains("„Text teilen“"), "PRIVACY.md names the story again")
        let de = try Self.flat("website/pages/de/datenschutz.html")
        for way in ["Reise-Atlas als Bild", "„Deine Foto-Geschichte“ als Text", "die Liste der Alben, die {{APP_NAME}} angelegt oder ergänzt hat",
                    "einzelne Fotos", "Kurzbefehl „Offene Vorschläge“", "Kopie in einem eigenen, vorübergehenden Ordner",
                    "den Namen deines Lieblingsziels"] {
            #expect(de.contains(way), "datenschutz.html: \(way)")
        }
        let en = try Self.flat("website/pages/en/privacy.html")
        for way in ["Travel Atlas as an image", "“Your photo story” as text", "the list of albums {{APP_NAME}} created or added to",
                    "single photos", "“Open suggestions” shortcut", "copy in a temporary folder of its own",
                    "the name of your favorite destination"] {
            #expect(en.contains(way), "privacy.html: \(way)")
        }
        // The atlas image names the favourite destination (second check of A82, round 1).
        #expect(!de.contains("Das Atlas-Bild enthält keine Ortsdaten"))
        #expect(!en.contains("The atlas image contains no location data"))
        // The passport's page names countries alone (`PassportPageView.isShared`).
        #expect(privacy.contains("keine Ortsnamen, keine Fotos und nicht dein Zuhause"))
        #expect(!(try Self.flat("website/pages/de/index.html")).contains("verändert oder kopiert"))
        #expect(!(try Self.flat("website/pages/en/index.html")).contains("changed or copied"))
    }

    /// The sentence on the map images, as the website and the app say it: "die Ausschnitte", since the trip film loads the
    /// next flight's areas a little earlier (second check of the film 2.12.2026, K7).
    static let mapImagesDE = "Die Karte „Deine Welt“ lädt ihre Kartenbilder von Apple, nur für die Ausschnitte, die sie zeigt."
    static let mapImagesEN = "The “Your World” map loads its map images from Apple, only for the areas it shows."
    /// The app says it for the trip movies too: they load their own map images, from the start page as well (A191).
    static let appMapImagesDE = "Die Karte „Deine Welt“ und die Reise-Filme laden ihre Kartenbilder von Apple, nur für die Ausschnitte, die sie zeigen."
    static let appMapImagesEN = "The “Your World” map and trip movies load their map images from Apple, only for the areas they show."

    /// R-04: the website's privacy policy names the map images from Apple, as PRIVACY.md does,
    /// and that the map follows the place-name switch.
    @Test func websiteNamesTheMapImages() throws {
        let de = try Self.flat("website/pages/de/datenschutz.html")
        #expect(de.contains("<h3>2.4 Karte „Deine Welt“ (abschaltbar)</h3>"))
        #expect(de.contains(Self.mapImagesDE))
        #expect(de.contains("Die Karte folgt demselben Schalter wie die Ortsnamen"))
        let en = try Self.flat("website/pages/en/privacy.html")
        #expect(en.contains("<h3>2.4 The “Your World” map (can be turned off)</h3>"))
        #expect(en.contains(Self.mapImagesEN))
        #expect(en.contains("The map follows the same setting as place names"))
        let privacy = try Self.flat("docs/PRIVACY.md")
        #expect(privacy.contains("Die Karte lädt ihre Kartenbilder von Apple"))
        // The film loads the next flight's areas early, under the title card too (second check 2.12.2026, K7: the website
        // said "the area it's showing" and named only the photo).
        #expect(de.contains("die Ausschnitte des nächsten Flugs lädt er schon verdeckt, unter dem Vorspann und während ein Foto"))
        #expect(en.contains("it loads the areas of the next flight ahead of time, hidden under the title card and while a photo"))
        #expect(privacy.contains("unter dem Vorspann") && !privacy.contains("den sie gerade zeigt"))
    }

    /// R-04, the app (Z47): the settings name the map images too, behind "Mehr erfahren" under the
    /// switch they follow and in "Was dein Gerät verlässt", with what Apple sees and how to turn
    /// them off; in both languages.
    @Test func theAppNamesTheMapImages() throws {
        let settings = try Self.flat("App/Albumist/Views/SettingsView.swift")
        #expect(settings.components(separatedBy: Self.appMapImagesDE).count - 1 == 2, "the footer's sentence and the privacy page")
        // The privacy page's text over three lines of code (SwiftLint's line_length): the catalog's
        // key is the joined text (`check_strings.py` finds every text of the app there).
        let catalog = try Self.flat("App/Albumist/Resources/Localizable.xcstrings")
        #expect(catalog.contains(Self.appMapImagesDE + " Apple sieht dabei die Ausschnitte und die IP-Adresse deines Geräts, nie ein Foto,"
                                 + " einen Namen oder eine Stecknadel. Auch das schaltest du unter „Orte online genauer bestimmen“ aus; dann gibt es"
                                 + " keine Karte und keine Reise-Filme."))
        #expect(catalog.components(separatedBy: Self.appMapImagesEN).count - 1 == 2, "the English of both")
    }
}
