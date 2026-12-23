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

    static func curate(_ proposals: [AlbumProposal], users: Set<AlbumistID> = []) -> Result {
        var standIns: [StandIn] = [], insideTrips: [AlbumProposal] = []
        let kept = germanEngine().curated(proposals, home: HomeContext(), standIns: &standIns, insideTrips: &insideTrips, users: users)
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

    /// A frequent place nobody named is such an album too: "Häufiger Ort in Rom" with the photos of both trips came back when
    /// the town's own album went (check of A178). Named, chosen or with a photo of no trip it stays.
    @Test func aFrequentPlaceNobodyNamedIsNoAlbumEither() {
        let trips = [Self.trip("A", 0..<20), Self.trip("B", 20..<40)], town = Self.place(.locality, 0..<40)
        func spot(_ photos: Range<Int>, named: Bool = false) -> AlbumProposal {
            AlbumProposal(id: AlbumistID("spot"), kind: .frequentPlace, title: named ? "Ferienhaus" : "Häufiger Ort in Rom", assetIDs: Self.ids(photos),
                          requiresUserName: !named)
        }
        let result = Self.curate(trips + [town, spot(0..<40)])
        #expect(result.kept == [AlbumistID("A"), AlbumistID("B")] && result.insideTrips.contains(AlbumistID("spot")))
        #expect(Self.curate(trips + [town, spot(0..<41)]).kept.contains(AlbumistID("spot")))
        #expect(Self.curate(trips + [town, spot(0..<40, named: true)]).kept.contains(AlbumistID("spot")))
        #expect(Self.curate(trips + [town, spot(0..<40)], users: [AlbumistID("spot")]).kept.contains(AlbumistID("spot")))
    }

    /// The town goes with its trips, the region around it holds photos of no trip and stays: rule 3 must not have given
    /// the region up for the town before.
    @Test func theRegionWithPhotosOfNoTripStaysWithoutItsTown() {
        let town = Self.place(.locality, 0..<92), region = Self.place(.administrativeArea, 0..<100, title: "Latium")
        let result = Self.curate([Self.trip("A", 0..<50), Self.trip("B", 50..<92), town, region])
        #expect(result.kept == [AlbumistID("A"), AlbumistID("B"), region.id] && result.insideTrips == [town.id])
    }
}
