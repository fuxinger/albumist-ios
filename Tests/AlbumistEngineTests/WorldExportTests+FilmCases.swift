import Foundation
import Testing
@testable import AlbumistEngine
import AlbumistCore
@testable import AlbumistMap
import AlbumistTestSupport

/// The film check itself on one small trip: its numbers reach the file, and each fault planted here shows in the number that is there for it.
/// A judge that lets a planted fault pass would call every real trip clean.
extension WorldExportTests {
    /// Home at 48° N 11° E; from 4 to 7 June through four towns of Italy, some hundred kilometres apart, five photos in each.
    static func filmLibrary() throws -> Library {
        var library = try library(away: 0, named: true)
        let first = try #require(library.assets.first)
        for (day, town) in [(41.9, 12.5, "s-t1"), (43.77, 11.25, "s-t2"), (44.49, 11.34, "s-t3"), (45.44, 12.33, "s-t4")].enumerated() {
            for hour in 0..<5 {
                var photo = first
                (photo.id, photo.capturedAt) = ("s-\(town.2)-\(hour)", String(format: "2024-06-%02dT%02d:00:00Z", 4 + day, 9 + 2 * hour))
                photo.location?.lat = town.0 + Double(hour) * 0.0004
                photo.location?.lon = town.1
                photo.location?.city = town.2
                photo.location?.country = "s-land2"
                library.assets.append(photo)
            }
        }
        return library
    }

    /// The library's one film as the report planned it, for the faults below.
    private static func oneFilm() async throws -> Film {
        try #require(try await observe(try filmLibrary(), home: nil, films: true).films?.first)
    }

    /// One film, every number there and finite, inside the limits the app's own tests keep, and nothing but numbers; without the order none.
    @Test func theFilmOfATripReachesTheFile() async throws {
        let row = Row(case: "c", fixture: "f", fixtureSha256: String(repeating: "b", count: 64), confirmedHome: nil)
        func films(_ asked: Bool) async throws -> [String: Any]? {
            let observed = try await Self.observe(try Self.filmLibrary(), home: nil, films: asked)
            let object = try JSONSerialization.jsonObject(with: try observed.json(row: row, commit: String(repeating: "a", count: 40)))
            return (object as? [String: Any])?["films"] as? [String: Any]
        }
        #expect(try await films(false) == nil)
        let written = try #require(try await films(true))
        #expect(written["trips"] as? Int == 1 && Set(written.keys) == ["trips", "films"])
        let film = try #require((written["films"] as? [[String: Double]])?.first)
        #expect(film["stops"] == 4 && film["lost"] == nil && film.values.allSatisfy { $0 != -1 }, "\(film)")
        for (code, limit) in [("jolt", 1.6), ("jump", 0.05), ("zoom", 2.2), ("dive", 4.2), ("turn", 12), ("tip", 37), ("landing", 5)] {
            #expect(film[code] ?? .infinity <= limit, "\(code)")
        }
        #expect(film["empty"] == 0 && film["near_home"] == 0 && film["unseen"] == 0 && film["back"] == 0, "\(film)")
        #expect(film["seconds"] ?? 0 > 20 && film["shortest"] ?? 0 > 2, "\(film)")
        // No side place here, so the way without a photo is the way between two landings; its places lie 80 to 232 km apart.
        #expect(film["passed"] == 0 && film["no_photo"] == film["longest_way"] && (80...240).contains(film["no_photo_km"] ?? 0), "\(film)")
    }

    /// Faults of the camera: a picture that stands 3 % of its width beside its neighbours, one that turns, one that tips, one that is nowhere.
    @Test func plantedFaultsOfTheCameraAreSeen() async throws {
        let film = try await Self.oneFilm(), flight = film.flight
        let clean = FilmMoves(film, trip: 0, home: nil).values
        let leg = try #require(flight.shots.lazy.compactMap { shot -> FilmFlight? in
            if case .flight(let leg) = shot.shot, leg.start > 1, leg.role != .rise { leg } else { nil }
        }.first)
        let time = ((leg.start + leg.duration / 2) * 60).rounded() / 60
        func planted(_ change: @escaping (inout FilmCamera) -> Void) -> [String: Double] {
            FilmMoves(film, trip: 0, home: nil) { at in
                var camera = flight.camera(at: at)
                if abs(at - time) < 0.001 { change(&camera) }
                return camera
            }.values
        }
        let beside = planted {
            let north = $0.distance * FilmLens.extentPerDistance * 0.03 / 111_195
            $0.center = GeoCoordinate(latitude: $0.center.latitude + north, longitude: $0.center.longitude)
        }
        #expect(clean["jolt"]! < 1.6 && beside["jolt"]! > 1.6 && abs(beside["jolt_at"]! - time) < 0.05, "\(clean["jolt"]!) \(beside["jolt"]!)")
        #expect(clean["turn"]! < 12 && planted { $0.heading += 1 }["turn"]! > 50)
        #expect(clean["tip"]! < 37 && planted { $0.pitch = max(0, $0.pitch - 2) }["tip"]! > 100)
        #expect(clean["lost"] == nil && planted { $0.distance = .nan }["lost"] != nil)
    }

    /// Faults of the plan: a place with no photo, today's home at one of its places.
    @Test func plantedFaultsOfThePlanAreSeen() async throws {
        let film = try await Self.oneFilm(), stop = try #require(film.flight.stops.last)
        #expect(FilmMoves(film, trip: 0, home: GeoCoordinate(latitude: 48, longitude: 11)).values["near_home"] == 0)
        #expect(try #require(FilmMoves(film, trip: 0, home: stop.coordinate).values["near_home"]) > 0)
    }
}
