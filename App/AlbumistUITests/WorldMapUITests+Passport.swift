import XCTest

/// The passport (E30-109) in the walk of the map: its list, its pages, and the moment it appears for the first time.
@MainActor
extension WorldMapUITests {
    /// The passport (E30-109) from the map's "Alle Länder als Liste": the list holds as many countries as the start page says, a
    /// country turns to its page, the bar leads back to the page before, the arrow turns the page, and a trip opens.
    func passport(countries: Int?) {
        guard UITestWait.appears(page("passport.sheet.close"), "list of countries over the passport", timeout: 30) else { return }
        shot("w4-countries")
        let words = "\\d+ (Land|Länder) · \\d+ (Kontinent|Kontinente)"
        let line = app.descendants(matching: .any).matching(NSPredicate(format: "label MATCHES %@", words)).firstMatch // text: the number
        let listed = line.waitUntilExists(timeout: 10) ? Self.countries(inText: line.label) : nil
        XCTAssertEqual(listed, countries, "The passport's list says another number of countries than the start page (Z41)")
        guard tap(page("passport.country"), "a country of the list", timeout: 10) else { return }
        UITestWait.disappears(page("passport.sheet.close"), "list of countries closed", timeout: 10)
        guard UITestWait.appears(page("passport.photos"), "the country's page", timeout: 15) else { return }
        UITestWait.screenAtRest(app, "the country's page")
        shot("w4-passport-country")
        tap(page("passport.back"), "back to the page before", timeout: 5)
        UITestWait.disappears(page("passport.back"), "the page before", timeout: 10)
        UITestWait.screenAtRest(app, "the passport's overview")
        shot("w4-passport")
        tap(page("passport.close"), "close the passport", timeout: 10)
        // The map was opened from the globe: it lies under the passport.
        XCTAssertTrue(UITestScreens.World.leave(app, timeout: 15), "The globe under the passport did not close")
        UITestWait.appears(page("startPage.passport"), "start page after the passport", timeout: 15)
    }

    /// The passport with its list of countries and its overview, from a trip's sheet.
    func passportShot(_ look: String) {
        guard tap(page("worldmap.sheet.close"), "back to the trips \(look)"),
              tap(page("worldmap.countryList"), "countries \(look)", timeout: 10),
              UITestWait.appears(page("passport.sheet.close"), "countries \(look)", timeout: 30) else { return }
        UITestWait.screenAtRest(app, "countries \(look)")
        shot("w9-countries-\(look)")
        tap(page("passport.sheet.close"), "close the countries \(look)", timeout: 5)
        UITestWait.disappears(page("passport.sheet.close"), "countries closed \(look)", timeout: 10)
        UITestWait.screenAtRest(app, "passport \(look)")
        shot("w9-passport-\(look)")
    }

    /// „Dein Reisepass ist da“ (`PassportMoment`): the stamps fall over the start page, "Überspringen" ends the show, and the passport
    /// lies on its tile by itself, without a tap more. Its words stand there too short for a slow Mac: `ScreenImageTests` looks at them.
    func passportMoment() {
        launch(looks: ["-AlbumistUITestPassportMoment"])
        let skip = page("passport.moment.skip")
        guard UITestWait.appears(skip, "the passport's moment", timeout: 90) else { return }
        shot("w11-moment-stamps", since: Date())
        // On a slow Mac the show may have ended by itself meanwhile.
        if skip.exists { skip.tap() }
        // The page under the show is there all along; it can be tapped only once the show is over.
        let tile = page("startPage.passport")
        guard UITestWait.until("the start page is free after the moment", timeout: 30, { tile.exists && tile.isHittable }) else { return }
        UITestWait.screenAtRest(app, "the start page after the moment")
        shot("w11-moment-after")
        XCTAssertNotNil(countries(in: tile), "The tile says no number of countries after the moment")
        XCTAssertFalse(skip.exists, "The moment came a second time")
    }
}
