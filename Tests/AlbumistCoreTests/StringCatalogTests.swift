import Foundation
import Testing
import AlbumistTestSupport

/// Design review W5 (15.11.2026): counts read "1 Fotos und Videos" or "von 1 Schritten"
/// because their catalog entries had no plural forms. Strings with several numbers use
/// substitutions (`%#@name@`), which only Xcode checks; this test checks them on Linux too:
/// every substitution a value names is defined with an argument number and both plural forms,
/// and every count string listed below varies by plural in German and English.
@Suite("String catalog")
struct StringCatalogTests {
    static func catalog() throws -> [String: [String: Any]] {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let data = try Data(contentsOf: root.appendingPathComponent("App/Albumist/Resources/Localizable.xcstrings"))
        let json = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        return try #require(json["strings"] as? [String: [String: Any]])
    }

    static func localization(_ entry: [String: Any], _ language: String) -> [String: Any]? {
        (entry["localizations"] as? [String: Any])?[language] as? [String: Any]
    }

    static func hasPluralForms(_ node: [String: Any]?) -> Bool {
        guard let plural = (node?["variations"] as? [String: Any])?["plural"] as? [String: Any] else { return false }
        return plural["one"] != nil && plural["other"] != nil
    }

    @Test func everySubstitutionIsDefined() throws {
        let pattern = try Regex("%#@([A-Za-z0-9_]+)@")
        var problems: [String] = []
        for (key, entry) in try Self.catalog() {
            for language in ["de", "en"] {
                guard let loc = Self.localization(entry, language),
                      let value = (loc["stringUnit"] as? [String: Any])?["value"] as? String else { continue }
                let named = Set(value.matches(of: pattern).map { String($0.output[1].substring ?? "") })
                let defined = loc["substitutions"] as? [String: [String: Any]] ?? [:]
                if named != Set(defined.keys) { problems.append("\(language) \(key): uses \(named.sorted()), defines \(defined.keys.sorted())") }
                for (name, sub) in defined {
                    if sub["argNum"] as? Int == nil { problems.append("\(language) \(key): \(name) has no argNum") }
                    if !Self.hasPluralForms(sub) { problems.append("\(language) \(key): \(name) lacks one/other") }
                }
            }
        }
        #expect(problems.isEmpty, "\(problems.joined(separator: "\n"))")
    }

    /// Counts that can be 1 and were singled out by the design review.
    static let countStrings = [
        "%lld %@ Fotos und Videos",
        "Erledigt: %lld von %lld Schritten",
        "Unterbrochen: %lld von %lld Schritten erledigt",
        "%lld von %lld Schritten",
        "von %lld Alben fertig",
        "%lld von %lld Alben fertig, %lld %@ Fotos einsortiert",
        "%lld Fotos ignoriert",
        "%lld %@ Fotos ignoriert",
        "Vorschlag mit %lld %@ Fotos",
        "%lld %@ Fotos kommen dazu",
        "Für diese Auswahl brauchst du %lld Alben. Kostenlos sind noch %lld. Mit einem einmaligen Kauf sortierst du unbegrenzt "
            + "und spielst deine Reisen als Film ab, ohne Abo.",
        // The free films (E30-21): the purchase sheet and the start page's line under the big trip.
        "Deine %lld kostenlosen Reise-Filme sind abgespielt. Mit einem einmaligen Kauf spielst du deine Reisen als Film ab und "
            + "legst unbegrenzt Alben an, ohne Abo.",
        "Kostenlos: noch %lld Reisen als Film",
        "Die ersten %lld Filme sind kostenlos.",
        // "Deine ersten Alben" keeps what is left of it for the visit, down to one album (VoiceOver hears the number).
        "%lld %@ Alben ansehen",
        // "Dein Zuhause".
        "%lld Tage mit Fotos",
        // "Sortiert" › "Mehr erfahren" (I-02).
        "%lld %@ Fotos sind teilweise sortiert: Sie liegen schon in einem passenden Album, aber noch nicht in allen.",
        // A check that gave photos analysed before their labels ("Themen" or "Dokumente" on).
        "Beim Prüfen %lld %@ Fotos für die neuen Bereiche angesehen.",
        "Beim Prüfen %lld %@ neue Fotos analysiert und %lld %@ weitere für die neuen Bereiche angesehen.",
        "Für die neuen Bereiche fehlen noch %lld %@ Fotos.",
    ]

    @Test(arguments: countStrings)
    func countVariesByPlural(_ key: String) throws {
        let entry = try #require(try Self.catalog()[key], "\(key) is missing")
        for language in ["de", "en"] {
            let loc = try #require(Self.localization(entry, language), "\(key) has no \(language)")
            let subs = loc["substitutions"] as? [String: [String: Any]] ?? [:]
            #expect(Self.hasPluralForms(loc) || (!subs.isEmpty && subs.values.allSatisfy(Self.hasPluralForms)),
                    "\(language) \(key) does not vary by plural")
        }
    }

    /// Design review W4: one word for photos. "Aufnahmen", "Bilder" and "Medien" are gone from
    /// the catalog, except in the analysis show that is rebuilt elsewhere (ScanShow).
    @Test func photosAreCalledFotos() throws {
        let allowed: Set<String> = ["%lld %@ Aufnahmen"]
        let words = try Regex("\\b(Aufnahmen|Bilder|Medien)\\b")
        let left = try Self.catalog().keys.filter { $0.contains(words) && !allowed.contains($0) }
        #expect(left.isEmpty, "\(left.sorted())")
    }

    /// Z243 (Fuchs' iPhone, 16.12.2026): iOS lists an app's own language in Settings only when the iPhone has more than
    /// one preferred language, unless the app asks for it with `UIPrefersShowingLanguageSettings` (Apple, WWDC24 „Build
    /// multilingual-ready apps“). Without it, an iPhone set to German alone could not choose English for Albumist.
    @Test func theLanguageCanBeChosenOnAnIPhoneWithOneLanguage() throws {
        let project = try AppSource.read("App/project.yml")
        let lines = project.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }
        #expect(lines.contains("UIPrefersShowingLanguageSettings: true"), "the Info.plist does not ask iOS to show the choice")
        let english = try Self.catalog().values.filter { Self.localization($0, "en") != nil }
        #expect(!english.isEmpty, "the catalog has no English: the choice would offer nothing")
    }

    /// An iPhone in neither German nor English shows English (E30-15, point 3; store rules review 23.12.2026, A191): iOS takes
    /// the development region when none of the user's languages is in the app (Apple QA1828), and that was German. What the
    /// built app says: `otherLanguagesSeeEnglishAndGermanStaysTheSource` on the Mac. Every text must then have English.
    @Test func anIPhoneInAnotherLanguageShowsEnglish() throws {
        let lines = try AppSource.read("App/project.yml").split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }
        #expect(lines.contains("CFBundleDevelopmentRegion: en"), "an iPhone in French would show German")
        #expect(lines.contains("developmentLanguage: de"), "the texts are written in German")
        for name in ["Localizable", "InfoPlist", "AppShortcuts"] {
            let data = Data(try AppSource.read("App/Albumist/Resources/\(name).xcstrings").utf8)
            let strings = try #require((try JSONSerialization.jsonObject(with: data) as? [String: Any])?["strings"] as? [String: [String: Any]])
            let missing = strings.filter { !$0.key.isEmpty && Self.localization($0.value, "en") == nil }.keys.sorted()
            #expect(missing.isEmpty, "\(name): \(missing)")
        }
    }
}
