import AlbumistCore
import Foundation

/// What one view of the app says about a trip: its name and its numbers (A229). The start page, the trip's page, the map, the film, the
/// passport and Siri take them on ways of their own, and each way once went wrong alone: this lays them side by side, in the tests and in
/// the self-test on the iPhone. `nil` where a view says nothing of it.
public struct TripFigures: Sendable, Equatable {
    public enum View: String, Sendable, CaseIterable {
        /// Its card, and with it the trip's page, "Reise anpassen" and the search.
        case card
        case map, film, passport, siri
    }

    public var view: View
    /// The whole name ("Kyoto, Oktober 2024"), also where the place stands large and the time apart (`TripTime.apart`).
    public var name: String?
    /// Calendar days from the first to the last (P17-R5).
    public var days: Int?
    public var places: Int?
    public var photos: Int?
    /// The countries visited (`TravelCount`, P4-R13).
    public var countries: Int?
    /// When it was, "Oktober – November 2024" (`TripTime.words(of:)`). The card says only what its name does not, so it is not compared.
    public var when: String?

    public init(_ view: View, name: String? = nil, days: Int? = nil, places: Int? = nil, photos: Int? = nil, countries: Int? = nil, when: String? = nil) {
        self.view = view
        self.name = name
        self.days = days
        self.places = places
        self.photos = photos
        self.countries = countries
        self.when = when
    }

    /// As the map has it, whose pins and globe cards take name and days from here.
    public init(map trip: MapTrip) {
        self.init(.map, name: trip.title, days: trip.geometry.days, photos: trip.geometry.photoCount, countries: trip.countries?.count,
                  when: TripTime.words(of: trip.geometry))
    }

    /// As its film says it: `FilmFacts` names countries only from two up.
    public init(film facts: FilmFacts, title: String) {
        self.init(.film, name: title, days: facts.days, places: facts.places, photos: facts.photos, countries: facts.countries)
    }

    /// As the passport counts it (`TravelCount`, the one count of A159 point 4); `name`: as its row has it.
    public init(passport trip: TravelCount.CountedTrip, name: String?) {
        self.init(.passport, name: name, days: trip.days, photos: trip.photoCount, countries: trip.countries.count,
                  when: TripTime.words(from: trip.firstDay, to: trip.lastDay, title: ""))
    }

    public init(siri trip: SpokenTrip) {
        self.init(.siri, name: trip.title, days: trip.days.upperBound - trip.days.lowerBound + 1, photos: trip.photos,
                  countries: trip.countries.count,
                  when: TripTime.words(from: LocalDay(wallDay: trip.days.lowerBound), to: LocalDay(wallDay: trip.days.upperBound), title: ""))
    }
}

extension TripFigures {
    /// What the views say of a trip.
    public enum What: String, Sendable, CaseIterable { case name, when, days, places, photos, countries }

    /// One thing the views do not agree on.
    public struct Difference: Sendable, Equatable, CustomStringConvertible {
        public var what: What
        /// Who says the same stands together, the largest group first, then in the views' order.
        public var groups: [[View]]
        /// The numbers of the groups; none for a name and a time.
        public var numbers: [Int]

        /// "days: card, map 5 | siri 4". Never a name or a time: it stands in the diagnosis and in public logs, and they say where one was and when.
        public var description: String {
            let sides = groups.enumerated().map { index, views in
                views.map(\.rawValue).joined(separator: ", ") + (numbers.indices.contains(index) ? " \(numbers[index])" : "")
            }
            return "\(what.rawValue): " + sides.joined(separator: " | ")
        }
    }

    /// Where the views of one trip say different things; empty when they agree. A view that says nothing is left out.
    public static func differences(_ all: [TripFigures]) -> [Difference] {
        let numbers: [(What, KeyPath<TripFigures, Int?>)] = [
            (.days, \.days), (.places, \.places), (.photos, \.photos), (.countries, \.countries)
        ]
        let words: [(What, KeyPath<TripFigures, String?>)] = [(.name, \.name), (.when, \.when)]
        let said = words.compactMap { what, path in groups(all, path).map { Difference(what: what, groups: $0.map(\.views), numbers: []) } }
        return said + numbers.compactMap { what, path in
            groups(all, path).map { Difference(what: what, groups: $0.map(\.views), numbers: $0.map(\.value)) }
        }
    }

    /// Who says what, nil when all say the same.
    private static func groups<Value: Hashable>(_ all: [TripFigures], _ path: KeyPath<TripFigures, Value?>) -> [(value: Value, views: [View])]? {
        var order: [Value] = [], views: [Value: [View]] = [:]
        for figures in all {
            guard let value = figures[keyPath: path] else { continue }
            if views[value] == nil { order.append(value) }
            views[value, default: []].append(figures.view)
        }
        guard order.count > 1 else { return nil }
        return order.enumerated().map { (offset: $0.offset, value: $0.element, views: views[$0.element] ?? []) }
            .sorted { ($1.views.count, $0.offset) < ($0.views.count, $1.offset) }
            .map { (value: $0.value, views: $0.views) }
    }
}
