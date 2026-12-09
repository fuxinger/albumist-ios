import XCTest

/// Apple's logo and its legal link on the map, and the number of countries the sheet says (Z41, Z42).
extension WorldMapUITests {
    /// Apple's map must show its legal link ("Rechtliches") where people can tap it: Apple's licence for maps forbids
    /// covering it, and it is a reason to reject the app (review R-08, 30.11.2026). Z42: the sheet under the map covered
    /// it (run 46638044682: "found false", the logo cut to "Ka…" at the sheet's edge). The map keeps the low sheet's
    /// height free at its bottom since 9.12.2026 (`WorldMapView.legalPadding`): hard now.
    func mapLegalLink() {
        let legal = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label CONTAINS[c] 'Rechtliches' OR label CONTAINS[c] 'Legal'")).firstMatch // text: Apple's link
        let found = legal.waitUntilExists(timeout: 5)
        let tappable = found && legal.isHittable
        print(tappable ? "UI_STEP_OK map legal link tappable" : "UI_STEP_MISSING map legal link tappable (R-08, found \(found))")
        // Read from a snapshot: `frame` of a link that went away in between would fail the test (second review A82).
        if found, let snapshot = try? legal.snapshot() {
            print("MAP_LEGAL frame \(snapshot.frame) window \(app.windows.firstMatch.frame)")
        }
        XCTAssertTrue(tappable, "Apple's legal link on the map is covered or missing (Z42, found \(found))")
    }

    /// The number of countries an element's text says ("12 Länder"), nil without one.
    func countries(in element: XCUIElement) -> Int? {
        guard element.waitUntilExists(timeout: 30) else { return nil }
        return Self.countries(inText: element.label)
    }

    static func countries(inText text: String) -> Int? {
        guard let range = text.range(of: #"\d+(?=\s+(Länder|Land)\b)"#, options: .regularExpression) else { return nil }
        return Int(text[range])
    }

    /// The map's sheet says as many countries as the start page's card "Deine Welt" before it (Z41: 12 on the card and
    /// in the atlas, 11 in the sheet; limit "Dieselbe Zahl ist in allen Ansichten gleich").
    func sameCountries(asCard card: Int?) {
        // The sheet's line "12 Länder, 12 Reisen", not a grouped pin's "Westeuropa, 5 Länder, und 2 weitere" (second check).
        let words = "\\d+ (Land|Länder), \\d+ (Reise|Reisen)"
        let line = app.descendants(matching: .any).matching(NSPredicate(format: "label MATCHES %@", words)).firstMatch // text: the number
        let sheet = line.waitUntilExists(timeout: 15) ? Self.countries(inText: line.label) : nil
        print("MAP_COUNTRIES card \(card.map(String.init) ?? "none") sheet \(sheet.map(String.init) ?? "none")")
        XCTAssertNotNil(card, "The card Deine Welt says no number of countries")
        XCTAssertEqual(sheet, card, "The map's sheet says another number of countries than the start page (Z41)")
    }
}
