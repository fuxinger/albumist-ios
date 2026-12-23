import Foundation
import Testing
@testable import AlbumistCore
import AlbumistTestSupport

/// `PlaceAlbums.names(in:)`: every album Albumist can make for a town, a region or the visits to one is known by its ID, from the
/// photos alone (second check of A178, round 2: with "Städte als eigene Alben" off the towns were not known).
@Suite("The places of the photos")
struct PlaceAlbumsTests {
    static func isBelowACountry(_ p: AlbumProposal) -> Bool {
        if case .placeCollection(let level) = p.kind { level > .country } else { false }
    }

    /// Rome twice and once in passing, Florence once, five weekends at Lake Garda.
    static func analysis() -> AnalysisSnapshot {
        var lib = LibraryBuilder()
        let weekends = (1...5).map { (String(format: "2025-%02d-08", $0 + 3), String(format: "2025-%02d-10", $0 + 3)) }
        lib.daily(from: "2024-01-01", to: "2026-12-31", at: Fixture.Places.munichHome, perDay: 1, everyNthDay: 2, skipping: weekends)
        for w in weekends { lib.daily(from: w.0, to: w.1, at: Fixture.Places.gardaLake, perDay: 8, hour: 10) }
        lib.daily(from: "2024-05-12", to: "2024-05-19", at: Fixture.Places.rome, perDay: 6, hour: 10)
        lib.daily(from: "2025-10-03", to: "2025-10-08", at: Fixture.Places.rome, perDay: 6, hour: 10)
        lib.daily(from: "2026-06-10", to: "2026-06-10", at: Fixture.Places.rome, perDay: 3, hour: 10)
        lib.daily(from: "2026-04-02", to: "2026-04-06", at: Fixture.Places.florence, perDay: 6, hour: 10)
        return AnalysisSnapshot(facts: FixtureGeocoder.facts(for: lib.assets), trips: TripDetector(calendar: Fixture.calendar).detect(in: lib.assets))
    }

    @Test func everyPlaceAlbumIsKnownWhateverIsSwitchedOn() {
        let analysis = Self.analysis(), names = PlaceAlbums.names(in: analysis.facts)
        var levels = Set<PlaceLevel>(), visits = 0
        for (cities, further) in [(true, []), (false, []), (true, [.administrativeArea]), (false, [.administrativeArea])] as [(Bool, [PlaceLevel])] {
            var settings = OrganizationSettings()
            settings.titleLanguage = .german
            settings.places.includesCities = cities
            settings.places.levels = further
            let engine = ProposalEngine(settings: settings, calendar: Fixture.calendar), found = engine.suggestions(for: analysis)
            for place in found.open + found.withheld + engine.placeProposals(analysis.facts) where Self.isBelowACountry(place) {
                #expect(names[place.id] == place.title, "\(place.title) \(place.kind)")
                if case .placeCollection(let level) = place.kind { levels.insert(level) }
                if place.madeOfTrips == true { visits += 1 }
            }
        }
        #expect(levels.isSuperset(of: [.administrativeArea, .locality]) && visits > 0, "the library has the cases")
    }

    /// Not the countries, whose albums are the user's switch, nor a sight; a lake by its own name.
    @Test func aCountryOrASightIsNoSuchPlace() {
        let lake = PlaceComponents(isoCountryCode: "IT", country: "Italien", administrativeArea: "Venetien", areaOfInterest: "Hafen", inlandWater: "Gardasee")
        let sight = PlaceComponents(isoCountryCode: "IT", country: "Italien", areaOfInterest: "Turm")
        func facts(_ place: PlaceComponents) -> [AssetFacts] {
            [AssetFacts(asset: AssetSnapshot(id: "a", creationDate: Fixture.date("2026-05-01")), place: place, placeSource: .gpsReverseGeocoded)]
        }
        #expect(Set(PlaceAlbums.names(in: facts(lake)).values) == ["Venetien", "Gardasee"])
        #expect(PlaceAlbums.names(in: facts(sight)).isEmpty)
        // A place guessed from the picture names no album.
        #expect(PlaceAlbums.names(in: [AssetFacts(asset: AssetSnapshot(id: "a"), place: lake, placeSource: .contentInferred)]).isEmpty)
    }
}
