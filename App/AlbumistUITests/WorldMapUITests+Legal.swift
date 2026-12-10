import XCTest

/// Apple's logo and its legal link on the map, and the number of countries the sheet says (Z41, Z42).
extension WorldMapUITests {
    /// Apple's map must show its legal link where people can see and tap it: Apple's licence for maps forbids covering
    /// it, and it is a reason to reject the app (review R-08, 30.11.2026). Z42: the sheet under the map covered it (run
    /// 46638044682: "found false", the logo cut to "Ka…" at the sheet's edge). The map keeps the low sheet's height free
    /// at its bottom since 9.12.2026 (`WorldMapView.legalPadding`): hard now. German MapKit writes "Rechtl.
    /// Informationen" (proof run 48395560355: on the screen above the sheet, while the old search for "Rechtliches"
    /// found nothing). XCTest calls MapKit's link not hittable even where nothing covers it (proof run 48410779750: the
    /// link at y 482-493 above the sheet's top at 520, at the largest text 78 points above it, screenshots w1-map and
    /// w6-map-largest), so the test looks at what could cover it: the sheet, the bar over the map, a pin or home.
    func mapLegalLink(_ look: String = "") {
        let step = look.isEmpty ? "map legal link clear" : "map legal link clear \(look)"
        guard let link = mapLegalLinkFact(look.isEmpty ? "map opened" : "map \(look)") else {
            print("UI_STEP_MISSING \(step) (R-08, not found)")
            print("UI_FACT map legal candidates: \(legalCandidates())")
            XCTFail("Apple's legal link on the map is missing (Z42) \(look)")
            return
        }
        var covers = mapCovers(link)
        let window = app.windows.firstMatch.frame
        if !window.contains(link) { covers.append("the screen's edge \(window)") }
        if !page("worldmap.sheet.title").exists { covers.append("a sheet without its title") }
        print(covers.isEmpty ? "UI_STEP_OK \(step)" : "UI_STEP_MISSING \(step) (R-08: \(covers.joined(separator: "; ")))")
        XCTAssertTrue(covers.isEmpty, "Apple's legal link on the map is covered (Z42): \(covers.joined(separator: "; ")) \(look)")
    }

    /// Where Apple's legal link stands and whether XCTest calls it hittable, for the log; nil when there is none.
    @discardableResult
    func mapLegalLinkFact(_ step: String) -> CGRect? {
        let legal = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label CONTAINS[c] 'Rechtl' OR label CONTAINS[c] 'Legal'")).firstMatch // text: Apple's link
        // Read from a snapshot: `frame` of a link that went away in between would fail the test (second review A82).
        guard legal.waitUntilExists(timeout: 5), let link = try? legal.snapshot() else { return nil }
        print("UI_FACT map legal link \(step): \(link.label) type \(link.elementType.rawValue) at \(link.frame), "
              + "XCTest hittable \(legal.isHittable), covered by \(mapCovers(link.frame).joined(separator: "; "))")
        return link.frame
    }

    /// What lies over `frame` on the map: the sheet (from its title's top less the 24 points above it, as for the pins),
    /// a button of the bar over the map, a pin or home. Read from snapshots, so nothing that goes away fails the test.
    func mapCovers(_ frame: CGRect) -> [String] {
        var found: [String] = []
        if let top = mapSheetTop(), frame.maxY > top { found.append("the sheet from y \(Int(top))") }
        guard let root = try? app.snapshot() else { return found + ["no snapshot"] }
        var stack = [root]
        while let node = stack.popLast() {
            let mark = node.identifier.hasPrefix("worldmap.pin.") || ["worldmap.all", "worldmap.close"].contains(node.identifier)
                || node.label == "Zuhause" // text: the home pin's name
            if mark, node.frame.intersects(frame) { found.append("\(node.identifier.isEmpty ? node.label : node.identifier) \(node.frame)") }
            stack.append(contentsOf: node.children)
        }
        return found
    }

    /// The sheet's top: its title's top less the 24 points above it. Read from the title's own snapshot: a snapshot of
    /// the whole app never held the title (proof run 48410779750: "sheet top -1" in every step).
    func mapSheetTop() -> CGFloat? {
        (try? page("worldmap.sheet.title").snapshot()).map { $0.frame.minY - 24 }
    }

    /// The labels on the screen that could be Apple's logo or link, for the log when the link was not found.
    private func legalCandidates() -> String {
        guard let root = try? app.snapshot() else { return "no snapshot" }
        var labels: [String] = []
        var stack = [root]
        while let node = stack.popLast() {
            let label = node.label
            if ["Karten", "Maps", "Apple", "Recht", "Legal", "Hinweis"].contains(where: { label.localizedCaseInsensitiveContains($0) }) {
                labels.append("\(node.elementType.rawValue) '\(label.prefix(40))' \(node.frame)")
            }
            stack.append(contentsOf: node.children)
        }
        return labels.isEmpty ? "none" : labels.prefix(8).joined(separator: "; ")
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
        print("UI_FACT map countries card \(card.map(String.init) ?? "none") sheet \(sheet.map(String.init) ?? "none")")
        XCTAssertNotNil(card, "The card Deine Welt says no number of countries")
        XCTAssertEqual(sheet, card, "The map's sheet says another number of countries than the start page (Z41)")
    }
}
