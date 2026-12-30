import Foundation

/// Input to proposal generation: everything the analysis produced.
public struct AnalysisSnapshot: Sendable {
    public var facts: [AssetFacts]
    public var trips: [Trip]
    public var frequentPlaces: [FrequentPlace]
    /// Person/pet groups (confirmed and unconfirmed).
    public var groups: [ObservationGroup]
    /// Places the user said they are often at (Trips/RecurringPlaces.swift).
    public var recurringPlaces: [RecurringPlace]
    /// What the user set in "Dein Zuhause": the home of each date for trip names and place albums.
    public var home: HomeSettings
    /// Suggestions that already have their album (from the managed-album records). Of a place
    /// suggested both as recurring and as frequent place, the one with its album stays.
    public var applied: Set<AlbumistID> = []
    /// Suggestions the user named in the app (`user.titles`) or chose to create (an accepted
    /// decision): kept like a suggestion that has its album.
    public var chosen: Set<AlbumistID> = []
    /// The trips in the times of places Albumist found the user to be regularly at, with these places (`[RegularPlace].visits`, A274).
    public var regularVisits: [AlbumistID: [RegularPlace]] = [:]
    /// The trips that visited nothing abroad but airports, each with the photos there (`TravelCount.airportStays`,
    /// AlbumistMap: the count of countries judges them, so suggestions and count agree). They make no album of the town
    /// there (Fuchs 22.12.2026, E30-106 rule 5, BEFUNDE Z361, Z389), and however often they come each stays a trip of its own.
    public var airportStays: [AlbumistID: AirportHours] = [:]
    /// The photos of the whole library that surely came through a messenger, where `facts` are of the trial year only: a trip over New
    /// Year comes whole, with its photos of the other year. Those of `facts` count anyway (`AssetFacts.isForwarded`).
    public var forwardedInLibrary: Set<AssetID> = []

    public init(facts: [AssetFacts], trips: [Trip] = [], frequentPlaces: [FrequentPlace] = [], groups: [ObservationGroup] = [],
                recurringPlaces: [RecurringPlace] = [], home: HomeSettings = HomeSettings()) {
        self.facts = facts
        self.trips = trips
        self.frequentPlaces = frequentPlaces
        self.groups = groups
        self.recurringPlaces = recurringPlaces
        self.home = home
    }

    var forwarded: Set<AssetID> { Self.forwarded(in: facts).union(forwardedInLibrary) }

    public static func forwarded(in facts: [AssetFacts]) -> Set<AssetID> { Set(facts.lazy.filter(\.isForwarded).map(\.id)) }
}

/// Generates album proposals for all enabled areas (prompt §4, §7 Schritt 4–6).
/// Pure and deterministic: the same analysis produces the same proposal ids, so user
/// decisions stay attached across re-analysis.
public struct ProposalEngine: Sendable {
    public var settings: OrganizationSettings
    public var calendar: Calendar

    public init(settings: OrganizationSettings, calendar: Calendar = .albumistDefault) {
        self.settings = settings
        self.calendar = calendar
    }

    var labels: Labels { Labels(settings.titleLanguage) }

    public func proposals(for analysis: AnalysisSnapshot, overrides: OverrideSet = OverrideSet()) -> [AlbumProposal] {
        suggestions(for: analysis, overrides: overrides).open
    }

    /// The suggestions to show, the ones the user dismissed, and which album stands for the
    /// photos that get no album of their own (`Suggestions`).
    /// `stop`: asked between the parts of the work; when it says so, the suggestions are given
    /// up and none are returned. Only for work whose result is dropped then (an analysis run
    /// paused meanwhile, review P4-07); never stopped, the result is the same.
    public func suggestions(for analysis: AnalysisSnapshot, overrides: OverrideSet = OverrideSet(),
                            stoppingWhen stop: () -> Bool = { false }) -> Suggestions {
        var analysis = analysis
        while true {
            let result = suggestionsOnce(for: analysis, overrides: overrides, stoppingWhen: stop)
            guard analysis.keepAsTrips(result.regularVisitsNotOffered(of: analysis)) else {
                return wholeRegularPlaces(result, of: analysis, overrides: overrides)
            }
        }
    }

    private func suggestionsOnce(for analysis: AnalysisSnapshot, overrides: OverrideSet, stoppingWhen stop: () -> Bool) -> Suggestions {
        let none = Suggestions(open: [])
        let usable = analysis.facts.filter { !overrides.isExcluded($0.id) && !overrides.isIgnored($0.id) }
        let profile = LibraryProfile(facts: usable, trips: analysis.trips)
        if stop() { return none }
        let home = HomeContext(settings: analysis.home, profile: profile, facts: usable, radius: settings.trips.advanced.homeRadiusMeters)
        var result: [AlbumProposal] = []
        var standIns: [StandIn] = [], withheld: [AlbumProposal] = [], insideTrips: [AlbumProposal] = [], moreThemes: [AlbumProposal] = []
        let areas = settings.enabledAreas
        let atAirports = analysis.airportStays.values.reduce(into: Set<AssetID>()) { $0.formUnion($1.photos) }
        if areas.contains(.places) {
            let places = placeSuggestions(atAirports.isEmpty ? usable : usable.filter { !atAirports.contains($0.id) }, profile: profile)
            result += places.shown
            withheld = places.withheld
        }
        if stop() { return none }
        if areas.contains(.trips) {
            result += tripProposals(analysis.trips, facts: usable, profile: profile, home: home,
                                    leftOut: LeftOut(forwarded: analysis.forwarded, overrides: overrides),
                                    airportStays: analysis.airportStays, regularVisits: analysis.regularVisits, routineVisits: &standIns)
        }
        if stop() { return none }
        let users = analysis.applied.union(analysis.chosen)
        let notHome = areas.contains(.frequentPlaces) ? withoutHome(analysis.frequentPlaces, facts: usable, home: analysis.home, users: users)
            : (places: [], homes: [])
        let frequentPlaces = notHome.places
        // A place the user is often at gets one album instead of its trips, so it comes with
        // either area (Trips/RecurringPlaces.swift).
        let recurring = areas.contains(.frequentPlaces) || areas.contains(.trips) ? recurringPlaceProposals(analysis.recurringPlaces, facts: usable) : []
        let named = Set(frequentPlaces.filter { frequentPlaceName($0) != nil }.map(\.id))
        let once = Self.suggestEachPlaceOnce(frequent: frequentPlaces, named: named, recurring: recurring,
                                             kept: users, rejected: overrides.isRejected)
        standIns += once.standIns
        // The cap on unnamed places counts the places that are shown, after the ones that went.
        result += frequentPlaceProposals(once.frequent, facts: analysis.facts, chosen: analysis.chosen) + once.recurring
        if stop() { return none }
        if areas.contains(.chronology) { result += chronologyProposals(usable) }
        if areas.contains(.mediaTypes) { result += mediaTypeProposals(usable) }
        if stop() { return none }
        if areas.contains(.screenshots) { result += screenshotProposals(usable, profile: profile) }
        if areas.contains(.imageCategories) { result += themeProposals(usable, profile: profile, users: users, overrides: overrides, more: &moreThemes) }
        if stop() { return none }
        if areas.contains(.documents) { result += documentProposals(usable, profile: profile) }
        if areas.contains(.messenger) { result += messengerProposals(usable) }
        if areas.contains(.peopleAndPets) { result += groupProposals(analysis.groups) }
        if stop() { return none }
        // Curated before rejections are taken out: a trip the user said no to still stands for
        // its country, which would otherwise come back as the same photos under another name.
        // One name in one area, one album (I-11): what curation left under one name is told
        // apart by where its photos were taken (looked up only then).
        let curatedOnce = curated(result, home: home, standIns: &standIns, insideTrips: &insideTrips, users: users.union(named), facts: usable)
        let kept = withTitleDates(Self.distinctTitles(curatedOnce, labels: labels, placeOf: Self.lazyPlaces(of: usable)), facts: usable)
        if stop() { return none }
        if areas.contains(.places) { standIns += placesOfTrips(kept, standIns: standIns) }
        withheld = keptBack(withheld, trips: result.filter { $0.kind == .trip }, home: home) + insideTrips + moreThemes
        let dismissed = { (p: AlbumProposal) in overrides.isRejected(p.id) || overrides.mustNotRecreate(p.id) }
        return Suggestions(open: kept.filter { !dismissed($0) }, dismissed: kept.filter(dismissed),
                           standIns: Self.resolved(standIns, kept: kept), homePlaces: notHome.homes, withheld: withheld)
    }

    /// The place albums to show, and the places worked out all the same and kept back so that
    /// the albums that fit them keep their photos sorted (`Suggestions.withheld`, E30-23):
    /// - the countries while "Länder als eigene Alben" is off;
    /// - the towns between the photos any place needs and the more a town needs now, so that an
    ///   album Albumist made for one when fewer were enough keeps counting (second check of
    ///   A102, B2).
    /// The towns and regions whose photos all lie in trips join them after curation (E30-116).
    func placeSuggestions(_ facts: [AssetFacts], profile: LibraryProfile) -> (shown: [AlbumProposal], withheld: [AlbumProposal]) {
        var shown: [AlbumProposal] = []
        var withheld: [AlbumProposal] = []
        let cities = cityMinimum(profile)
        for p in placeProposals(facts, profile: profile, townMinimum: min(cities, settings.places.minPhotos)) {
            if p.kind == .placeCollection(.locality) && profile.shots(in: p.assetIDs) < cities { withheld.append(p) } else { shown.append(p) }
        }
        if !settings.places.includesCountries { withheld += placeProposals(facts, profile: profile, levels: [.country]) }
        return (shown, withheld)
    }

    /// What is kept back follows the first two curation rules too: home is no album, and a
    /// country or town seen on one trip only is that trip's album. Otherwise "Marokko" would take
    /// the user's own album "Marokko" from the trip it belongs to when albums are matched. Towns
    /// and countries apart: one kept back never goes for another (rule 3), each keeps the albums
    /// that fit it.
    func keptBack(_ withheld: [AlbumProposal], trips: [AlbumProposal], home: HomeContext) -> [AlbumProposal] {
        func curatedAlone(_ some: [AlbumProposal]) -> [AlbumProposal] {
            guard !some.isEmpty else { return [] }
            var unused: [StandIn] = [], insideTrips: [AlbumProposal] = []
            let ids = Set(some.map(\.id))
            return curated(trips + some, home: home, standIns: &unused, insideTrips: &insideTrips).filter { ids.contains($0.id) } + insideTrips
        }
        let isTown = { (p: AlbumProposal) in p.kind == .placeCollection(.locality) }
        return curatedAlone(withheld.filter(isTown)) + curatedAlone(withheld.filter { !isTown($0) })
    }

    // MARK: Places (4.1)

    /// The ids of the suggestions for the town with this key (`TownKeys`).
    public static func suggestions(ofTown path: String) -> [AlbumistID] {
        let town = PlaceKey(level: .locality, path: path)
        return [PlaceAlbums.id(ofPlace: town), PlaceAlbums.id(ofVisitsTo: town)]
    }

    /// The place albums (E30-23): each in its country's folder under "Reisen", with the trips
    /// there ("Reisen › Italien › Rom"); a country's own album in that folder too ("Reisen ›
    /// Italien › Italien"). `levels`: the levels that get albums (`PlaceSettings.albumLevels`).
    /// `townMinimum`: the photos a town needs, `cityMinimum` unless given.
    func placeProposals(_ facts: [AssetFacts], profile: LibraryProfile = LibraryProfile(), levels wanted: [PlaceLevel]? = nil,
                        townMinimum: Int? = nil) -> [AlbumProposal] {
        let levels = (wanted ?? settings.places.albumLevels).sorted()
        guard !levels.isEmpty else { return [] }
        var groups: [PlaceKey: (components: PlaceComponents, assets: Set<AssetID>)] = [:]
        func add(_ f: AssetFacts, at place: PlaceComponents, to key: PlaceKey) {
            groups[key, default: (place, [])].assets.insert(f.id)
            // A town in several regions lies in the folder of the one in its key, whichever photo came first (Z375).
            if key.level == .locality, place.localityKey == nil, groups[key]?.components.localityKey != nil { groups[key]?.components = place }
        }
        for f in facts {
            guard let place = f.gpsPlace else { continue }
            var deepest: PlaceKey?
            for level in levels {
                guard let key = place.key(at: level) else { continue }
                deepest = key
                if settings.allowMultipleAssignments { add(f, at: place, to: key) }
            }
            if !settings.allowMultipleAssignments, let deepest { add(f, at: place, to: deepest) }
        }
        // One suggestion per country or region name: photos whose country came without its
        // code (or with another spelling of it) formed a second "Deutschland" next to the
        // first (first device test 15.11.). The larger group keeps its id, so decisions stay.
        // Towns are not merged: two towns of the same name are different places.
        var keysOf: [PlaceKey: [PlaceKey]] = [:]
        var keptByName: [String: PlaceKey] = [:]
        let bySize = groups.keys.sorted { a, b in
            let ca = groups[a]?.assets.count ?? 0, cb = groups[b]?.assets.count ?? 0
            return ca != cb ? ca > cb : a < b
        }
        for key in bySize {
            guard let value = groups[key] else { continue }
            keysOf[key] = [key]
            guard key.level <= .administrativeArea else { continue }
            // The continent is left out: it is only known together with the country code.
            let names = PlaceLevel.allCases.filter { $0 <= key.level && ($0 != .continent || key.level == .continent) }
                .compactMap { displayName(value.components, level: $0) }
            let identity = "\(key.level):" + names.map(PlaceKey.normalize).joined(separator: "/")
            if let kept = keptByName[identity] {
                groups[kept]?.assets.formUnion(value.assets)
                keysOf[kept, default: [kept]].append(key)
                groups[key] = nil
                keysOf[key] = nil
            } else {
                keptByName[identity] = key
            }
        }
        let cities = townMinimum ?? cityMinimum(profile)
        return groups.compactMap { key, value -> AlbumProposal? in
            let minimum = key.level == .locality ? cities : settings.places.minPhotos
            guard profile.shots(in: value.assets) >= minimum, let name = displayName(value.components, level: key.level) else { return nil }
            var path = [labels.folder(for: .trips)]
            if key.level >= .country, let country = displayName(value.components, level: .country) { path.append(country) }
            if settings.places.hierarchical {
                for parent in levels where parent > .country && parent < key.level {
                    if let n = displayName(value.components, level: parent) { path.append(n) }
                }
            }
            // A disputed area stands where a country would: which country it is, is not sure
            // (decision Fuchs 18.11.2026), so the user decides, never Albumist.
            let disputed = key.level == .country && value.components.disputedArea != nil
            return AlbumProposal(
                id: PlaceAlbums.id(ofPlace: key),
                kind: .placeCollection(key.level),
                title: name,
                folderPath: path,
                assetIDs: value.assets,
                reliability: disputed ? .uncertain : .certain,
                reasons: [.photosInPlace(count: value.assets.count, place: name)] + (disputed ? [.disputedArea(place: name)] : []),
                placeKeys: keysOf[key] ?? [key],
                madeOfTrips: false
            )
        }
        .sorted { $0.id.rawValue < $1.id.rawValue }
    }

    /// Photos a town needs for an album of its own (E30-23, "nur für Städte mit genug Fotos"):
    /// `PlaceSettings.cityMinPhotos`, in a large library 1 in 1,000 photos. A stopover or a town
    /// passed through leaves too few; a town seen on one trip only is that trip's album anyway
    /// (curation rule 2). `CityAlbumThresholdTests` shows what the number leaves. A town with
    /// fewer, but as many as any place needs, is kept back (`Suggestions.withheld`).
    func cityMinimum(_ profile: LibraryProfile) -> Int {
        LibraryProfile.scaled(settings.places.cityMinPhotos, perMille: 1, of: profile.photoCount)
    }

    /// The folder of a trip or of a place's trips (E30-23): the country with most of `places`,
    /// the one visited first when two have as many ("Portugal & Spanien" lies in "Portugal" when
    /// most photos were taken there). Nil when no country is known.
    static func folderCountry(_ places: [PlaceComponents]) -> String? {
        countriesByPhotos(places).first
    }

    /// The countries of `places`, the one with the most photos first (ties: the one visited
    /// first). It gives a trip through several countries its folder and comes first in its name,
    /// so name and folder agree (E30-23, draft 2.12.2026).
    static func countriesByPhotos(_ places: [PlaceComponents]) -> [String] {
        var visited: [String] = []
        var names: [String: String] = [:]
        var counts: [String: Int] = [:]
        for place in places {
            guard let name = place.name(at: .country), !name.isEmpty else { continue }
            let key = PlaceKey.normalize(name)
            if counts[key] == nil {
                visited.append(key)
                names[key] = name
            }
            counts[key, default: 0] += 1
        }
        return visited.enumerated().sorted { a, b in
            let photos = (counts[a.element] ?? 0, counts[b.element] ?? 0)
            return photos.0 != photos.1 ? photos.0 > photos.1 : a.offset < b.offset
        }.compactMap { names[$0.element] }
    }

    /// "Reisen" with the folder of the country where most of `places` lie ("Reisen › Thailand").
    func tripFolder(_ places: [PlaceComponents]) -> [String] {
        [labels.folder(for: .trips)] + (Self.folderCountry(places).map { [$0] } ?? [])
    }

    private func displayName(_ c: PlaceComponents, level: PlaceLevel) -> String? {
        if level == .continent, let continent = c.continent {
            return DateRangeFormatter(language: settings.titleLanguage).continentName(continent)
        }
        return c.name(at: level)
    }

    // MARK: Trips (4.2)

    /// The template trips are named with. The stored default up to 15.11.2026 follows the new
    /// default: no screen ever let anyone choose a template, so it was nobody's choice.
    var tripTemplate: NamingTemplate {
        settings.trips.template == .tripDateRange ? .tripDefault : settings.trips.template
    }

    /// - Parameters:
    ///   - home: whether a region or country is home at the trip's date (no trip is named after it).
    ///   - leftOut: what "Vielleicht passend" does not offer; of it the photos the user excluded or ignored do not count for a trip's
    ///     own album either.
    ///   - airportStays: the trips with photos that make no album of a place (`AnalysisSnapshot.airportStays`). One they are
    ///     most of is no visit anywhere; any other is one as if it did not have them: a weekend with the parents stays that
    ///     with an hour at the airport one changed planes at.
    ///   - regularVisits: `AnalysisSnapshot.regularVisits`.
    ///   - routineVisits: gets, per routine visit, the album of the place visited that stands
    ///     for it (a routine visit is not a trip of its own).
    func tripProposals(_ trips: [Trip], facts: [AssetFacts], profile: LibraryProfile, home: HomeContext,
                       leftOut: LeftOut = LeftOut(), airportStays: [AlbumistID: AirportHours] = [:],
                       regularVisits: [AlbumistID: [RegularPlace]] = [:], routineVisits: inout [StandIn]) -> [AlbumProposal] {
        let byID = Dictionary(facts.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let collections = settings.trips.placeCollectionForRepeatedTrips
        let visits = trips.filter { airportStays[$0.id]?.isMostOfTheTrip != true }
        var awayFromAirports = byID
        for id in airportStays.values.flatMap(\.photos) { awayFromAirports[id] = nil }
        let regular = collections ? regularDestinations(visits, facts: awayFromAirports, regularVisits: regularVisits) : RegularDestinations()
        // One album per place the user goes to again and again (Scenario B): every routine
        // visit there, and the longer trips there too.
        let routine = routineAlbums(regular, profile: profile, home: home, facts: byID, leftOut: leftOut)
        let held = Set(routine.visits.compactMap(\.dropped))

        struct Draft {
            var trip: Trip
            var name: String
            /// The name of `key`, for the album of the place: other than `name` for a trip through the home country.
            var place: String
            var key: PlaceKey?
            var country: String?
            var places: [PlaceComponents]
            var formatter: DateRangeFormatter
            var path: [String]
            var title: String
            /// The trip's shots with a place, counted as before E30-58 (excluded and ignored ones too): for the limit of
            /// the place album, which stays as it was.
            var shots: Int
        }
        var drafts: [Draft] = []
        var finder = TimeZoneFinder()
        for trip in trips {
            // Only shots with a place count, without the excluded and ignored ones (E30-58, R2). Not only those in
            // `facts`: in the trial year a trip over New Year comes whole, but its facts only for the year.
            let usableShots = profile.shots(in: trip.geotaggedAssetIDs.filter { !leftOut.byTheUser($0) })
            guard usableShots >= settings.trips.minShots else { continue }
            if trip.kind == .dayTrip && !settings.trips.includeDayTrips { continue }
            // A routine visit (the parents' town, the lake every summer Sunday) is not a trip of
            // its own: its photos go to the one album of that destination below. Only where that
            // album holds it: a destination no map names has no album, and its visits stay trips
            // like a single visit there (Fuchs 16.12.2026, E30-69; before, 0 of 45 photos, Z251).
            if held.contains(trip.id) { continue }
            let located = trip.geotaggedAssetIDs.compactMap { id in byID[id].flatMap { f in f.gpsPlace.map { (f, $0) } } }
            let places = located.map(\.1), coordinates = located.map(\.0.asset.usableLocation)
            let isHome = { home.isHome($0, at: trip.start) }
            let (place, key, country) = Self.primaryPlaceName(places, coordinates: coordinates, kind: trip.kind, labels: labels, isHome: isHome)
            // Abroad the places it stayed at name it (E30-223), at home its towns (E30-171). The place it is of stays, with the album beside it.
            let days = located.map { $0.0.wallClock(or: calendar.timeZone).map(Self.stayDay) }
            let name = Self.stayedAt(places, coordinates: coordinates, days: days, kind: trip.kind, isHome: isHome)
                ?? Self.primaryPlaceName(places, coordinates: coordinates, kind: trip.kind, labels: labels, atHomeByTowns: true, isHome: isHome).0
            // The first day where the first photo was taken, the last day where the last one was
            // (the photos are in time order): Munich – New York – Tokyo ends on Tokyo's date. The
            // zones the places tell: online their own, offline their country's (review P1-15).
            let zones = trip.albumAssetIDs.compactMap { id in byID[id].flatMap { finder.zone(of: $0.gpsPlace, at: $0.asset.usableLocation) } }
            let timeZone = zones.first ?? calendar.timeZone
            let formatter = DateRangeFormatter(language: settings.titleLanguage, timeZone: timeZone, endTimeZone: zones.last)
            // One folder per country, the trips in it (E30-23; the year folders before).
            let path = tripFolder(places)
            let placeLabel = name ?? labels.unknownPlace
            drafts.append(Draft(trip: trip, name: placeLabel, place: place ?? placeLabel, key: key, country: country, places: places,
                                formatter: formatter, path: path,
                                title: renderTripTitle(placeLabel, country: country, places: places, trip: trip, formatter: formatter, precise: false),
                                shots: profile.shots(in: trip.geotaggedAssetIDs)))
        }
        // Two trips with the same title in the same folder ("Mustersee, Juli 2025" twice) name
        // their days; the planner would refuse two new albums of the same name anyway.
        let clashes = Dictionary(grouping: drafts.indices) { drafts[$0].path + [drafts[$0].title] }.values.filter { $0.count > 1 }
        for group in clashes {
            for i in group {
                let d = drafts[i]
                drafts[i].title = renderTripTitle(d.name, country: d.country, places: d.places, trip: d.trip, formatter: d.formatter, precise: true)
            }
        }

        var result: [AlbumProposal] = drafts.map { d in
            let visited = Self.visitedTowns(d.places, labels: labels) ?? d.name
            let maybe = leftOut.split(d.trip.inferredAssetIDs, beside: d.trip.albumAssetIDs, in: d.trip.id, facts: byID)
            return AlbumProposal(
                id: d.trip.id,
                kind: .trip,
                title: d.title,
                folderPath: d.path,
                assetIDs: Set(d.trip.albumAssetIDs),
                optionalAssetIDs: maybe.offered,
                unofferedAssetIDs: maybe.unoffered,
                reliability: d.name == labels.unknownPlace ? .plausible : .likely,
                reasons: [.photosInPlaceDuringPeriod(count: d.trip.albumAssetIDs.count, place: visited, start: d.trip.start, end: d.trip.end)]
                    + (maybe.offered.isEmpty ? [] : [.inferredWithoutLocation(count: maybe.offered.count)]),
                dateRange: DateInterval(start: d.trip.start, end: d.trip.end),
                placeKeys: d.key.map { [$0] } ?? [],
                titleDates: Self.titleDates(ofTrip: d.title, start: d.trip.start, end: d.trip.end, formatter: d.formatter)
            )
        }
        guard collections else { return result.sorted(by: Self.byStart) }

        result += routine.albums
        routineVisits += routine.visits
        var made = Set(routine.albums.map(\.id))
        // Repeated trips to the same place get that place's album next to the trips. Day trips
        // do not count: two afternoons in Innsbruck made three albums of the same 40 photos. Nor
        // do trips with fewer shots than `minPhotos`, counted as before: the place album keeps its
        // limit while a trip gets an album of its own from `minShots` on (E30-58, R2: „andere
        // Schwellen unverändert“; two weekends of 8 photos are no town album of 16, E30-23).
        var tripsPerPlace: [PlaceKey: [Draft]] = [:]
        for d in drafts where d.trip.kind != .dayTrip && d.shots >= settings.trips.minPhotos && airportStays[d.trip.id]?.isMostOfTheTrip != true {
            if let key = d.key { tripsPerPlace[key, default: []].append(d) }
        }
        for (key, repeated) in tripsPerPlace where repeated.count >= 2 && gathersAlbum(key) {
            let id = PlaceAlbums.id(ofVisitsTo: key)
            guard made.insert(id).inserted else { continue }
            let members = repeated.flatMap(\.trip.geotaggedAssetIDs)
            result.append(collection(id: id, name: repeated[0].place, key: key, members: members, facts: byID))
        }
        return result.sorted(by: Self.byStart)
    }

    /// The albums of the regular destinations, and the routine visits each one stands for (a
    /// routine visit has no trip album: the album of its destination is its album, and holds every
    /// photo of the visit, `RoutinePlaces`). A visit no
    /// album stands for stays a trip of its own: one to a place without a name (E30-69), also one
    /// only partly there unless its other destinations' albums hold most of it, and one to a
    /// destination with too few photos for an album. Destinations
    /// whose albums would have the same name share one album: two lakes in a country the device
    /// knows only by name ("Österreich" without "Orte online genauer bestimmen") are one album
    /// "Österreich", not one album and 48 photos without any (second check of A102, R2-1; a second
    /// album of the same name in the same folder could not be made anyway).
    private func routineAlbums(_ regular: RegularDestinations, profile: LibraryProfile, home: HomeContext, facts byID: [AssetID: AssetFacts],
                               leftOut: LeftOut) -> (albums: [AlbumProposal], visits: [StandIn]) {
        struct Shared { var name: String; var key: PlaceKey?; var members: [AssetID] = []; var there: [AssetID] = []; var trips: [AlbumistID] = [] }
        var places = RoutinePlaces(regular)
        for destination in regular.destinations {
            let found = destination.members.compactMap { byID[$0]?.gpsPlace }
            let firstVisit = destination.members.compactMap { byID[$0]?.asset.creationDate }.min()
            // Whatever names the place, its country alone too: unlike the album of repeated trips,
            // this is the only album of the outings (second check of A102, B1).
            let (name, key, _) = Self.primaryPlaceName(found, kind: .shortTrip, labels: labels,
                                                       isHome: { home.isHome($0, at: firstVisit) })
            if let name {
                places.named.append(.init(destination: destination, name: name, key: key))
            } else if profile.shots(in: destination.members) >= settings.trips.minPhotos {
                // No map names the place (open water, no entry offline): no album without a name, and
                // its visits stay trips like a single visit there (E30-69, BEFUNDE Z251).
                places.nameless.formUnion(destination.trips)
            }
        }
        places.giveVisitsWhole(facts: byID, skipping: leftOut.byTheUser,
                               enough: { profile.shots(in: $0) >= settings.trips.minPhotos })
        var albums: [(id: AlbumistID, album: Shared)] = []
        for place in places.named {
            let destination = place.destination
            let id = place.key.map(PlaceAlbums.id(ofVisitsTo:)) ?? .stable("trip-place", destination.anchor)
            let i = albums.firstIndex { $0.id == id } ?? albums.count
            if i == albums.count { albums.append((id, Shared(name: place.name, key: place.key))) }
            albums[i].album.members += place.members
            albums[i].album.there += destination.members
            albums[i].album.trips += destination.trips
        }
        let tripsByID = Dictionary(regular.trips.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        var result: [AlbumProposal] = []
        var visits: [StandIn] = []
        for (id, album) in albums {
            var seen = Set<AssetID>()
            let members = album.members.filter { seen.insert($0).inserted }
            var proposal = collection(id: id, name: album.name, key: album.key, members: members, facts: byID)
            // The folder of the place itself, not of a day out across the border.
            proposal.folderPath = tripFolder(album.there.compactMap { byID[$0]?.gpsPlace })
            var standing = Set<AlbumistID>()
            var maybe = Set<AssetID>()
            for tripID in album.trips where places.held.contains(tripID) && standing.insert(tripID).inserted {
                guard let trip = tripsByID[tripID] else { continue }
                let visit = seen.intersection(regular.photos(of: trip))
                if !visit.isEmpty {
                    maybe.formUnion(trip.inferredAssetIDs)
                    visits.append(StandIn(area: .trips, suggestion: id, dropped: tripID, assetIDs: visit, reason: .routineVisit))
                }
            }
            let own = leftOut.split(maybe, beside: members, in: id, facts: byID)
            result.append(proposal.offering(own.offered, unoffered: own.unoffered))
        }
        return (result, visits)
    }

    /// What "Vielleicht passend" does not offer of a trip's photos without a location: what came through a messenger (E30-117),
    /// what the user ignores or excluded, and a copy without its place of a photo the album has already (`SameShot`, Z711).
    struct LeftOut {
        var forwarded: Set<AssetID> = []
        var overrides = OverrideSet()

        func byTheUser(_ photo: AssetID) -> Bool { overrides.isExcluded(photo) || overrides.isIgnored(photo) }

        /// - Parameter members: the photos of the album of `suggestion`.
        func split(_ photos: some Sequence<AssetID>, beside members: [AssetID], in suggestion: AlbumistID,
                   facts: [AssetID: AssetFacts]) -> (offered: Set<AssetID>, unoffered: Set<AssetID>) {
            let all = Set(photos)
            var unoffered = all.filter { forwarded.contains($0) || byTheUser($0) }
            var copies: [Int: [AssetSnapshot]] = [:]
            for photo in all.subtracting(unoffered) {
                guard let asset = facts[photo]?.asset, asset.location == nil, let date = asset.creationDate else { continue }
                copies[SameShot.second(of: date), default: []].append(asset)
            }
            if !copies.isEmpty {
                for member in members where !byTheUser(member) && overrides.mayAdd(member, toSource: suggestion) {
                    guard let original = facts[member]?.asset, let date = original.creationDate else { continue }
                    for copy in copies[SameShot.second(of: date)] ?? [] where SameShot.isCopyWithoutPlace(copy, of: original) { unoffered.insert(copy.id) }
                }
            }
            return (all.subtracting(unoffered), unoffered)
        }
    }

    private static func byStart(_ a: AlbumProposal, _ b: AlbumProposal) -> Bool {
        (a.dateRange?.start ?? .distantPast, a.id.rawValue) < (b.dateRange?.start ?? .distantPast, b.id.rawValue)
    }

    private func renderTripTitle(_ place: String, country: String?, places: [PlaceComponents], trip: Trip, formatter: DateRangeFormatter, precise: Bool) -> String {
        tripTemplate.render(
            .init(place: place, country: country, region: places.first?.administrativeArea, city: places.first?.locality,
                  start: trip.start, end: trip.end, preciseDates: precise),
            formatter: formatter
        )
    }

    /// Whether the repeated trips to the place with `key` get an album of that place next to their
    /// own. Not a country while "Länder als eigene Alben" is off (E30-23): two trips to Thailand
    /// are two albums in the folder "Thailand", not one album with both. Routine outings keep
    /// the album of their destination whatever names it: they have no other.
    private func gathersAlbum(_ key: PlaceKey?) -> Bool {
        key?.level != .country || settings.places.includesCountries
    }

    /// The album of a place visited on several trips: "Mustersee", with when and how often, in
    /// the folder of its country under "Reisen" (E30-23).
    private func collection(id: AlbumistID, name: String, key: PlaceKey?, members: [AssetID], facts: [AssetID: AssetFacts]) -> AlbumProposal {
        let assets = Set(members)
        let dates = members.compactMap { facts[$0]?.asset.creationDate }
        // Days on the photos' own clocks (review P1-15).
        let days = Set(members.compactMap { facts[$0]?.wallClock(or: calendar.timeZone) }.map(LocalTime.day)).count
        var reasons: [ProposalReason] = []
        if let first = dates.min(), let last = dates.max() {
            reasons.append(.photosInPlaceDuringPeriod(count: assets.count, place: name, start: first, end: last))
        } else {
            reasons.append(.photosInPlace(count: assets.count, place: name))
        }
        if days > 1 { reasons.append(.recurringPlace(count: assets.count, days: days)) }
        return AlbumProposal(
            id: id,
            kind: .placeCollection(key?.level ?? .locality),
            title: name,
            folderPath: tripFolder(members.compactMap { facts[$0]?.gpsPlace }),
            assetIDs: assets,
            reliability: .likely,
            reasons: reasons,
            placeKeys: key.map { [$0] } ?? [],
            madeOfTrips: true
        )
    }

    /// Short trips to places the user goes to again and again, found by where they went, not
    /// by name: a town name alone would join two different lakes of one district.
    struct RegularDestinations {
        struct Destination {
            /// Every photo taken there from the first visit to the last.
            var members: [AssetID]
            /// The middle of the days spent there.
            var center: GeoCoordinate
            /// Fallback identity when the place has no name yet.
            var anchor: String
            /// The trips with days there that are a habit (`habitualVisits`, or `AnalysisSnapshot.regularVisits`), routine visits among them.
            var trips: [AlbumistID] = []
            /// Per trip of `trips`, its photos on the days it spent there and those taken there on its other days (what
            /// makes it an outing, `routineShare`).
            var routinePhotos: [AlbumistID: Set<AssetID>] = [:]
        }
        var destinations: [Destination] = []
        /// The trips they were found in.
        var trips: [Trip] = []
        /// Those of these trips spent mostly at such places.
        var outings: Set<AlbumistID> = []
        /// Per trip with days at such places, its photos with a location (the whole of `routineShare`).
        var locatedPhotos: [AlbumistID: Int] = [:]
        /// Those of `AnalysisSnapshot.regularVisits`.
        var regular: Set<AlbumistID> = []

        /// What the album of its place gets of a visit: all of it, of one to a regular place also what was taken at the airport at home.
        func photos(of trip: Trip) -> [AssetID] { regular.contains(trip.id) ? trip.albumAssetIDs : trip.geotaggedAssetIDs }

        /// Marks the trips spent mostly at these places (`routineShare`) as outings.
        mutating func markOutings(facts: [AssetID: AssetFacts]) {
            let atDestinations = destinations.reduce(into: [AlbumistID: Set<AssetID>]()) { photos, destination in
                photos.merge(destination.routinePhotos) { $0.union($1) }
            }
            for trip in trips {
                guard let count = atDestinations[trip.id]?.count else { continue }
                let located = trip.geotaggedAssetIDs.filter { facts[$0]?.asset.usableLocation != nil }.count
                locatedPhotos[trip.id] = located
                if located > 0, Double(count) >= Double(located) * ProposalEngine.routineShare { outings.insert(trip.id) }
            }
        }
    }

    /// Short trips (one to three days) to the same spot at least this often within
    /// `regularWindowDays` make it a regular destination: once is a trip, twice may be a
    /// coincidence, three times in a year is a habit.
    static let regularVisits = 3
    /// Days from the first to the last of `regularVisits` short trips that are a habit, counted
    /// from their first days like the question „Bist du hier öfter?“ (`RecurringPlaces.window`).
    /// Fuchs 14.12.2026 (E30-50): three weekends in one town over eight years are three trips;
    /// rarer short trips to a regular destination stay trips of their own.
    static let regularWindowDays = 365
    /// Days whose photos lie within this distance of each other count as the same spot.
    static let destinationRadius: Double = 5_000
    /// A short trip is a routine visit when this share of its photos is at regular destinations: on the days it spent
    /// there, and those taken there on its other days.
    static let routineShare = 0.6

    /// - Parameter regularVisits: trips to a place the user is regularly at (A274). There every one of them is a routine visit, a long one too, if they
    ///   were at that very spot on one of its days and mostly around it: a weekend spent in the next town 11 km away is a trip like any other.
    func regularDestinations(_ trips: [Trip], facts: [AssetID: AssetFacts],
                             regularVisits: [AlbumistID: [RegularPlace]] = [:]) -> RegularDestinations {
        var points: [DayPoint] = []
        // Days on the photos' own clocks (review P1-15).
        let zone = calendar.timeZone
        func day(_ id: AssetID) -> Int? { facts[id]?.wallClock(or: zone).map(LocalTime.day) }
        for (index, trip) in trips.enumerated() {
            let short = trip.kind == .dayTrip || trip.kind == .weekendTrip || trip.kind == .shortTrip
            var byDay: [Int: [(AssetID, GeoCoordinate)]] = [:]
            for id in trip.geotaggedAssetIDs {
                guard let c = facts[id]?.asset.usableLocation, let day = day(id) else { continue }
                byDay[day, default: []].append((id, c))
            }
            for (day, items) in byDay.sorted(by: { $0.key < $1.key }) {
                // The median, not the mean: the drive there does not move the spot.
                let lat = items.map(\.1.latitude).sorted()[items.count / 2]
                let lon = items.map(\.1.longitude).sorted()[items.count / 2]
                points.append(DayPoint(trip: index, day: day, short: short, members: items.map(\.0), point: GeoCoordinate(latitude: lat, longitude: lon)))
            }
        }
        guard !points.isEmpty else { return RegularDestinations() }
        let clusters = GeoClusterer(epsilonMeters: Self.destinationRadius, minPoints: 1).cluster(points.map(\.point)).clusters
        var result = RegularDestinations(trips: trips, regular: Set(regularVisits.keys))
        let located = facts.values.compactMap { f -> (id: AssetID, at: GeoCoordinate, day: Int)? in
            guard let c = f.asset.usableLocation, let wall = f.wallClock(or: zone) else { return nil }
            return (f.id, c, LocalTime.day(wall))
        }
        // A trip starts with its first photo and ends with its last one: their days (outside
        // a trial year's photos, the calendar's).
        func first(_ trip: Trip) -> Int { trip.geotaggedAssetIDs.first.flatMap(day) ?? LocalTime.day(LocalTime.wallClock(trip.start, in: zone)) }
        func last(_ trip: Trip) -> Int { trip.geotaggedAssetIDs.last.flatMap(day) ?? LocalTime.day(LocalTime.wallClock(trip.end, in: zone)) }
        let regular = Self.placesRegularlyVisited(points, by: trips, among: regularVisits)
        for cluster in clusters {
            let shortTrips = Set(cluster.memberIndices.filter { points[$0].short }.map { points[$0].trip })
            var routine = Self.habitualVisits(shortTrips.map { (trip: $0, day: first(trips[$0])) })
            routine.formUnion(cluster.memberIndices.lazy.filter { regular[$0] != nil }.map { points[$0].trip })
            guard !routine.isEmpty else { continue }
            // Every photo taken there from the first visit to the last, also on visits too short
            // to count as a trip: the album of the parents' town holds every visit. Nothing from
            // before or after: somebody who lived in Hamburg until last year and now visits it
            // gets the visits, not the years of everyday life there.
            let visits = Set(cluster.memberIndices.map { points[$0].trip }).map { trips[$0] }
            guard let from = visits.map(first).min(), let until = visits.map(last).max() else { continue }
            let spots = GeoSpatialIndex(cellSize: Self.destinationRadius, points: cluster.memberIndices.map { (points[$0].point, $0) })
            let reach = (cluster.memberIndices.map { GeoMath.distance(points[$0].point, cluster.centroid) }.max() ?? 0) + Self.destinationRadius
            let members = located.filter { photo in
                photo.day >= from && photo.day <= until && GeoMath.distance(photo.at, cluster.centroid) <= reach
                    && !spots.query(near: photo.at, radius: Self.destinationRadius).isEmpty
            }.map(\.id).sorted()
            let anchor = String(format: "%.2f,%.2f", cluster.centroid.latitude, cluster.centroid.longitude)
            // A day spent mostly in the next town does not make a weekend here with most of its photos taken here a trip
            // of its own: those of that day taken here count (Z330: 5 of 7 photos in Wien, two of three on Saturday not).
            let there = Set(members)
            var here = Dictionary(routine.map { (trips[$0].id, there.intersection(trips[$0].geotaggedAssetIDs)) }, uniquingKeysWith: { $0.union($1) })
            for i in cluster.memberIndices where routine.contains(points[i].trip) {
                here[trips[points[i].trip].id, default: []].formUnion(Self.photos(on: points[i], of: trips, around: regular[i], facts: facts))
            }
            result.destinations.append(.init(members: members, center: cluster.centroid, anchor: anchor,
                                             trips: routine.sorted().map { trips[$0].id }, routinePhotos: here))
        }
        result.markOutings(facts: facts)
        return result
    }

    /// The short trips among `visits` (trip and first day) that are a habit: at least
    /// `regularVisits` of them begin within `regularWindowDays` (E30-50).
    static func habitualVisits(_ visits: [(trip: Int, day: Int)]) -> Set<Int> {
        let sorted = visits.sorted { ($0.day, $0.trip) < ($1.day, $1.trip) }
        var result = Set<Int>()
        var lo = 0
        for hi in sorted.indices {
            while sorted[hi].day - sorted[lo].day > regularWindowDays { lo += 1 }
            if hi - lo + 1 >= regularVisits { result.formUnion(sorted[lo...hi].map(\.trip)) }
        }
        return result
    }

    /// A trip with this share of its photos in one country is a trip to that country; a day
    /// across the border does not change its name.
    static let oneCountryShare = 0.8

    /// A town names a trip only when this share of its photos lies within `townRadiusMeters` of
    /// the town (Fuchs' iPhone 30.11.2026: a round trip through Morocco was named after the beach
    /// town with most of its photos). A day out nearby (Rom and Tivoli, 30 km) stays the town's.
    static let townShare = 0.8
    static let townRadiusMeters = 50_000.0

    /// Most fitting name for a set of places (prompt §4.2), in this order:
    /// 1. a lake holding 60 % of the photos ("Gardasee"),
    /// 2. a town holding 60 % of the photos ("Rom"), when 80 % lie within 50 km of it (with the
    ///    photos' `coordinates`; without them the share alone decides),
    /// 3. a region – at home always, abroad only a plain one ("Sardinien", "Toskana"): composite
    ///    administrative names like "Marrakesch-Safi" or "Split-Dalmatien" read like a form, the
    ///    country is what people call such a trip; never the home region ("Bayern" for a
    ///    weekend near Munich says nothing),
    /// 4. the country, unless it is the home country ("Kroatien"; road trips "Kroatien-Roadtrip", in English
    ///    "Croatia Road Trip"),
    /// 5. the two or three towns that hold most photos ("Salzburg & Berchtesgaden"),
    /// 6. the countries, the one with the most photos first ("Portugal & Spanien"): it is also
    ///    the trip's folder (`countriesByPhotos`, E30-23; before 2.12.2026 in visiting order).
    /// Regions and countries (3, 4) only name a trip that stayed (almost) in one country.
    /// A trip through the home country is named after its one or two towns before all that but the lake (`homeTowns`, E30-171).
    static func primaryPlaceName(_ places: [PlaceComponents], kind: TripKind, labels: Labels,
                                 profile: LibraryProfile = LibraryProfile()) -> (String?, PlaceKey?, String?) {
        primaryPlaceName(places, kind: kind, labels: labels, isHome: profile.isEveryday)
    }

    /// - Parameter isHome: whether a country or region is home at the trip's time
    ///   (`HomeContext.isHome(_:at:)`).
    /// - Parameter coordinates: where each of `places` was taken (same order), if known.
    /// - Parameter atHomeByTowns: only the name is asked for, and `places` are those of a trip, not of one spot the user is often at.
    static func primaryPlaceName(_ places: [PlaceComponents], coordinates: [GeoCoordinate?]? = nil, kind: TripKind, labels: Labels,
                                 atHomeByTowns: Bool = false, isHome: (PlaceKey) -> Bool) -> (String?, PlaceKey?, String?) {
        guard !places.isEmpty else { return (nil, nil, nil) }
        /// Nearly all photos lie near the town with this key (`townShare`, `townRadiusMeters`).
        func nearlyAllNear(_ town: PlaceKey) -> Bool {
            guard let coordinates, coordinates.count == places.count else { return true }
            let known = coordinates.indices.filter { coordinates[$0]?.isPlausible == true }
            let inTown = known.filter { places[$0].key(at: .locality) == town }
            guard !known.isEmpty, let center = GeoMath.centroid(inTown.compactMap { coordinates[$0] }) else { return true }
            // The town's own photos are near however large it is; the others by distance.
            let near = known.filter { places[$0].key(at: .locality) == town || GeoMath.distance(center, coordinates[$0]!) <= Self.townRadiusMeters }.count
            return Double(near) >= Double(known.count) * Self.townShare
        }
        func dominant(_ level: PlaceLevel, share: Double = 0.6) -> (String, PlaceKey)? {
            var counts: [PlaceKey: (String, Int)] = [:]
            for p in places {
                guard let key = p.key(at: level), let name = p.name(at: level) else { continue }
                counts[key, default: (name, 0)].1 += 1
            }
            guard let best = counts.max(by: { ($0.value.1, $1.key) < ($1.value.1, $0.key) }) else { return nil }
            return Double(best.value.1) / Double(places.count) >= share ? (best.value.0, best.key) : nil
        }
        let country = dominant(.country)
        let atHome = country.map { isHome($0.1) } ?? false
        // Photos on the lake itself name the trip after the lake: "Gardasee", not "Malcesine".
        if kind != .roadTrip, let area = lakeOfTheTrip(places) {
            return (area, places.first { $0.inlandWater == area }?.key(at: .pointOfInterest), country?.0)
        }
        // A region or a country names a trip that stayed there: a tour from Lisbon to Granada is
        // neither an "Andalusien-Roadtrip" nor a "Spanien-Roadtrip" because most photos were
        // taken in Spain.
        let oneCountry = country.map { c in
            Double(places.filter { $0.key(at: .country) == c.1 }.count) >= Double(places.count) * Self.oneCountryShare
        } ?? true
        if atHomeByTowns, atHome, oneCountry, let towns = homeTowns(places) { return (towns, nil, country?.0) }
        let town = kind != .roadTrip ? dominant(.locality) : nil
        if let town, nearlyAllNear(town.1) { return (town.0, town.1, country?.0) }
        // A town too far from the rest names nothing; then a region only with nearly all photos
        // in it (second review 30.11.2026: "Sevilla, Madrid, Barcelona" became "Andalusien").
        let regionShare = town != nil ? Self.townShare : 0.6
        if oneCountry, let region = dominant(.administrativeArea, share: regionShare), !isHome(region.1),
           country == nil || atHome || !region.0.contains("-") {
            return (kind == .roadTrip ? labels.roadTrip(region.0) : region.0, region.1, country?.0)
        }
        if let country, oneCountry, !atHome {
            return (kind == .roadTrip ? labels.roadTrip(country.0) : country.0, country.1, country.0)
        }
        // Two or three towns that hold most of the photos.
        let towns = rankedTowns(places)
        let top = towns.prefix(3)
        if !top.isEmpty, Double(top.reduce(0) { $0 + $1.count }) >= Double(places.count) * 0.8 {
            let names = saidOnce(top.map(\.name))
            let title = names.count == 1 ? names[0] : names.dropLast().joined(separator: ", ") + " & " + names[names.count - 1]
            return (title, top.count == 1 ? top.first?.key : nil, country?.0)
        }
        if let country, oneCountry {
            // A long trip through the home country.
            return (kind == .roadTrip ? labels.roadTrip(country.0) : country.0, country.1, country.0)
        }
        let names = countriesByPhotos(places).prefix(3)
        return (names.isEmpty ? nil : names.joined(separator: " & "), nil, nil)
    }

    /// The lake with 60 % of the photos on it.
    static func lakeOfTheTrip(_ places: [PlaceComponents]) -> String? {
        guard let area = places.compactMap(\.inlandWater).first else { return nil }
        return Double(places.filter { $0.inlandWater == area }.count) / Double(places.count) >= 0.6 ? area : nil
    }

    /// Towns by number of photos (ties: first visited first).
    static func rankedTowns(_ places: [PlaceComponents]) -> [(name: String, key: PlaceKey, count: Int, first: Int)] {
        var towns: [PlaceKey: (name: String, count: Int, first: Int)] = [:]
        for (i, p) in places.enumerated() {
            guard let key = p.key(at: .locality), let name = p.locality else { continue }
            towns[key, default: (name, 0, i)].count += 1
        }
        return towns.map { (name: $0.value.name, key: $0.key, count: $0.value.count, first: $0.value.first) }
            .sorted { ($0.count, -$0.first) > ($1.count, -$1.first) }
    }

    /// Every name once, where it first stands: a trip through two towns of one name is no „Victoria & Victoria“ (Z535).
    static func saidOnce(_ names: [String]) -> [String] {
        var said = Set<String>()
        return names.filter { said.insert(AlbumTitle.normalized($0)).inserted }
    }

    /// The towns a trip went to, for its reason: "Split, Hvar und Dubrovnik". Up to four, in the
    /// order they were visited; nil when the towns are not known yet.
    static func visitedTowns(_ places: [PlaceComponents], labels: Labels) -> String? {
        let towns = rankedTowns(places)
        guard !towns.isEmpty else { return nil }
        // Towns with only a photo or two (a stop on the motorway) are left out.
        let minimum = max(1, places.count / 20)
        let shown = saidOnce(towns.filter { $0.count >= minimum }.prefix(4).sorted { $0.first < $1.first }.map(\.name))
        return shown.isEmpty ? nil : labels.list(shown)
    }

    // MARK: Frequent places (4.3)

    /// A place the user is often at (recurring) and a frequent place can be the same place
    /// (Fuchs, build 36: "Bayern", 509 photos, and "Häufiger Ort in Musterstadt", 422 photos). They
    /// are the same when they share at least half of the larger one's photos (422 of 509 do; a
    /// favourite spot inside a large holiday area does not, and stays a place of its own). Then
    /// the place is suggested once:
    /// - A place that is the user's stays: a frequent place they named (in the settings or in the
    ///   app, `chosen`), a suggestion they chose to create (`chosen`), one that has its album
    ///   (`kept`). When both are the user's, both stay.
    /// - Otherwise the recurring place stays: the user said they are often there (or added it as
    ///   their place), and its album replaces the trips there.
    /// The frequent places that stay are decided first: a recurring place goes only for a
    /// frequent place that stays, and an unnamed frequent place only for a recurring place that
    /// stays. Trade-off (decision of the coordinator, re-review 18.11.): the photos only the
    /// recurring place had (Fuchs: 87 of 509) are in no frequent or recurring place when it goes;
    /// unless another suggestion holds them (a town's place album), they stay "Unsortiert"
    /// (`theRecurringPlacesOwnPhotosHaveNoPlaceSuggestionWhenItGoes`, docs/KNOWN_LIMITATIONS.md). A suggestion the user said
    /// "Nicht jetzt" to (`rejected`) neither goes nor makes another one go. Each place that goes
    /// leaves a stand-in: the album of the other one stands for its photos.
    static func suggestEachPlaceOnce(frequent: [FrequentPlace], named: Set<AlbumistID>, recurring: [AlbumProposal],
                                     kept: Set<AlbumistID>, rejected: (AlbumistID) -> Bool)
        -> (frequent: [FrequentPlace], recurring: [AlbumProposal], standIns: [StandIn]) {
        guard !frequent.isEmpty, !recurring.isEmpty else { return (frequent, recurring, []) }
        func same(_ a: Set<AssetID>, _ b: Set<AssetID>) -> Bool {
            let (small, large) = a.count <= b.count ? (a, b) : (b, a)
            return !large.isEmpty && small.filter(large.contains).count * 2 >= large.count
        }
        let frequentSets = frequent.map { Set($0.assetIDs) }
        let isUsers = frequent.map { !rejected($0.id) && (named.contains($0.id) || kept.contains($0.id)) }
        var standIns: [StandIn] = []
        var droppedRecurring = Set<AlbumistID>()
        for place in recurring where !rejected(place.id) && !kept.contains(place.id) {
            guard let i = frequent.indices.first(where: { isUsers[$0] && same(frequentSets[$0], place.assetIDs) }) else { continue }
            droppedRecurring.insert(place.id)
            standIns.append(StandIn(area: place.kind.area, suggestion: frequent[i].id, dropped: place.id,
                                    assetIDs: place.assetIDs.intersection(frequentSets[i]), reason: .samePhotos))
        }
        let staying = recurring.filter { !droppedRecurring.contains($0.id) }
        var droppedFrequent = Set<AlbumistID>()
        for (i, place) in frequent.enumerated() where !isUsers[i] && !rejected(place.id) {
            guard let other = staying.first(where: { !rejected($0.id) && same(frequentSets[i], $0.assetIDs) }) else { continue }
            droppedFrequent.insert(place.id)
            standIns.append(StandIn(area: ProposalKind.frequentPlace.area, suggestion: other.id, dropped: place.id,
                                    assetIDs: frequentSets[i].intersection(other.assetIDs), reason: .samePhotos))
        }
        return (frequent.filter { !droppedFrequent.contains($0.id) }, staying, standIns)
    }

    /// The frequent places without the user's own home (review P1-10, decision 7, Fuchs
    /// 26.11.2026 "Alles wie empfohlen"): "Häufiger Ort in München" was the user's flat. The
    /// home gets no album of its own unless the user asks for it ("Album fürs Zuhause",
    /// `FrequentPlaceSettings.suggestHome`), named it, chose its suggestion or already has its
    /// album (`users`). Which places are home: `homePlaces`. Returns the places to suggest and
    /// the homes left out (`Suggestions.homePlaces`: their photos are not counted as unsorted).
    func withoutHome(_ places: [FrequentPlace], facts: [AssetFacts], home: HomeSettings = HomeSettings(), users: Set<AlbumistID>)
        -> (places: [FrequentPlace], homes: Set<AlbumistID>) {
        guard !settings.frequentPlaces.suggestHome else { return (places, []) }
        let homes = Self.homePlaces(places, facts: facts, home: home, calendar: calendar, radius: settings.trips.advanced.homeRadiusMeters)
            .filter { id in !users.contains(id) && places.first { $0.id == id }.map { frequentPlaceName($0) == nil } == true }
        guard !homes.isEmpty else { return (places, []) }
        return (places.filter { !homes.contains($0.id) }, homes)
    }

    /// The frequent places that are where the user lives. Only evenings and nights count
    /// (`isEvening`, on the clock of the place the photo was taken, `AssetFacts.timeZone`): that
    /// is when people are at home, not at work, in the park or at the gym.
    ///
    /// Candidates are the places with most of their photos at home (`AssetFacts.atHome`: within
    /// the home radius of the home of their time, as the trip detection judges it) and photos
    /// on at least `minimumHomeEvenings` evenings. Each candidate is judged against its
    /// competitors: the candidates within twice the home radius (both inside the radius of one
    /// home) with evenings in its span (first to last evening, without the outer twentieth on
    /// each side), counting only the evenings in that span.
    /// It is the home when
    /// - it has at least `homeLead` times the evenings of each competitor there (a partner's
    ///   flat on more than half as many evenings: nothing is left out rather than the wrong
    ///   one), and
    /// - at least `homeShareOfEvenings` of the evenings with photos at home around it (twice the home radius) in its span, or
    ///   `loneHomeShareOfEvenings` without a competitor of at least `minimumHomeEvenings` there
    ///   (a café visited in the evening among
    ///   evening photos all over town is not the home).
    /// Judged pairwise, a park or the parents' place visited for years never ties two homes of
    /// a move together: each flat is judged in its own years. A home split in two clusters: a
    /// candidate within `sameHomeMeters` of a home whose evenings are mostly the home's goes
    /// with it.
    /// "Kein Zuhause" marks no photo at home: then no place is home.
    ///
    /// A home the user chose, with no place around it photographed on enough evenings, is told by its days instead: who
    /// takes photos at home only by day got „Häufiger Ort in München“ for the flat they had confirmed as their home (BEFUNDE
    /// Z362). It is the place at the spot they chose (`chosenHomeMeters`), however many more days they photograph at the
    /// studio next door. With no place there (they chose the town, whose middle is elsewhere), the same shares count as for
    /// evenings, of all days with photos. Only for a home they chose: without it the place could as well be where they work.
    static func homePlaces(_ places: [FrequentPlace], facts: [AssetFacts], home: HomeSettings = HomeSettings(), calendar: Calendar,
                           radius: Double) -> Set<AlbumistID> {
        guard !places.isEmpty else { return [] }
        let evenings = HomeDays(facts, calendar: calendar, onlyEvenings: true)
        guard !evenings.atHome.isEmpty else { return [] }
        let byEvening = homeCandidates(places, days: evenings)
        var homes = byEvening.filter { isHome($0, among: byEvening, places: places, days: evenings, radius: radius) }
        let onlyByDay = home.chosenPlaces.filter { chosen in
            !byEvening.contains { GeoMath.distance(places[$0.index].centroid, chosen.center) <= radius }
        }
        if !onlyByDay.isEmpty {
            let days = HomeDays(facts, calendar: calendar, onlyEvenings: false)
            let candidates = homeCandidates(places, days: days)
            for chosen in onlyByDay {
                let near = candidates.map { (candidate: $0, meters: GeoMath.distance(places[$0.index].centroid, chosen.center)) }
                    .filter { $0.meters <= radius }
                if let nearest = near.min(by: { $0.meters < $1.meters }), nearest.meters <= chosenHomeMeters {
                    homes.append(nearest.candidate)
                } else {
                    let byDay = near.map(\.candidate)
                    homes += byDay.filter { isHome($0, among: byDay, places: places, days: days, radius: radius) }
                }
            }
        }
        return joiningSplitHomes(homes, candidates: byEvening, places: places)
    }

    /// The places with most of their photos at home, evening or not, and photos on enough of `days`.
    private static func homeCandidates(_ places: [FrequentPlace], days: HomeDays) -> [HomeCandidate] {
        places.enumerated().compactMap { index, place in
            guard place.assetIDs.lazy.filter(days.atHome.contains).count * 2 > place.assetIDs.count else { return nil }
            let own = Set(place.assetIDs.compactMap { days.ofAsset[$0] }).sorted()
            return own.count >= minimumHomeEvenings ? HomeCandidate(index: index, days: own) : nil
        }
    }

    /// A place most of whose photos are at home, with its evenings (or days, `HomeDays`), sorted.
    private struct HomeCandidate {
        var index: Int
        var days: [Int]

        /// Its span without its outer twentieth on each side: a single visit to the old flat
        /// years after the move does not stretch it over the new flat's years.
        var span: (first: Int, last: Int) {
            let cut = days.count / 20
            return (days[cut], days[days.count - 1 - cut])
        }
    }

    /// The evenings (or all the days) of the photos at home. Days and hours by the offset of the photo's zone:
    /// one lookup per photo, no `startOfDay` (this runs with every refresh of the suggestions).
    private struct HomeDays {
        var ofAsset: [AssetID: Int] = [:]
        var atHome = Set<AssetID>()
        /// The days per square of a kilometre: photos at home lie within the home radius, so there are few.
        private var bySquare: [GeoCell: Set<Int>] = [:]

        init(_ facts: [AssetFacts], calendar: Calendar, onlyEvenings: Bool) {
            for f in facts where f.atHome {
                atHome.insert(f.id)
                guard let date = f.asset.creationDate,
                      let day = Self.day(date, in: f.timeZone ?? calendar.timeZone, onlyEvenings: onlyEvenings) else { continue }
                ofAsset[f.id] = day
                if let place = f.asset.usableLocation { bySquare[GeoCell(place, sizeMeters: 1_000), default: []].insert(day) }
            }
        }

        /// Every one within `radius` of `center`, sorted: those of another home far away say nothing about this one. With
        /// all of them counted, neither of two homes held half, and the flat of the week was „Häufiger Ort in Kairo“
        /// (BEFUNDE Z373).
        func near(_ center: GeoCoordinate, within radius: Double) -> [Int] {
            bySquare.reduce(into: Set<Int>()) { days, square in
                if GeoMath.distance(square.key.center, center) <= radius { days.formUnion(square.value) }
            }.sorted()
        }

        private static func day(_ date: Date, in zone: TimeZone, onlyEvenings: Bool) -> Int? {
            let local = Int(date.timeIntervalSince1970.rounded(.down)) + zone.secondsFromGMT(for: date)
            let seconds = ((local % 86_400) + 86_400) % 86_400
            let day = (local - seconds) / 86_400, hour = seconds / 3_600
            guard onlyEvenings else { return day }
            guard ProposalEngine.isEvening(hour: hour) else { return nil }
            // Up to 7 in the morning is the evening before.
            return hour < 12 ? day - 1 : day
        }

        /// How many of the sorted `list` lie from `first` to `last`.
        static func between(_ list: [Int], _ first: Int, _ last: Int) -> Int { index(last + 1, in: list) - index(first, in: list) }

        private static func index(_ value: Int, in list: [Int]) -> Int {
            var low = 0, high = list.count
            while low < high { let mid = (low + high) / 2; if list[mid] < value { low = mid + 1 } else { high = mid } }
            return low
        }
    }

    /// Whether `candidate` leads every competitor near it in its own span and holds the share
    /// of all evenings (or days) at home around it there.
    private static func isHome(_ candidate: HomeCandidate, among candidates: [HomeCandidate], places: [FrequentPlace],
                               days: HomeDays, radius: Double) -> Bool {
        let (first, last) = candidate.span
        let mine = HomeDays.between(candidate.days, first, last)
        let center = places[candidate.index].centroid
        var lone = true
        for other in candidates where other.index != candidate.index
            && GeoMath.distance(places[other.index].centroid, center) <= 2 * radius {
            let theirs = HomeDays.between(other.days, first, last)
            guard theirs > 0 else { continue }
            // Only a real competitor lowers the share needed (fourth review: a place with
            // one evening there made a café easier to take for the home).
            if theirs >= minimumHomeEvenings { lone = false }
            if Double(mine) < homeLead * Double(theirs) { return false }
        }
        let share = lone ? loneHomeShareOfEvenings : homeShareOfEvenings
        return Double(mine) >= share * Double(HomeDays.between(days.near(center, within: 2 * radius), first, last))
    }

    /// The homes, with a home split in two clusters (GPS drift) joined: a place close by whose
    /// evenings are mostly the home's own evenings goes with it. A café, a bar or a partner's
    /// flat next door has evenings of its own and stays (fourth review).
    private static func joiningSplitHomes(_ homes: [HomeCandidate], candidates: [HomeCandidate], places: [FrequentPlace]) -> Set<AlbumistID> {
        var result = Set(homes.map { places[$0.index].id })
        for c in candidates where !result.contains(places[c.index].id) {
            for home in homes where GeoMath.distance(places[home.index].centroid, places[c.index].centroid) <= sameHomeMeters {
                let own = Set(home.days)
                let shared = c.days.lazy.filter(own.contains).count
                if Double(shared) >= sameHomeSharedEvenings * Double(c.days.count) { result.insert(places[c.index].id); break }
            }
        }
        return result
    }

    /// From 6 in the evening to 7 in the morning, local time.
    static func isEvening(hour: Int) -> Bool { hour >= 18 || hour < 7 }
    /// A home has photos on at least this many evenings.
    static let minimumHomeEvenings = 5
    /// The home has at least this many times the evenings of each competitor in its time.
    static let homeLead = 2.0
    /// Of the evenings with photos at home in its time, the share the home itself holds.
    static let homeShareOfEvenings = 0.25
    /// The same without any competitor: a lone place must hold half of them.
    static let loneHomeShareOfEvenings = 0.5
    /// Another place this close to the home whose evenings are mostly the home's (this share)
    /// is part of it (a home split in two clusters).
    static let sameHomeMeters = 200.0
    static let sameHomeSharedEvenings = 0.8
    /// A place this close to the spot of a home the user chose is that home.
    static let chosenHomeMeters = 500.0

    /// The name the user gave a frequent place in the settings (nil: none yet).
    func frequentPlaceName(_ place: FrequentPlace) -> String? {
        settings.frequentPlaces.names[place.id] ?? place.userName
    }

    /// At most this many places without a name are offered, the most visited ones. A long tail
    /// of "Häufiger Ort 12 … 44" asks for names nobody can give (first device test 15.11.).
    static let maxUnnamedFrequentPlaces = 5

    /// `chosen`: places the user named in the app (`user.titles`) or chose to create; they keep
    /// the placeholder title here (the app shows the user's) but are not counted by the cap.
    func frequentPlaceProposals(_ places: [FrequentPlace], facts: [AssetFacts] = [], chosen: Set<AlbumistID> = []) -> [AlbumProposal] {
        let placeOf = Dictionary(facts.compactMap { f in f.place.map { (f.id, $0) } }, uniquingKeysWith: { first, _ in first })
        var unnamed = 0, capped = 0
        var perCity: [String: Int] = [:]
        var result: [AlbumProposal] = []
        // Most visited first (the detector's order), so the cap keeps the places that matter.
        for place in places {
            let name = frequentPlaceName(place)
            var title = name ?? ""
            if name == nil {
                if !chosen.contains(place.id) {
                    capped += 1
                    if capped > Self.maxUnnamedFrequentPlaces { continue }
                }
                unnamed += 1
                // "Häufiger Ort in München" says which place is meant; a number alone does not.
                if let city = Self.dominantCity(of: place.assetIDs, in: placeOf) {
                    perCity[city, default: 0] += 1
                    let n = perCity[city] ?? 1
                    title = n == 1 ? labels.frequentPlacePlaceholder(in: city) : "\(labels.frequentPlacePlaceholder(in: city)) \(n)"
                } else {
                    title = labels.frequentPlacePlaceholder(number: unnamed)
                }
            }
            result.append(AlbumProposal(
                id: place.id,
                kind: .frequentPlace,
                title: title,
                folderPath: [labels.folder(for: .frequentPlaces)],
                assetIDs: Set(place.assetIDs),
                reliability: .likely,
                reasons: [.recurringPlace(count: place.photoCount, days: place.distinctDays)],
                dateRange: DateInterval(start: place.firstDate, end: place.lastDate),
                isSensitive: true,
                requiresUserName: name == nil
            ))
        }
        return result
    }

    /// The town most of the place's photos were taken in (nil while towns are not known yet).
    static func dominantCity(of ids: [AssetID], in placeOf: [AssetID: PlaceComponents]) -> String? {
        var counts: [String: Int] = [:]
        for id in ids {
            guard let city = placeOf[id]?.locality ?? placeOf[id]?.subAdministrativeArea, !city.isEmpty else { continue }
            counts[city, default: 0] += 1
        }
        return counts.max { ($0.value, $1.key) < ($1.value, $0.key) }?.key
    }

    // MARK: Chronology (4.9)

    func chronologyProposals(_ facts: [AssetFacts]) -> [AlbumProposal] {
        let levels = settings.chronology.levels.sorted()
        guard let leaf = levels.last else { return [] }
        let grouper = ChronologyGrouper(calendar: calendar)
        let formatter = DateRangeFormatter(language: settings.titleLanguage, timeZone: calendar.timeZone)
        // Each photo in the month and year of its own clock (review P1-15).
        let (buckets, _) = grouper.group(facts, levels: levels)
        var result: [AlbumProposal] = buckets.compactMap { path, assets in
            guard assets.count >= settings.chronology.minPhotos, let key = path.last else { return nil }
            let folders = [labels.folder(for: .chronology)] + path.dropLast().map(formatter.label(for:))
            return AlbumProposal(
                id: .stable("chrono", path.map(\.description).joined(separator: "/")),
                kind: .chronology(leaf),
                title: formatter.label(for: key),
                folderPath: folders,
                assetIDs: Set(assets),
                reliability: .certain,
                reasons: [.mediaType(count: assets.count, label: formatter.label(for: key))]
            )
        }
        for period in settings.chronology.customPeriods {
            let assets = Set(facts.filter { period.contains($0.asset.creationDate) }.map(\.id))
            guard !assets.isEmpty else { continue }
            result.append(AlbumProposal(
                id: period.id, kind: .customPeriod, title: period.title, folderPath: [labels.folder(for: .chronology)],
                assetIDs: assets, reliability: .certain,
                reasons: [.photosInPeriod(count: assets.count, start: period.start, end: period.end)],
                dateRange: DateInterval(start: period.start, end: period.end)
            ))
        }
        return result.sorted { $0.id.rawValue < $1.id.rawValue }
    }

    // MARK: Media types (4.10)

    func mediaTypeProposals(_ facts: [AssetFacts]) -> [AlbumProposal] {
        let classifier = MediaTypeClassifier()
        var groups: [MediaTypeCategory: Set<AssetID>] = [:]
        for f in facts {
            for c in classifier.categories(for: f.asset) where settings.mediaTypes.categories.contains(c) {
                groups[c, default: []].insert(f.id)
            }
        }
        return groups.compactMap { category, assets in
            guard assets.count >= settings.mediaTypes.minItems else { return nil }
            return AlbumProposal(
                id: .stable("mediatype", category.rawValue), kind: .mediaType(category.rawValue), title: labels.name(category),
                folderPath: [labels.folder(for: .mediaTypes)], assetIDs: assets, reliability: .certain,
                reasons: [.mediaType(count: assets.count, label: labels.name(category))]
            )
        }
        .sorted { $0.id.rawValue < $1.id.rawValue }
    }

    // MARK: Screenshots (4.6)

    /// Screenshot kinds that are real things to keep or find again (chats, recipes, orders,
    /// tickets, wish lists). Settings pages, error messages, sales, news, notes, how-tos and
    /// route screenshots are only useful in the moment: as albums they buried the useful ones
    /// (first device test 15.11.: 19 screenshot albums). Search still finds all of them.
    static let lastingScreenshotCategories: Set<ScreenshotCategory> = [
        .chat, .order, .invoice, .ticket, .flight, .hotel, .recipe, .product, .coupon, .socialMedia, .realEstate, .job, .qrCode,
    ]

    func screenshotProposals(_ facts: [AssetFacts], profile: LibraryProfile = LibraryProfile()) -> [AlbumProposal] {
        var groups: [ScreenshotCategory: Set<AssetID>] = [:]
        for f in facts where f.asset.subtypes.contains(.screenshot) {
            for raw in f.textCategories {
                if let c = ScreenshotCategory(rawValue: raw), Self.lastingScreenshotCategories.contains(c) { groups[c, default: []].insert(f.id) }
            }
        }
        // Five at least, and 1 % of the screenshots: three chats among 900 screenshots are noise.
        let minimum = LibraryProfile.scaled(max(settings.screenshots.minItems, 5), perMille: 10, of: profile.screenshotCount)
        return groups.compactMap { category, assets in
            guard assets.count >= minimum else { return nil }
            return AlbumProposal(
                id: .stable("screenshot", category.rawValue), kind: .screenshotCategory(category.rawValue), title: labels.name(category),
                folderPath: [labels.folder(for: .screenshots)], assetIDs: assets, reliability: .likely,
                reasons: [.recognizedText(count: assets.count, label: labels.name(category))]
            )
        }
        .sorted { $0.id.rawValue < $1.id.rawValue }
    }

    // MARK: Image categories (4.7)

    /// Categories the classifier finds in the background of ordinary photos rather than as
    /// their subject: every photo of people shows clothing, every room furniture, every street
    /// a building ("Immobilien"), every table a drink or a phone. As albums they were the
    /// biggest themes and the least useful ones (first device test 15.11.). Search still finds
    /// them ("Möbel"), and a search result can become an album.
    static let incidentalThemes: Set<String> = [
        "misc.clothing", "home.furniture", "home.interior", "home.realEstate", "home.garden", "misc.technology",
        "misc.shopping", "misc.collection", "work.tools", "work.documentation", "nature.landscape", "food.drink",
    ]
    /// A theme is something that comes back: photos of it on at least this many days. One
    /// afternoon at a horse farm is an event, not "Pferde".
    static let minimumThemeDays = 5
    /// At most this many themes, the biggest (`themeProposals`). Themes come after trips and places in the list,
    /// and a dozen of them pushed everything else out of sight; any other theme is one search
    /// away ("Kunst"), and a search result can be saved as an album.
    static let maximumThemes = 8

    /// A motif with enough photos for an album.
    struct Theme {
        var category: ImageCategory
        var assets: Set<AssetID>
        /// Its photos without those that surely came through a messenger (`AssetFacts.isForwarded`).
        var own: Set<AssetID>
        /// Whether the user's own photos alone are enough. A forwarded one may lie in the album, but never makes one (Fuchs 28.12.2026,
        /// E30-187, BEFUNDE Z710: fifteen pictures of the sea from WhatsApp became the album "Meer").
        var isOfOwnPhotos: Bool
        /// The id of its suggestion.
        var id: AlbumistID { ProposalEngine.themeID(category.id) }
    }

    /// The id of the suggestion of a motif, whether there is one now or not.
    public static func themeID(_ category: String) -> AlbumistID { .stable("category", category) }

    /// The motifs with enough photos on enough days, those with the most of the user's own photos first. Also the ones that have enough
    /// only with forwarded photos (`Theme.isOfOwnPhotos`): an album there is already keeps its photos sorted.
    func themes(in facts: [AssetFacts], profile: LibraryProfile) -> [Theme] {
        /// The photos of a motif and their days on the photos' own clocks (review P1-15).
        struct Group {
            var assets = Set<AssetID>(), days = Set<Int>()
            mutating func add(_ id: AssetID, day: Int?) {
                assets.insert(id)
                if let day { days.insert(day) }
            }
        }
        var groups: [String: (all: Group, own: Group)] = [:]
        for f in facts where !f.asset.isScreenshotLike {
            let day = f.wallClock(or: calendar.timeZone).map(LocalTime.day)
            for (id, reliability) in f.categories where reliability >= settings.imageCategories.minimumReliability {
                groups[id, default: (Group(), Group())].all.add(f.id, day: day)
                if !f.isForwarded { groups[id]?.own.add(f.id, day: day) }
            }
        }
        // 15 photos at least, and 2.5 per thousand photos: 125 in a library of 50,000.
        let minimum = LibraryProfile.scaled(settings.imageCategories.minPhotos, perMille: 2.5, of: profile.photoCount)
        func isEnough(_ group: Group) -> Bool { profile.shots(in: group.assets) >= minimum && group.days.count >= Self.minimumThemeDays }
        return groups.compactMap { id, group -> Theme? in
            guard let category = ImageTaxonomy.byID[id], !settings.imageCategories.disabledCategories.contains(id),
                  !Self.incidentalThemes.contains(id), isEnough(group.all) else { return nil }
            if settings.imageCategories.leafCategoriesOnly && category.parentID == nil { return nil }
            return Theme(category: category, assets: group.all.assets, own: group.own.assets, isOfOwnPhotos: isEnough(group.own))
        }
        .sorted { ($0.own.count, $1.category.id) > ($1.own.count, $0.category.id) }
    }

    /// The themes to show, and those with enough photos beyond `maximumThemes`.
    ///
    /// More motifs are found since the learned rule (E30-149), and an album Albumist made would be offered no new photos any more
    /// once others are bigger. So a motif of the user's with enough photos has its place here before the biggest others fill up
    /// to `maximumThemes`. Curation (`curated`) may still leave it out, as every theme that is one trip or another theme's photos.
    /// - Parameter users: suggestions that have their album or that the user chose; not one turned down, or whose album was deleted.
    ///   Such a one stays however few of its photos are the user's own (E30-187: an album there is already is filled as before).
    /// - Parameter more: gets the others, also those with enough only by forwarded photos: never shown, but the user's own album of
    ///   such a motif keeps its photos sorted (`Suggestions.withheld`).
    func themeProposals(_ facts: [AssetFacts], profile: LibraryProfile, users: Set<AlbumistID>, overrides: OverrideSet,
                        more: inout [AlbumProposal]) -> [AlbumProposal] {
        let kept = { (theme: Theme) in
            users.contains(theme.id) && !overrides.isRejected(theme.id) && !overrides.mustNotRecreate(theme.id)
        }
        let enough = themes(in: facts, profile: profile)
        let own = enough.filter(kept), others = enough.filter { !kept($0) }, new = others.filter(\.isOfOwnPhotos)
        let places = max(0, Self.maximumThemes - own.count)
        more = (new.dropFirst(places) + others.filter { !$0.isOfOwnPhotos }).map(proposal)
        return (own + new.prefix(places)).map(proposal).sorted { $0.id.rawValue < $1.id.rawValue }
    }

    /// All in one folder "Themen": with a handful of themes, parent folders ("Natur", "Weitere Bereiche") only put each album one
    /// tap further away.
    private func proposal(of theme: Theme) -> AlbumProposal {
        let category = theme.category
        return AlbumProposal(
            id: theme.id, kind: .imageCategory(category.id), title: labels.name(category),
            folderPath: [labels.folder(for: .imageCategories)],
            assetIDs: theme.assets, reliability: settings.imageCategories.minimumReliability,
            reasons: [.recognizedContent(count: theme.assets.count, label: labels.name(category))],
            coverAssetID: AlbumProposal.cover(for: theme.id, from: theme.own)
        )
    }

    // MARK: Documents (4.8)

    func documentProposals(_ facts: [AssetFacts], profile: LibraryProfile = LibraryProfile()) -> [AlbumProposal] {
        var groups: [DocumentType: (assets: Set<AssetID>, sensitive: Bool)] = [:]
        for f in facts {
            guard let doc = f.document, doc.typeReliability >= .plausible else { continue }
            let sensitive = doc.sensitivity != .normal
            if sensitive && !settings.documents.includeSensitive { continue }
            groups[doc.type, default: ([], false)].assets.insert(f.id)
            if sensitive { groups[doc.type]?.sensitive = true }
        }
        // One receipt is not an album: four at least (a few warranty cards are worth keeping
        // together), more in big libraries. "Sonstige Dokumente" says nothing about its content.
        let minimum = LibraryProfile.scaled(max(settings.documents.minItems, 4), perMille: 0.5, of: profile.photoCount + profile.screenshotCount)
        return groups.compactMap { type, value in
            guard value.assets.count >= minimum, type != .other else { return nil }
            return AlbumProposal(
                id: .stable("document", type.rawValue), kind: .documentCategory(type.rawValue), title: labels.name(type),
                folderPath: [labels.folder(for: .documents)], assetIDs: value.assets, reliability: .plausible,
                reasons: [.recognizedText(count: value.assets.count, label: labels.name(type))],
                isSensitive: true
            )
        }
        .sorted { $0.id.rawValue < $1.id.rawValue }
    }

    // MARK: Messenger (4.5)

    func messengerProposals(_ facts: [AssetFacts]) -> [AlbumProposal] {
        var groups: [String: (app: MessengerApp, evidence: MessengerEvidence, assets: Set<AssetID>)] = [:]
        for f in facts {
            guard let m = f.messenger, m.evidence > .unknownOrigin else { continue }
            if m.evidence == .plausibleHint && !settings.messenger.includeHints { continue }
            let key = "\(m.app.rawValue).\(m.evidence.rawValue)"
            groups[key, default: (m.app, m.evidence, [])].assets.insert(f.id)
        }
        return groups.compactMap { key, value in
            guard value.assets.count >= settings.messenger.minItems else { return nil }
            let title = labels.name(value.app, evidence: value.evidence)
            return AlbumProposal(
                id: .stable("messenger", key), kind: .messenger(key), title: title,
                folderPath: [labels.folder(for: .messenger)], assetIDs: value.assets,
                reliability: value.evidence >= .existingAlbum ? .likely : .uncertain,
                reasons: [.recognizedContent(count: value.assets.count, label: title)],
                isSensitive: value.evidence < .existingAlbum
            )
        }
        .sorted { $0.id.rawValue < $1.id.rawValue }
    }

    // MARK: People and pets (4.4)

    func groupProposals(_ groups: [ObservationGroup]) -> [AlbumProposal] {
        var counters: [GroupKind: Int] = [:]
        return groups.compactMap { group in
            if group.kind == .person && !settings.people.faceGroupingEnabled { return nil }
            if group.kind != .person && !settings.people.petGroupingEnabled { return nil }
            counters[group.kind, default: 0] += 1
            let name = group.confirmedName ?? labels.groupPlaceholder(group.kind, number: counters[group.kind]!)
            return AlbumProposal(
                id: group.id, kind: .personOrPet, title: name, folderPath: [labels.folder(for: .peopleAndPets)],
                assetIDs: group.assetIDs, reliability: group.isConfirmed ? .certain : .uncertain,
                reasons: [.confirmedGroup(count: group.assetIDs.count, name: name)],
                isSensitive: true,
                requiresUserName: group.confirmedName == nil
            )
        }
    }
}
