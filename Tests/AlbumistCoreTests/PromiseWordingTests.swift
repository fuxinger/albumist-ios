import Foundation
import Testing
@testable import AlbumistCore

/// What Albumist promises, against what it does (decisions Fuchs 18.11.2026, reviews P2-03,
/// P3-02, G7-01). Place names come from Apple's map service, from the first start on (E30-98), so
/// "Nichts wird hochgeladen" became "Kein Foto wird hochgeladen", and the onboarding says in one
/// sentence what leaves the device. Since E30-23 (2.12.2026) every trip lies in its country's
/// folder, towns of several visits get albums and whole countries only on request, so the store
/// texts say "Ein Ordner für jedes Land".
@Suite("Promise wording")
struct PromiseWordingTests {
    static let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()

    static func text(_ path: String) throws -> String {
        try String(contentsOf: root.appendingPathComponent(path), encoding: .utf8)
    }

    /// Swift source without its comments (string literals kept), so a sentence in a comment
    /// cannot stand in for the one on screen (review of bundle-i, 19.11.).
    static func withoutComments(_ source: String) -> String {
        var out = "", chars = Array(source), i = 0, inString = false
        while i < chars.count {
            let c = chars[i], next: Character? = i + 1 < chars.count ? chars[i + 1] : nil
            if inString {
                out.append(c)
                if c == "\\", let next { out.append(next); i += 2; continue }
                if c == "\"" { inString = false }
                i += 1
            } else if c == "\"" {
                inString = true; out.append(c); i += 1
            } else if c == "/", next == "/" {
                while i < chars.count, chars[i] != "\n" { i += 1 }
            } else if c == "/", next == "*" {
                i += 2
                while i + 1 < chars.count, !(chars[i] == "*" && chars[i + 1] == "/") { i += 1 }
                i += 2
            } else {
                out.append(c); i += 1
            }
        }
        return out
    }

    /// What goes to Apple: the photo locations and the language the names should come in
    /// (`SystemGeocoder` passes `preferredLocale`), nothing else from Albumist (second review
    /// of 752ba07: "nur Koordinaten" left out the language).
    /// One sentence everywhere (21.12.2026, E30-98), without a number: Fuchs lets Apple learn as many photo locations as the
    /// best result needs, and the trip movie may ask about a photo's exact place, so "etwa einen pro Gegend" would be wrong.
    static let placeNamesDE = "Für Ortsnamen und Reise-Filme schickt iOS Aufnahmeorte"
        + " (nur Koordinaten und die Sprache der Ortsnamen) an Apples Kartendienst"
    static let placeNamesEN = "For place names and trip movies, iOS sends photo locations"
        + " (only coordinates and the language for place names) to Apple’s map service"

    /// Whitespace folded, so a sentence wrapped across lines in Markdown is still found.
    static func flat(_ path: String) throws -> String {
        try said(text(path), path: path).split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    /// What a file says to the user: a Swift or YAML file without its comments (string
    /// literals kept).
    static func said(_ text: String, path: String) -> String {
        if path.hasSuffix(".swift") { return withoutComments(text) }
        if path.hasSuffix(".yml") || path.hasSuffix(".yaml") { return withoutYAMLComments(text) }
        return text
    }

    /// YAML without its comments: a `#` at the start of a line or after a space, outside double
    /// quotes, ends the line. A `#` in a single-quoted value is cut too: that can only fail the
    /// check, never pass it.
    static func withoutYAMLComments(_ yaml: String) -> String {
        yaml.split(separator: "\n", omittingEmptySubsequences: false).map { line -> Substring in
            var inQuotes = false, previous: Character = " "
            for index in line.indices {
                let c = line[index]
                if c == "\"", previous != "\\" { inQuotes.toggle() }
                if c == "#", !inQuotes, previous == " " || previous == "\t" { return line[..<index] }
                previous = c
            }
            return line
        }.joined(separator: "\n")
    }

    /// The self-check in the diagnostic report (A157, E30-106 point 9): every text on the diagnosis names the made-up examples
    /// that stand in it, in both languages; without that a reader of the report takes the example for photos of their own.
    @Test func theDiagnosisNamesTheMadeUpExamples() throws {
        let settings = try Self.flat("App/Albumist/Views/SettingsView.swift"), texts = try Self.text("App/Albumist/Resources/Localizable.xcstrings")
        #expect(settings.contains("Die Diagnose enthält nur Zustände, Zahlen und erfundene Beispiele, keine Fotos, Albumnamen oder Orte."))
        #expect(settings.contains("Zustände, Zahlen und erfundene Beispiele, keine Fotos, Namen oder Orte."))
        #expect(texts.contains("Diagnostics contain only status information, numbers, and made-up examples, no photos, album names, or places."))
        #expect(texts.contains("status information, numbers, and made-up examples, no photos, names, or places."))
        #expect(try Self.flat("website/pages/de/datenschutz.html")
            .contains("was der Selbsttest der App gefunden hat (nur Art, Anzahl und ein erfundenes Beispiel)"))
        #expect(try Self.flat("website/pages/en/privacy.html").contains("what the app’s self-check found (only the kind, the number and a made-up example)"))
        let privacy = try Self.flat("docs/PRIVACY.md")
        #expect(privacy.contains("ein fest eingebautes, erfundenes Beispiel, für alle gleich und nie aus deiner Mediathek"))
        #expect(privacy.contains("`analysis.selfCheck`"))
    }

    @Test func aCommentDoesNotCountAsTheSentence() {
        let source = """
        // Kein Foto wird hochgeladen.
        /* Kein Foto wird hochgeladen. */
        Text("Deine Fotos // bleiben")
        """
        let code = Self.withoutComments(source)
        #expect(!code.contains("Kein Foto"))
        #expect(code.contains("Text(\"Deine Fotos // bleiben\")"))
    }

    /// The same for the system's question in `App/project.yml` (second review of bundle-i: a
    /// YAML comment above the value passed the check).
    @Test func aYAMLCommentDoesNotCountAsTheSentence() {
        let yaml = """
        # Kein Foto wird hochgeladen, Originale werden nie verändert.
        NSPhotoLibraryUsageDescription: "Albumist liest deine Fotos." # Kein Foto wird hochgeladen
        Website: "https://albumist.app/#datenschutz"
        """
        let said = Self.said(yaml, path: "App/project.yml")
        #expect(!said.contains("Kein Foto"))
        #expect(said.contains("NSPhotoLibraryUsageDescription: \"Albumist liest deine Fotos.\""))
        #expect(said.contains("\"https://albumist.app/#datenschutz\""))
    }

    /// The files that make promises to the user: the app's strings, the store, the website.
    static let promises = [
        "App/Albumist/Resources/Localizable.xcstrings", "App/Albumist/Views/OnboardingView.swift", "App/Albumist/Views/SettingsView.swift",
        "docs/launch/APP_STORE_DE.md", "docs/launch/APP_STORE_EN.md", "docs/PRIVACY.md",
        "website/pages/de/index.html", "website/pages/en/index.html", "website/pages/de/support.html",
        "website/pages/en/support.html", "website/pages/de/datenschutz.html", "website/pages/en/privacy.html",
        "App/project.yml", "App/Albumist/Resources/InfoPlist.xcstrings",
    ]

    @Test func noPromiseThatNothingIsUploaded() throws {
        for path in Self.promises {
            let text = try Self.text(path)
            for wrong in ["Nichts wird hochgeladen", "Nothing is uploaded", "Keine Fotos werden hochgeladen", "Alles bleibt auf deinem",
                          "Es werden keine Fotos hochgeladen", "No photos are uploaded"] {
                #expect(!text.contains(wrong), "\(path): \(wrong)")
            }
        }
    }

    /// E30-98 (21.12.2026): place names come from Apple from the start, nobody chooses at the first start any more, so no text
    /// says so; none makes the places Apple learns fewer or rougher than they may be; and none says the absolute "your
    /// photos stay on your device" (V-04: sharing and iCloud Photos take photos elsewhere).
    @Test func noTextSaysPlaceNamesAreChosenAtTheFirstStart() throws {
        let paths = Self.promises + ["docs/launch/APP_REVIEW_NOTES.md", "docs/launch/PRESS_KIT.md", "docs/launch/FEATURING_NOMINATION.md",
                                     "docs/launch/SCREENSHOTS_VIDEO_PLAN.md", "docs/launch/BARRIEREFREIHEIT_ANGABEN.md",
                                     "docs/launch/LAUNCH_CHECKLIST.md"]
        for path in paths {
            let text = try Self.flat(path)
            for wrong in ["wählst du beim ersten Start", "wählt der Nutzer beim ersten Start", "wählt man beim ersten Start",
                          "beim ersten Start gewählt", "ohne Vorbelegung", "Mit Städten, Karte und Reise-Filmen",
                          "at first launch", "nothing is preselected", "With Cities, Map and Trip Movies",
                          "einen pro Gegend", "eine pro Rasterzelle", "wie beim Geocoder", "wie bei den Ortsnamen", "one per area",
                          "as with place names", "sample of photo locations", "einzelne Aufnahmeorte (nur", "single photo locations",
                          "sind alle ihre Daten weg", "removes all of its data", "Deine Fotos bleiben auf deinem Gerät",
                          "Your photos stay on your device", "keinen erkannten Text und keine Koordinaten",
                          "no recognized text and no coordinates"] {
                #expect(!text.contains(wrong), "\(path): \(wrong)")
            }
        }
    }

    @Test func onboardingSaysWhatLeavesTheDevice() throws {
        let onboarding = Self.withoutComments(try Self.text("App/Albumist/Views/OnboardingView.swift"))
        #expect(onboarding.contains("Kein Foto wird hochgeladen."))
        #expect(onboarding.contains("\(Self.placeNamesDE), nie ein Foto."))
        // Nothing to choose (E30-98), but where to turn it off, and the switch is there; on in a new installation.
        #expect(onboarding.contains("Das kannst du in Albumists Einstellungen unter „Orte online genauer bestimmen“ ausschalten."))
        #expect(Self.withoutComments(try Self.text("App/Albumist/Views/SettingsView.swift")).contains("$model.settings.privacy.allowOnlineGeocoding"))
        #expect(PrivacySettings().allowOnlineGeocoding)
    }

    /// The sentences themselves, where each promise is made (second review of 752ba07: the
    /// old texts in the settings, the privacy pages and PRIVACY.md passed the test unchanged).
    // A constant, not an inline list: the coverage map reads a test's name after its arguments.
    static let sentences: [(String, [String])] = [
        ("App/Albumist/Views/SettingsView.swift", [
            "Die Analyse läuft immer auf deinem Gerät. \(placeNamesDE), nie ein Foto.",
            "\(placeNamesDE). Das schaltest du unter „Orte online genauer bestimmen“ aus."
                + " Albumist lädt keine Fotos hoch.",
        ]),
        ("App/Albumist/Views/OnboardingView.swift", ["Kein Foto wird hochgeladen. Die Analyse läuft auf deinem Gerät.",
                                                   "\(placeNamesDE), nie ein Foto."]),
        ("docs/PRIVACY.md", ["Kein Foto wird hochgeladen;", "\(placeNamesDE); das ist von Anfang an so",
                             "und die Sprache der Ortsnamen", "IP-Adresse",
                             // What the self-check keeps in the database and in the copy that is part of the backup (A157).
                             "`analysis.selfCheck`", "`analysis.selfCheckRun`", "deine Antworten „Stimmt“ im Selbsttest", "`user.selfCheckConfirmed`)"]),
        ("website/pages/de/datenschutz.html", ["Kein Foto wird hochgeladen. \(placeNamesDE) – das kannst du in der App jederzeit ausschalten.",
                                               "nur Koordinaten und die Sprache der Ortsnamen, keine Fotos und keine Namen", "IP-Adresse",
                                               "Einstellungen › Datenschutz › Orte online genauer bestimmen",
                                               "Die Kopie enthält keine Fotos und keinen erkannten Text; geschützt ist sie wie dein Backup."]),
        ("website/pages/en/privacy.html", ["No photo is ever uploaded. \(placeNamesEN); you can turn this off in the app at any time.",
                                           "only coordinates and the language for place names, no photos and no names", "IP address",
                                           "The copy contains no photos and no recognized text; it is protected like your backup."]),
        ("website/pages/de/index.html", ["Kein Foto wird hochgeladen.", "\(placeNamesDE) – das kannst du in der App ausschalten.",
                                         "<h3>Ein Ordner für jedes Land</h3>"]),
        ("website/pages/en/index.html", ["No photo is ever uploaded.", "\(placeNamesEN); you can turn this off in the app.",
                                         "<h3>A folder for every country</h3>"]),
        ("website/pages/de/support.html", ["Nein, kein Foto wird hochgeladen.", "Nur f\(placeNamesDE.dropFirst()) – das kannst du in der App unter"]),
        ("website/pages/en/support.html", ["No, no photo is ever uploaded.", "Only f\(placeNamesEN.dropFirst()); you can turn this off in the app under"]),
        ("docs/launch/APP_STORE_DE.md", ["Kein Foto wird hochgeladen", "\(placeNamesDE) – das kannst du in den Einstellungen ausschalten"]),
        ("docs/launch/APP_STORE_EN.md", ["No photo is ever uploaded", "\(placeNamesEN); you can turn this off in Settings."]),
        // The system's question for photo access (review of bundle-i, 19.11.): one sentence of about two lines since
        // A159 point 19 (17.12.2026), reading and writing ("Alben") and that no photo is uploaded.
        ("App/project.yml", ["NSPhotoLibraryUsageDescription: \"Albumist macht aus deinen Fotos Reisen und Alben, ohne sie hochzuladen.\""]),
        ("App/Albumist/Resources/InfoPlist.xcstrings", ["Albumist turns your photos into trips and albums without uploading them."]),
    ]

    @Test(arguments: sentences)
    func everyPromiseSaysTheSameSentence(path: String, sentences: [String]) throws {
        let text = try Self.flat(path)
        for sentence in sentences { #expect(text.contains(sentence), "\(path): \(sentence)") }
    }

    /// The texts name Apple's service, never the interface behind it (`CLGeocoder` today, maybe
    /// MapKit's successor tomorrow, A79; review R-05, 30.11.2026), and the language goes along, so
    /// no text says that nothing else is sent.
    @Test func noTextNamesAnAppleInterfaceOrDeniesTheLanguage() throws {
        for path in Self.promises + ["docs/launch/APP_REVIEW_NOTES.md", "docs/launch/LAUNCH_CHECKLIST.md"] {
            let text = try Self.flat(path)
            for wrong in ["MapKit", "CLGeocoder", "MKReverseGeocoding", "keine anderen Daten", "No photos, names or other data",
                          "(nur Koordinaten)", "(coordinates only)"] {
                #expect(!text.contains(wrong), "\(path): \(wrong)")
            }
        }
    }

    @Test func theSentencesHaveEnglish() throws {
        let data = try Data(contentsOf: Self.root.appendingPathComponent("App/Albumist/Resources/Localizable.xcstrings"))
        let catalog = try #require((try JSONSerialization.jsonObject(with: data) as? [String: Any])?["strings"] as? [String: [String: Any]])
        let keys = catalog.keys.filter { $0.contains("Kein Foto wird hochgeladen") || $0.contains(Self.placeNamesDE) }
        #expect(keys.count >= 3)
        for key in keys {
            let english = ((catalog[key]?["localizations"] as? [String: Any])?["en"] as? [String: Any])?["stringUnit"] as? [String: Any]
            let value = try #require(english?["value"] as? String, "\(key)")
            #expect(value.contains("photo"), "\(key): \(value)")
            if key.contains(Self.placeNamesDE) { #expect(value.contains(Self.placeNamesEN), "\(key): \(value)") }
        }
    }

    /// E30-23 (Fuchs 2.12.2026): every trip is an album in its country's folder, towns visited
    /// several times get albums of their own, a country's album only comes with its switch. The
    /// store and the website say so, and none of them still promises country albums by default.
    @Test func storeTextsPromiseWhatTheDefaultsMake() throws {
        let places = PlaceSettings()
        #expect(places.includesCities && !places.includesCountries, "the defaults since E30-23: towns on, countries on request")
        #expect(places.albumLevels == [.locality])
        var said: [String: String] = [:]
        for (path, heading) in [("docs/launch/APP_STORE_DE.md", "**Beschreibung**"), ("docs/launch/APP_STORE_EN.md", "**Description**")] {
            // The description itself: the notes around it quote the old wording.
            let parts = try Self.flat(path).components(separatedBy: heading)
            try #require(parts.count == 2, "\(path)")
            let blocks = parts[1].components(separatedBy: "```")
            try #require(blocks.count > 2, "\(path)")
            said[path] = blocks[1]
        }
        for path in ["website/pages/de/index.html", "website/pages/en/index.html"] { said[path] = try Self.flat(path) }
        let de = said["docs/launch/APP_STORE_DE.md", default: ""], en = said["docs/launch/APP_STORE_EN.md", default: ""]
        #expect(de.contains("EIN ORDNER FÜR JEDES LAND In Fotos liegen deine Reisen im Ordner ihres Landes."))
        #expect(de.contains("Städte, in denen du mehrmals warst, bekommen ein eigenes Album, auf Wunsch auch ganze Länder."))
        #expect(en.contains("A FOLDER FOR EVERY COUNTRY In Photos, your trips sit in their country’s folder."))
        #expect(en.contains("Cities you’ve visited more than once get their own album, and whole countries can too, if you like."))
        let wrong = ["LÄNDER, AUF WUNSCH AUCH STÄDTE", "Alben für Länder an, auf Wunsch auch für Städte", "in Ländern und Städten",
                     "Länder (auf Wunsch auch Städte)", "Länder, auf Wunsch auch Städte", "im Album ihres Landes",
                     "CITIES IF YOU LIKE", "albums for countries, and for cities if you like", "in countries and cities automatically",
                     "countries (and cities if you like)", "Countries, and cities if you like", "in their country’s album"]
        for (path, text) in said.sorted(by: { $0.key < $1.key }) {
            for phrase in wrong { #expect(!text.contains(phrase), "\(path): \(phrase)") }
            #expect(!text.contains("Länder, Städte,") && !text.contains("countries, cities,"), "\(path)")
        }
    }
}
