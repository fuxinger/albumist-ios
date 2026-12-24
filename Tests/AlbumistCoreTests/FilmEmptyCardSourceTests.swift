import Foundation
import Testing
import AlbumistTestSupport

/// How the app keeps to `FilmPhotoArrivals`: no card of the trip film opens without a photo on it (Z569).
@Suite struct FilmEmptyCardSourceTests {
    private static func code(_ file: String) throws -> String {
        AppSource.code(try AppSource.read("App/Albumist/Map/World/Film/\(file)"))
    }

    @Test func aCardAsksForItsPhotoAsItOpens() throws {
        let frame = try Self.code("FilmPlayer+Frame.swift")
        #expect(frame.contains("let shown = opensCard(photo.stop)"))
        #expect(frame.contains("let isBare = shown == .nothing && flight.edition == .journey && !flight.calm"))
        #expect(frame.contains("let fans = isBare || flight.fans("))
        #expect(frame.contains("if let card, card.stop != postcard?.stop { opensCard(card.stop) }"))
    }

    @Test func itsPhotoGoesBeforeTheOthers() throws {
        let pictures = try Self.code("FilmPictures.swift"), cut = try Self.code("FilmPictureCut.swift")
        #expect(pictures.contains("first: true"))
        #expect(pictures.contains("guard arrivals.isWorkedOut(stop, at: CACurrentMediaTime()) else {"))
        #expect(cut.contains("await acquire(first: first)") && cut.contains("FilmWorkLine<"))
        for file in ["FilmPictures+Buffer.swift", "FilmPictures+Arrivals.swift"] {
            #expect(try !Self.code(file).contains("first: true"), "\(file): only a card's own photo goes first")
        }
    }

    @Test func noPrintIsDrawnEmpty() throws {
        let postcard = try Self.code("FilmPostcardLayer.swift")
        #expect(!postcard.contains("FilmStyle.cover"))
        #expect(postcard.contains("let image = player.pictures.whole[card.stop] ?? player.pictures.large[card.stop] {"))
        #expect(try Self.code("FilmStopFanLayer.swift").contains("} else if count == 0 {"))
    }
}
