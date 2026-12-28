import Foundation
import Testing
@testable import AlbumistCore
import AlbumistTestSupport

/// BEFUNDE Z731: after a move to Basel 277 everyday photos were suggested as the album „Basel“. Home was only the town with a quarter of
/// all everyday photos: a new home has fewer for months, and one at a border shares them with the towns next to it.
@Suite("Photos from home are no album of a place (Z731)")
struct HomeTownAlbumTests {
    static let flat = GeoCoordinate(latitude: 47.5584, longitude: 7.5733)
    static let basel = PlaceComponents(isoCountryCode: "CH", country: "Schweiz", administrativeArea: "Basel-Stadt", locality: "Basel")
    static let weil = PlaceComponents(isoCountryCode: "DE", country: "Deutschland", administrativeArea: "Baden-Württemberg", locality: "Weil am Rhein")
    static let saintLouis = PlaceComponents(isoCountryCode: "FR", country: "Frankreich", administrativeArea: "Grand Est", locality: "Saint-Louis")

    /// Three years in Munich, two photos a day at home, before any of the others.
    static let before = HomeAlbumTests.facts("munich", at: HomeAlbumTests.flat, days: 500, every: 2, from: "2022-01-01")

    /// `photos` in `town`, from 2025 on: at home, or on days out from there.
    static func facts(_ name: String, in town: PlaceComponents, photos: Int, atHome: Bool = true) -> [AssetFacts] {
        HomeAlbumTests.facts(name, at: flat, town: town, days: photos / 2, every: 1, from: "2025-01-01", atHome: atHome)
    }

    /// The albums of places: those suggested, and those only kept back for an album the user has.
    static func places(_ facts: [AssetFacts], applied: Set<AlbumistID> = [], chosen: Set<AlbumistID> = [], countries: Bool = false)
        -> (open: [AlbumProposal], withheld: [AlbumProposal]) {
        var analysis = AnalysisSnapshot(facts: before + facts)
        analysis.applied = applied
        analysis.chosen = chosen
        let found = germanEngine {
            $0.places.levels = [.administrativeArea]
            $0.places.includesCountries = countries
        }.suggestions(for: analysis)
        func ofPlaces(_ list: [AlbumProposal]) -> [AlbumProposal] { list.filter { $0.kind.area == .places } }
        return (ofPlaces(found.open), ofPlaces(found.withheld))
    }

    static func id(of town: PlaceComponents) throws -> AlbumistID { PlaceAlbums.id(ofPlace: try #require(town.key(at: .locality))) }

    /// 60 days there are 11 % of the everyday photos.
    @Test func aTownTheUserJustMovedToIsNoAlbum() {
        let found = Self.places(Self.facts("basel", in: Self.basel, photos: 120), countries: true)
        #expect(found.open.isEmpty && found.withheld.isEmpty, "\(found.open.map(\.title)) \(found.withheld.map(\.title))")
    }

    /// One home, three countries: each town has less than a quarter, however long the user lives there.
    @Test func aHomeInTheTownsOfThreeCountriesIsNoAlbum() {
        let home = Self.facts("basel", in: Self.basel, photos: 300) + Self.facts("weil", in: Self.weil, photos: 200)
            + Self.facts("louis", in: Self.saintLouis, photos: 180)
        let found = Self.places(home, countries: true)
        #expect(found.open.isEmpty && found.withheld.isEmpty, "\(found.open.map(\.title)) \(found.withheld.map(\.title))")
    }

    /// Up to half of the photos from home, the town is one they go to: its album stays.
    @Test(arguments: [(60, 60), (40, 80), (0, 120)]) func aTownTheUserMostlyVisitsKeepsItsAlbum(home: Int, visits: Int) throws {
        let photos = Self.facts("home", in: Self.basel, photos: home) + Self.facts("visits", in: Self.basel, photos: visits, atHome: false)
        let album = try #require(Self.places(photos).open.first { $0.kind == .placeCollection(.locality) })
        #expect(album.title == "Basel" && album.assetIDs.count == home + visits)
        let more = Self.facts("home", in: Self.basel, photos: visits + 2) + Self.facts("visits", in: Self.basel, photos: visits, atHome: false)
        #expect(Self.places(more).open.isEmpty)
    }

    /// An album the user has, or chose to have, goes on: also the one of a town that has too few photos for a new one.
    @Test func anAlbumTheUserHasStays() throws {
        let id = try Self.id(of: Self.basel), many = Self.facts("basel", in: Self.basel, photos: 120), few = Array(many.prefix(16))
        for found in [Self.places(many, applied: [id]), Self.places(many, chosen: [id])] {
            #expect(found.open.contains { $0.id == id && $0.assetIDs.count == 120 })
        }
        #expect(Self.places(few, applied: [id]).withheld.contains { $0.id == id && $0.assetIDs.count == 16 })
        #expect(!Self.places(few).withheld.contains { $0.id == id })
    }

    /// The search had the same gap (Z732): nothing taken at the new home is „Ausland“, a trip still is.
    @Test func photosFromTheNewHomeAreNotAbroad() {
        let rome = PlaceComponents(isoCountryCode: "IT", country: "Italien", administrativeArea: "Latium", locality: "Rom")
        let trip = HomeAlbumTests.facts("rome", at: Fixture.Places.rome, town: rome, days: 5, every: 1, from: "2025-04-10", atHome: false)
        let home = Self.facts("basel", in: Self.basel, photos: 120) + Self.facts("louis", in: Self.saintLouis, photos: 40)
        let found = SearchIndex(facts: Self.before + home + trip, calendar: Fixture.calendar).search("Ausland", now: Fixture.date("2025-06-01")).ids
        #expect(Set(found) == Set(trip.map(\.id)), "\(found.count)")
    }
}
