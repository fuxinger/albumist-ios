import Foundation
import Testing
import AlbumistCore
import AlbumistTestSupport

/// A148: the export of the boundary panel on small cases written here, so that every run checks how it reads the
/// panel's fields and what it writes (the panel itself lives in the research repo and runs only with its folder).
extension BoundaryPanelExportTests {
    /// A home at 20° N 10° E with a photo every four days for more than five weeks (`HabitualArea.livingDays`) and on five days
    /// afterwards, and `away` photos an hour apart on 15 January, 1,100 km north. Field names and values as `a141-boundary-input/1` writes them.
    static func input(away: Int, extra: String = "", subtypes: String = "[]") throws -> Input {
        func photo(_ id: String, _ time: String, lat: Int, city: String) -> String {
            """
            {"captured_at": "\(time)", "excluded": false, "id": "\(id)", "ignored": false, "kind": "photo", \
            "location": {"city": \(city), "country": "s-land1", "lat": \(lat), "lon": 10}, "offset_minutes": 0, \
            "subtypes": \(subtypes)\(extra)}
            """
        }
        func early(_ number: Int) -> String {
            RandomLibraryTests.iso(Fixture.date("2023-11-28").addingTimeInterval(Double(number * 4) * 86_400)) + "T12:00:00Z"
        }
        let home = (1...10).map { photo("s-h\($0)", early($0), lat: 20, city: "\"s-home\"") }
            + (20...24).map { photo("s-h\($0)", "2024-01-\($0)T12:00:00Z", lat: 20, city: "\"s-home\"") }
        let trip = (0..<away).map { photo("s-t\($0)", String(format: "2024-01-15T%02d:00:00Z", 10 + $0), lat: 30, city: "null") }
        let bursts = (homeIDs + (0..<away).map { "s-t\($0)" }).map { "\"\($0)\": null" }.joined(separator: ", ")
        let json = """
            {"albums": [], "assets": [\((home + trip).joined(separator: ", "))], "burst_ids": {\(bursts)}, "data_class": "synthetic", \
            "schema": "a141-boundary-input/1", "settings": {"cities": false, "home_album": false, "main_areas": ["trips"], \
            "months": false, "scope_year": null, "trips": true}, "test_clock": "2025-01-01T00:00:00Z"}
            """
        return try decode(Input.self, Data(json.utf8))
    }

    static func actions(confirmed: Bool) throws -> Actions {
        let home = confirmed ? #"{"city": "s-home", "country": "s-land1", "lat": 20, "lon": 10}"# : ""
        let json = #"{"actions": [], "confirmed_home_locations": [\#(home)], "data_class": "synthetic", "schema": "a141-boundary-actions/1"}"#
        return try decode(Actions.self, Data(json.utf8))
    }

    static let homeIDs = ((1...10).map { "s-h\($0)" } + (20...24).map { "s-h\($0)" }).sorted()

    @Test(arguments: [false, true])
    func fiveShotsAwayAreOneTripAndHomeStaysHome(confirmed: Bool) throws {
        let observation = try Self.observation(try Self.input(away: 5), try Self.actions(confirmed: confirmed),
                                               commit: String(repeating: "a", count: 40), fixture: String(repeating: "b", count: 64))
        #expect(observation.coreTrips == [(0..<5).map { "s-t\($0)" }])
        #expect(observation.homeIDs == Self.homeIDs)
    }

    @Test func fourShotsAwayAreNoTrip() throws {
        let observation = try Self.observation(try Self.input(away: 4), try Self.actions(confirmed: true),
                                               commit: String(repeating: "a", count: 40), fixture: String(repeating: "b", count: 64))
        #expect(observation.coreTrips.isEmpty)
        #expect(observation.homeIDs == Self.homeIDs)
    }

    /// A field this export cannot give the app is refused, never dropped: the case then has no export at all.
    @Test func fieldsTheAppCannotGetAreRefused() throws {
        let refused: [Input] = [
            try Self.input(away: 5, subtypes: #"["panorama"]"#),
            try Self.input(away: 5).with { $0.assets[0].excluded = true },
            try Self.input(away: 5).with { $0.assets[0].kind = "document" },
            try Self.input(away: 5).with { $0.assets[0].capturedAt = "15.01.2024" },
            try Self.input(away: 5).with { $0.schema = "a141-boundary-input/2" },
        ]
        for input in refused {
            #expect(throws: PanelError.self) { try Self.assets(input) }
        }
    }

    /// The written file: exactly the keys of `a148-core-observation/1`, suggestions `null`, nothing else.
    @Test func theFileHoldsTheObservationAndNothingElse() throws {
        let observation = try Self.observation(try Self.input(away: 5), try Self.actions(confirmed: false),
                                               commit: String(repeating: "a", count: 40), fixture: String(repeating: "b", count: 64))
        let object = try #require(try JSONSerialization.jsonObject(with: try observation.json()) as? [String: Any])
        #expect(Set(object.keys) == ["schema", "data_class", "app_commit", "fixture_sha256", "core_trips", "home_ids",
                                     "trip_proposals", "place_proposals"])
        #expect(object["schema"] as? String == "a148-core-observation/1")
        #expect(object["trip_proposals"] is NSNull && object["place_proposals"] is NSNull)
        #expect(object["core_trips"] as? [[String]] == [(0..<5).map { "s-t\($0)" }])
    }
}

extension BoundaryPanelExportTests.Input {
    func with(_ change: (inout Self) -> Void) -> Self {
        var copy = self
        change(&copy)
        return copy
    }
}
