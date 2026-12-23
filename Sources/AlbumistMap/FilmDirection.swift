import Foundation
import AlbumistCore

/// The new film's direction from the trip itself (E30-42, `FilmEdition.journey`; the film review's combined film of
/// 4.12.2026 and Fuchs' decisions that evening): which places land with a photo, which the camera passes with a
/// postcard, which lie only on the line, where the high point is, which stops show two photos and which personal line
/// is true. Worked out once when the film starts, from what the iPhone knows of the trip (never sent anywhere); a pure
/// function, tested on Linux (`FilmDirectionTests`).
///
/// The rules:
/// - A place is one of the trip's stations at its own radius, never merged to 14 (`TripFilm.journeyStations`), and
///   counts only the photos the film may show (A70: never a screenshot or a document). A place without one never lands
///   and never passes: between two stops it lies on the line, before the first or after the last it is left out.
/// - Every place is a scene, landing or passed (`TripFlight.sidePlaces`: from five places, those with the fewest photos,
///   never the first, the last or a place with a favourite, never two in a row), as long as at most
///   `FilmChoice.mostLandings` land. A longer trip takes the big trip's choice (`FilmChoice`): at most that many
///   landings and `FilmChoice.mostSides` side places, the heaviest; every other place lies on the line (E30-42,
///   decision 2: „keine feste Grenze von 14 echten Orten, begrenzt wird die Zahl der ausführlich inszenierten Szenen“).
///   There a place with a favourite that does not land may pass with its postcard: on the line alone its photo would not show at all.
/// - The high point only where one landing clearly weighs most by its photos, favourites, beauty and variety
///   (`FilmPlace.weight`, `FilmChoice.highPointLead`), from three landings on; else none (decision 9).
/// - Two photos only at a main stop (`PhotoPair.choose`), never at a side place, and only when both are known to be good
///   (`goodFrom`); a pair never takes the high point's time (`FilmPlanner`).
/// - „Hier hast du die meisten Fotos gemacht“ only at the place that really has the most (`mostPhotos`), „Dein längster
///   Tag“ only at the place of the one busiest day (`busiestStop`, `FilmFacts.busiestDay(of:)`).
public struct FilmDirection: Hashable, Sendable {
    /// One place of the trip, in the trip's order.
    public struct Place: Hashable, Sendable {
        public var coordinate: GeoCoordinate
        /// The looks of its photos but screenshots and documents, best first (`TripPhotos.taken(ofStations:)`); nil where
        /// nothing is known of one. What weighs the place and what the film says of it counts them all, also the unfit ones
        /// and all of a series of the same view: they were taken there.
        public var looks: [PhotoPair.Look?]
        /// The looks of those of them the film may show, best first (`FilmJourney`).
        public var shown: [PhotoPair.Look?]
        /// From its first photo to its last (`PhotoPair.Station.stay`).
        public var stay: TimeInterval

        /// `shown`: nil for all of them.
        public init(coordinate: GeoCoordinate, looks: [PhotoPair.Look?], shown: [PhotoPair.Look?]? = nil, stay: TimeInterval = 0) {
            self.coordinate = coordinate
            self.looks = looks
            self.shown = shown ?? looks
            self.stay = max(stay, 0)
        }

        public var photos: Int { looks.count }
        public var favorites: Int { looks.filter { $0?.favorite == true }.count }

        /// Its best photo's beauty as `FilmPlace.quality` takes it (0 ... 1); nil when the analysis has rated none.
        public var quality: Double? {
            looks.compactMap { $0?.beauty }.max().map { min(max(($0 + 1) / 2, 0), 1) }
        }

        /// How varied its motifs are (0 ... 1): its photos with keywords in groups of photos that share at most a third of
        /// their keywords (`PhotoPair.mostShared`), `varietyFull` groups or more is 1; nil with fewer than two such photos
        /// (`FilmDirection.variety(of:compare:)`).
        public var variety: Double? { FilmDirection.variety(of: looks) }

        /// The place as the big trip's choice weighs it (`FilmPlace.weight`): what is not known counts as the middle.
        public var weighed: FilmPlace {
            FilmPlace(coordinate: coordinate, photos: photos, favorites: favorites, quality: quality ?? 0.5, variety: variety ?? 0.5)
        }
    }

    /// One day of the trip (`TripGeometry.dayCounts`): its photos and the place of most of them (an index into the places).
    public struct Day: Hashable, Sendable {
        public var photos: Int
        public var place: Int?

        public init(photos: Int, place: Int?) {
            self.photos = photos
            self.place = place
        }
    }

    /// The film's stops, by their place in the trip, in order: the places that land or are passed.
    public var stops: [Int]
    /// The stops passed with a postcard (by stop).
    public var passing: Set<Int>
    /// For each leg (by the stop it leaves) the places the line runs through without a stop, by their place in the trip.
    public var vias: [[Int]]
    /// The stop of the high point, if one place clearly stands out.
    public var highlight: Int?
    /// The stops with two photos: for each the second photo, an index into its place's `shown`.
    public var seconds: [Int: Int]
    /// The stop whose place has more photos than every other place of the trip, if it lands: the only one the film may
    /// say „Hier hast du die meisten Fotos gemacht“ of.
    public var mostPhotos: Int?
    /// The most photos of one day (`FilmFacts.busiestDay`) and the stop where that day was, if it lands; nil unless both
    /// are true for sure.
    public var busiestDay: Int?
    public var busiestStop: Int?
    /// The places on the film's way, from its first stop to its last: what its paper and its closing titles count.
    public var placeCount: Int
    /// Whether the trip took the big trip's choice (`FilmChoice`), not every place a scene.
    public var bigTrip: Bool

    /// The new film's look, the same for every trip (the film review's combined film): the photo first and the ride round
    /// the route, two tight beats, a line in each flight, the line's tone only under photos, the next place's name on the
    /// way in, the photos in a row in the trip's order at the end.
    public static let bloom = PhotoBloom.tightBeats
    public static let opening = FilmOpening.signature
    public static let ending = FilmEnding.lightRun
    public static let beginning = FilmBeginning.photoAndRide

    /// Two photos only where both are at least this beautiful (`AssetFacts.aestheticsScore`, -1 ... 1; the middle), so a
    /// pair never shows a weak photo. Not rated yet: one photo.
    public static let goodFrom = 0.0
    /// Motif groups for full variety (`Place.variety`); an assumption, no number was given.
    public static let varietyFull = 5

    /// The direction for `places` (in the trip's order) and the trip's `days`. `choices`: how many of a place's best
    /// photos the film loads (its second photo is one of them, `FilmPictures.choices`). `canPass(stops, stop)`: whether
    /// the film can pass that stop of those stops (`TripFlight.canPass`).
    public init(places: [Place], days: [Day] = [], choices: Int = 3, canPass: ([GeoCoordinate], Int) -> Bool = TripFlight.canPass) {
        let withPhotos = places.indices.filter { places[$0].photos > 0 }
        // A trip of fewer than two places with photos keeps all of them: no film without its places.
        let eligible = withPhotos.count >= 2 ? withPhotos : Array(places.indices)
        let chosen = Self.choose(places, eligible: eligible, choices: choices, canPass: canPass)
        let stops = chosen.stops
        self.stops = stops
        passing = chosen.passing
        highlight = chosen.highlight
        seconds = chosen.seconds
        bigTrip = chosen.bigTrip
        vias = zip(stops, stops.dropFirst()).map { Array(($0 + 1)..<$1) }
        placeCount = stops.last.map { $0 - (stops.first ?? 0) + 1 } ?? 0
        func landing(_ stop: Int) -> Bool { !chosen.passing.contains(stop) }
        // The most photos: one place more than every other, landing.
        let counts = places.map(\.photos)
        if let most = counts.max(), most > 0, counts.filter({ $0 == most }).count == 1, let place = counts.firstIndex(of: most),
           let stop = stops.firstIndex(of: place), landing(stop) {
            mostPhotos = stop
        }
        // The busiest day: one day more than every other, with its place landing.
        let busiest = Self.busiest(days)
        busiestDay = busiest?.photos
        if let place = busiest?.place, let stop = stops.firstIndex(of: place), landing(stop) { busiestStop = stop }
    }

    /// The one day with the most photos (`FilmFacts.busiestFrom` at least, of two days with photos at least), nil on a tie.
    static func busiest(_ days: [Day]) -> Day? {
        let counted = days.filter { $0.photos > 0 }
        guard counted.count >= 2, let most = counted.map(\.photos).max(), most >= FilmFacts.busiestFrom,
              counted.filter({ $0.photos == most }).count == 1 else { return nil }
        return counted.first { $0.photos == most }
    }

    /// Two sets of keywords that share at most `PhotoPair.mostShared` of all of them.
    static func differ(_ a: Set<String>, _ b: Set<String>) -> Bool {
        Double(a.intersection(b).count) <= PhotoPair.mostShared * Double(a.union(b).count) + 1e-9
    }

    /// How varied the motifs of `looks` are (`Place.variety`): the photos with keywords in groups of photos that share at
    /// most a third of their keywords (`differ`), each photo in the first group it does not differ from, else a group of
    /// its own; `varietyFull` groups or more is 1, nil with fewer than two such photos. Once `varietyFull` groups are
    /// found the answer is 1 whatever follows, so the rest of the photos is not looked at: at most `varietyFull - 1`
    /// comparisons a photo. Second check of #120, S3: every photo of a place against every group, a long stay of 3,000
    /// photos with many motifs took hundreds of thousands of comparisons on the main thread when the film was tapped.
    /// `compare`: how two photos' keywords are compared (`differ`; the tests count the comparisons).
    static func variety(of looks: [PhotoPair.Look?], compare: (Set<String>, Set<String>) -> Bool = FilmDirection.differ) -> Double? {
        var groups: [Set<String>] = []
        var seen = 0
        for look in looks {
            guard let keywords = look?.keywords, !keywords.isEmpty else { continue }
            seen += 1
            if !groups.contains(where: { !compare($0, keywords) }) { groups.append(keywords) }
            if groups.count >= varietyFull, seen >= 2 { break }
        }
        guard seen >= 2 else { return nil }
        return min(Double(groups.count) / Double(varietyFull), 1)
    }

    // MARK: Choosing

    struct Chosen {
        var stops: [Int]
        var passing: Set<Int>
        var highlight: Int?
        var seconds: [Int: Int]
        var bigTrip = false
    }

    /// Every eligible place a scene while at most `FilmChoice.mostLandings` land, else the big trip's choice.
    static func choose(_ places: [Place], eligible: [Int], choices: Int, canPass: ([GeoCoordinate], Int) -> Bool) -> Chosen {
        guard eligible.count > 1 else { return Chosen(stops: eligible, passing: [], highlight: nil, seconds: [:]) }
        let weighed = eligible.map { places[$0].weighed }
        let high = highPoint(weighed.indices.map { $0 }, weighed: weighed)
        let pairs = seconds(eligible, places: places, choices: choices)
        let keep = Set(pairs.keys).union([high].compactMap { $0 })
        let favorites = Set(eligible.indices.filter { places[eligible[$0]].favorites > 0 })
        let sides = TripFlight.sidePlaces(photos: eligible.map { places[$0].photos }, favorites: favorites, keep: keep)
        let coordinates = eligible.map { places[$0].coordinate }
        let passing = Set(sides.filter { canPass(coordinates, $0) })
        if eligible.count - passing.count <= FilmChoice.mostLandings {
            return Chosen(stops: eligible, passing: passing, highlight: high, seconds: pairs)
        }
        // The big trip: at most six landings and four side places, the rest on the line.
        let choice = FilmChoice.choose(weighed, canPass: canPass)
        let stops = choice.stops.map { eligible[$0] }
        let landings = stops.indices.filter { !choice.passing.contains($0) }
        let chosenPairs = seconds(landings.map { stops[$0] }, places: places, choices: choices)
        var byStop: [Int: Int] = [:]
        for (index, stop) in landings.enumerated() { if let second = chosenPairs[index] { byStop[stop] = second } }
        return Chosen(stops: stops, passing: choice.passing, highlight: choice.highPoint, seconds: byStop, bigTrip: true)
    }

    /// The high point among `candidates` (indices into `weighed`): the heaviest, from three on, `FilmChoice.highPointLead`
    /// times as heavy as the next at least.
    static func highPoint(_ candidates: [Int], weighed: [FilmPlace]) -> Int? {
        guard candidates.count >= 3 else { return nil }
        let order = candidates.sorted { (weighed[$0].weight, -$0) > (weighed[$1].weight, -$1) }
        return weighed[order[0]].weight >= FilmChoice.highPointLead * weighed[order[1]].weight ? order[0] : nil
    }

    /// The second photo of each of `stops` (places, in order; keyed by their position there) that shows two: the rule of
    /// two photos (`PhotoPair.choose`) among the best `choices`, and only where both are good (`goodFrom`).
    static func seconds(_ stops: [Int], places: [Place], choices: Int) -> [Int: Int] {
        let stations = stops.map { place in
            PhotoPair.Station(photos: places[place].photos, stay: places[place].stay, looks: Array(places[place].shown.prefix(choices)))
        }
        var found: [Int: Int] = [:]
        for (index, second) in PhotoPair.choose(stations).enumerated() {
            guard let second, let first = stations[index].looks.first ?? nil, let other = stations[index].looks[second] ?? nil,
                  (first.beauty ?? -.infinity) >= goodFrom, (other.beauty ?? -.infinity) >= goodFrom else { continue }
            found[index] = second
        }
        return found
    }
}
