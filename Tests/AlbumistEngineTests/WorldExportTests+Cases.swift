import Foundation
import Testing
@testable import AlbumistEngine
import AlbumistCore
import AlbumistTestSupport

/// The world export on small libraries written here, so that every run checks how it reads the format and what it
/// writes (the worlds themselves live in the research repo and run only with their folder).
extension WorldExportTests {
    /// Home at 48° N 11° E (named), one photo a day from 1 June to 10 July (more than `HabitualArea.livingDays`) but for the trip;
    /// `away` photos on 4 and 5 June at 41° N 12° E, with a name or without one (and the zone the place lookup tells, if `zone`); one photo ignored and one
    /// left out of the analysis, both at home.
    static func library(away: Int = 10, named: Bool = false, zone: String? = nil, extra: String = "",
                        settings: String? = nil) throws -> Library {
        func photo(_ id: String, _ time: String, _ place: String, ignored: Bool = false, excluded: Bool = false) -> String {
            """
            {"captured_at": "\(time)", "excluded": \(excluded), "id": "\(id)", "ignored": \(ignored), "kind": "photo", \
            "location": \(place), "offset_minutes": 0, "subtypes": []\(extra)}
            """
        }
        let home = #"{"city": "s-home", "country": "s-land1", "lat": 48.0, "lon": 11.0}"#
        let told = zone.map { #", "timezone": "\#($0)""# } ?? ""
        let awayPlace = named ? #"{"city": "s-away", "country": "s-land2", "lat": 41.0, "lon": 12.0\#(told)}"#
            : #"{"city": null, "country": null, "lat": 41.0, "lon": 12.0\#(told)}"#
        func date(_ day: Int) -> String { RandomLibraryTests.iso(Fixture.date("2024-05-31").addingTimeInterval(Double(day) * 86_400)) }
        let photos = homeDays.map { photo(String(format: "s-h%02d", $0), date($0) + "T09:00:00Z", home) }
            + [photo("s-i0", "2024-06-01T10:00:00Z", home, ignored: true), photo("s-x0", "2024-06-01T11:00:00Z", home, excluded: true)]
            + (0..<away).map { photo(String(format: "s-t%02d", $0), String(format: "2024-06-%02dT%02d:00:00Z", 4 + $0 / 5, 8 + $0 % 5), awayPlace) }
        let switches = settings ?? #"{"cities": false, "home_album": false, "main_areas": ["trips"], "months": false, "scope_year": null, "trips": true}"#
        let json = """
            {"albums": [], "assets": [\(photos.joined(separator: ", "))], "calendar": "gregorian", "data_class": "synthetic", \
            "provenance": {}, "schema": "a137-library/1", "settings": \(switches), "truth": {}}
            """
        return try decode(Library.self, Data(json.utf8))
    }

    static let tripIDs = (0..<10).map { String(format: "s-t%02d", $0) }
    static let homeDays = Array(1...3) + Array(6...40)

    @Test(arguments: [false, true])
    func tenShotsAwayAreOneTripNamedOrNot(named: Bool) async throws {
        let observed = try await Self.observe(try Self.library(named: named), home: nil)
        #expect(observed.coreTrips() == [Self.tripIDs])
        #expect(observed.proposals.filter { $0.kind == .trip }.map { observed.ids($0.assetIDs) } == [Self.tripIDs])
        // The app asked for the trip's place and got exactly the library's answer: a name, or none.
        let away = observed.lookups.filter { $0.coordinate == GeoCoordinate(latitude: 41, longitude: 12) }
        #expect(!away.isEmpty && away.allSatisfy { $0.known && ($0.answer?.locality == (named ? "s-away" : nil)) })
        #expect(observed.overridden(.ignoreAsset) == [AssetID("s-i0")])
        #expect(observed.overridden(.excludeFromAnalysis) == [AssetID("s-x0")])
        let homeIDs = Self.homeDays.map { String(format: "s-h%02d", $0) }
        #expect(observed.ids(observed.inventory) == (homeIDs + ["s-i0", "s-x0"] + Self.tripIDs).sorted())
    }

    /// A photo at the airport of home on the way out belongs to the trip and to home (E30-91, R4): the file names it, so that
    /// the harness tells it from a photo that is in two places by mistake. So it does with one of a day at home, which is in
    /// no trip.
    @Test func thePhotosAtTheAirportOfHomeAreNamed() async throws {
        var library = try Self.library(named: true)
        for index in library.assets.indices where library.assets[index].location?.lat == 48 {
            library.assets[index].location?.lat = 48.1374
            library.assets[index].location?.lon = 11.5755
        }
        for (id, time) in [("s-f0", "2024-06-03T17:00:00Z"), ("s-f1", "2024-06-15T12:00:00Z")] {
            var photo = try #require(library.assets.first { $0.id == "s-h01" })
            (photo.id, photo.capturedAt) = (id, time)
            photo.location?.lat = 48.3538
            photo.location?.lon = 11.7861
            library.assets.append(photo)
        }
        let observed = try await Self.observe(library, home: nil)
        #expect(observed.coreTrips() == [["s-f0"] + Self.tripIDs])
        #expect(observed.homeAtAnAirport() == ["s-f0", "s-f1"])
        #expect(observed.ids(observed.facts.filter(\.atHome).map(\.id)).filter { $0.hasPrefix("s-f") } == ["s-f0", "s-f1"])
    }

    /// A place whose lookup tells its zone is read on that zone's clock, as on the iPhone: 12:00 UTC on 4 June is already
    /// 5 June at UTC+14 (Kiritimati), but still 4 June on the country's clock the app takes without it.
    @Test func aPlaceThatTellsItsZoneSetsTheDay() async throws {
        let told = try await Self.observe(try Self.library(named: true, zone: "Pacific/Kiritimati"), home: nil)
        let untold = try await Self.observe(try Self.library(named: true), home: nil)
        #expect(told.localDays()["s-t04"] == "2024-06-05")
        #expect(untold.localDays()["s-t04"] == "2024-06-04")
        #expect(told.lookups.contains { $0.answer?.timeZoneIdentifier == "Pacific/Kiritimati" })
    }

    @Test func aConfirmedHomeIsTheUsersHome() async throws {
        let home = Location(lat: 48, lon: 11, city: "s-home", country: "s-land1")
        let observed = try await Self.observe(try Self.library(), home: home)
        #expect(observed.home.currentMode == .confirmed)
        #expect(observed.coreTrips() == [Self.tripIDs])
    }

    /// A field this export cannot give the app is refused, never dropped: the case then has no export at all.
    @Test func fieldsTheAppCannotGetAreRefused() async throws {
        let refused: [Library] = [
            try Self.library().with { $0.assets[0].subtypes = ["panorama"] },
            try Self.library().with { $0.assets[0].kind = "document" },
            try Self.library().with { $0.assets[0].capturedAt = "1.6.2024" },
            try Self.library().with { $0.assets[1].id = $0.assets[0].id },
            try Self.library().with { $0.schema = "a137-library/2" },
            try Self.library().with { $0.albums = [Album(id: "s-u0", owner: "user", members: ["s-unknown"])] },
            try Self.library().with { $0.settings.mainAreas = ["other"] },
            try Self.library().with { $0.assets[1].location?.city = "s-elsewhere" },
        ]
        for library in refused {
            await #expect(throws: WorldError.self) { _ = try await Self.observe(library, home: nil) }
        }
    }

    /// The written file: the observation's keys, the result `a137-result/1` with null where the app says nothing.
    @Test func theFileHoldsTheObservation() async throws {
        let observed = try await Self.observe(try Self.library(named: true), home: nil)
        let row = Row(case: "c", fixture: "f", fixtureSha256: String(repeating: "b", count: 64), confirmedHome: nil)
        let data = try observed.json(row: row, commit: String(repeating: "a", count: 40))
        let object = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        #expect(Set(object.keys) == ["schema", "data_class", "app_commit", "case", "fixture_sha256", "base", "run", "home", "core_trips",
                                     "home_ids", "home_airport_ids", "proposals", "lookups", "local_days", "all_ids", "questions", "evaluation_clock",
                                     "bursts_sha256", "night", "rules"])
        #expect(object["bursts_sha256"] is NSNull && object["night"] is NSNull && object["rules"] is NSNull)
        #expect(object["evaluation_clock"] as? String == "2026-12-17T00:00:00Z")
        let base = try #require(object["base"] as? [String: Any])
        #expect(base["schema"] as? String == "a137-result/1" && base["producer"] as? String == "swift")
        let trips = try #require(base["trips"] as? [[String: Any]])
        #expect(trips.count == 1 && trips[0]["start"] as? String == "2024-06-04" && trips[0]["end"] as? String == "2024-06-05")
        let counts = try #require(base["counts"] as? [String: Any])
        #expect(counts["ring_total"] is NSNull && counts["excluded"] as? Int == 1 && counts["ignored"] as? Int == 1)
    }
}

extension WorldExportTests {
    /// Five shots away are a trip of their own (R2, E30-58), but a burst counts once: with three of them one burst, as
    /// the bursts file says, they are three shots and no trip album (the app trusts the burst as Photos tells it).
    @Test func aBurstFromTheBurstsFileCountsOnce() async throws {
        let library = try Self.library(away: 5)
        let ids = (0..<5).map { String(format: "s-t%02d", $0) }
        let bursts = Dictionary(uniqueKeysWithValues: library.assets.map { ($0.id, ids.prefix(3).contains($0.id) ? "s-b0" : nil) })
        let row = Row(case: "c", fixture: "f", fixtureSha256: String(repeating: "c", count: 64), confirmedHome: nil,
                      bursts: "f.bursts", burstsSha256: String(repeating: "d", count: 64))
        let file = try JSONSerialization.data(withJSONObject: [
            "schema": "a141-burst-observations/1", "library_sha256": row.fixtureSha256,
            "burst_ids": bursts.mapValues { $0 ?? NSNull() as Any },
        ])
        let read = try Self.bursts(file, row: row, library: library)
        #expect(read == Dictionary(uniqueKeysWithValues: ids.prefix(3).map { ($0, "s-b0") }))
        let single = try await Self.observe(library, home: nil)
        let burst = try await Self.observe(library, home: nil, bursts: read)
        #expect(single.proposals.filter { $0.kind == .trip }.map { single.ids($0.assetIDs) } == [ids])
        #expect(burst.proposals.filter { $0.kind == .trip }.isEmpty)
        #expect(burst.coreTrips() == single.coreTrips())
        let written = try JSONSerialization.jsonObject(with: try burst.json(row: row, commit: String(repeating: "a", count: 40)))
        #expect((written as? [String: Any])?["bursts_sha256"] as? String == row.burstsSha256)
    }

    /// A bursts file only ever meets its own library: another library's, or one that leaves out a photo or names an
    /// unknown one, is refused.
    @Test func aBurstsFileMustFitItsLibrary() throws {
        let library = try Self.library(away: 5)
        let row = Row(case: "c", fixture: "f", fixtureSha256: String(repeating: "c", count: 64), confirmedHome: nil,
                      bursts: "f.bursts", burstsSha256: String(repeating: "d", count: 64))
        func file(_ sha: String = String(repeating: "c", count: 64), schema: String = "a141-burst-observations/1",
                  ids: [String]) throws -> Data {
            try JSONSerialization.data(withJSONObject: [
                "schema": schema, "library_sha256": sha, "burst_ids": Dictionary(uniqueKeysWithValues: ids.map { ($0, NSNull()) }),
            ])
        }
        let all = library.assets.map(\.id)
        #expect(try Self.bursts(try file(ids: all), row: row, library: library).isEmpty)
        for refused in [try file(String(repeating: "e", count: 64), ids: all), try file(schema: "a141-burst-observations/2", ids: all),
                        try file(ids: Array(all.dropLast())), try file(ids: all + ["s-unknown"])] {
            #expect(throws: WorldError.self) { _ = try Self.bursts(refused, row: row, library: library) }
        }
    }
}

extension WorldExportTests.Library {
    func with(_ change: (inout Self) -> Void) -> Self {
        var copy = self
        change(&copy)
        return copy
    }
}

extension WorldExportTests {
    /// The app asks for at most 40 places a minute (`RequestThrottle.apple`), and the first analysis does not wait for
    /// more while the user watches: the rest stay open (and their photos on the country's clock) until the night's
    /// refinement, which waits for the limit. YFCC run app-1b (17.12.2026): every one of the 196 real timelines with
    /// photos the check missed had places still open after the first analysis; `night` shows what the night leaves.
    @Test func placesBeyondTheLimitWaitForTheNight() async throws {
        let library = try Self.library(away: 60).with { library in
            for index in library.assets.indices where library.assets[index].id.hasPrefix("s-t") {
                let number = Int(library.assets[index].id.dropFirst(3)) ?? 0
                library.assets[index].location = Location(lat: 40 + Double(number) / 10, lon: 12,
                                                          city: String(format: "s-ort%02d", number), country: "s-land2")
            }
        }
        let observed = try await Self.observe(library, home: nil, night: true)
        #expect(observed.report.onlineRequests == RequestThrottle.apple.maxRequests)
        #expect(observed.report.placesPendingOnline > 0)
        let night = try #require(observed.night)
        #expect(night.report.placesPendingOnline == 0 && night.report.onlineRequests > 0)
        let row = Row(case: "c", fixture: "f", fixtureSha256: String(repeating: "b", count: 64), confirmedHome: nil)
        let object = try JSONSerialization.jsonObject(with: try observed.json(row: row, commit: String(repeating: "a", count: 40)))
        let written = try #require((object as? [String: Any])?["night"] as? [String: Any])
        #expect(Set(written.keys) == ["run", "local_days", "core_trips"])
        #expect((written["run"] as? [String: Any])?["places_pending_online"] as? Int == 0)
        #expect((written["local_days"] as? [String: String])?.count == observed.localDays().count)
    }
}
