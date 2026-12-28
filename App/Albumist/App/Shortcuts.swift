import AppIntents
import SwiftUI
import AlbumistCore

/// "Neue Fotos sortieren" for Shortcuts and Siri: opens Albumist and checks for new photos.
/// Nothing in the library changes without the user's confirmation in the app.
struct SortNewPhotosIntent: AppIntent {
    static let title: LocalizedStringResource = "Neue Fotos sortieren"
    static let description = IntentDescription("Öffnet Albumist und sucht nach neuen Fotos, für die es Vorschläge gibt.")
    static var openAppWhenRun: Bool { true }

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        guard let model = await IntentData.readyModel() else {
            return .result(dialog: "Richte Albumist zuerst in der App ein.")
        }
        // Paused by the user: the Pause stays until "Fortsetzen" in the app (AnalysisState.pausedByUser).
        if model.analysis.isPausedByUser {
            return .result(dialog: "Die Analyse ist pausiert. Tippe in Albumist auf „Fortsetzen“, damit sie weitergeht.")
        }
        model.startAnalysis()
        return .result(dialog: "Albumist sucht nach neuen Fotos. Neue Vorschläge findest du dann auf der Seite „Reisen“.")
    }
}

/// "Was hat Albumist für mich?": says how many suggestions are waiting, without opening the
/// app, and hands them to Shortcuts (for example to open one of them).
struct OpenSuggestionsIntent: AppIntent {
    static let title: LocalizedStringResource = "Offene Vorschläge"
    static let description = IntentDescription("Sagt dir, wie viele Albumvorschläge auf dich warten, und gibt sie an Kurzbefehle weiter.")
    /// It shows what is in the photos: not on a locked iPhone (Z601).
    static let authenticationPolicy: IntentAuthenticationPolicy = .requiresAuthentication

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<[SuggestionEntity]> & ProvidesDialog {
        guard let model = await IntentData.readyModel() else {
            return .result(value: [], dialog: "Richte Albumist zuerst in der App ein.")
        }
        let open = IntentData.suggestions(model)
        if open.isEmpty {
            return .result(value: [], dialog: "Alle Vorschläge sind entschieden.")
        }
        return .result(value: open, dialog: "\(open.count) Vorschläge warten auf dich.")
    }
}

/// Opens one suggestion. Also runs when a suggestion is tapped in Spotlight.
struct OpenSuggestionIntent: OpenIntent {
    static let title: LocalizedStringResource = "Vorschlag öffnen"
    static let description = IntentDescription("Öffnet einen Albumvorschlag in Albumist.")
    /// It shows what is in the photos: not on a locked iPhone (Z601).
    static let authenticationPolicy: IntentAuthenticationPolicy = .requiresAuthentication

    @Parameter(title: "Vorschlag")
    var target: SuggestionEntity

    @MainActor
    func perform() async throws -> some IntentResult {
        AppModel.shared.arrival = .page(.suggestion(AlbumistID(target.id)))
        return .result()
    }
}

/// "Zeig meine Fotos aus Italien": opens the photos of one country from the travel atlas.
/// Also runs when a country is tapped in Spotlight.
struct OpenCountryIntent: OpenIntent {
    static let title: LocalizedStringResource = "Fotos aus einem Land zeigen"
    static let description = IntentDescription("Zeigt in Albumist alle Fotos, die in einem Land aufgenommen wurden.")
    /// It shows what is in the photos: not on a locked iPhone (Z601).
    static let authenticationPolicy: IntentAuthenticationPolicy = .requiresAuthentication

    @Parameter(title: "Land")
    var target: CountryEntity

    @MainActor
    func perform() async throws -> some IntentResult {
        AppModel.shared.arrival = .page(.country(target.id))
        return .result()
    }
}

struct AlbumistShortcuts: AppShortcutsProvider {
    /// The trips first: Albumist is a travel app. Ten are the most iOS takes. A trip's name is in none of the phrases, only the country, which
    /// was there before: what iOS makes of the words in phrases Apple says less clearly than of the search's index (`docs/PRIVACY.md`).
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: PlayCountryFilmIntent(),
            phrases: [
                "Spiel meinen Film aus \(\.$country) in \(.applicationName)",
                "Spiel meinen \(.applicationName) Film aus \(\.$country)",
                "Zeig meinen Film aus \(\.$country) in \(.applicationName)"
            ],
            shortTitle: "Film aus einem Land",
            systemImageName: "play.rectangle"
        )
        AppShortcut(
            intent: PlayLatestFilmIntent(),
            phrases: [
                "Spiel meinen letzten Film in \(.applicationName)",
                "Spiel meinen letzten \(.applicationName) Film",
                "Zeig den Film meiner letzten Reise in \(.applicationName)"
            ],
            shortTitle: "Neuester Film",
            systemImageName: "play.circle"
        )
        AppShortcut(
            intent: PlayTripFilmIntent(),
            phrases: [
                "Spiel einen Reisefilm in \(.applicationName)",
                "Spiel einen \(.applicationName) Film",
                "Zeig einen Reisefilm in \(.applicationName)"
            ],
            shortTitle: "Reisefilm",
            systemImageName: "film"
        )
        AppShortcut(
            intent: ShowCountryTripIntent(),
            phrases: [
                "Zeig meine Reise nach \(\.$country) in \(.applicationName)",
                "Zeig meine Reise in \(\.$country) in \(.applicationName)",
                "Öffne meine Reise nach \(\.$country) in \(.applicationName)"
            ],
            shortTitle: "Reise in ein Land",
            systemImageName: "suitcase"
        )
        AppShortcut(
            intent: ShowLatestTripIntent(),
            phrases: [
                "Zeig meine letzte Reise in \(.applicationName)",
                "Öffne meine letzte Reise in \(.applicationName)",
                "Meine letzte Reise in \(.applicationName)"
            ],
            shortTitle: "Letzte Reise",
            systemImageName: "clock.arrow.circlepath"
        )
        AppShortcut(
            intent: SortNewPhotosIntent(),
            phrases: [
                "Neue Fotos sortieren mit \(.applicationName)",
                "Fotos mit \(.applicationName) sortieren",
                "Neue Fotos mit \(.applicationName) sortieren"
            ],
            shortTitle: "Neue Fotos sortieren",
            systemImageName: "rectangle.stack.badge.plus"
        )
        AppShortcut(
            intent: OpenCountryIntent(),
            phrases: [
                "Fotos aus \(\.$target) in \(.applicationName)",
                "Zeig meine Fotos aus \(\.$target) in \(.applicationName)",
                "\(.applicationName) Fotos aus \(\.$target)",
                "Fotos aus einem Land in \(.applicationName)"
            ],
            shortTitle: "Fotos aus einem Land",
            systemImageName: "globe.europe.africa"
        )
        AppShortcut(
            intent: OpenSuggestionsIntent(),
            phrases: [
                "Offene Vorschläge in \(.applicationName)",
                "Was hat \(.applicationName) für mich",
                "\(.applicationName) Vorschläge"
            ],
            shortTitle: "Offene Vorschläge",
            systemImageName: "rectangle.stack"
        )
    }
}
