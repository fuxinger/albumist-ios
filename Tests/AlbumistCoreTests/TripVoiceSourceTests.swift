import Foundation
import Testing
import AlbumistTestSupport

/// Trips and films with Siri, Shortcuts and the iPhone's search as the App wires them (A217, E30-151); which trip is meant and what is refused
/// is in `TripVoiceTests`. The App does not build on Linux, so these read its code and its catalogs.
@Suite("Trips with Siri in the App")
struct TripVoiceSourceTests {
    static let folder = "App/Albumist/App"
    static let intents = "App/Albumist/App/TripIntents.swift", entity = "App/Albumist/App/TripEntity.swift"
    static let entities = "App/Albumist/App/AppEntities.swift", shortcuts = "App/Albumist/App/Shortcuts.swift"

    static func code(_ path: String) throws -> String { AppSource.code(try AppSource.read(path), keepStrings: true) }

    static func body(_ path: [String], in file: String) throws -> String {
        try #require(AppSource.body(of: path, in: try code(file)), "\(path) is not there")
    }

    static func catalog(_ name: String) throws -> [String: Any] {
        let data = Data(try AppSource.read("App/Albumist/Resources/\(name).xcstrings").utf8)
        let file = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        return try #require(file["strings"] as? [String: Any])
    }

    // MARK: Nothing for a server

    /// "Fotos und Auswertungen verlassen nie das iPhone". What an app offers under one of Apple's schemas, as a tool or to share is what Siri AI
    /// takes to its models, on Apple's servers too (developer.apple.com/documentation/appintents/siri-ai-developer-preview): none of it here.
    @Test func nothingIsOfferedToAModelOnAServer() throws {
        let files = AppSource.swiftFiles(under: Self.folder)
        #expect(files.contains(Self.intents) && files.contains(Self.entity))
        for path in AppSource.swiftFiles(under: "App/Albumist") where try Self.code(path).contains("import AppIntents") {
            let code = try Self.code(path)
            for wrong in ["schema:", "@AppIntent", "@AppEntity", "@AppEnum", "@Assistant", "Transferable", "appEntityIdentifier", "RelevantIntent",
                          "ShowsSnippet", "IntentFile", "import Photos", "UIImage", "import FoundationModels"] {
                #expect(!code.contains(wrong), "\(path): \(wrong)")
            }
            for image in AppSource.calls(of: "DisplayRepresentation.Image(", in: code) { #expect(image.hasPrefix("systemName:"), "\(path): \(image)") }
        }
    }

    /// A trip gives its name, its time, the number of its photos and its countries; no town, which only finds it inside the app.
    @Test func whatATripGivesAway() throws {
        let entity = try Self.body(["struct TripEntity"], in: Self.entity)
        let stored = entity.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { $0.hasPrefix("var ") && !$0.contains("{") }.map { $0.dropFirst(4).prefix { $0 != ":" } }
        #expect(stored == ["id", "title", "details", "countries"])
        let made = try Self.body(["extension TripEntity", "init("], in: Self.entity)
        #expect(!made.contains("places") && !made.contains("AssetID"))
        #expect(made.contains("Counted.join([trip.when(), String(localized: \"\\(trip.photos) \\(trip.photos.formatted()) Fotos\")]"))
    }

    /// iOS may take the words of phrases apart for more than finding them (Apple's note on App Shortcuts): a trip's name is in none.
    @Test func noPhraseHasATripsName() throws {
        let code = try Self.code(Self.shortcuts)
        let provider = try Self.body(["struct AlbumistShortcuts"], in: Self.shortcuts)
        let parameters = Set(provider.components(separatedBy: "\\(\\.$").dropFirst().map { String($0.prefix { $0 != ")" }) })
        #expect(parameters == ["country", "target"])
        #expect(try Self.body(["struct OpenCountryIntent"], in: Self.shortcuts).contains("var target: CountryEntity"))
        #expect(!code.contains("OpenTripIntent()"))
    }

    // MARK: The iPhone is unlocked

    /// The names of trips are nothing for the lock screen, and nothing opens there.
    @Test func everyIntentOfATripNeedsTheIPhoneUnlocked() throws {
        let code = try Self.code(Self.intents), intents = code.components(separatedBy: "\nstruct ").dropFirst().filter { $0.contains("Intent {") }
        #expect(intents.count == 6)
        for intent in intents {
            let name = intent.prefix { $0 != ":" }
            #expect(intent.contains("static let authenticationPolicy: IntentAuthenticationPolicy = .requiresAuthentication"), "\(name)")
            // Siri asks and answers over what is on the screen; the app comes once the trip is clear.
            let asksFirst = intent.contains("static let supportedModes: IntentModes = [.background, .foreground(.dynamic)]")
            #expect(asksFirst != intent.contains(": OpenIntent {"), "\(name)")
        }
    }

    /// Nor are the suggestions' names and a country's photos (Z601): every intent of the app but the one that only starts the analysis, and
    /// that opens the app, so iOS asks for the code itself.
    @Test func everyOtherIntentNeedsItToo() throws {
        let intents = try Self.code(Self.shortcuts).components(separatedBy: "\nstruct ").dropFirst().filter { $0.contains("Intent {") }
        #expect(intents.count == 4)
        for intent in intents {
            let name = String(intent.prefix { $0 != ":" })
            let needsIt = intent.contains("static let authenticationPolicy: IntentAuthenticationPolicy = .requiresAuthentication")
            #expect(needsIt != (name == "SortNewPhotosIntent"), "\(name)")
            if name == "SortNewPhotosIntent" { #expect(intent.contains("static var openAppWhenRun: Bool { true }")) }
        }
    }

    // MARK: The free films

    /// Siri asks before a free film is taken, and the film itself is still decided by the one gate on the trip's page: nothing here plays or
    /// counts one.
    @Test func siriDoesNotGoRoundTheGate() throws {
        let run = try Self.body(["enum TripVoiceRun"], in: Self.intents)
        let go = try #require(run.range(of: "case .go(let trip):")), after = String(run[go.upperBound...])
        let asks = try #require(after.range(of: "if film { try await askForFreeFilm(trip, by: intent) }"))
        let opens = try #require(after.range(of: "AppModel.shared.arrival = film ? .film(target) : .trip(target)"))
        #expect(asks.upperBound < opens.lowerBound, "it opens before she asks")
        let ask = try Self.body(["enum TripVoiceRun", "func askForFreeFilm("], in: Self.intents)
        let starts = try #require(ask.range(of: "purchases.start()"), "with Albumist closed nobody has asked the App Store (Z597)")
        #expect(try starts.upperBound < #require(ask.range(of: "await purchases.ready()")).lowerBound)
        #expect(ask.contains("knowsPurchase: purchases.purchaseState != .unknown, left: purchases.remainingFreeFilms)"))
        #expect(ask.contains("try await intent.requestConfirmation("), "a \"no\" has to end it")
        let code = try Self.code(Self.intents)
        for wrong in ["claimFilm", "FilmRequest", "FilmStarter", "try? await intent"] { #expect(!code.contains(wrong), "\(wrong)") }
        let page = try Self.code("App/Albumist/Views/Start/FilmAtArrival.swift")
        #expect(page.contains("if model.travel.plays(trip) { playing = trip } else { model.message = .noFilm }"))
        #expect(!page.contains("FilmRequest"))
        #expect(try Self.code("App/Albumist/Views/ProposalViews.swift").contains(".modifier(FilmAtArrival(trip: proposal.id, playing: $playing))"))
    }

    // MARK: The way

    /// The trip's page first, and the film on it; a film asked for before that has not begun is given up for whatever comes after it.
    @Test func theFilmComesOnItsTripsPage() throws {
        let go = try Self.body(["struct ArrivalGate", "func go("], in: "App/Albumist/Views/ArrivalGate.swift")
        #expect(go.contains("model.filmAtArrival = nil"))
        #expect(go.contains("if case .film = arrival { model.filmAtArrival = AppModel.AskedFilm(trip: trip) }"))
        let page = try Self.body(["struct FilmAtArrival"], in: "App/Albumist/Views/Start/FilmAtArrival.swift")
        #expect(page.contains("asked.trip == trip"), "another trip's page would play it")
        #expect(page.contains("asked.since.duration(to: .now) < .seconds(30)"), "a page looked at again would play it")
    }

    /// Siri waits a limited time for the films, and never answers from trips she read before her question.
    @Test func siriDoesNotWaitForever() throws {
        let prepare = try Self.body(["enum TripVoiceRun", "func prepare("], in: Self.intents)
        #expect(prepare.contains("ContinuousClock.now.advanced(by: .seconds(10))") && prepare.contains("!Task.isCancelled"))
        let open = try Self.body(["enum TripVoiceRun", "static func open("], in: Self.intents)
        #expect(open.contains("switch TripVoice.step(for: wish, film: film, input(films: films))"))
    }

    // MARK: The iPhone's search

    /// The trips go in with every change of them and all go out with "Analyse neu aufbauen", one change after the other; and a trip is found
    /// once, not also as the suggestion of its album.
    @Test func theSearchHasTheTripsOfNow() throws {
        let index = try Self.body(["enum SpotlightIndex"], in: Self.entities)
        #expect(index.components(separatedBy: "await before?.value").count == 3)
        #expect(index.contains("await replace(suggestions: [], countries: [], trips: [])"))
        #expect(index.contains("SpokenTrip.proposed(IntentData.trips(model))"))
        #expect(index.contains("IntentData.suggestions(model).filter { !areTrips.contains($0.id) }"))
        #expect(index.contains("deleteAppEntities(ofType: TripEntity.self)"))
        #expect(index.contains("CSSearchableIndex(name: \"trips\", protectionClass: .completeUntilFirstUserAuthentication)"))
        let rename = try Self.body(["func setUserTitle("], in: "App/Albumist/Model/AppModel.swift")
        #expect(rename.contains("SpotlightIndex.scheduleUpdate(self)"), "the old name would stay")
    }

    // MARK: The words

    /// At most ten shortcuts, each phrase with the app's name (iOS drops the others), and the same in both languages.
    @Test func thePhrases() throws {
        let provider = try Self.body(["struct AlbumistShortcuts"], in: Self.shortcuts)
        let lists = provider.components(separatedBy: "phrases: [").dropFirst().map { part in
            part.prefix { $0 != "]" }.split(separator: "\n").map { $0.trimmingCharacters(in: CharacterSet(charactersIn: " ,\"")) }.filter { !$0.isEmpty }
                .map { $0.replacingOccurrences(of: "\\(.applicationName)", with: "${applicationName}")
                    .replacing(#/\\\(\\\.\$(\w+)\)/#) { "${\($0.output.1)}" } }
        }
        #expect((1...10).contains(lists.count))
        let catalog = try Self.catalog("AppShortcuts")
        #expect(catalog.count == lists.count)
        var said: [String: Set<String>] = [:]
        for phrases in lists {
            let first = try #require(phrases.first)
            let entry = try #require(catalog[first] as? [String: Any], "\(first) is not in the catalog")
            let languages = try #require(entry["localizations"] as? [String: [String: [String: Any]]])
            for language in ["de", "en"] {
                let values = try #require(languages[language]?["stringSet"]?["values"] as? [String], "\(first): no \(language)")
                if language == "de" { #expect(values == phrases) }
                #expect(!values.isEmpty)
                for value in values {
                    #expect(value.components(separatedBy: "${applicationName}").count == 2, "\(value)")
                    // One phrase for two shortcuts: iOS takes either.
                    #expect(said[language, default: []].insert(value).inserted, "\(value) twice")
                }
                let parameters = Set((phrases + values).joined().matches(of: #/\$\{(\w+)\}/#).map { String($0.output.1) })
                #expect(parameters.count <= 2, "\(parameters)")
            }
        }
    }

    /// Every sentence of Siri's is in the catalog, in English too; `check_strings.py` does not see these places.
    @Test func everySentenceIsInBothLanguages() throws {
        let catalog = try Self.catalog("Localizable")
        let code = try Self.code(Self.intents)
        let refusals = try Self.body(["struct TripVoiceRefusal", "var localizedStringResource"], in: Self.intents)
        let asks = try Self.body(["enum TripVoiceRun", "func askForFreeFilm("], in: Self.intents)
        var sentences = Self.literals(in: refusals) + Self.literals(in: asks)
        #expect(sentences.count == 13, "\(sentences.count)")
        for call in ["requestValue(", "Summary(", "requestValueDialog: "] {
            let found = code.components(separatedBy: call).dropFirst().compactMap { Self.literals(in: "\"" + $0.drop { $0 != "\"" }.dropFirst()).first }
            #expect(!found.isEmpty, "\(call)")
            sentences += found
        }
        for sentence in sentences {
            let entry = try #require(catalog[sentence] as? [String: Any], "\(sentence) is not in the catalog")
            let english = (entry["localizations"] as? [String: [String: [String: String]]])?["en"]?["stringUnit"]?["value"] ?? ""
            #expect(!english.isEmpty && english != sentence, "\(sentence): no English")
            for place in ["%@", "%lld", "${country}", "${trip}"] { #expect(english.contains(place) == sentence.contains(place), "\(sentence): \(place)") }
        }
    }

    /// The string literals as the catalog has them.
    static func literals(in code: String) -> [String] {
        code.matches(of: #/"((?:[^"\\]|\\\((?:[^()]|\([^()]*\))*\)|\\.)*)"/#).map { match in
            String(match.output.1).replacing(#/\\\(\\\.\$(\w+)\)/#) { "${\($0.output.1)}" }
                .replacingOccurrences(of: "\\(left)", with: "%lld").replacing(#/\\\((?:[^()]|\([^()]*\))*\)/#, with: "%@")
        }
    }

    /// Apple takes no build in which an action's title, description or phrase names Siri or Apple (ITMS-90626): the upload is green, and the build
    /// never appears in TestFlight. Build 123 had "… fragt Siri, welche Reise du meinst" in two descriptions (Z580, 24.12.2026). Every text next
    /// to an action, in German and in English; `Siri` in the code's comments is fine.
    @Test func noActionNamesSiriOrApple() throws {
        let files = try AppSource.swiftFiles(under: "App/Albumist").filter { try Self.code($0).contains("import AppIntents") }
        #expect(files.contains(Self.intents) && files.contains(Self.entity) && files.contains(Self.entities) && files.contains(Self.shortcuts))
        let localizable = try Self.catalog("Localizable")
        var texts: Set<String> = []
        for path in files { texts.formUnion(Self.literals(in: try Self.code(path))) }
        #expect(texts.contains { $0.hasPrefix("Spielt den Film deiner Reise in ein Land.") }, "the descriptions are not read")
        var english = 0
        for text in texts {
            let translated = Self.translations(of: text, in: localizable)
            english += translated.count
            for said in [text] + translated { #expect(!Self.namesApple(said), "\(said)") }
        }
        #expect(english > 40, "\(english)")
        for (phrase, entry) in try Self.catalog("AppShortcuts") {
            let languages = (entry as? [String: Any])?["localizations"] as? [String: [String: [String: Any]]] ?? [:]
            let values = languages.values.flatMap { $0["stringSet"]?["values"] as? [String] ?? [] }
            #expect(!values.isEmpty, "\(phrase)")
            for said in [phrase] + values { #expect(!Self.namesApple(said), "\(said)") }
        }
    }

    @Test(arguments: [("Warst du dort mehrmals, fragt Siri, welche Reise du meinst.", true), ("Siri asks which trip you mean.", true),
                      ("Opens Apple’s Photos.", true), ("Hey SIRI", true), ("Warst du dort mehrmals, wählst du die Reise aus.", false),
                      ("Zeigt eine Ananas.", false), ("Shows a pineapple.", false)])
    func whatNamesApple(text: String, names: Bool) { #expect(Self.namesApple(text) == names) }

    static func namesApple(_ text: String) -> Bool { text.lowercased().contains(#/\b(?:siri|apple)/#) }

    static func translations(of text: String, in catalog: [String: Any]) -> [String] {
        let languages = (catalog[text] as? [String: Any])?["localizations"] as? [String: Any] ?? [:]
        func values(_ any: Any) -> [String] {
            guard let part = any as? [String: Any] else { return [] }
            return part.flatMap { key, inner in key == "value" ? [inner as? String].compactMap { $0 } : values(inner) }
        }
        return values(languages)
    }

    // MARK: The diagnosis

    @Test func theDiagnosisSaysHowOften() throws {
        #expect(try Self.body(["func diagnosticReport("], in: "App/Albumist/Model/AppModel.swift").contains("lines.append(TripVoiceStore.shared.use.report)"))
        let run = try Self.code(Self.intents)
        #expect(run.contains("TripVoiceStore.shared.opened(film: film)") && run.contains("TripVoiceStore.shared.opened(film: false)"))
        #expect(run.contains("TripVoiceStore.shared.refused(refusal)"))
    }
}
