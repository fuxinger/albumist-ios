import Foundation
import Testing
@testable import AlbumistCore
import AlbumistTestSupport

/// Senior review 5 (30.11.2026), decision E30-11: the app speaks American English, album names too.
/// E-01: a road trip was "Iceland-Roadtrip" (a German compound) in English. E-03: the English dates
/// and seasons were British ("12 July 2026", "Autumn"). German names stay exactly as they were.
@Suite("English album names (en-US) and unchanged German names")
struct EnglishAlbumNameTests {
    let en = DateRangeFormatter(language: .english, timeZone: Fixture.utc)
    let de = DateRangeFormatter(language: .german, timeZone: Fixture.utc)
    static let home = LibraryProfile(everydayPlaces: [
        PlaceKey(level: .country, path: "de"), PlaceKey(level: .administrativeArea, path: "de/bayern"),
    ])

    func roadTrip(_ places: [PlaceComponents], _ language: TitleLanguage) -> String? {
        ProposalEngine.primaryPlaceName(places, kind: .roadTrip, labels: Labels(language), profile: Self.home).0
    }

    @Test func aRoadTripIsTwoWordsInEnglishAndOneCompoundInGerman() {
        #expect(Labels(.english).roadTrip("Iceland") == "Iceland Road Trip")
        #expect(Labels(.german).roadTrip("Island") == "Island-Roadtrip")
        // A country, and a plain region of one country, as the suggestion names them.
        let reykjavik = PlaceComponents(isoCountryCode: "IS", country: "Iceland", administrativeArea: nil, locality: "Reykjavik")
        let vik = PlaceComponents(isoCountryCode: "IS", country: "Iceland", administrativeArea: nil, locality: "Vik")
        let akureyri = PlaceComponents(isoCountryCode: "IS", country: "Iceland", administrativeArea: nil, locality: "Akureyri")
        #expect(roadTrip([reykjavik, vik, akureyri, reykjavik, vik], .english) == "Iceland Road Trip")
        let seville = PlaceComponents(isoCountryCode: "ES", country: "Spain", administrativeArea: "Andalusia", locality: "Seville")
        let granada = PlaceComponents(isoCountryCode: "ES", country: "Spain", administrativeArea: "Andalusia", locality: "Granada")
        #expect(roadTrip([seville, granada, seville, granada], .english) == "Andalusia Road Trip")
        let sevilla = PlaceComponents(isoCountryCode: "ES", country: "Spanien", administrativeArea: "Andalusien", locality: "Sevilla")
        let granadaDE = PlaceComponents(isoCountryCode: "ES", country: "Spanien", administrativeArea: "Andalusien", locality: "Granada")
        #expect(roadTrip([sevilla, granadaDE, sevilla, granadaDE], .german) == "Andalusien-Roadtrip")
    }

    @Test func englishDatesAreAmerican() {
        let day = (Fixture.date("2026-07-12 09:00"), Fixture.date("2026-07-12 18:00"))
        #expect(en.period(start: day.0, end: day.1) == "July 12, 2026")
        let days = (Fixture.date("2025-05-03"), Fixture.date("2025-05-05"))
        #expect(en.period(start: days.0, end: days.1, precise: true) == "May 3–5, 2025")
        #expect(en.period(start: days.0, end: days.1) == "May 2025")
        let summer = (Fixture.date("2026-06-30"), Fixture.date("2026-07-02"))
        #expect(en.period(start: summer.0, end: summer.1, precise: true) == "June 30 – July 2, 2026")
        #expect(en.period(start: summer.0, end: summer.1) == "June–July 2026")
        let newYear = (Fixture.date("2024-12-29"), Fixture.date("2025-01-04"))
        #expect(en.period(start: newYear.0, end: newYear.1, precise: true) == "December 29, 2024 – January 4, 2025")
        // The whole name, as the suggestion shows it and Photos keeps it.
        let values = NamingTemplate.Values(place: Labels(.english).roadTrip("Iceland"), start: day.0, end: day.1)
        #expect(NamingTemplate.tripDefault.render(values, formatter: en) == "Iceland Road Trip, July 12, 2026")
    }

    @Test func theEnglishSeasonIsFall() throws {
        let grouper = ChronologyGrouper(calendar: Fixture.calendar)
        let october = try #require(grouper.key(for: Fixture.date("2025-10-10"), granularity: .season, latitude: 48))
        #expect(en.label(for: october) == "Fall 2025")
        #expect(de.label(for: october) == "Herbst 2025")
        #expect(en.seasonName(.autumn) == "Fall")
    }

    /// German names are byte for byte what they were before the English change.
    @Test func germanNamesAreUnchanged() {
        struct Case { let start: String, end: String, precise: Bool, expected: String }
        let cases = [
            Case(start: "2026-07-12 09:00", end: "2026-07-12 18:00", precise: false, expected: "12. Juli 2026"),
            Case(start: "2025-05-03", end: "2025-05-05", precise: true, expected: "3.–5. Mai 2025"),
            Case(start: "2025-05-03", end: "2025-05-05", precise: false, expected: "Mai 2025"),
            Case(start: "2026-06-30", end: "2026-07-02", precise: true, expected: "30. Juni – 2. Juli 2026"),
            Case(start: "2026-06-30", end: "2026-07-02", precise: false, expected: "Juni–Juli 2026"),
            Case(start: "2024-12-29", end: "2025-01-04", precise: true, expected: "29. Dezember 2024 – 4. Januar 2025"),
            Case(start: "2024-12-29", end: "2025-01-04", precise: false, expected: "Dezember 2024 – Januar 2025"),
        ]
        for c in cases {
            let name = de.period(start: Fixture.date(c.start), end: Fixture.date(c.end), precise: c.precise)
            #expect(Array(name.utf8) == Array(c.expected.utf8), "\(c.start)…\(c.end): \(name)")
        }
        let values = NamingTemplate.Values(place: Labels(.german).roadTrip("Island"), start: Fixture.date("2026-07-12"),
                                           end: Fixture.date("2026-07-12"))
        #expect(Array(NamingTemplate.tripDefault.render(values, formatter: de).utf8) == Array("Island-Roadtrip, 12. Juli 2026".utf8))
    }

    // MARK: Albums made under the old English names (the names stay in Photos)

    static let oldName = "Iceland-Roadtrip, 12 July 2026"
    static let newName = "Iceland Road Trip, July 12, 2026"

    func proposal(_ assets: Set<AssetID>) -> AlbumProposal {
        AlbumProposal(id: AlbumistID("trip-iceland"), kind: .trip, title: Self.newName, assetIDs: assets)
    }

    /// Albumist knows the album it made by the suggestion's id (`assignments`), not by its name.
    @Test func anAlbumAlbumistMadeUnderTheOldNameIsStillItsAlbum() throws {
        let photos = ids("iceland", 0..<40)
        let album = CollectionSnapshot(id: "made", title: Self.oldName, assetIDs: photos)
        let inventory = CollectionInventory([album])
        let complete = try #require(AlbumMatcher().match([proposal(photos)], against: inventory,
                                                         assignments: [AlbumistID("trip-iceland"): "made"])[AlbumistID("trip-iceland")])
        #expect(complete.status == .alreadyComplete)
        #expect(complete.best?.albumID == "made")
        // New photos of the trip go into that album, not into a second one of the new name.
        let more = try #require(AlbumMatcher().match([proposal(ids("iceland", 0..<45))], against: inventory,
                                                     assignments: [AlbumistID("trip-iceland"): "made"])[AlbumistID("trip-iceland")])
        #expect(more.status == .extendable)
        #expect(more.best?.albumID == "made")
    }

    /// Without the record (a lost database): the photos still find the album.
    @Test func withoutTheRecordTheContentStillFindsTheOldNamedAlbum() throws {
        let photos = ids("iceland", 0..<40)
        let inventory = CollectionInventory([CollectionSnapshot(id: "made", title: Self.oldName, assetIDs: photos)])
        let result = try #require(AlbumMatcher().match([proposal(photos)], against: inventory)[AlbumistID("trip-iceland")])
        #expect(result.status == .alreadyComplete)
        #expect(result.best?.albumID == "made")
    }
}
