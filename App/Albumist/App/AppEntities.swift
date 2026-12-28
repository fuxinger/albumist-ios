import AppIntents
import CoreSpotlight
import AlbumistCore
import AlbumistMap

/// An open album suggestion, for Siri, Shortcuts and Spotlight.
struct SuggestionEntity: AppEntity, IndexedEntity {
    static var typeDisplayRepresentation: TypeDisplayRepresentation { "Albumvorschlag" }
    static var defaultQuery: SuggestionQuery { SuggestionQuery() }

    var id: String
    var title: String
    var photoCount: Int

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(
            title: "\(title)",
            subtitle: "\(photoCount) \(photoCount.formatted()) Fotos",
            image: DisplayRepresentation.Image(systemName: "rectangle.stack.badge.plus")
        )
    }

    var attributeSet: CSSearchableItemAttributeSet {
        let attributes = CSSearchableItemAttributeSet()
        attributes.keywords = [String(localized: "Album"), String(localized: "Vorschlag"), String(localized: "Fotos")]
        return attributes
    }
}

struct SuggestionQuery: EntityStringQuery {
    @MainActor
    func entities(for identifiers: [String]) async throws -> [SuggestionEntity] {
        guard let model = await IntentData.readyModel() else { return [] }
        let wanted = Set(identifiers)
        return IntentData.suggestions(model).filter { wanted.contains($0.id) }
    }

    @MainActor
    func entities(matching string: String) async throws -> [SuggestionEntity] {
        guard let model = await IntentData.readyModel() else { return [] }
        return IntentData.suggestions(model).filter { $0.title.localizedStandardContains(string) }
    }

    @MainActor
    func suggestedEntities() async throws -> [SuggestionEntity] {
        guard let model = await IntentData.readyModel() else { return [] }
        return IntentData.suggestions(model)
    }
}

/// A country of the travel atlas ("Fotos aus Italien", "mein Film aus der Schweiz"), for Siri, Shortcuts and Spotlight.
struct CountryEntity: AppEntity, IndexedEntity {
    static var typeDisplayRepresentation: TypeDisplayRepresentation { "Land" }
    static var defaultQuery: CountryQuery { CountryQuery() }

    /// ISO country code, for example "IT".
    var id: String
    var name: String
    var photoCount: Int

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(
            title: "\(TravelAtlas.flag(id)) \(name)",
            subtitle: "\(photoCount) \(photoCount.formatted()) Fotos",
            // What is said of it: Siri would look for the title with its flag.
            synonyms: SpokenCountry.forms(of: id, name: name, language: Bundle.main.preferredLocalizations.first ?? "de").map { "\($0)" }
        )
    }

    var attributeSet: CSSearchableItemAttributeSet {
        let attributes = CSSearchableItemAttributeSet()
        attributes.keywords = [id, String(localized: "Reise"), String(localized: "Urlaub"), String(localized: "Fotos")]
        return attributes
    }
}

struct CountryQuery: EntityStringQuery {
    @MainActor
    func entities(for identifiers: [String]) async throws -> [CountryEntity] {
        guard let model = await IntentData.readyModel() else { return [] }
        let wanted = Set(identifiers.map { $0.uppercased() })
        return IntentData.countries(model).filter { wanted.contains($0.id) }
    }

    @MainActor
    func entities(matching string: String) async throws -> [CountryEntity] {
        guard let model = await IntentData.readyModel() else { return [] }
        let text = string.trimmingCharacters(in: .whitespaces)
        return IntentData.countries(model).filter {
            $0.name.localizedStandardContains(text) || $0.id.caseInsensitiveCompare(text) == .orderedSame
        }
    }

    @MainActor
    func suggestedEntities() async throws -> [CountryEntity] {
        guard let model = await IntentData.readyModel() else { return [] }
        return IntentData.countries(model)
    }
}

/// What Siri, Shortcuts and Spotlight can see: the open suggestions, the countries
/// with photos and the trips (`TripEntity`). Everything stays on the device; Spotlight's index is local.
@MainActor
enum IntentData {
    /// The app state, loaded if an intent runs before the app was opened.
    /// `nil` while Albumist is not set up yet.
    static func readyModel() async -> AppModel? {
        let model = AppModel.shared
        if model.phase == .loading { await model.bootstrap() }
        return model.phase == .ready ? model : nil
    }

    static func suggestions(_ model: AppModel) -> [SuggestionEntity] {
        model.openProposals.map {
            SuggestionEntity(id: $0.id.rawValue, title: model.userTitles[$0.id] ?? $0.title, photoCount: $0.assetIDs.count)
        }
    }

    /// Countries with photos, most photographed first.
    static func countries(_ model: AppModel) -> [CountryEntity] {
        var counts: [String: Int] = [:]
        for facts in model.facts {
            guard let code = facts.place?.isoCountryCode?.uppercased(), code.count == 2 else { continue }
            counts[code, default: 0] += 1
        }
        return counts
            .map { CountryEntity(id: $0.key, name: AtlasStyle.countryName($0.key), photoCount: $0.value) }
            .sorted { ($0.photoCount, $1.name) > ($1.photoCount, $0.name) }
    }
}

/// Keeps Spotlight and the Siri phrases ("Fotos aus Italien") in step with the library.
@MainActor
enum SpotlightIndex {
    private static var pending: Task<Void, Never>?

    /// Called after every analysis, decision or new name; bundled so a burst of changes indexes once.
    static func scheduleUpdate(_ model: AppModel) {
        let before = pending
        before?.cancel()
        pending = Task {
            // One after the other: an older one still writing would put back what this one takes out.
            await before?.value
            try? await Task.sleep(for: .seconds(2))
            guard !Task.isCancelled, model.phase == .ready else { return }
            let trips = SpokenTrip.proposed(IntentData.trips(model)), areTrips = Set(trips.map(\.id.rawValue))
            // A trip is found once: as the trip, not also as the suggestion of its album. Both open the same page.
            let suggestions = IntentData.suggestions(model).filter { !areTrips.contains($0.id) }
            let countries = IntentData.countries(model)
            await replace(suggestions: suggestions, countries: countries, trips: trips.map { TripEntity($0) })
            MainThreadWatch.shared.section("shortcut parameters") { AlbumistShortcuts.updateAppShortcutParameters() }
        }
    }

    /// After "Analyse neu aufbauen": Spotlight and Siri forget the old results at once.
    static func clear() {
        let before = pending
        before?.cancel()
        pending = Task {
            await before?.value
            await replace(suggestions: [], countries: [], trips: [])
            MainThreadWatch.shared.section("shortcut parameters") { AlbumistShortcuts.updateAppShortcutParameters() }
        }
    }

    private nonisolated static func replace(suggestions: [SuggestionEntity], countries: [CountryEntity], trips: [TripEntity]) async {
        let index = CSSearchableIndex.default()
        try? await index.deleteAppEntities(ofType: SuggestionEntity.self)
        try? await index.deleteAppEntities(ofType: CountryEntity.self)
        if !suggestions.isEmpty { try? await index.indexAppEntities(suggestions) }
        if !countries.isEmpty { try? await index.indexAppEntities(countries) }
        // Protected as the database is: readable once the iPhone was unlocked after its start, so an analysis at night can write it.
        let ownTrips = CSSearchableIndex(name: "trips", protectionClass: .completeUntilFirstUserAuthentication)
        try? await ownTrips.deleteAppEntities(ofType: TripEntity.self)
        if !trips.isEmpty { try? await ownTrips.indexAppEntities(trips) }
    }
}
