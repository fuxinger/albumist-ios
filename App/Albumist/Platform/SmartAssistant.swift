import Foundation
import Observation
import UIKit
import AlbumistCore
#if canImport(FoundationModels)
import FoundationModels
#endif

/// Optional help from Apple's on-device language model (Apple Intelligence).
/// Everything here is a bonus: when the model is unavailable (older iPhone, feature off,
/// unsupported language) the app works exactly as without it. Nothing leaves the device.
enum SmartAssistant {
    /// Whether the model can be used, as last asked; no until the system's first answer. Views read this in their `body`
    /// (search field prompt, suggested album titles; the atlas story left 1.0 with E30-70) and change with the answer.
    /// Asking the system blocked the main thread for 0.7 to 1 s on a cold start (hang watch, UI run 44870948643: SearchView,
    /// AtlasView, ProposalDetailView), and a read before the first answer still did, on a slow device for as long as the
    /// answer takes (Z399). So it is only ever asked off the main thread: at launch and whenever the app comes back on
    /// screen (Apple Intelligence can be switched on or its model can finish downloading meanwhile).
    @MainActor static var isAvailable: Bool { Answer.shared.isAvailable }

    @MainActor @Observable
    fileprivate final class Answer {
        static let shared = Answer()
        var isAvailable = false
    }

    /// Launch (`AlbumistApp.init`): asks once in the background now and again each time the app
    /// becomes active.
    static func watchAvailability() {
        refreshInBackground()
        _ = NotificationCenter.default.addObserver(forName: UIApplication.didBecomeActiveNotification, object: nil, queue: nil) { _ in
            refreshInBackground()
        }
    }

    private static func refreshInBackground() {
        DispatchQueue.global(qos: .utility).async {
            let available = askTheSystem()
            Task { @MainActor in
                // Only a new answer: each write redraws the views that read it.
                if Answer.shared.isAvailable != available { Answer.shared.isAvailable = available }
            }
        }
    }

    /// Can take seconds: never on the main thread.
    private static func askTheSystem() -> Bool {
        #if canImport(FoundationModels)
        if case .available = SystemLanguageModel.default.availability { return true }
        #endif
        return false
    }

    /// Turns a sentence like "Fotos vom Strand in Italien letzten Sommer" into the keywords
    /// Albumist's search understands ("Italien 2025 Strand"). Returns nil when unavailable.
    static func searchKeywords(for sentence: String, now: Date = Date()) async -> String? {
        #if canImport(FoundationModels)
        guard await isAvailable else { return nil }
        let year = Calendar.current.component(.year, from: now)
        let session = LanguageModelSession(instructions: """
        Du zerlegst Suchanfragen für eine Fotomediathek in Suchbegriffe. Heute ist \(now.formatted(date: .long, time: .omitted)), das aktuelle Jahr ist \(year).
        Rechne relative Zeitangaben ("letzten Sommer", "vor zwei Jahren") in Jahreszahlen und Monatsnamen um.
        Gib nur Begriffe zurück, die in der Anfrage gemeint sind. Erfinde nichts.
        """)
        do {
            let response = try await session.respond(to: sentence, generating: SearchKeywords.self)
            let k = response.content
            let parts = k.places + k.years.map(String.init) + k.months + k.topics + k.mediaTypes
            let joined = parts.map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }.joined(separator: " ")
            return joined.isEmpty ? nil : joined
        } catch {
            return nil
        }
        #else
        return nil
        #endif
    }

    /// Suggests a short, natural album title for a trip ("Toskana-Rundreise"), without date.
    static func tripTitle(currentTitle: String, details: [String], language: TitleLanguage) async -> String? {
        #if canImport(FoundationModels)
        guard await isAvailable else { return nil }
        // Album names follow the language chosen in Settings, not the system language.
        let instructions = switch language {
        case .german: """
            Du schlägst kurze, natürliche deutsche Albumtitel für Reisefotos vor.
            Höchstens vier Wörter, ohne Datum, ohne Emojis, ohne Anführungszeichen.
            Verwende nur Orte, die in den Angaben vorkommen.
            """
        case .english: """
            You suggest short, natural English album titles for travel photos.
            At most four words, no dates, no emojis, no quotation marks.
            Only use places that appear in the details.
            """
        }
        let session = LanguageModelSession(instructions: instructions)
        let prompt = language == .german
            ? "Bisheriger Titel: \(currentTitle)\nAngaben:\n" + details.joined(separator: "\n")
            : "Current title: \(currentTitle)\nDetails:\n" + details.joined(separator: "\n")
        do {
            let response = try await session.respond(to: prompt, generating: TitleSuggestion.self)
            let title = response.content.title.trimmingCharacters(in: .whitespacesAndNewlines.union(.init(charactersIn: "\"„“")))
            return title.isEmpty || title.count > 60 ? nil : title
        } catch {
            return nil
        }
        #else
        return nil
        #endif
    }
}

#if canImport(FoundationModels)
@Generable
struct SearchKeywords {
    @Guide(description: "Länder, Städte oder Orte aus der Anfrage, auf Deutsch")
    var places: [String]
    @Guide(description: "Gemeinte Jahreszahlen, z. B. 2023")
    var years: [Int]
    @Guide(description: "Gemeinte Monate als deutsche Monatsnamen, z. B. Juli")
    var months: [String]
    @Guide(description: "Motive oder Themen als einzelne deutsche Substantive, z. B. Strand, Hund, Essen, Rechnung")
    var topics: [String]
    @Guide(description: "Medientypen wie Video, Screenshot, Live Photo, Panorama, falls genannt")
    var mediaTypes: [String]
}

@Generable
struct TitleSuggestion {
    @Guide(description: "Short album title in the language of the instructions, at most four words, no date")
    var title: String
}
#endif
