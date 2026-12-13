import Foundation
import Testing
import AlbumistTestSupport

@Suite("Film opening: paper glide slowly condition")
struct FilmPaperGlideSourceTests {
    @Test func glidesSlowlyWhilePaperStandsWhole() throws {
        let player = AppSource.code(try AppSource.read("App/Albumist/Map/World/Film/FilmPlayer.swift"))
        #expect(player.contains("slowly: opening.paper >= 0.999"))
        #expect(!player.contains("slowly: (frame.opening?.paper ?? 1) <= 0"))
    }
}
