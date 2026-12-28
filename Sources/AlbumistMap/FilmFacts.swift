import AlbumistCore
import Foundation

/// The trip's numbers on the film's title card and under its closing titles (Fuchs 2.12.2026: "Evtl mit ein paar
/// coolen Start Infos"): the same numbers the app shows elsewhere for the trip (`TripGeometry`), worked out on the
/// iPhone from the photos. At most four: days, places, photos, and the highest point of a mountain trip or the
/// countries of a trip across borders.
public struct FilmFacts: Hashable, Sendable {
    public var days: Int
    /// The film's stops.
    public var places: Int
    public var photos: Int
    /// The highest place of the trip in metres (its photos' altitude, `TripPlace.altitude`), from `highestFrom` up.
    public var highest: Int?
    /// The countries visited on the trip (`MapTrip.countries`, A159 point 4: no home country, no pure change of planes),
    /// from two up.
    public var countries: Int?
    /// The most photos of one day (`TripGeometry.dayCounts`), for beginning A's personal line (Fable: „Dein längster
    /// Tag: 87 Fotos“): only on a trip of more than one day with `busiestFrom` photos that day, since the line comes only
    /// „wenn die Zahl etwas hergibt“.
    public var busiestDay: Int?
    /// The way from the first stop to the last in kilometres (Fable's version 2, its closing titles: „9 Tage · 6 Orte ·
    /// 312 Fotos · 1.240 km“): shown last where the trip has no highest point or countries to show; none until Fuchs
    /// picks version 2.
    public var kilometers: Int?

    /// A trip reaching this high is a mountain trip: its highest point is one of its numbers.
    public static let highestFrom = 1_000.0
    /// A day with fewer photos makes no personal line (an assumption: Fable gives no number).
    public static let busiestFrom = 10

    public init(days: Int, places: Int, photos: Int, highest: Int? = nil, countries: Int? = nil, busiestDay: Int? = nil,
                kilometers: Int? = nil) {
        self.days = max(days, 0)
        self.places = max(places, 0)
        self.photos = max(photos, 0)
        self.highest = highest
        self.countries = countries
        self.busiestDay = busiestDay
        self.kilometers = kilometers
    }

    /// The trip's numbers with `places` places (the new film's: the places on its way, `FilmDirection.placeCount`) and the
    /// personal line's day where the direction found it true (`FilmDirection.busiestDay`).
    public init(trip: MapTrip, places: Int, busiestDay: Int? = nil) {
        let geometry = trip.geometry
        let top = geometry.places.compactMap(\.altitude).filter(\.isFinite).max()
        let countries = trip.countries?.count ?? FilmRoundTrip.sustainedCountryCount(geometry: geometry)
        self.init(days: geometry.days, places: places, photos: geometry.photoCount,
                  highest: top.flatMap { $0 >= Self.highestFrom ? Int($0.rounded()) : nil },
                  countries: countries >= 2 ? countries : nil, busiestDay: busiestDay)
    }

    /// The most photos of one day (`TripGeometry.dayCounts`: on the map, no screenshot), for the personal line: only on a
    /// trip with photos on more than one day and `busiestFrom` that day; nil otherwise.
    public static func busiestDay(of geometry: TripGeometry) -> Int? {
        let perDay = geometry.dayCounts.map(\.photoCount).filter { $0 > 0 }
        return perDay.max().flatMap { perDay.count >= 2 && $0 >= busiestFrom ? $0 : nil }
    }

    /// Which numbers show, in this order: days, places, photos, then the highest point, else the countries, else the
    /// kilometres.
    public var shown: [Kind] {
        var kinds: [Kind] = [.days, .places, .photos]
        if highest != nil {
            kinds.append(.highest)
        } else if countries != nil {
            kinds.append(.countries)
        } else if kilometers != nil {
            kinds.append(.kilometers)
        }
        return kinds
    }

    public enum Kind: Hashable, Sendable {
        case days, places, photos, highest, countries, kilometers
    }

    /// The number of `kind` (0 when the trip has none).
    public func value(_ kind: Kind) -> Int {
        switch kind {
        case .days: days
        case .places: places
        case .photos: photos
        case .highest: highest ?? 0
        case .countries: countries ?? 0
        case .kilometers: kilometers ?? 0
        }
    }
}

/// The trip's name and time on the film's title card and closing titles, the time once (as in the map's list, I-14:
/// "Musterort, September 2026" stood over "September 2026"): a name that ends in the time loses it, and the time stands
/// under it; a name that says the time anywhere else keeps it, and nothing stands under it. The time as Albumist writes it in a name is
/// found in other words too, as on the cards (`NameSaysWhen.ending`, `TripTime.apart`): "Japan, Juli–August 2025" stood over "Juli – August
/// 2025", and "Kyoto, 3.–5. Mai 2025" lost its month alone and was "Kyoto, 3.–5." (A229).
public enum FilmTitleText {
    public static func parts(title: String, when: String) -> (name: String, when: String?) {
        let name = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let time = when.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !time.isEmpty else { return (name, nil) }
        if let ending = NameSaysWhen.ending(of: name), ending.time.contains(where: \.isLetter), ending.years.allSatisfy({ time.contains(String($0)) }) {
            return (ending.name, ending.namesDays ? ending.time : time)
        }
        let loose: String.CompareOptions = [.caseInsensitive, .diacriticInsensitive]
        for separator in [", ", " · ", " – ", " - ", " "] {
            guard let range = name.range(of: separator + time, options: loose.union([.anchored, .backwards])) else { continue }
            let rest = name[..<range.lowerBound].trimmingCharacters(in: .whitespacesAndNewlines)
            if !rest.isEmpty { return (rest, time) }
        }
        return name.range(of: time, options: loose) == nil ? (name, time) : (name, nil)
    }
}
