import Foundation
import Testing
import AlbumistCore
@testable import AlbumistMap

/// Review R-02 (30.11.2026): with the sample photos alone, "Reise abspielen" never played, as
/// every sample trip stayed in one town and the film needs two stations. App Review tries the
/// app with them, so one sample trip, the Dolomites, is a round trip of three towns.
@Suite("Sample photos play a film")
struct SampleFilmTests {
    /// Each sample trip's photos (scene other than home), as the analysis stores them: the town
    /// a photo is nearest to as its place name, like the geocoder would give.
    static func trips() -> [SampleLibrary.Scene: [AssetFacts]] {
        let towns: [(String, GeoCoordinate)] = [
            ("Bozen", GeoCoordinate(latitude: 46.4983, longitude: 11.3548)),
            ("Brixen", GeoCoordinate(latitude: 46.7150, longitude: 11.6570)),
            ("Cortina d'Ampezzo", GeoCoordinate(latitude: 46.5405, longitude: 12.1357)),
        ]
        var result: [SampleLibrary.Scene: [AssetFacts]] = [:]
        for spec in SampleLibrary.specs() where spec.scene != .home {
            let town = towns.min { GeoMath.distance($0.1, spec.location) < GeoMath.distance($1.1, spec.location) }
            let name = spec.scene == .mountains ? town?.0 : spec.scene.rawValue
            let asset = AssetSnapshot(id: AssetID(spec.filename), kind: .image, creationDate: spec.date, location: spec.location,
                                      pixelWidth: 1600, pixelHeight: 1200, originalFilename: spec.filename)
            let place = PlaceComponents(isoCountryCode: "IT", country: "Italien", locality: name, timeZoneIdentifier: "Europe/Rome")
            result[spec.scene, default: []].append(AssetFacts(asset: asset, place: place, placeSource: .gpsReverseGeocoded,
                                                              tripID: AlbumistID("sample-\(spec.scene.rawValue)"), contentKnown: true))
        }
        return result
    }

    static func film(_ facts: [AssetFacts]) -> TripFilm {
        let trip = MapFixture.trip(facts[0].tripID!, facts)
        let geometry = TripGeometry.build(trip: trip, facts: facts, airborne: [], timeZone: TimeZone(identifier: "Europe/Berlin")!)
        return TripFilm(geometry: geometry)
    }

    @Test func theDolomitesPlayAsAFilmOfThreeTowns() throws {
        let film = Self.film(try #require(Self.trips()[.mountains]))
        #expect(film.kind == .film)
        #expect(film.stations.count == 3, "\(film.stations.map(\.coordinate)) r=\(film.stationRadiusMeters) places=\(film.stations.map(\.placeIndices))")
    }

    /// The other sample trips stay in their town: their photo story is unchanged.
    @Test func theOtherSampleTripsStayPhotoStories() {
        for (scene, facts) in Self.trips() where scene != .mountains {
            #expect(Self.film(facts).kind == .photoStory, "\(scene)")
        }
    }
}
