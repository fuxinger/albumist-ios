import Foundation
import Testing
import AlbumistTestSupport

/// "Nochmal" at the end of a trip's film plays all of it again, with the whole album (E30-147; Fuchs 24.12.2026: „Wie spiele ich
/// nochmal das volle Reise Video“): the album's beginning asks `TravelBookSeen` right after the tap, so the trip is forgotten before
/// the next film is asked for. "Film abspielen" still begins short the second time.
@Suite("Trip film: played again with the whole album")
struct FilmAgainSourceTests {
    private static let film = "App/Albumist/Map/World/Film/"
    private static func code(_ name: String) throws -> String { AppSource.code(try AppSource.read(film + name)) }

    @Test func nochmalForgetsTheTripBeforeTheNextFilm() throws {
        let view = try Self.code("TripFlightView.swift")
        let again = try #require(AppSource.body(of: "private func again()", in: view))
        let forgets = try #require(again.range(of: "TravelBookSeen.forget(trip)")), next = try #require(again.range(of: "onAgain()"))
        #expect(again.contains("if let trip = request.tripID"))
        #expect(forgets.lowerBound < next.lowerBound)
        // Only "Nochmal": closing the film keeps the short one for the next time.
        #expect(view.components(separatedBy: "TravelBookSeen.forget").count == 2)
        #expect(view.contains("onAgain: again, stage: request.stage)"))
    }

    @Test func aTripSeenBeginsShortAndAForgottenOneLong() throws {
        let beginning = try Self.code("Book/TravelBookBeginning.swift")
        #expect(beginning.contains("let isSeen = request.tripID.map(TravelBookSeen.contains) ?? false"))
        #expect(beginning.contains("version: isSeen ? .short : .long"))
    }
}
