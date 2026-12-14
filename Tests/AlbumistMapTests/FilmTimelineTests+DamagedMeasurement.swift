import Foundation
import Testing
@testable import AlbumistCore
@testable import AlbumistMap

/// What the report says about how the film played (`FilmMeasurement`), when what the iPhone kept is damaged.
extension FilmTimelineTests {
    /// BEFUNDE Z84, second review: the measurement is kept on the iPhone, and a damaged one (a played time of next to
    /// nothing) neither stops the diagnostic report nor ends the app, as an `Int(_:)` of a rate beyond `Int` would.
    @Test("A damaged measurement kept on the iPhone neither stops the report nor ends the app")
    func aDamagedMeasurementStillReads() throws {
        var measured = FilmMeasurement(stops: 2, calm: false, length: 30)
        measured.frame(at: 0, part: .flight)
        measured.frame(at: 1.0 / 60, part: .flight)
        var stored = try #require(try JSONSerialization.jsonObject(with: JSONEncoder().encode(measured)) as? [String: Any])
        stored["played"] = 1e-300
        var parts = try #require(stored["parts"] as? [String: Any])
        var flight = try #require(parts["flight"] as? [String: Any])
        flight["played"] = 1e-300
        parts["flight"] = flight
        stored["parts"] = parts
        let damaged = try JSONDecoder().decode(FilmMeasurement.self, from: JSONSerialization.data(withJSONObject: stored))
        #expect(damaged.lines[1].contains("not the map's own drawing), ? a second of 60 allowed"), "\(damaged.lines[1])")
        #expect(damaged.lines[4].contains("flight ? a second, hitches 0"), "\(damaged.lines[4])")
        // Valid times read as before.
        #expect(measured.lines[1].contains("not the map's own drawing), 60 a second of 60 allowed"), "\(measured.lines[1])")
    }
}
