import Foundation
import Testing
@testable import AlbumistCore

/// No album of a town or region whose photos all lie in trips (Fuchs 22.12.2026, E30-116: „Nein wenn die Orts reisen nach
/// Datum getrennt sind würde ich nicht auch noch ein ganzes Album von dem Ort anlegen“). Expected values: `REGELN-A178.md`
/// in the research repository, written before this change.
@Suite("Places inside trips")
struct PlacesInsideTripsTests {
    static func ids(_ range: Range<Int>) -> Set<AssetID> { Set(range.map { AssetID("p\($0)") }) }

    static func trip(_ name: String, _ photos: Range<Int>) -> AlbumProposal {
        AlbumProposal(id: AlbumistID(name), kind: .trip, title: name, folderPath: ["Reisen"], assetIDs: ids(photos))
    }

    static func place(_ level: PlaceLevel, _ photos: Range<Int>, title: String = "Rom") -> AlbumProposal {
        AlbumProposal(id: AlbumistID("place-\(title)-\(level.rawValue)"), kind: .placeCollection(level), title: title, folderPath: ["Reisen"],
                      assetIDs: ids(photos), placeKeys: [PlaceKey(level: level, path: "it/\(title)")])
    }

    struct Result {
        var kept: Set<AlbumistID>
        var standIns: [StandIn]
        var insideTrips: [AlbumistID]
    }

    static func curate(_ proposals: [AlbumProposal]) -> Result {
        var standIns: [StandIn] = [], insideTrips: [AlbumProposal] = []
        let kept = germanEngine().curated(proposals, home: HomeContext(), standIns: &standIns, insideTrips: &insideTrips)
        return Result(kept: Set(kept.map(\.id)), standIns: standIns, insideTrips: insideTrips.map(\.id))
    }

    @Test(arguments: [PlaceLevel.administrativeArea, .subAdministrativeArea, .locality, .subLocality])
    func aPlaceOfTwoTripsHasNoAlbum(level: PlaceLevel) {
        let place = Self.place(level, 0..<40)
        let result = Self.curate([Self.trip("Mai", 0..<20), Self.trip("August", 20..<40), place])
        #expect(result.kept == [AlbumistID("Mai"), AlbumistID("August")])
        // Kept back, so that an album made for it earlier keeps its photos sorted.
        #expect(result.insideTrips == [place.id])
        // Each trip stands for its own photos of the place, together for all of them.
        let standing = result.standIns.filter { $0.dropped == place.id }
        #expect(Set(standing.map(\.suggestion)) == result.kept && standing.allSatisfy { $0.reason == .partOfTrip && $0.area == .places })
        #expect(standing.reduce(into: Set()) { $0.formUnion($1.assetIDs) } == place.assetIDs)
    }

    /// However many trips, and where a trip was there only in part (75 photos: 57 of one trip, 18 of another's 30).
    @Test func threeTripsAndATripOnlyPartlyThere() {
        let three = [Self.trip("A", 0..<10), Self.trip("B", 10..<20), Self.trip("C", 20..<30)]
        #expect(Self.curate(three + [Self.place(.locality, 0..<30)]).kept.count == 3)
        let partly = [Self.trip("A", 0..<57), Self.trip("B", 57..<87)]
        #expect(Self.curate(partly + [Self.place(.locality, 0..<75)]).kept.count == 2)
    }

    /// One photo of no trip is enough for the album, and a country is the user's own switch.
    @Test func aPhotoOfNoTripOrACountryKeepsTheAlbum() {
        let trips = [Self.trip("A", 0..<20), Self.trip("B", 20..<40)]
        for place in [Self.place(.locality, 0..<41), Self.place(.country, 0..<40)] {
            let result = Self.curate(trips + [place])
            #expect(result.kept.contains(place.id) && result.insideTrips.isEmpty, "\(place.kind)")
        }
    }

    /// What was left out inside trips is remembered with its name, to protect an album made for it earlier: with several trips
    /// (E30-116), nearly all in one (rule 2), also the album of the visits. Not a country, nor a place that stays.
    @Test func placesInsideTripsAreRemembered() {
        let trips = [Self.trip("A", 0..<20), Self.trip("B", 20..<40)]
        var visits = Self.place(.locality, 0..<40, title: "Mailand")
        visits.id = AlbumistID("visits")
        visits.madeOfTrips = true
        let several = Self.place(.locality, 5..<35), nearlyOne = Self.place(.administrativeArea, 0..<21, title: "Latium")
        let country = Self.place(.country, 0..<20, title: "Italien"), stays = Self.place(.locality, 30..<60, title: "Bari")
        let places = [several, nearlyOne, visits, country, stays]
        let result = Self.curate(trips + places)
        #expect(result.kept == [AlbumistID("A"), AlbumistID("B"), stays.id])
        #expect(ProposalEngine.placesInTrips(trips + places, leftOut: result.standIns)
            == [several.id: "Rom", nearlyOne.id: "Latium", visits.id: "Mailand"])
    }

    /// The town goes with its trips, the region around it holds photos of no trip and stays: rule 3 must not have given
    /// the region up for the town before.
    @Test func theRegionWithPhotosOfNoTripStaysWithoutItsTown() {
        let town = Self.place(.locality, 0..<92), region = Self.place(.administrativeArea, 0..<100, title: "Latium")
        let result = Self.curate([Self.trip("A", 0..<50), Self.trip("B", 50..<92), town, region])
        #expect(result.kept == [AlbumistID("A"), AlbumistID("B"), region.id] && result.insideTrips == [town.id])
    }
}
