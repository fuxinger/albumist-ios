import Foundation
import Testing
@testable import AlbumistCore
import AlbumistTestSupport

func germanEngine(_ configure: (inout OrganizationSettings) -> Void = { _ in }) -> ProposalEngine {
    var s = OrganizationSettings()
    s.titleLanguage = .german
    configure(&s)
    return ProposalEngine(settings: s, calendar: Fixture.calendar)
}

/// Two suggestions holding (nearly) the same photos: the duplicates curation removes.
func nearDuplicates(_ proposals: [AlbumProposal]) -> [(String, String)] {
    let compared = proposals.filter { p in
        switch p.kind {
        case .trip, .placeCollection, .frequentPlace, .documentCategory, .screenshotCategory, .imageCategory: true
        default: false
        }
    }
    var pairs: [(String, String)] = []
    for (i, a) in compared.enumerated() {
        for b in compared[(i + 1)...] {
            let shared = a.assetIDs.intersection(b.assetIDs).count
            if Double(shared) >= Double(max(a.assetIDs.count, b.assetIDs.count)) * ProposalEngine.sameAlbumShare {
                pairs.append((a.title, b.title))
            }
        }
    }
    return pairs
}

// MARK: - The realistic library (first iPhone test, 15.11.)

@Suite("Proposal curation on a realistic library")
struct SimulatedLibraryProposalTests {
    static let library = SimulatedLibrary.fuchs()
    static let analysis = library.analysis()
    /// The standard since E30-23: towns on, countries only on request.
    static let defaults = germanEngine().proposals(for: analysis)
    /// Both switches on.
    static let withCountries = germanEngine { $0.places.includesCountries = true }.proposals(for: analysis)
    /// The standard before E30-23: countries, no towns.
    static let before = germanEngine { $0.places.includesCountries = true; $0.places.includesCities = false }.proposals(for: analysis)

    /// `ALBUMIST_PROPOSAL_REPORT=/path/report.txt swift test --filter SimulatedLibraryProposalTests`
    /// writes every suggestion to that file, for comparing before and after a change.
    @Test func report() throws {
        guard let path = ProcessInfo.processInfo.environment["ALBUMIST_PROPOSAL_REPORT"] else { return }
        let a = Self.analysis
        var text = "library: \(a.facts.count) items, \(a.facts.filter { $0.asset.isScreenshotLike }.count) screenshots, "
            + "\(a.trips.count) trips, \(a.frequentPlaces.count) frequent places\n"
        text += "=== defaults ===\n" + ProposalReport.render(Self.defaults) + "\n"
        text += "=== with countries ===\n" + ProposalReport.render(Self.withCountries) + "\n"
        text += "=== before E30-23 ===\n" + ProposalReport.render(Self.before) + "\n"
        text += "=== english ===\n" + ProposalReport.render(germanEngine { $0.titleLanguage = .english }.proposals(for: a).filter { $0.kind == .trip }) + "\n"
        try text.write(toFile: path, atomically: true, encoding: .utf8)
    }

    @Test func aFewDozenSuggestionsInsteadOfOneHundred() {
        // Before curation: 113 suggestions (145 with towns) for these 5,875 photos and screenshots.
        // Towns by default (E30-23) keep it at a few dozen: a town of one trip is that trip's album.
        // A trip's own album from five shots (E30-58) adds four of nine photos: the first Sunday at
        // the lake a year before the habit, two day trips and the business trip (62, 64, 61).
        print("suggestions: \(Self.defaults.count) standard, \(Self.withCountries.count) with countries, \(Self.before.count) before E30-23")
        #expect((40...64).contains(Self.defaults.count))
        #expect((40...66).contains(Self.withCountries.count))
        #expect((40...64).contains(Self.before.count))
        for proposals in [Self.defaults, Self.withCountries, Self.before] {
            #expect(nearDuplicates(proposals).isEmpty, "\(nearDuplicates(proposals))")
        }
    }

    @Test func tripsAreNamedLikePeopleTalkAboutThem() {
        let titles = Set(Self.defaults.filter { $0.kind == .trip }.map(\.title))
        for expected in ["Marokko, Mai 2025", "Kroatien, August 2025", "Portugal & Spanien, September 2024",
                         "Wien, Dezember 2024 – Januar 2025", "Gardasee, Juni 2024", "Rom, April 2026", "Paris, Oktober 2023"] {
            #expect(titles.contains(expected), "\(expected) missing in \(titles.sorted())")
        }
        // Composite regions abroad read like a form; the country is what people say.
        #expect(!titles.contains { $0.hasPrefix("Split-Dalmatien") || $0.hasPrefix("Marrakesch-Safi") })
        // Never the home region: "Bayern" says nothing to someone living in Munich.
        #expect(!titles.contains { $0.hasPrefix("Bayern") })
        // Two trips with the same title in one folder would block the plan.
        let byFolder = Dictionary(grouping: Self.defaults) { $0.folderPath + [$0.title] }
        #expect(byFolder.values.allSatisfy { $0.count == 1 })
        // The trip's reason names the towns it went to.
        let croatia = Self.defaults.first { $0.title == "Kroatien, August 2025" }
        if case .photosInPlaceDuringPeriod(_, let place, _, _)? = croatia?.reasons.first {
            #expect(place == "Split, Hvar und Dubrovnik")
        } else {
            Issue.record("Croatia trip without its towns")
        }
    }

    @Test func routineVisitsBecomeOneAlbumPerPlace() {
        let trips = Self.defaults.filter { $0.kind == .trip }
        // Summer Sundays at the lake and the parents in Augsburg are no trips of their own, but for the
        // first Sunday at the lake, a year before the habit: a rare short trip stays a trip (E30-50), its
        // nine photos an album of its own (from five shots, E30-58) …
        #expect(trips.filter { $0.title.hasPrefix("Mustersee") || $0.title.hasPrefix("Augsburg") }.map(\.title)
                == ["Mustersee, 4. September 2022"])
        // … but one album each, with every visit, in Germany's folder: with towns on (E30-23) the
        // town's own album (I-11), without towns the album of the visits.
        for proposals in [Self.defaults, Self.before] {
            let lakeVillage = proposals.filter { $0.title == "Mustersee" }
            #expect(lakeVillage.count == 1)
            #expect((lakeVillage.first?.assetIDs.count ?? 0) > 100)
            #expect(lakeVillage.first?.folderPath == ["Reisen", "Deutschland"])
            #expect(proposals.contains { $0.title == "Augsburg" && $0.folderPath == ["Reisen", "Deutschland"] })
        }
        #expect(Self.defaults.first { $0.title == "Mustersee" }?.kind == .placeCollection(.locality))
        let visits = Self.before.first { $0.title == "Mustersee" }
        #expect(visits?.reasons.contains { if case .recurringPlace = $0 { true } else { false } } == true)
        // The unnamed frequent place at the parents' house is the same photos: it gives way.
        #expect(!Self.defaults.contains { $0.title == "Häufiger Ort in Augsburg" })
    }

    /// Towns by default (E30-23): only those visited more than once (Fuchs 2.12.2026) with photos of no
    /// trip (Augsburg's routine visits; Sölden's are all in its two trips, E30-116), never the home town,
    /// each in its country's folder under "Reisen". Countries only with their switch: then those visited
    /// more than once.
    @Test func placesAreTheTownsAndCountriesVisitedMoreThanOnce() {
        let towns = Self.defaults.filter { $0.kind == .placeCollection(.locality) }
        let names = towns.map(\.title)
        #expect(!names.contains("München"))
        #expect(!names.contains("Rom") && !names.contains("Marrakesch") && !names.contains("Lissabon"))
        #expect(names.contains("Augsburg") && !names.contains("Sölden"), "\(names)")
        #expect(Self.defaults.filter { $0.kind == .trip && $0.title.hasPrefix("Sölden") }.count == 2)
        #expect(towns.allSatisfy { $0.folderPath.count == 2 && $0.folderPath.first == "Reisen" }, "\(towns.map(\.folderPath))")
        #expect(!Self.defaults.contains { $0.kind == .placeCollection(.country) })
        let countries = Set(Self.before.filter { $0.kind == .placeCollection(.country) }.map(\.title))
        #expect(countries == ["Italien", "Österreich"])
    }

    @Test func themesScreenshotsAndDocumentsAreTheUsefulOnes() {
        let themes = Self.defaults.filter { if case .imageCategory = $0.kind { true } else { false } }
        #expect(themes.count <= ProposalEngine.maximumThemes)
        #expect(themes.allSatisfy { $0.folderPath == ["Themen"] })
        #expect(!themes.contains { ["Kleidung", "Möbel", "Immobilien", "Einrichtung", "Technik", "Getränke"].contains($0.title) })
        #expect(themes.contains { $0.title == "Gerichte" } && themes.contains { $0.title == "Meer" })

        let screenshots = Set(Self.defaults.filter { if case .screenshotCategory = $0.kind { true } else { false } }.map(\.title))
        #expect(screenshots.contains("Chats") && screenshots.contains("Rezepte"))
        #expect(screenshots.isDisjoint(with: ["Technische Informationen", "Nachrichtenartikel", "Angebote", "Notizen", "Anleitungen", "Karten und Navigation"]))
        // Orders and tickets are with the documents, once.
        #expect(Self.defaults.filter { $0.title == "Bestellungen" }.count == 1)
        #expect(Self.defaults.filter { $0.title == "Tickets" }.count == 1)

        let documents = Self.defaults.filter { if case .documentCategory = $0.kind { true } else { false } }
        #expect(documents.allSatisfy { $0.assetIDs.count >= 4 })
    }

    @Test func noAlbumForWhereTheUserLives() {
        // Towns are on by default (E30-23), countries on request: neither ever for the home.
        #expect(!Self.defaults.contains { $0.title == "Deutschland" || $0.title == "München" })
        #expect(!Self.withCountries.contains { $0.title == "Deutschland" || $0.title == "München" })
    }

    @Test func englishTitles() {
        let titles = Set(germanEngine { $0.titleLanguage = .english }.proposals(for: Self.analysis).map(\.title))
        #expect(titles.contains("Wien, December 2024 – January 2025"))
        #expect(titles.contains("Marokko, May 2025"))
    }
}

// MARK: - Rules one by one

@Suite("Proposal curation rules")
struct ProposalCurationRuleTests {
    static let munich = PlaceComponents(isoCountryCode: "DE", country: "Deutschland", administrativeArea: "Bayern", locality: "München")
    static let home = LibraryProfile(everydayPlaces: [
        PlaceKey(level: .country, path: "de"), PlaceKey(level: .administrativeArea, path: "de/bayern"), PlaceKey(level: .locality, path: "de/bayern/munchen"),
    ])
    let labels = Labels(.german)

    func place(_ code: String, _ country: String, _ region: String?, _ town: String?, water: String? = nil) -> PlaceComponents {
        PlaceComponents(isoCountryCode: code, country: country, administrativeArea: region, locality: town, inlandWater: water)
    }

    func name(_ places: [PlaceComponents], kind: TripKind = .vacation) -> String? {
        ProposalEngine.primaryPlaceName(places, kind: kind, labels: labels, profile: Self.home).0
    }

    @Test func tripNames() {
        let split = place("HR", "Kroatien", "Split-Dalmatien", "Split")
        let hvar = place("HR", "Kroatien", "Split-Dalmatien", "Hvar")
        let dubrovnik = place("HR", "Kroatien", "Dubrovnik-Neretva", "Dubrovnik")
        #expect(name(Array(repeating: split, count: 4) + Array(repeating: hvar, count: 3) + Array(repeating: dubrovnik, count: 3)) == "Kroatien")
        let cagliari = place("IT", "Italien", "Sardinien", "Cagliari")
        let alghero = place("IT", "Italien", "Sardinien", "Alghero")
        #expect(name([cagliari, cagliari, alghero, alghero]) == "Sardinien")
        // A region at home is fine (Germans know "Schleswig-Holstein"), the home region is not.
        let kiel = place("DE", "Deutschland", "Schleswig-Holstein", "Kiel")
        let luebeck = place("DE", "Deutschland", "Schleswig-Holstein", "Lübeck")
        #expect(name([kiel, kiel, luebeck, luebeck]) == "Schleswig-Holstein")
        let augsburg = place("DE", "Deutschland", "Bayern", "Augsburg")
        let lakeVillage = place("DE", "Deutschland", "Bayern", "Mustersee")
        #expect(name([augsburg, augsburg, lakeVillage, lakeVillage], kind: .weekendTrip) == "Augsburg & Mustersee")
        // Across a border: the towns; across countries far apart: the countries, the one with the
        // most photos first, which is also the trip's folder (E30-23; before, in visiting order).
        let salzburg = place("AT", "Österreich", "Salzburg", "Salzburg")
        let berchtesgaden = place("DE", "Deutschland", "Bayern", "Berchtesgaden")
        #expect(name([salzburg, salzburg, berchtesgaden, berchtesgaden], kind: .weekendTrip) == "Salzburg & Berchtesgaden")
        let towns = ["Lissabon", "Porto", "Sevilla", "Granada", "Córdoba"]
        let roadTrip = towns.enumerated().flatMap { i, town in
            Array(repeating: place(i < 2 ? "PT" : "ES", i < 2 ? "Portugal" : "Spanien", i < 2 ? "Lissabon" : "Andalusien", town), count: 2)
        }
        #expect(name(roadTrip, kind: .roadTrip) == "Spanien & Portugal")
        #expect(ProposalEngine.folderCountry(roadTrip) == "Spanien")
        let longerInPortugal = roadTrip.prefix(4) + roadTrip.prefix(4) + roadTrip.suffix(6)
        #expect(name(Array(longerInPortugal), kind: .roadTrip) == "Portugal & Spanien")
        #expect(ProposalEngine.folderCountry(Array(longerInPortugal)) == "Portugal")
        // As many in both: the one visited first.
        let even = roadTrip.prefix(4) + roadTrip.suffix(4)
        #expect(name(Array(even), kind: .roadTrip) == "Portugal & Spanien")
        #expect(ProposalEngine.folderCountry(Array(even)) == "Portugal")
        // On the lake itself: the lake.
        let garda = place("IT", "Italien", "Venetien", "Malcesine", water: "Gardasee")
        #expect(name([garda, garda, garda]) == "Gardasee")
    }

    /// Two towns of one name are said once, in the trip's name and in its reason (campaign seeds 5894 and 5464: „Victoria, Victoria & …“, Z535).
    /// Which towns name the trip stays as it was: a third one of another name keeps its place.
    @Test func townsOfOneNameAreSaidOnce() {
        let canada = place("CA", "Kanada", "British Columbia", "Victoria"), hongKong = place("HK", "Hongkong", nil, "Victoria")
        let seattle = place("US", "USA", "Washington", "Seattle"), small = place("US", "USA", "Washington", "Tacoma")
        func times(_ town: PlaceComponents, _ count: Int) -> [PlaceComponents] { Array(repeating: town, count: count) }
        let three = times(canada, 4) + times(hongKong, 3) + times(seattle, 2) + times(small, 1)
        #expect(name(three) == "Victoria & Seattle")
        #expect(name(times(seattle, 4) + times(canada, 3) + times(hongKong, 3)) == "Seattle & Victoria")
        let two = times(canada, 3) + times(hongKong, 3)
        #expect(name(two) == "Victoria")
        // It is neither town's own name: no place stands for the whole trip.
        #expect(ProposalEngine.primaryPlaceName(two, kind: .vacation, labels: labels, profile: Self.home).1 == nil)
        #expect(ProposalEngine.visitedTowns(three, labels: labels) == "Victoria, Seattle und Tacoma")
        #expect(ProposalEngine.visitedTowns(two, labels: labels) == "Victoria")
    }

    /// Builds facts for a trip at one place, `perDay` photos on each day.
    func trip(_ lib: inout LibraryBuilder, _ coordinate: GeoCoordinate, from: String, to: String, perDay: Int) -> [AssetID] {
        lib.daily(from: from, to: to, at: coordinate, perDay: perDay, hour: 10)
    }

    /// Three photos on one day: too few for a trip, so a town seen on trips too has a photo of no trip and its own album (E30-116).
    func passingBy(_ lib: inout LibraryBuilder, _ coordinate: GeoCoordinate, on day: String) -> [AssetID] {
        trip(&lib, coordinate, from: day, to: day, perDay: 3)
    }

    func analysis(_ lib: LibraryBuilder, places: [(GeoCoordinate, PlaceComponents)]) -> AnalysisSnapshot {
        let trips = TripDetector(calendar: Fixture.calendar).detect(in: lib.assets)
        let facts = lib.assets.map { a -> AssetFacts in
            guard let c = a.usableLocation else { return AssetFacts(asset: a) }
            let nearest = places.min { GeoMath.distance(c, $0.0) < GeoMath.distance(c, $1.0) }!
            return AssetFacts(asset: a, place: nearest.1, placeSource: .gpsReverseGeocoded)
        }
        return AnalysisSnapshot(facts: facts, trips: trips)
    }

    static let lakeVillageSpot = GeoCoordinate(latitude: 48.2835, longitude: 12.1992)
    static let innsbruckSpot = GeoCoordinate(latitude: 47.2692, longitude: 11.4041)
    static let marrakeshSpot = GeoCoordinate(latitude: 31.6295, longitude: -7.9811)
    static let lisbonSpot = GeoCoordinate(latitude: 38.7223, longitude: -9.1393)
    static let sevilleSpot = GeoCoordinate(latitude: 37.3891, longitude: -5.9845)
    var places: [(GeoCoordinate, PlaceComponents)] {
        [(Fixture.Places.munichHome, Self.munich),
         (Self.lakeVillageSpot, place("DE", "Deutschland", "Bayern", "Mustersee")),
         (Self.innsbruckSpot, place("AT", "Österreich", "Tirol", "Innsbruck")),
         (Self.marrakeshSpot, place("MA", "Marokko", "Marrakesch-Safi", "Marrakesch")),
         (Self.lisbonSpot, place("PT", "Portugal", "Lissabon", "Lissabon")),
         (Self.sevilleSpot, place("ES", "Spanien", "Andalusien", "Sevilla")),
         (Fixture.Places.rome, place("IT", "Italien", "Latium", "Rom"))]
    }

    /// Two photos a day at home, except on the days of the trips (`away`): day trips come home
    /// in the evening, longer trips do not.
    func everydayLibrary(away: [(String, String)] = []) -> LibraryBuilder {
        var lib = LibraryBuilder()
        lib.daily(from: "2025-01-01", to: "2026-10-31", at: Fixture.Places.munichHome, perDay: 2, hour: 18, skipping: away)
        return lib
    }

    @Test func countriesSeenOnOneTripAreThatTripsAlbum() {
        var lib = everydayLibrary(away: [("2025-05-03", "2025-05-12"), ("2025-09-06", "2025-09-15"), ("2026-03-01", "2026-03-05")])
        _ = trip(&lib, Self.marrakeshSpot, from: "2025-05-03", to: "2025-05-12", perDay: 8)
        _ = trip(&lib, Self.lisbonSpot, from: "2025-09-06", to: "2025-09-10", perDay: 8)
        _ = trip(&lib, Self.sevilleSpot, from: "2025-09-11", to: "2025-09-15", perDay: 8)
        let proposals = germanEngine().proposals(for: analysis(lib, places: places))
        let titles = Set(proposals.map(\.title))
        // Ten days in one town are named after the town, five and five days in two towns after both.
        #expect(titles == ["Marrakesch, Mai 2025", "Lissabon & Sevilla, September 2025"], "\(titles)")
        // No country or town album beside them (not even with countries switched on), nothing for home.
        let withCountries = germanEngine { $0.places.includesCountries = true }.proposals(for: analysis(lib, places: places))
        #expect(Set(withCountries.map(\.title)) == titles)
        // A second trip to Marrakesh: the town is its two trips, no album beside them (E30-116); with countries
        // switched on and towns off, the country.
        _ = trip(&lib, Self.marrakeshSpot, from: "2026-03-01", to: "2026-03-05", perDay: 8)
        let later = germanEngine().proposals(for: analysis(lib, places: places))
        #expect(later.filter { $0.kind == .trip && $0.title.hasPrefix("Marrakesch") }.count == 2)
        #expect(!later.contains { $0.kind == .placeCollection(.locality) }, "\(later.map(\.title))")
        #expect(!later.contains { $0.title == "Marokko" })
        let countries = germanEngine { $0.places.includesCountries = true; $0.places.includesCities = false }
            .proposals(for: analysis(lib, places: places))
        #expect(countries.contains { $0.title == "Marokko" && $0.folderPath == ["Reisen", "Marokko"] })
        // Three photos of no trip there: now the town's album holds more than its trips.
        let more = passingBy(&lib, Self.marrakeshSpot, on: "2026-06-10")
        let town = germanEngine().proposals(for: analysis(lib, places: places)).first { $0.kind == .placeCollection(.locality) }
        #expect(town?.title == "Marrakesch" && town?.folderPath == ["Reisen", "Marokko"] && town?.assetIDs.isSuperset(of: more) == true)
    }

    @Test func aRejectedTripStillStandsForItsCountry() throws {
        var lib = everydayLibrary(away: [("2025-05-03", "2025-05-12")])
        _ = trip(&lib, Self.marrakeshSpot, from: "2025-05-03", to: "2025-05-12", perDay: 8)
        let a = analysis(lib, places: places)
        let trip = try #require(germanEngine().proposals(for: a).first { $0.kind == .trip })
        let rejected = germanEngine().proposals(for: a, overrides: OverrideSet([UserOverride(scope: .source(trip.id), decision: .rejectProposal)]))
        #expect(!rejected.contains { $0.title.hasPrefix("Marokko") })
    }

    @Test func routineDayTripsBecomeOneAlbum() throws {
        var lib = everydayLibrary()
        for day in ["2025-05-04", "2025-06-08", "2025-07-13", "2025-08-17"] {
            _ = trip(&lib, Self.lakeVillageSpot, from: day, to: day, perDay: 12)
        }
        let a = analysis(lib, places: places)
        let proposals = germanEngine().proposals(for: a)
        #expect(!proposals.contains { $0.kind == .trip })
        let album = try #require(proposals.first { $0.title == "Mustersee" })
        #expect(album.assetIDs.count == 48)
        #expect(album.folderPath == ["Reisen", "Deutschland"])
        // With towns on (E30-23) the town's album is the album of the visits (I-11); without, the
        // album of the visits says so.
        #expect(album.kind == .placeCollection(.locality))
        let visits = try #require(germanEngine { $0.places.includesCities = false }.proposals(for: a).first { $0.title == "Mustersee" })
        #expect(visits.folderPath == ["Reisen", "Deutschland"])
        #expect(visits.reasons.contains(.recurringPlace(count: 48, days: 4)))
        // Without place albums for repeated trips, they stay trips.
        let plain = germanEngine { $0.trips.placeCollectionForRepeatedTrips = false }.proposals(for: a)
        #expect(plain.filter { $0.kind == .trip }.count == 4)
    }

    /// Lived in Hamburg until June 2024, in Munich since, back in Hamburg every two months: the
    /// Hamburg album holds the visits, not a year and a half of everyday life there.
    @Test func aFormerHomeTownHoldsTheVisitsNotTheYearsThere() throws {
        let hamburgSpot = GeoCoordinate(latitude: 53.5511, longitude: 9.9937)
        let weekends = [("2024-11-09", "2024-11-10"), ("2025-01-11", "2025-01-12"), ("2025-03-08", "2025-03-09"),
                        ("2025-05-10", "2025-05-11"), ("2025-07-12", "2025-07-13"), ("2025-09-13", "2025-09-14")]
        var lib = LibraryBuilder()
        lib.daily(from: "2023-01-01", to: "2024-06-30", at: hamburgSpot, perDay: 2, hour: 18)
        lib.daily(from: "2024-07-01", to: "2025-10-31", at: Fixture.Places.munichHome, perDay: 2, hour: 18, skipping: weekends)
        var visits: [AssetID] = []
        for (from, to) in weekends { visits += lib.daily(from: from, to: to, at: hamburgSpot, perDay: 6, hour: 10) }
        let a = analysis(lib, places: places + [(hamburgSpot, place("DE", "Deutschland", "Hamburg", "Hamburg"))])
        let proposals = germanEngine().proposals(for: a)
        let album = try #require(proposals.first { $0.title == "Hamburg" && $0.folderPath == ["Reisen", "Deutschland"] },
                                 "\(proposals.map { "\($0.title) \($0.folderPath)" })")
        // A former home is home too: no town album "Hamburg" beside the visits (rule 1).
        #expect(proposals.filter { $0.title == "Hamburg" }.count == 1)
        // Before 15.11.: 1,166 photos, the visits and every photo from the years in Hamburg.
        #expect(album.assetIDs.subtracting(visits).isEmpty, "\(album.assetIDs.subtracting(visits).count) photos from the years there")
        #expect(album.assetIDs.count == visits.count)
    }

    /// New York, then Tokyo: the last photo, at 8 in the morning in Tokyo on 1 June, was still
    /// 31 May in New York. The trip ended in June.
    @Test func aTripEndsOnTheDateWhereItEnded() throws {
        let newYork = GeoCoordinate(latitude: 40.7128, longitude: -74.0060)
        let tokyo = GeoCoordinate(latitude: 35.6762, longitude: 139.6503)
        let stops: [(GeoCoordinate, PlaceComponents, [String])] = [
            (newYork, PlaceComponents(isoCountryCode: "US", country: "Vereinigte Staaten", administrativeArea: "New York", locality: "New York",
                                      timeZoneIdentifier: "America/New_York"),
             ["2025-05-26 14:00", "2025-05-27 14:00", "2025-05-28 14:00"]),
            (tokyo, PlaceComponents(isoCountryCode: "JP", country: "Japan", administrativeArea: "Tokio", locality: "Tokio",
                                    timeZoneIdentifier: "Asia/Tokyo"),
             ["2025-05-30 01:00", "2025-05-31 01:00", "2025-05-31 21:40"]), // the last at 8:00 on 1 June in Tokyo
        ]
        var facts: [AssetFacts] = []
        for (coordinate, place, mornings) in stops {
            for morning in mornings {
                for i in 0..<5 {
                    let asset = AssetSnapshot(id: AssetID(String(format: "t-%03d", facts.count)),
                                              creationDate: Fixture.date(morning).addingTimeInterval(Double(i) * 1_200), location: coordinate)
                    facts.append(AssetFacts(asset: asset, place: place, placeSource: .gpsReverseGeocoded))
                }
            }
        }
        let start = try #require(facts.first?.asset.creationDate)
        let end = try #require(facts.last?.asset.creationDate)
        let trip = Trip(id: AlbumistID("ny-tokyo"), start: start, end: end, geotaggedAssetIDs: facts.map(\.id), inferredAssetIDs: [],
                        centroid: tokyo, maxDistanceFromHomeMeters: 9_000_000, distinctStops: 2, kind: .vacation)
        let proposals = germanEngine { $0.enabledAreas = [.trips] }.proposals(for: AnalysisSnapshot(facts: facts, trips: [trip]))
        #expect(proposals.map(\.title) == ["New York & Tokio, Mai–Juni 2025"])
    }

    /// Two visits are no routine yet: no album of the visits beside the trips. The town, seen on
    /// both, has none either: the trips hold all its photos (E30-116, Fuchs 22.12.2026; until then
    /// an album "Innsbruck", E30-23). With countries instead of towns, Austria holds both.
    @Test func twoDayTripsAreTwoTripsWithoutTheirTown() {
        var lib = everydayLibrary()
        _ = trip(&lib, Self.innsbruckSpot, from: "2025-05-04", to: "2025-05-04", perDay: 15)
        _ = trip(&lib, Self.innsbruckSpot, from: "2026-08-02", to: "2026-08-02", perDay: 15)
        let proposals = germanEngine().proposals(for: analysis(lib, places: places))
        #expect(Set(proposals.map(\.title)) == ["Innsbruck, 4. Mai 2025", "Innsbruck, 2. August 2026"])
        let countries = germanEngine { $0.places.includesCountries = true; $0.places.includesCities = false }
            .proposals(for: analysis(lib, places: places))
        #expect(Set(countries.map(\.title)) == ["Innsbruck, 4. Mai 2025", "Innsbruck, 2. August 2026", "Österreich"])
    }

    @Test func tripsWithTheSameTitleNameTheirDays() {
        var lib = everydayLibrary(away: [("2025-05-02", "2025-05-05"), ("2025-05-20", "2025-05-24")])
        _ = trip(&lib, Fixture.Places.rome, from: "2025-05-02", to: "2025-05-05", perDay: 8)
        _ = trip(&lib, Fixture.Places.rome, from: "2025-05-20", to: "2025-05-24", perDay: 8)
        let titles = Set(germanEngine().proposals(for: analysis(lib, places: places)).filter { $0.kind == .trip }.map(\.title))
        #expect(titles == ["Rom, 2.–5. Mai 2025", "Rom, 20.–24. Mai 2025"])
    }

    @Test func theOldDefaultTemplateFollowsTheNewOne() {
        var lib = everydayLibrary(away: [("2025-05-02", "2025-05-05")])
        _ = trip(&lib, Fixture.Places.rome, from: "2025-05-02", to: "2025-05-05", perDay: 8)
        let a = analysis(lib, places: places)
        let stored = germanEngine { $0.trips.template = .tripDateRange }.proposals(for: a)
        #expect(stored.contains { $0.title == "Rom, Mai 2025" })
        let chosen = germanEngine { $0.trips.template = .tripYearFirst }.proposals(for: a)
        #expect(chosen.contains { $0.title == "2025 – Rom" })
    }

    @Test func aNamedPlaceWinsOverTheSameTownAlbum() {
        var lib = everydayLibrary()
        for day in ["2025-05-04", "2025-06-08", "2025-07-13", "2025-08-17"] {
            _ = trip(&lib, Self.lakeVillageSpot, from: day, to: day, perDay: 12)
        }
        let a = analysis(lib, places: places)
        let atLake = a.facts.filter { $0.place?.locality == "Mustersee" }.map(\.id)
        let named = FrequentPlace(id: .stable("fp", "lake"), centroid: Self.lakeVillageSpot, radiusMeters: 100, assetIDs: atLake.sorted(),
                                  distinctDays: 4, firstDate: Fixture.date("2025-05-04"), lastDate: Fixture.date("2025-08-17"), userName: "Unser See")
        let proposals = germanEngine().proposals(for: AnalysisSnapshot(facts: a.facts, trips: a.trips, frequentPlaces: [named]))
        #expect(proposals.map(\.title) == ["Unser See"])
        var unnamed = named
        unnamed.userName = nil
        let other = germanEngine().proposals(for: AnalysisSnapshot(facts: a.facts, trips: a.trips, frequentPlaces: [unnamed]))
        #expect(other.map(\.title) == ["Mustersee"])
    }
}

// MARK: - Routine visits only within a year (E30-50)

extension ProposalCurationRuleTests {
    /// Three day trips to one place are routine visits only when they begin within 365 days
    /// (E30-50, Fuchs 14.12.2026: like the question „Bist du hier öfter?“, the first days count);
    /// further apart they stay three trips. The town has its album for the routine visits; three trips
    /// hold all its photos themselves (E30-116).
    @Test(arguments: [("2026-01-04", true), ("2026-01-05", false)])
    func threeDayTripsAreRoutineOnlyWithinAYear(last: String, routine: Bool) {
        var lib = everydayLibrary()
        for day in ["2025-01-04", "2025-07-06", last] {
            _ = trip(&lib, Self.innsbruckSpot, from: day, to: day, perDay: 15)
        }
        let a = analysis(lib, places: places)
        let proposals = germanEngine().proposals(for: a)
        #expect(proposals.filter { $0.kind == .trip }.count == (routine ? 0 : 3), "\(proposals.map(\.title))")
        #expect(proposals.contains { $0.title == "Innsbruck" && $0.kind == .placeCollection(.locality) } == routine)
        let regular = germanEngine().regularDestinations(a.trips, facts: Dictionary(a.facts.map { ($0.id, $0) }, uniquingKeysWith: { f, _ in f }))
        #expect(regular.outings.count == (routine ? 3 : 0))
    }

    /// A rare day trip beside three within a year stays a trip of its own; the three are routine
    /// visits in the town's album, which holds every visit there (E30-50).
    @Test func aRareDayTripBesideAHabitStaysATrip() throws {
        var lib = everydayLibrary()
        for day in ["2025-01-04", "2025-03-08", "2025-05-10", "2026-08-02"] {
            _ = trip(&lib, Self.innsbruckSpot, from: day, to: day, perDay: 15)
        }
        let a = analysis(lib, places: places)
        let proposals = germanEngine().proposals(for: a)
        #expect(proposals.filter { $0.kind == .trip }.map(\.title) == ["Innsbruck, 2. August 2026"])
        let album = try #require(proposals.first { $0.title == "Innsbruck" })
        #expect(album.assetIDs.count == 60)
        let regular = germanEngine().regularDestinations(a.trips, facts: Dictionary(a.facts.map { ($0.id, $0) }, uniquingKeysWith: { f, _ in f }))
        #expect(regular.outings.count == 3)
    }

    /// Day trips every half year stay a habit however long they go on: each three of them begin
    /// within 365 days, though the first and the last are 540 days apart. Every 200 days no
    /// three do, and each is a trip (E30-50).
    @Test(arguments: [(["2025-01-04", "2025-07-03", "2025-12-30", "2026-06-28"], true),
                      (["2025-01-04", "2025-07-23", "2026-02-08", "2026-08-27"], false)])
    func dayTripsEveryHalfYearAreAHabit(days: [String], routine: Bool) {
        var lib = everydayLibrary()
        for day in days { _ = trip(&lib, Self.innsbruckSpot, from: day, to: day, perDay: 15) }
        let a = analysis(lib, places: places)
        let proposals = germanEngine().proposals(for: a)
        #expect(proposals.filter { $0.kind == .trip }.count == (routine ? 0 : 4), "\(proposals.map(\.title))")
        let regular = germanEngine().regularDestinations(a.trips, facts: Dictionary(a.facts.map { ($0.id, $0) }, uniquingKeysWith: { f, _ in f }))
        #expect(regular.outings.count == (routine ? 4 : 0))
    }

    /// Three weekends in one town years apart are three trips, not a habit (E30-50).
    @Test func threeWeekendsYearsApartAreThreeTrips() {
        var lib = LibraryBuilder()
        let weekends = [("2016-05-07", "2016-05-08"), ("2020-05-09", "2020-05-10"), ("2024-05-11", "2024-05-12")]
        lib.daily(from: "2016-01-01", to: "2024-12-31", at: Fixture.Places.munichHome, perDay: 1, everyNthDay: 2, hour: 18, skipping: weekends)
        for weekend in weekends { _ = trip(&lib, Self.innsbruckSpot, from: weekend.0, to: weekend.1, perDay: 12) }
        let trips = germanEngine().proposals(for: analysis(lib, places: places)).filter { $0.kind == .trip }
        #expect(trips.count == 3, "\(trips.map(\.title))")
        #expect(trips.allSatisfy { $0.title.hasPrefix("Innsbruck") })
    }

    /// Two habits years apart, three day trips in 2019 and three in 2025, are both routine: each three
    /// begin within 365 days. No trip of their own; the town's album holds all six visits
    /// (E30-50; Fable, Z193 round 3, case A2; BEFUNDE Z194).
    @Test func twoHabitsYearsApartAreBothRoutine() throws {
        var lib = LibraryBuilder()
        lib.daily(from: "2019-01-01", to: "2025-12-31", at: Fixture.Places.munichHome, perDay: 1, everyNthDay: 2, hour: 18)
        for day in ["2019-03-09", "2019-06-08", "2019-09-07", "2025-03-08", "2025-06-07", "2025-09-06"] {
            _ = trip(&lib, Self.innsbruckSpot, from: day, to: day, perDay: 15)
        }
        let a = analysis(lib, places: places)
        let proposals = germanEngine().proposals(for: a)
        #expect(!proposals.contains { $0.kind == .trip }, "\(proposals.map(\.title))")
        let album = try #require(proposals.first { $0.title == "Innsbruck" })
        #expect(album.assetIDs.count == 90)
        let regular = germanEngine().regularDestinations(a.trips, facts: Dictionary(a.facts.map { ($0.id, $0) }, uniquingKeysWith: { f, _ in f }))
        #expect(regular.outings.count == 6)
    }

    /// The year of E30-50 counts days on the photos' own clock, like every day of a trip (P1-15), not
    /// the hours between the visits: the third visit below begins 365 days after the first on the
    /// iPhone's clock (UTC here), but at 0:30 on 5 January on Innsbruck's clock, 366 days after.
    /// The question „Bist du hier öfter?“ counts seconds between the first days instead, up to 23
    /// hours apart (Fable, Z193 round 3; BEFUNDE Z194).
    @Test func theYearCountsDaysOnThePhotosOwnClock() throws {
        let vienna = try #require(TimeZone(identifier: "Europe/Vienna"))
        func visits(clock: TimeZone?) -> (trips: [Trip], facts: [AssetID: AssetFacts]) {
            var trips: [Trip] = []
            var facts: [AssetID: AssetFacts] = [:]
            for (index, start) in ["2025-01-04 10:00", "2025-07-06 10:00", "2026-01-04 23:30"].enumerated() {
                let ids = (0..<6).map { i in AssetID("visit-\(index)-\(i)") }
                for (i, id) in ids.enumerated() {
                    let photo = AssetSnapshot(id: id, creationDate: Fixture.date(start).addingTimeInterval(Double(i) * 1_200), location: Self.innsbruckSpot)
                    var fact = AssetFacts(asset: photo)
                    fact.timeZone = clock
                    facts[id] = fact
                }
                let first = Fixture.date(start)
                trips.append(Trip(id: AlbumistID("visit-\(index)"), start: first, end: first.addingTimeInterval(5 * 1_200), geotaggedAssetIDs: ids,
                                  inferredAssetIDs: [], centroid: Self.innsbruckSpot, maxDistanceFromHomeMeters: 120_000, distinctStops: 1,
                                  kind: .dayTrip))
            }
            return (trips, facts)
        }
        let iPhone = visits(clock: nil)
        #expect(germanEngine().regularDestinations(iPhone.trips, facts: iPhone.facts).outings.count == 3)
        let innsbruck = visits(clock: vienna)
        #expect(germanEngine().regularDestinations(innsbruck.trips, facts: innsbruck.facts).outings.isEmpty)
    }
}

// MARK: - Moments, screenshots and themes

extension ProposalCurationRuleTests {
    @Test func aBurstIsOneMoment() {
        var lib = everydayLibrary()
        let burst = (0..<25).map { i in
            lib.photo(at: Fixture.date("2025-05-04 12:00").addingTimeInterval(Double(i) * 0.3), Self.innsbruckSpot)
        }
        _ = trip(&lib, Self.innsbruckSpot, from: "2025-05-04", to: "2025-05-04", perDay: 3)
        let assets = lib.assets.map { a -> AssetSnapshot in
            var a = a
            if burst.contains(a.id) { a.burstIdentifier = "jump"; a.subtypes.insert(.burst) }
            return a
        }
        let a = analysis(lib, places: places)
        let facts = a.facts.map { f -> AssetFacts in
            var f = f
            f.asset = assets.first { $0.id == f.id } ?? f.asset
            return f
        }
        let proposals = germanEngine().proposals(for: AnalysisSnapshot(facts: facts, trips: a.trips))
        // 28 photos, but 4 moments: no trip of its own (a trip needs five, E30-58, R2;
        // `aBurstCountsOnce` has the fifth).
        #expect(!proposals.contains { $0.kind == .trip })
    }

    @Test func screenshotsAndDocumentsAreNotTwoAlbumsOfTheSameThing() {
        let texts = (0..<12).map { _ in "Amazon\nBestellung aufgegeben\nBestellnummer 302-1234567\nLieferung Donnerstag\nSendungsverfolgung" }
            + (0..<3).map { _ in "Einstellungen\nWLAN\nBluetooth\nFehler\nError 503" }
        let facts = texts.enumerated().map { i, text -> AssetFacts in
            let asset = AssetSnapshot(id: AssetID(String(format: "s-%03d", i)), kind: .image, subtypes: .screenshot,
                                      creationDate: Fixture.date("2026-01-01").addingTimeInterval(Double(i) * 86_400))
            var f = AssetFacts(asset: asset)
            f.textCategories = Set(ScreenshotClassifier().classify(text: text).categories.filter { $0.value >= .plausible }.map(\.key.rawValue))
            f.document = DocumentAnalyzer().analyze(text: text)
            return f
        }
        let proposals = germanEngine().proposals(for: AnalysisSnapshot(facts: facts))
        #expect(proposals.map(\.title) == ["Bestellungen"])
        #expect(proposals.first?.kind == .documentCategory("order"))
        // Without the documents area, the screenshots keep them.
        let screenshotsOnly = germanEngine { $0.enabledAreas = [.screenshots] }.proposals(for: AnalysisSnapshot(facts: facts))
        #expect(screenshotsOnly.map(\.kind) == [.screenshotCategory("order")])
    }

    @Test func shortKeywordsCountAsWholeWords() {
        let classifier = ScreenshotClassifier()
        // "ust" in "Zustellung" and "August" made this an invoice.
        let order = classifier.classify(text: "Deine Bestellung\nZustellung am 3. August\nSendungsverfolgung")
        #expect(order.categories[.invoice] == nil)
        #expect(order.categories[.order] != nil)
        #expect(classifier.classify(text: "Rechnung Nr. 17\nUSt-ID DE123\nzahlbar bis 1.3.").categories[.invoice] != nil)
        // "eta" in "Details", "min" in "Admin", "km" in nothing.
        #expect(classifier.classify(text: "Produktdetails\nAdmin\nDetails ansehen").categories[.mapNavigation] == nil)
    }

    @Test func themesMustComeBack() {
        // 30 horse photos on one afternoon: an event, not a theme.
        var facts = (0..<30).map { i -> AssetFacts in
            var f = AssetFacts(asset: AssetSnapshot(id: AssetID(String(format: "h-%03d", i)), kind: .image,
                                                    creationDate: Fixture.date("2026-05-01 14:00").addingTimeInterval(Double(i) * 60)))
            f.categories = ["animal.horse": .likely]
            return f
        }
        #expect(germanEngine { $0.enabledAreas = [.imageCategories] }.proposals(for: AnalysisSnapshot(facts: facts)).isEmpty)
        // A dog on 20 days is one.
        facts += (0..<20).map { i -> AssetFacts in
            var f = AssetFacts(asset: AssetSnapshot(id: AssetID(String(format: "d-%03d", i)), kind: .image,
                                                    creationDate: Fixture.date("2026-01-01").addingTimeInterval(Double(i) * 86_400 * 3)))
            f.categories = ["animal.dog": .likely, "misc.clothing": .likely]
            return f
        }
        let themes = germanEngine { $0.enabledAreas = [.imageCategories] }.proposals(for: AnalysisSnapshot(facts: facts))
        #expect(themes.map(\.title) == ["Hunde"])
        #expect(themes.first?.folderPath == ["Themen"])
    }
}

// MARK: - Unusual libraries (coverage map B6–B17)

/// How a round trip is named (A70): after the country, not after the town with most photos.
extension ProposalCurationRuleTests {
    /// Fuchs' iPhone 30.11.2026: a round trip through Morocco was named after the beach town
    /// with most of its photos, so the map showed the town's name with the whole of
    /// Morocco. A town names a trip only when nearly all its photos lie near that town
    /// (`townRadiusMeters`); a day out nearby stays the town's. Test gap: the names were tested
    /// by photo shares only, never by how far the other places lie.
    @Test func aRoundTripIsNotNamedAfterOneTown() {
        let beachTown = place("MA", "Marokko", "Souss-Massa", "Musterstrand")
        let marrakesch = place("MA", "Marokko", "Marrakesch-Safi", "Marrakesch")
        let essaouira = place("MA", "Marokko", "Marrakesch-Safi", "Essaouira")
        let beachTownSpot = GeoCoordinate(latitude: 30.20, longitude: -9.70)
        let essaouiraSpot = GeoCoordinate(latitude: 31.51, longitude: -9.77)
        let tour = Array(repeating: (beachTown, beachTownSpot), count: 13) + Array(repeating: (marrakesch, Self.marrakeshSpot), count: 4)
            + Array(repeating: (essaouira, essaouiraSpot), count: 3)
        func named(_ photos: [(PlaceComponents, GeoCoordinate)]) -> String? {
            ProposalEngine.primaryPlaceName(photos.map(\.0), coordinates: photos.map(\.1), kind: .vacation, labels: labels,
                                            isHome: Self.home.isEveryday).0
        }
        #expect(named(tour) == "Marokko")
        // Without the coordinates (older callers) the shares decide, as before.
        #expect(ProposalEngine.primaryPlaceName(tour.map(\.0), kind: .vacation, labels: labels, profile: Self.home).0 == "Musterstrand")
        // A day out 30 km away stays the town's trip: Rom with a day in Tivoli.
        let rom = place("IT", "Italien", "Latium", "Rom"), tivoli = place("IT", "Italien", "Latium", "Tivoli")
        let tivoliSpot = GeoCoordinate(latitude: 41.96, longitude: 12.80)
        #expect(named(Array(repeating: (rom, Fixture.Places.rome), count: 7) + Array(repeating: (tivoli, tivoliSpot), count: 3)) == "Rom")
        // Nearly all photos in the town and one far trip out: still the town; exactly 80 % too.
        #expect(named(Array(repeating: (beachTown, beachTownSpot), count: 17) + Array(repeating: (marrakesch, Self.marrakeshSpot), count: 3)) == "Musterstrand")
        #expect(named(Array(repeating: (beachTown, beachTownSpot), count: 8) + Array(repeating: (marrakesch, Self.marrakeshSpot), count: 2)) == "Musterstrand")
        #expect(named(Array(repeating: (beachTown, beachTownSpot), count: 3) + [(marrakesch, Self.marrakeshSpot)]) == "Marokko")
        // Some photos without a coordinate: those with one decide.
        let partly = tour.map(\.0)
        let somewhere = tour.enumerated().map { $0.offset.isMultiple(of: 3) ? nil : $0.element.1 }
        #expect(ProposalEngine.primaryPlaceName(partly, coordinates: somewhere, kind: .vacation, labels: labels, isHome: Self.home.isEveryday).0 == "Marokko")
        // Second review: the region does not take over with 60 % when the town was too far from
        // the rest; it needs nearly all photos too (a region without a hyphen, unlike Morocco's).
        let sevilla = place("ES", "Spanien", "Andalusien", "Sevilla"), madrid = place("ES", "Spanien", "Madrid", "Madrid")
        let barcelona = place("ES", "Spanien", "Katalonien", "Barcelona")
        let madridSpot = GeoCoordinate(latitude: 40.4168, longitude: -3.7038), barcelonaSpot = GeoCoordinate(latitude: 41.3874, longitude: 2.1686)
        #expect(named(Array(repeating: (sevilla, Self.sevilleSpot), count: 13) + Array(repeating: (madrid, madridSpot), count: 4)
                      + Array(repeating: (barcelona, barcelonaSpot), count: 3)) == "Spanien")
        // A trip that stays in its region keeps the region's name (Sardinien).
        let cagliari = place("IT", "Italien", "Sardinien", "Cagliari"), alghero = place("IT", "Italien", "Sardinien", "Alghero")
        let cagliariSpot = GeoCoordinate(latitude: 39.2238, longitude: 9.1217), algheroSpot = GeoCoordinate(latitude: 40.5580, longitude: 8.3193)
        #expect(named(Array(repeating: (cagliari, cagliariSpot), count: 13) + Array(repeating: (alghero, algheroSpot), count: 7)) == "Sardinien")
        // A road trip is named as before.
        #expect(ProposalEngine.primaryPlaceName(tour.map(\.0), coordinates: tour.map(\.1), kind: .roadTrip, labels: labels,
                                                isHome: Self.home.isEveryday).0 == "Marokko-Roadtrip")
    }

    /// Second review 30.11.2026, M2: the suggestions pass the photos' coordinates to the name (a
    /// test of the rule alone stayed green without them). Two days in Essaouira since 30.12.2026: one alone is a day out between two places
    /// (E30-223).
    @Test func aRoundTripSuggestionIsNamedAfterTheCountry() {
        var lib = everydayLibrary(away: [("2025-10-01", "2025-10-10")])
        let beachTownSpot = GeoCoordinate(latitude: 30.20, longitude: -9.70)
        let essaouiraSpot = GeoCoordinate(latitude: 31.51, longitude: -9.77)
        _ = trip(&lib, Self.marrakeshSpot, from: "2025-10-01", to: "2025-10-02", perDay: 8)
        _ = trip(&lib, essaouiraSpot, from: "2025-10-03", to: "2025-10-04", perDay: 8)
        _ = trip(&lib, beachTownSpot, from: "2025-10-05", to: "2025-10-10", perDay: 8)
        let places = places + [(beachTownSpot, place("MA", "Marokko", "Souss-Massa", "Musterstrand")),
                               (essaouiraSpot, place("MA", "Marokko", "Marrakesch-Safi", "Essaouira"))]
        let trips = germanEngine().proposals(for: analysis(lib, places: places)).filter { $0.kind == .trip }
        #expect(trips.count == 1)
        #expect(trips.first?.title.hasPrefix("Marokko") == true, "\(trips.map(\.title))")
        #expect(trips.first?.placeKeys == [PlaceKey(level: .country, path: "ma")])
    }
}

@Suite("Proposals for unusual libraries")
struct UnusualLibraryProposalTests {
    /// B6: a library of a dozen photos at home gives nothing to sort, not "Deutschland", once „Dein Zuhause?“ is answered. Before,
    /// the four days could be a holiday just as well and are a trip (Fuchs 28.12.2026, E30-172).
    @Test func tinyLibrary() {
        var lib = LibraryBuilder()
        lib.daily(from: "2026-11-01", to: "2026-11-04", at: Fixture.Places.munichHome, perDay: 3)
        let home = HomeSettings().choosing(HomePlace(center: Fixture.Places.munichHome, components: nil), from: Fixture.date("2026-11-01"),
                                           date: Fixture.date("2026-11-05"))
        for (home, titles) in [(HomeSettings(), ["München, November 2026"]), (home, [])] {
            let trips = TripDetector(calendar: Fixture.calendar).detect(in: lib.assets, home: home)
            let proposals = germanEngine().proposals(for: AnalysisSnapshot(facts: FixtureGeocoder.facts(for: lib.assets), trips: trips, home: home))
            #expect(proposals.map(\.title) == titles)
        }

        // Fifteen photos of one weekend in Rome and nothing else: that weekend.
        var rome = LibraryBuilder()
        rome.daily(from: "2026-05-15", to: "2026-05-17", at: Fixture.Places.rome, perDay: 5)
        let trips = TripDetector(calendar: Fixture.calendar).detect(in: rome.assets)
        let romeProposals = germanEngine().proposals(for: AnalysisSnapshot(facts: FixtureGeocoder.facts(for: rome.assets), trips: trips))
        #expect(romeProposals.count <= 1)
        #expect(nearDuplicates(romeProposals).isEmpty)
    }

    /// B8: only screenshots: screenshot and document albums, nothing about places.
    @Test func screenshotsOnly() {
        let texts = SimulatedLibrary.screenshotTexts.flatMap { entry in
            (0..<(entry.weight / 5)).map { i in entry.texts[i % entry.texts.count] }
        }
        let facts = texts.enumerated().map { i, text -> AssetFacts in
            let asset = AssetSnapshot(id: AssetID(String(format: "s-%04d", i)), kind: .image, subtypes: .screenshot,
                                      creationDate: Fixture.date("2025-01-01").addingTimeInterval(Double(i) * 40_000))
            var f = AssetFacts(asset: asset)
            f.textCategories = Set(ScreenshotClassifier().classify(text: text).categories.filter { $0.value >= .plausible }.map(\.key.rawValue))
            f.document = DocumentAnalyzer().analyze(text: text)
            return f
        }
        let proposals = germanEngine().proposals(for: AnalysisSnapshot(facts: facts))
        #expect(!proposals.isEmpty)
        #expect(proposals.allSatisfy { p in
            switch p.kind { case .screenshotCategory, .documentCategory: true; default: false }
        })
        #expect(proposals.count <= 12, "\(proposals.map(\.title))")
        #expect(nearDuplicates(proposals).isEmpty)
        let minimum = max(5, facts.count / 100)
        #expect(proposals.allSatisfy { $0.assetIDs.count >= 4 && ($0.kind.area != .screenshots || $0.assetIDs.count >= minimum) })
    }

    /// B9: no location at all: no places, trips or frequent places, themes still work.
    @Test func noLocations() {
        var lib = LibraryBuilder()
        lib.daily(from: "2025-01-01", to: "2025-12-31", at: nil, perDay: 3)
        let facts = lib.assets.enumerated().map { i, a -> AssetFacts in
            var f = AssetFacts(asset: a)
            if i % 10 == 0 { f.categories = ["nature.sunset": .likely] }
            if i % 3 == 0 { f.categories["misc.clothing"] = .likely }
            return f
        }
        let a = AnalysisSnapshot(facts: facts, trips: TripDetector(calendar: Fixture.calendar).detect(in: lib.assets),
                                 frequentPlaces: FrequentPlaceDetector(calendar: Fixture.calendar).detect(in: lib.assets))
        let proposals = germanEngine().proposals(for: a)
        #expect(proposals.map(\.title) == ["Sonnenuntergänge"])
    }

    /// B10: only videos: trips and places work the same, nothing else is made up.
    @Test func videosOnly() {
        var lib = LibraryBuilder()
        var day = Fixture.date("2025-01-01")
        while day < Fixture.date("2025-12-31") {
            _ = lib.photo(at: day.addingTimeInterval(18 * 3600), Fixture.Places.munichHome, kind: .video)
            day = day.addingTimeInterval(2 * 86_400)
        }
        for i in 0..<24 {
            _ = lib.photo(at: Fixture.date("2025-06-10 10:00").addingTimeInterval(Double(i) * 4 * 3600), Fixture.Places.rome, kind: .video)
        }
        let trips = TripDetector(calendar: Fixture.calendar).detect(in: lib.assets)
        let proposals = germanEngine().proposals(for: AnalysisSnapshot(facts: FixtureGeocoder.facts(for: lib.assets), trips: trips))
        #expect(proposals.map(\.title) == ["Rom, Juni 2025"])
    }

    /// B14: Live Photos and panoramas count like photos; a burst is one moment, in the counts
    /// and in the preview.
    @Test func burstsLivePhotosAndPanoramas() throws {
        var lib = LibraryBuilder()
        lib.daily(from: "2025-01-01", to: "2025-12-31", at: Fixture.Places.munichHome, perDay: 1, hour: 18)
        for i in 0..<12 {
            _ = lib.photo(at: Fixture.date("2025-06-10 10:00").addingTimeInterval(Double(i) * 3 * 3600), Fixture.Places.rome,
                          subtypes: i % 2 == 0 ? .livePhoto : .panorama)
        }
        let burst = (0..<30).map { i in lib.photo(at: Fixture.date("2025-06-11 12:00").addingTimeInterval(Double(i) * 0.25), Fixture.Places.rome) }
        let assets = lib.assets.map { a -> AssetSnapshot in
            var a = a
            if burst.contains(a.id) { a.burstIdentifier = "b1"; a.subtypes.insert(.burst) }
            return a
        }
        let trips = TripDetector(calendar: Fixture.calendar).detect(in: assets)
        let proposals = germanEngine().proposals(for: AnalysisSnapshot(facts: FixtureGeocoder.facts(for: assets), trips: trips))
        let trip = try #require(proposals.first { $0.kind == .trip })
        #expect(trip.assetIDs.count == 42) // the album holds every frame …
        let dates = Dictionary(uniqueKeysWithValues: assets.map { ($0.id, $0.creationDate!) })
        let preview = PreviewPicker.pick(trip.assetIDs, dates: dates, cover: nil, count: 8)
        #expect(preview.filter(burst.contains).count <= 1) // … the preview shows the burst once

        // Without the twelve photos, the burst alone is no trip.
        let onlyBurst = assets.filter { $0.creationDate! < Fixture.date("2025-06-10") || $0.creationDate! > Fixture.date("2025-06-12") || burst.contains($0.id) }
        let burstTrips = TripDetector(calendar: Fixture.calendar).detect(in: onlyBurst)
        let none = germanEngine().proposals(for: AnalysisSnapshot(facts: FixtureGeocoder.facts(for: onlyBurst), trips: burstTrips))
        #expect(!none.contains { $0.kind == .trip })
    }

    /// B17: the user already has an album of the trip's name with other photos. With one photo of the
    /// trip among them it is the trip's album ("Gleicher Name gewinnt", Fuchs 16.11., ENTWURF-BEDIENUNG
    /// point 8; 17.12.2026, E30-90 point 16; without one: `SameNameAlbumTests`): the plan adds the trip's
    /// photos to it (shown in the preview, undoable) and makes no second "Rom, Mai 2025". Because the
    /// album holds other photos, the suggestion is not chosen without the user looking at it.
    @Test func titleTakenByAUserAlbumWithOtherContent() throws {
        var lib = LibraryBuilder()
        lib.daily(from: "2025-01-01", to: "2025-12-31", at: Fixture.Places.munichHome, perDay: 1, hour: 18,
                  skipping: [("2025-05-12", "2025-05-16")])
        let rome = lib.daily(from: "2025-05-12", to: "2025-05-16", at: Fixture.Places.rome, perDay: 6, hour: 10)
        let trips = TripDetector(calendar: Fixture.calendar).detect(in: lib.assets)
        let proposals = germanEngine { $0.enabledAreas = [.trips] }
            .proposals(for: AnalysisSnapshot(facts: FixtureGeocoder.facts(for: lib.assets), trips: trips))
        let trip = try #require(proposals.first { $0.kind == .trip })
        #expect(trip.title == "Rom, Mai 2025")
        let others = Set(lib.assets.prefix(20).map(\.id)).subtracting(rome)
        let userAlbum = CollectionSnapshot(id: "mine", title: "Rom, Mai 2025", assetIDs: others.union(rome.prefix(1)))
        let inventory = CollectionInventory([userAlbum])
        let match = AlbumMatcher().match([trip], against: inventory)[trip.id]
        #expect(match?.status == .extendable)
        let decision = ProposalDecision.recommended(for: trip, match: match)
        #expect(decision == .extendExisting("mine"))
        #expect(!ProposalDecision.isSafeToAcceptUnseen(trip, match: match))

        let plan = OrganizationPlanner(rootFolderTitle: "").makePlan(from: [ConfirmedProposal(proposal: trip, decision: decision)], inventory: inventory)
        #expect(!plan.steps.contains { step in
            switch step.operation {
            case .createFolder, .createAlbum: true
            default: false
            }
        })
        let added = plan.steps.reduce(into: Set<AssetID>()) { result, step in
            if case .addAssets(.existing("mine"), let assets) = step.operation { result.formUnion(assets) }
        }
        #expect(added == trip.assetIDs.subtracting(rome.prefix(1)))
        #expect(!plan.steps.contains { step in
            switch step.operation {
            case .renameCollection("mine", _, _), .moveCollection("mine", _, _), .deleteCollection("mine", _): true
            default: false
            }
        })
    }
}
