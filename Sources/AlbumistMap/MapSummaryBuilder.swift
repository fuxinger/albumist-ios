import Foundation
import AlbumistCore

/// What the map summary is worked out from: what the analysis stored, nothing else. No location
/// access, no network: the map is made from the photos already on the iPhone.
public struct MapInput: Sendable {
    /// All facts of the library (as the overview has them).
    public var facts: [AssetFacts]
    /// The stored trips, with their remembered ids.
    public var trips: [Trip]
    /// The trips' names as the app shows them ("Island, Ringstraße"); a trip missing here is named
    /// by its destination, else its main country's code.
    public var tripTitles: [AlbumistID: String]
    /// "Dein Zuhause" as the user set it, and what the analysis found by itself.
    public var homeSettings: HomeSettings
    public var detectedHome: DetectedHome?
    /// The place „Dein Zuhause?“ asks about while no home is sure (`RecurringPlaceReport.likelyHome`, A249): on no picture to share, as a home.
    public var likelyHome: DetectedHome?
    /// Altitude per photo in metres, once the analysis stores it; empty until then (no
    /// "Höchstes Foto").
    public var altitudes: [AssetID: Double]
    /// The device's calendar. Only its time zone counts: it dates a photo whose own clock is not
    /// known (`AssetFacts.timeZone`) and tells "this year" of `now`. Every year on the map is the
    /// Gregorian year of a local day (`LocalDay`), as the app's albums count them, so a Japanese
    /// or Buddhist calendar on the device changes no year.
    public var calendar: Calendar
    public var now: Date
    /// The analysis is still running: numbers say "bisher" and never go down (`holdingHighs`).
    public var analysisRunning: Bool
    /// The trips the app suggests as trips (`countedTrips(shown:dismissed:)`): only they are on the map and count
    /// (`TravelCount`, A159 point 4). Nil: every stored trip.
    public var countedTrips: Set<AlbumistID>?
    /// Countries the user counted with a tap although a trip only changed planes there (`TravelCountInput`).
    public var countedTransfers: Set<String>
    /// The photos the user took out of each trip („Aus Vorschlag entfernen“): on the map and in the trip's film they are none of
    /// its photos (`MapSummary.factsByTrip`, BEFUNDE Z350).
    public var takenOut: [AlbumistID: Set<AssetID>]
    /// The one count the app already made of these inputs (`AppModel.travelCount`, A159 point 4): the map shows the
    /// same trips, countries and towns as the atlas. Nil: the map counts its input itself (`TravelCount.make`).
    public var count: TravelCount?

    public init(facts: [AssetFacts], trips: [Trip], tripTitles: [AlbumistID: String] = [:], homeSettings: HomeSettings = HomeSettings(),
                detectedHome: DetectedHome? = nil, likelyHome: DetectedHome? = nil, altitudes: [AssetID: Double] = [:],
                calendar: Calendar = .albumistDefault, now: Date = Date(), analysisRunning: Bool = false, countedTrips: Set<AlbumistID>? = nil,
                countedTransfers: Set<String> = [], takenOut: [AlbumistID: Set<AssetID>] = [:], count: TravelCount? = nil) {
        self.facts = facts
        self.trips = trips
        self.tripTitles = tripTitles
        self.homeSettings = homeSettings
        self.detectedHome = detectedHome
        self.likelyHome = likelyHome
        self.altitudes = altitudes
        self.calendar = calendar
        self.now = now
        self.analysisRunning = analysisRunning
        self.countedTrips = countedTrips
        self.countedTransfers = countedTransfers
        self.takenOut = takenOut
        self.count = count
    }

    /// The trips that count (rule P4-R2 of A159 point 4, with the reading of T1-F1 for Fuchs' card of 17.12.2026): every
    /// trip the app suggests as a trip, shown or dismissed („Nicht jetzt“, or its album deleted in Photos), whatever the
    /// user decided about its album. A trip suggestion has its trip's id. Not: routine visits (in their destination's
    /// album), day trips while they are off, stays at a place the user is often at („Keine Reise, hier bin ich öfter“).
    public static func countedTrips(shown: [AlbumProposal], dismissed: [AlbumProposal] = []) -> Set<AlbumistID> {
        Set((shown + dismissed).lazy.filter { $0.kind == .trip }.map(\.id))
    }

    /// The input of the one count (`TravelCount`) for this map.
    public var countInput: TravelCountInput {
        TravelCountInput(facts: facts, trips: trips, countedTrips: countedTrips, homeSettings: homeSettings, detectedHome: detectedHome,
                         countedTransfers: countedTransfers, takenOut: takenOut, altitudes: altitudes, deviceTimeZone: calendar.timeZone, now: now)
    }

    /// The trips' names on the map are their albums' names ("Kyoto, Oktober 2024"; A43, Fuchs
    /// approved the draft on 29.11.2026), so a trip reads the same on the map and in Fotos, and
    /// those of its card, the passport and Siri: one rule for all (`TripName`). A trip suggestion
    /// has its trip's id. The shown suggestions come before the dismissed ones: a dismissed trip is
    /// still on the map. (Second review of A43: the map showed the made-up name of a trip the user
    /// had renamed.)
    public static func tripTitles(shown: [AlbumProposal], dismissed: [AlbumProposal] = [], userTitles: [AlbumistID: String] = [:],
                                  decisions: [AlbumistID: ProposalDecision] = [:], matches: [AlbumistID: MatchResult] = [:],
                                  inventory: CollectionInventory = CollectionInventory()) -> [AlbumistID: String] {
        var titles: [AlbumistID: String] = [:]
        for proposal in shown + dismissed where proposal.kind == .trip && titles[proposal.id] == nil {
            let id = proposal.id
            let title = TripName.of(proposal, decision: decisions[id], userTitle: userTitles[id], match: matches[id], inventory: inventory)
            if !title.isEmpty { titles[id] = title }
        }
        return titles
    }
}

extension MapSummary {
    /// The visited countries of the count (never the home country, a pure change of planes or a photo from the plane;
    /// P4-R3 to R6), each with those of its trips the map shows (`trips`). A count made before the user took photos out (until the next
    /// refresh) still has a country they took all photos of a trip out of: that trip does not count on its pin any more.
    static func countries(of count: TravelCount, trips: [MapTrip], takenOut: [AlbumistID: Set<AssetID>]) -> [MapCountry] {
        let shown = Dictionary(trips.map { ($0.id, $0.geometry.countryPhotos) }, uniquingKeysWith: { first, _ in first })
        return count.countries.map { country in
            let there = country.tripIDs.filter { id in
                guard let photos = shown[id] else { return false }
                return takenOut[id]?.isEmpty ?? true || (photos[country.code] ?? 0) > 0
            }
            return MapCountry(code: country.code, firstVisit: country.firstVisit.date, firstVisitYear: country.firstVisit.year,
                       photoCount: country.photoCount, tripIDs: there,
                       isState: WorldStates.isState(country.code), continent: Continent.forCountryCode(country.code),
                       region: WorldRegion.of(countryCode: country.code))
        }
    }

    /// The trips of a country's sheet, oldest first: those the one count has there (`MapCountry.tripIDs`), as the passport, the globe and the
    /// pin say (BEFUNDE Z598, B2: one photo at a rest area, or a change of planes, made „2 Reisen“ of the pin's „1 Reise“). A disputed area
    /// is no country of the count: the trips with a photo there, or that mostly went there.
    public func trips(inCountry key: String) -> [MapTrip] {
        if let country = countries.first(where: { $0.code == key }) {
            let there = Set(country.tripIDs)
            return trips.filter { there.contains($0.id) }
        }
        return trips.filter { ($0.geometry.countryPhotos[key] ?? 0) > 0 || $0.geometry.mainCountryKey == key }
    }

    /// The countries a trip's film ends with (P4-R13): those visited on it (`countedTrip`), as the passport has them. A count made before
    /// the user took photos out may have one the trip has no photo of any more: not that one.
    static func countries(of countedTrip: TravelCount.CountedTrip, in geometry: TripGeometry, takenOut: Set<AssetID>) -> [String] {
        let visited = countedTrip.countries.keys.sorted()
        return takenOut.isEmpty ? visited : visited.filter { (geometry.countryPhotos[$0] ?? 0) > 0 }
    }

    /// The photos of every trip (`AssetFacts.tripID`), as the map and its films have them: without those the user took out of
    /// that trip (`takenOut`; „Aus Vorschlag entfernen“). One taken out of another suggestion stays (BEFUNDE Z350).
    /// `facts`: each photo once (`uniqueFacts`).
    public static func factsByTrip(_ facts: [AssetFacts], takenOut: [AlbumistID: Set<AssetID>]) -> [AlbumistID: [AssetFacts]] {
        var members: [AlbumistID: [AssetFacts]] = [:]
        for fact in facts {
            if let trip = trip(of: fact, takenOut: takenOut) { members[trip, default: []].append(fact) }
        }
        return members
    }

    /// The trip `fact` is a photo of; none when the user took it out of it (`factsByTrip`).
    public static func trip(of fact: AssetFacts, takenOut: [AlbumistID: Set<AssetID>]) -> AlbumistID? {
        guard let trip = fact.tripID, takenOut.isEmpty || takenOut[trip]?.contains(fact.id) != true else { return nil }
        return trip
    }

    /// Works out everything the map shows (concept §9: once per analysis state, a few hundred
    /// elements instead of every photo). `previous`: the summary shown so far; while the analysis
    /// runs no number goes below it (concept §5, "Zahlen springen nicht zurück").
    ///
    /// Each step is about linear in the photos, so 50,000 photos take a fraction of a second
    /// (`MapSummaryLoadTests`).
    public static func build(_ input: MapInput, previous: MapSummary? = nil) -> MapSummary {
        make(input, previous: previous).summary
    }

    /// `build`, and which photos it draws (`DrawnPhotos`), for the new film: judged once for both.
    public static func make(_ input: MapInput, previous: MapSummary? = nil) -> MapWork {
        let zone = input.calendar.timeZone
        // A photo listed twice counts once, everywhere: one photo three times would make a place.
        let facts = uniqueFacts(input.facts)
        // Only photos on the ground count: none taken in flight or maybe taken in flight makes a
        // place, a country, a town or a record (`FlightJudgement`).
        let flights = AirborneFilter.judge(facts.map(\.asset), altitudes: input.altitudes)
        let airborne = flights.airborne, maybeInFlight = flights.maybeInFlight

        // Today's home exactly, in memory only: a trip's photo near it counts as taken at home (`DrawnPhotos`).
        let drawn = DrawnPhotos(homeToday: exactHomeToday(input), flights: flights)
        var membersByTrip: [AlbumistID: [AssetFacts]] = [:]
        for fact in facts {
            guard let trip = trip(of: fact, takenOut: input.takenOut) else { continue }
            var member = fact
            if !member.atHome, drawn.isNearTodaysHome(member) { member.atHome = true }
            membersByTrip[trip, default: []].append(member)
        }
        let homes = MapHome.known(for: input.trips, facts: facts, settings: input.homeSettings, detected: input.detectedHome)
        // The one count (A159 point 4): the map shows its trips, countries and towns, as the atlas and the tile on „Reisen“.
        let count = input.count ?? TravelCount.make(input.countInput, facts: facts, flights: flights)
        let counted = Dictionary(count.trips.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })

        var trips: [MapTrip] = []
        trips.reserveCapacity(counted.count)
        var seen = Set<AlbumistID>()
        for trip in input.trips.sorted(by: { ($0.start, $0.id.rawValue, $0.end) < ($1.start, $1.id.rawValue, $1.end) }) {
            // A trip stored twice is shown once; one that does not count (`MapInput.countedTrips`), one whose photos are
            // all gone (deleted since the analysis) or none of whose photos is drawn (`isDrawn`, as the count asks) has
            // nowhere to be shown.
            guard seen.insert(trip.id).inserted, let countedTrip = counted[trip.id], let members = membersByTrip[trip.id],
                  members.contains(where: { isDrawn($0, airborne: airborne, maybeInFlight: maybeInFlight) }) else { continue }
            let geometry = TripGeometry.build(trip: trip, facts: members, airborne: airborne, maybeInFlight: maybeInFlight,
                                              altitudes: input.altitudes, timeZone: zone)
            let home = homes.atStart[trip.id]
            let title = input.tripTitles[trip.id] ?? geometry.destinationName ?? geometry.mainCountryKey ?? ""
            trips.append(MapTrip(geometry: geometry, title: title, stats: TripStats.compute(geometry, home: home), home: home,
                                 countries: Self.countries(of: countedTrip, in: geometry, takenOut: input.takenOut[trip.id] ?? []),
                                 homeAtEnd: homes.atEnd[trip.id]))
        }

        let countries = Self.countries(of: count, trips: trips, takenOut: input.takenOut)
        let cities = count.towns.count
        var numbers = WorldNumbers.compute(trips: trips, countries: countries, cities: cities, timeZone: zone, now: input.now,
                                           analysisRunning: input.analysisRunning)
        if input.analysisRunning { numbers = numbers.holdingHighs(over: previous?.numbers, trips: trips, countries: countries) }

        let summary = MapSummary(
            computedAt: input.now,
            home: MapHome.current(facts: facts, settings: input.homeSettings, detected: input.detectedHome, now: input.now),
            trips: trips,
            countries: countries,
            arcs: MapArcs.build(trips: trips),
            pins: MapPins.build(trips: trips, countries: countries),
            numbers: numbers,
            years: MapYears.compute(trips: trips, countries: countries, through: numbers.year),
            focus: MapPins.focus(on: trips.map(\.geometry.destination)),
            transferCountries: count.transferCountries,
            everyHome: homes.all + askedAbout(input)
        )
        return MapWork(summary: summary, drawn: drawn)
    }

    /// `MapInput.likelyHome`, rounded, unless the user said where their home is, or that they have none.
    private static func askedAbout(_ input: MapInput) -> [GeoCoordinate] {
        guard case .detected = input.homeSettings.home(at: input.now), let place = input.likelyHome?.center, place.isPlausible else { return [] }
        return [MapHome.rounded(place)]
    }

    /// A photo the map draws (as `TripGeometry.build` takes them): a usable location and a date,
    /// on the ground (`FlightJudgement`), no screenshot, and not taken at home
    /// (`AssetFacts.atHome`: the map shows trips, and a trip's photos at home would put a place on
    /// the exact home; `build` also marks so a trip's photos within `MapHome.maximumRoundingMeters`
    /// of today's home). A trip without one has no place on the map, even before its places are
    /// named.
    static func isDrawn(_ fact: AssetFacts, airborne: Set<AssetID>, maybeInFlight: Set<AssetID> = []) -> Bool {
        fact.asset.usableLocation != nil && fact.asset.creationDate != nil && !fact.asset.isScreenshotLike && !fact.atHome
            && !airborne.contains(fact.id) && !maybeInFlight.contains(fact.id)
    }

    /// Today's home exactly, as the house is worked out before rounding (`MapHome.current`): the
    /// home the user chose, else the detected one; none for "Kein Zuhause" or one the library
    /// could not have. Only ever in memory.
    static func exactHomeToday(_ input: MapInput) -> GeoCoordinate? {
        exactHome(settings: input.homeSettings, detected: input.detectedHome, now: input.now)
    }

    /// Today's home exactly (`exactHomeToday`), from the home settings, the detected home and the moment that is today.
    public static func exactHome(settings: HomeSettings, detected: DetectedHome?, now: Date) -> GeoCoordinate? {
        let center: GeoCoordinate?
        switch settings.home(at: now) {
        case .none: center = nil
        case .chosen(let place): center = place.center
        case .detected: center = detected?.center
        }
        return center.flatMap { $0.isPlausible ? $0 : nil }
    }

    /// `facts` with every asset id once, at the place where the id first comes. Of facts sharing
    /// an id (a library or a test listing one photo twice) the one first in `precedes` order
    /// stays, so the same facts in any order keep the same one. Equal facts need no picking:
    /// `precedes` would compare them down to their whole text (review: a library listing every
    /// photo twice took 9.9 s instead of 0.2 s for 50,000 photos).
    public static func uniqueFacts(_ facts: [AssetFacts]) -> [AssetFacts] {
        // Mostly every id comes once (the store keys facts by id): then they are all kept as they
        // are, without copying them.
        var seen = Set<AssetID>(minimumCapacity: facts.count)
        guard facts.contains(where: { !seen.insert($0.id).inserted }) else { return facts }
        var kept: [AssetID: Int] = [:]
        kept.reserveCapacity(facts.count)
        var result: [AssetFacts] = []
        result.reserveCapacity(facts.count)
        for fact in facts {
            if let index = kept[fact.id] {
                if fact != result[index] && precedes(fact, result[index]) { result[index] = fact }
            } else {
                kept[fact.id] = result.count
                result.append(fact)
            }
        }
        return result
    }

    /// A total order on facts sharing an id (two states of the analysis), to pick one whatever
    /// order they came in:
    /// - one taken at home first: if any copy says so, the photo is never drawn (privacy first,
    ///   as `TripGeometry.build` picks);
    /// - then the one most careful about showing it (`PreviewRank`: a sensitive document, then a
    ///   document, then an unfit photo, an analysed one, then one not analysed yet), so a copy the analysis
    ///   took for a bank card never loses to its twin not looked at yet, and an analysed photo
    ///   wins over its not yet analysed twin;
    /// - then trip, date, location, place and clock;
    /// - then everything else the map reads of it: what the trip geometry reads
    ///   (`TripGeometryBuilder.duplicateKey`), the location's stated accuracy and where the place
    ///   came from;
    /// - last, the whole fact as text, so facts that tie on all of it are equal.
    static func precedes(_ a: AssetFacts, _ b: AssetFacts) -> Bool {
        if a.atHome != b.atHome { return a.atHome }
        let (showA, showB) = (showingOrder(PreviewRank(a)), showingOrder(PreviewRank(b)))
        if showA != showB { return showA < showB }
        // Pair by pair, in order: the first value that differs decides, as in one comparison of
        // all of them.
        func when(_ fact: AssetFacts) -> (String, Double) {
            (fact.tripID?.rawValue ?? "", fact.asset.creationDate?.timeIntervalSinceReferenceDate ?? .infinity)
        }
        func whereTaken(_ fact: AssetFacts) -> (Double, Double) {
            let location = fact.asset.usableLocation
            return (location?.latitude ?? .infinity, location?.longitude ?? .infinity)
        }
        func what(_ fact: AssetFacts) -> (String, String) {
            (fact.place?.isoCountryCode ?? "", fact.place?.locality ?? "")
        }
        let (whenA, whenB) = (when(a), when(b))
        if whenA != whenB { return whenA < whenB }
        let (whereA, whereB) = (whereTaken(a), whereTaken(b))
        if whereA != whereB { return whereA < whereB }
        let (whatA, whatB) = (what(a), what(b))
        if whatA != whatB { return whatA < whatB }
        let (clockA, clockB) = (a.timeZone?.identifier ?? "", b.timeZone?.identifier ?? "")
        if clockA != clockB { return clockA < clockB }
        let (keyA, keyB) = (TripGeometryBuilder.duplicateKey(a), TripGeometryBuilder.duplicateKey(b))
        if keyA != keyB { return keyA.lexicographicallyPrecedes(keyB) }
        func rest(_ fact: AssetFacts) -> (Double, String) {
            (fact.asset.locationAccuracy ?? -1, fact.placeSource?.rawValue ?? "")
        }
        let (restA, restB) = (rest(a), rest(b))
        if restA != restB { return restA < restB }
        return String(describing: a) < String(describing: b)
    }

    /// `PreviewRank` from the most careful about showing a photo to the least.
    static func showingOrder(_ rank: PreviewRank) -> Int {
        switch rank {
        case .sensitive: 0
        case .document: 1
        case .forwarded: 2
        case .unfit: 3
        case .photo: 4
        case .unknown: 5
        }
    }
}
