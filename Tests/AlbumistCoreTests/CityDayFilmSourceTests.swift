import Foundation
import Testing
import AlbumistTestSupport
@testable import AlbumistCore

/// The city film „Ein Tag in deinem Leben" (film review 4.12.2026, probe 1; decision 8) in the app, read from its source
/// (the app is not built on Linux; the film itself is tested in `CityDayFilmTests`). Mac runs 47419826198 and 48962588107:
/// the day page's town stood under the clock and the island, because the window's safe area was read by a reader that
/// itself ignored it, and such a reader reads it as none. Test gap: nothing read where the film takes its safe area.
extension WorldMapFilmSourceTests {
    @Test func theCityFilmReadsTheSafeAreaInsideItAndOnlyItsStageCoversIt() throws {
        let view = AppSource.code(try AppSource.read("App/Albumist/Map/World/Film/CityDayFilmView.swift"))
        let body = try #require(AppSource.body(of: "var body: some View", in: view)).filter { !$0.isWhitespace }
        // The reader that reads the insets stays inside the safe area; the stage under it covers the whole screen.
        #expect(body.contains("GeometryReader{outerinletinsets=outer.safeAreaInsets"))
        #expect(body.contains(".background(Color.black).ignoresSafeArea()}") && body.contains(".onAppear{startPlayer()}"))
        #expect(!body.contains("}.ignoresSafeArea().onAppear"))
        // The page sets its words under the clock and the island, and its buttons over the home indicator.
        #expect(view.contains("let topInset = max(insets.top + 28, 56)") && view.contains(".padding(.top, topInset)"))
        #expect(view.contains(".padding(.bottom, max(insets.bottom, 16) + 16)"))
    }
}
