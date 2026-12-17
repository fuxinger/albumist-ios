import Foundation
import Testing
@testable import AlbumistEngine
import AlbumistCore
import AlbumistTestSupport

/// The home export on one small library in every test run, so a change in the app cannot break it unseen (the worlds
/// themselves live in the research repo and run only with their folder).
extension HomeWorldExportTests {
    /// 2022 with a photo every evening: at home in s-old until the end of May, in s-new from 1 June, and four days back
    /// in s-old in October with three photos a day (`s-visit-00` … `s-visit-11`).
    static func moveLibrary() throws -> WorldExportTests.Library {
        func photo(_ id: String, _ time: String, _ place: String) -> String {
            #"{"captured_at": "\#(time)", "excluded": false, "id": "\#(id)", "ignored": false, "kind": "photo", "#
                + #""location": \#(place), "offset_minutes": 0, "subtypes": []}"#
        }
        let old = #"{"city": "s-old", "country": "s-land1", "lat": 48.0, "lon": 11.0}"#
        let new = #"{"city": "s-new", "country": "s-land2", "lat": 41.0, "lon": 12.0}"#
        let day = ISO8601DateFormatter()
        day.formatOptions = [.withFullDate]
        var photos: [String] = []
        for offset in 0..<365 {
            let date = Date(timeIntervalSince1970: 1_640_995_200 + TimeInterval(offset) * 86_400)
            let text = day.string(from: date)
            if ("2022-10-10"..."2022-10-13").contains(text) { continue }
            photos.append(photo(String(format: "s-res-%03d", offset), text + "T18:00:00Z", text < "2022-06-01" ? old : new))
        }
        for index in 0..<12 {
            photos.append(photo(String(format: "s-visit-%02d", index), String(format: "2022-10-%02dT%02d:00:00Z", 10 + index / 3, 9 + 3 * (index % 3)), old))
        }
        let json = """
            {"albums": [], "assets": [\(photos.joined(separator: ", "))], "calendar": "gregorian", "data_class": "synthetic", \
            "provenance": {}, "schema": "a137-library/1", "settings": {"cities": true, "home_album": false, \
            "main_areas": ["trips", "cities"], "months": false, "scope_year": null, "trips": true}, "truth": {}}
            """
        return try WorldExportTests.decode(WorldExportTests.Library.self, Data(json.utf8))
    }

    static func checkRow(city: String = "s-new") -> Row {
        Row(case: "check", fixture: "check", fixtureSha256: String(repeating: "0", count: 64), steps: [
            Step(step: "offer", action: "offer", city: nil, from: nil),
            Step(step: "confirm", action: "confirm", city: city, from: "2022-06-01"),
            Step(step: "settled", action: "settle", city: nil, from: nil),
        ])
    }

    @Test func aMoveTheUserConfirmsIsTraced() async throws {
        let library = try Self.moveLibrary()
        let trace = try await Self.trace(library, row: Self.checkRow(), clock: WorldExportTests.defaultClock)
        #expect(trace.compactMap { $0["step"] as? String } == ["offer", "confirm", "settled"])
        #expect(trace[0]["offer"] as? [String] == ["s-new", "2022-06"])
        #expect(trace[1]["confirmed"] as? [String] == ["s-new", "2022-06"])
        let settled = trace[2]
        let visit = (0..<12).map { String(format: "s-visit-%02d", $0) }
        #expect(settled["trips"] as? [[String]] == [visit])
        #expect(settled["effective_from"] as? [String] == ["s-new", "2022-06"])
        #expect(settled["home_mode"] as? String == "confirmed")
        let all = library.assets.map(\.id).sorted()
        #expect(settled["all_ids"] as? [String] == all)
        #expect(settled["home_ids"] as? [String] == all.filter { !visit.contains($0) })
        #expect(trace.allSatisfy { $0["fixture_sha256"] as? String == String(repeating: "0", count: 64) })
    }

    @Test func aTownTheLibraryDoesNotHaveIsRefused() async throws {
        let library = try Self.moveLibrary()
        await #expect(throws: Refused.self) {
            try await Self.trace(library, row: Self.checkRow(city: "s-nowhere"), clock: WorldExportTests.defaultClock)
        }
    }
}
