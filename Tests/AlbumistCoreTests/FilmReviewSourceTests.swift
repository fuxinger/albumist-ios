import Foundation
import Testing
import AlbumistTestSupport

/// Film review of 4.12.2026 (review branch): each test reproduces a finding the independent review confirmed on the film
/// demo (e1c108d, 33061f5), read from the app's source as `WorldMapPhotosSourceTests` does (the app is not built on Linux).
/// Each one was red before the commit that brought its change and is green with it.
@Suite("Film review 4.12.2026: the app's source")
struct FilmReviewSourceTests {
    static let film = "App/Albumist/Map/World/Film/"

    static func code(_ file: String) throws -> String {
        AppSource.code(try AppSource.read(film + file))
    }

    /// P03 (App Review 2.1): the closing titles never offer a button that does nothing („Album ansehen“ as `Button {}`).
    @Test func theClosingTitlesHaveNoButtonWithoutAction() throws {
        let titles = try Self.code("FilmTitles.swift").filter { !$0.isWhitespace }
        #expect(!titles.contains("Button{}label:"), "„Album ansehen“ is a button without an action")
        #expect(!titles.contains("Button(action:{})"))
    }
}
