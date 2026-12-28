import AppIntents
import CoreSpotlight
import AlbumistCore
import AlbumistMap

/// A trip for Siri, Shortcuts and the iPhone's search (A217, E30-151). They get its name, its time and how many photos it has, and for the
/// search the names of its countries, which are there already: no photo, no town, no day, no coordinate (`docs/PRIVACY.md`).
///
/// It follows none of Apple's schemas for Siri (`@AppEntity(schema:)`), hands over nothing to share (`Transferable`) and is no part of a
/// phrase (`AlbumistShortcuts`): so nothing of it is meant for a model on a server. `TripVoiceSourceTests` holds that.
struct TripEntity: AppEntity, IndexedEntity {
    static var typeDisplayRepresentation: TypeDisplayRepresentation { "Reise" }
    static var defaultQuery: TripQuery { TripQuery() }

    /// `TripReminderTarget.text`: found again also after a new analysis.
    var id: String
    var title: String
    /// "Juli · 1.204 Fotos".
    var details: String
    var countries: [String]

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(title)", subtitle: "\(details)", image: DisplayRepresentation.Image(systemName: "suitcase"))
    }

    var attributeSet: CSSearchableItemAttributeSet {
        let attributes = CSSearchableItemAttributeSet()
        attributes.keywords = [String(localized: "Reise"), String(localized: "Urlaub"), String(localized: "Film")] + countries
        return attributes
    }
}

extension TripEntity {
    /// - Parameter id: the one it was asked for by, where that is an older one.
    init(_ trip: SpokenTrip, id: String? = nil) {
        self.id = id ?? TripReminderTarget(trip: trip.id, firstDay: trip.days.lowerBound).text
        title = trip.title
        details = Counted.join([trip.when(), String(localized: "\(trip.photos) \(trip.photos.formatted()) Fotos")].filter { !$0.isEmpty })
        countries = trip.countries.union(trip.mainCountry.map { [$0] } ?? []).map(AtlasStyle.countryName).sorted()
    }

    var target: TripReminderTarget? { TripReminderTarget(text: id) }
}

struct TripQuery: EntityStringQuery {
    /// The trips of shortcuts and search results, as they are now; one that is gone is not among them.
    @MainActor
    func entities(for identifiers: [String]) async throws -> [TripEntity] {
        guard let model = await IntentData.readyModel() else { return [] }
        let trips = Dictionary(IntentData.trips(model).map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        return identifiers.compactMap { text in
            TripReminderTarget(text: text).flatMap(model.trip(of:)).flatMap { trips[$0] }.map { TripEntity($0, id: text) }
        }
    }

    /// "Rom", "Italien 2025", "die letzte": what is typed in Shortcuts, or answered to Siri's question.
    @MainActor
    func entities(matching string: String) async throws -> [TripEntity] {
        guard let model = await IntentData.readyModel() else { return [] }
        return TripVoice.trips(named: string, among: IntentData.trips(model)).map { TripEntity($0) }
    }

    @MainActor
    func suggestedEntities() async throws -> [TripEntity] {
        guard let model = await IntentData.readyModel() else { return [] }
        return SpokenTrip.proposed(IntentData.trips(model)).map { TripEntity($0) }
    }
}

extension IntentData {
    /// The trips there are now, those set aside too (`SpokenTrip.isSetAside`): with the user's names, and without the photos taken out of them.
    static func trips(_ model: AppModel) -> [SpokenTrip] {
        let counted = Dictionary(model.travelCount.trips.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let open = Set(model.proposals.map(\.id))
        return model.tripsWithThoseSetAside.compactMap { trip in
            guard let days = model.days(of: trip) else { return nil }
            let count = counted[trip.id], countries = Set(count.map { Array($0.countries.keys) } ?? [])
            let went = countries.union(count?.mainCountry.map { [$0] } ?? [])
            let photos = model.photos(of: trip).count
            guard photos > 0 else { return nil }
            return SpokenTrip(id: trip.id, title: model.userTitles[trip.id] ?? trip.title, days: days, photos: photos,
                              mainCountry: count?.mainCountry, countries: countries,
                              places: went.map(AtlasStyle.countryName) + (count?.towns.keys.map(\.name) ?? []),
                              isSetAside: model.decisions[trip.id] == .reject || !open.contains(trip.id))
        }
    }
}
