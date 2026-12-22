import Foundation
import Testing
@testable import AlbumistCore
@testable import AlbumistMap

/// The picture over a map Apple has not drawn yet lies on the same ground as the map, or does not show (22.12.2026).
@Suite("Trip film: the overview picture over an undrawn map")
struct FilmOverviewBridgeTests {
    private static let flight = TripFlight(stops: FilmSprintBMapTests.tuscanyTenStops, home: nil, lens: .phone, calm: false,
                                           bloom: .tightBeats, opening: .signature, ending: .lightRun, legLines: true, highlight: 3,
                                           lineupPhotos: true, ride: true, passing: [2, 4, 6, 8], combined: true,
                                           beginning: .photoAndRide, edition: .journey)

    private static func picture(_ flight: TripFlight) throws -> FilmOverviewBridge.Picture {
        let last = flight.camera(at: flight.duration)
        let ground = try #require(FilmOverviewBridge.ground(of: last, lens: flight.lens))
        return .init(center: ground.center, width: flight.lens.width, height: flight.lens.height,
                     metersPerPoint: ground.width / flight.lens.width)
    }

    @Test("In the climb to the last view it covers the screen and every place lies where the map has it")
    func liesOnTheMapsGround() throws {
        let flight = Self.flight, lens = flight.lens
        let picture = try Self.picture(flight)
        let left = try #require(flight.visits.last?.closed)
        var shown = 0, frames = 0, farthest = 0.0
        var t = left
        while t <= flight.endCardTime {
            let camera = flight.camera(at: t)
            frames += 1
            t += 1.0 / 30
            guard let bridge = FilmOverviewBridge(picture, camera: camera, lens: lens) else { continue }
            shown += 1
            for stop in flight.stops {
                guard let map = lens.project(stop.coordinate, camera: camera),
                      map.x >= 0, map.x <= lens.width, map.y >= 0, map.y <= lens.height else { continue }
                let cosine = cos(picture.center.latitude * .pi / 180)
                let east = (stop.coordinate.longitude - picture.center.longitude) * 111_195 * cosine
                let north = (stop.coordinate.latitude - picture.center.latitude) * 111_195
                let x = lens.width / 2 + bridge.x + east / picture.metersPerPoint * bridge.scale
                let y = lens.height / 2 + bridge.y - north / picture.metersPerPoint * bridge.scale * bridge.flatten
                farthest = max(farthest, hypot(x - map.x, y - map.y))
            }
        }
        #expect(farthest < 40, "a place \(farthest) points off its place on the map")
        // All but the climb's first half second, which is too close to the ground for this picture.
        #expect(Double(frames - shown) / 30 < 0.7, "\(frames - shown) of \(frames) frames without it")
        #expect(FilmOverviewBridge(picture, camera: flight.camera(at: flight.duration), lens: lens) != nil)
    }

    @Test("Down at the places, on the way between them and looking anywhere but north it never shows")
    func neverOverAnotherLandscape() throws {
        let flight = Self.flight
        let picture = try Self.picture(flight)
        for visit in flight.visits {
            #expect(FilmOverviewBridge(picture, camera: flight.camera(at: visit.arrival), lens: flight.lens) == nil)
        }
        var last = flight.camera(at: flight.duration)
        last.heading = 20
        #expect(FilmOverviewBridge(picture, camera: last, lens: flight.lens) == nil)
        last.heading = 0
        last.distance *= 1.6
        #expect(FilmOverviewBridge(picture, camera: last, lens: flight.lens) == nil, "would leave the screen's edges bare")
    }

    @Test("Across the date line it still fits; a trip around the world and one at the pole get no picture")
    func edgesOfTheMap() throws {
        let fiji = FilmCamera(center: GeoCoordinate(latitude: -17, longitude: 179.8), distance: 700_000, pitch: 10, heading: 0)
        let ground = try #require(FilmOverviewBridge.ground(of: fiji, lens: .phone))
        let picture = FilmOverviewBridge.Picture(center: ground.center, width: 390, height: 844, metersPerPoint: ground.width / 390)
        var east = fiji
        east.center = GeoCoordinate(latitude: -17, longitude: -179.95)
        let bridge = try #require(FilmOverviewBridge(picture, camera: east, lens: .phone))
        #expect(bridge.x < 0 && bridge.x > -70, "a quarter of a degree to the west, not once around the Earth: \(bridge.x)")
        var world = fiji
        world.distance = 9_000_000
        #expect(FilmOverviewBridge.ground(of: world, lens: .phone) == nil)
        var pole = fiji
        pole.center = GeoCoordinate(latitude: 79, longitude: 15)
        #expect(FilmOverviewBridge.ground(of: pole, lens: .phone) == nil)
    }
}
