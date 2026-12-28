import XCTest

/// Waits for /tmp/probe/auftrag-N.txt, one step per line, and does it on the simulator's Home Screen or in the probe app; then for N + 1.
/// A throwaway driver for a draft: no part of Albumist.
@MainActor
final class Fernsteuerung: XCTestCase {
    private let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
    private let out = "/tmp/probe/out/"
    private var log = ""
    private var app = XCUIApplication(bundleIdentifier: "com.apple.springboard")
    /// The widget's place on the Home Screen, found with the step "basis".
    private var basis = CGRect(x: 29, y: 76, width: 344, height: 366)

    private func say(_ text: String) {
        let line = String(format: "%.3f ", Date().timeIntervalSince1970) + text
        print("PROBE " + line)
        log += line + "\n"
        try? log.write(toFile: out + "schritte-log.txt", atomically: true, encoding: .utf8)
    }

    private func find(_ words: String, in app: XCUIApplication) -> XCUIElement? {
        let parts = words.components(separatedBy: "||")
        for part in parts {
            for type in [XCUIElement.ElementType.icon, .button, .menuItem, .cell, .searchField, .switch, .staticText, .any] {
                let all = app.descendants(matching: type).matching(NSPredicate(format: "label ==[c] %@ OR identifier ==[c] %@", part, part))
                if all.firstMatch.exists { return all.allElementsBoundByIndex.first { $0.isHittable } ?? all.firstMatch }
            }
            let like = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS[c] %@ OR identifier CONTAINS[c] %@", part, part))
            if like.firstMatch.exists { return like.allElementsBoundByIndex.first { $0.isHittable } ?? like.firstMatch }
        }
        return nil
    }

    private func point(_ x: Double, _ y: Double) -> XCUICoordinate {
        springboard.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: x, dy: y))
    }

    func testSchritte() throws {
        continueAfterFailure = true
        let files = FileManager.default, ordner = "/tmp/probe/", ende = Date().addingTimeInterval(85 * 60)
        var n = Int((try? String(contentsOfFile: ordner + "n", encoding: .utf8))?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "") ?? 1
        files.createFile(atPath: ordner + "bereit", contents: nil)
        while Date() < ende, !files.fileExists(atPath: ordner + "schluss") {
            guard let text = try? String(contentsOfFile: ordner + "auftrag-\(n).txt", encoding: .utf8) else { Thread.sleep(forTimeInterval: 0.05); continue }
            log = ""
            app = springboard
            for raw in text.split(separator: "\n") {
                let line = raw.trimmingCharacters(in: .whitespaces)
                if !line.isEmpty, !line.hasPrefix("#") { tue(line) }
            }
            say("done")
            files.createFile(atPath: ordner + "auftrag-\(n).fertig", contents: nil)
            n += 1
        }
    }

    /// The first frame of about this size in the screen's tree.
    private func suche(_ n: [Double]) {
        let tree = springboard.debugDescription, pattern = #/\{\{(-?[\d.]+), (-?[\d.]+)\}, \{([\d.]+), ([\d.]+)\}\}/#
        for line in tree.split(separator: "\n") {
            guard let m = line.firstMatch(of: pattern), let x = Double(m.1), let y = Double(m.2), let w = Double(m.3), let h = Double(m.4) else { continue }
            if x >= 0, x < 400, y > 30, w >= n[0], w <= n[1], h >= n[2], h <= n[3] {
                basis = CGRect(x: x, y: y, width: w, height: h)
                say("basis \(basis) \(line.trimmingCharacters(in: .whitespaces).prefix(160))")
                return
            }
        }
        say("NOT FOUND basis")
    }

    private func schnell(_ x: Double, _ y: Double) {
        let zeit = tippe(x, y, 0.06)
        say(String(format: "TIPP %.3f bei %.1f %.1f", zeit, x, y))
        if zeit == 0 { point(x, y).tap() }
    }

    private func tue(_ line: String) {
        let word = line.split(separator: " ", maxSplits: 1).map(String.init), rest = word.count > 1 ? word[1] : ""
        let n = rest.split(separator: " ").compactMap { Double($0) }
        say("> " + line)
        switch word[0] {
        case "home": XCUIDevice.shared.press(.home)
        case "sleep": Thread.sleep(forTimeInterval: n.first ?? 1)
        case "in": app = XCUIApplication(bundleIdentifier: rest)
        case "launch": XCUIApplication(bundleIdentifier: rest).activate()
        case "shot": try? XCUIScreen.main.screenshot().pngRepresentation.write(to: URL(fileURLWithPath: out + rest + ".png"))
        case "dump": try? app.debugDescription.write(toFile: out + rest + ".txt", atomically: true, encoding: .utf8)
        case "tap", "press":
            var words = rest, long = 1.2
            if word[0] == "press", let last = rest.split(separator: " ").last, let s = Double(last) {
                long = s
                words = rest.split(separator: " ").dropLast().joined(separator: " ")
            }
            let limit = Date().addingTimeInterval(4)
            var found = find(words, in: app)
            while found == nil, Date() < limit { Thread.sleep(forTimeInterval: 0.3); found = find(words, in: app) }
            guard let found else { say("NOT FOUND " + words); return }
            say("found \(found.elementType.rawValue) '\(found.label)' id '\(found.identifier)' \(found.frame)")
            if word[0] == "press" { found.press(forDuration: long) } else if found.isHittable { found.tap() } else {
                found.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
            }
        case "basis": suche(n) // basis 320 372 330 400: the widget's width and height, from and to
        case "wtipp": schnell(basis.minX + n[0], basis.minY + n[1]) // a point of the widget
        case "tipp": schnell(n[0], n[1])
        case "wpress": point(basis.minX + n[0], basis.minY + n[1]).press(forDuration: n[2])
        case "tapxy": point(n[0], n[1]).tap()
        case "pressxy": point(n[0], n[1]).press(forDuration: n[2])
        case "drag":
            point(n[0], n[1]).press(forDuration: n.count > 4 ? n[4] : 0.05, thenDragTo: point(n[2], n[3]), withVelocity: .default, thenHoldForDuration: 0.1)
        case "type": app.typeText(rest)
        case "at": Thread.sleep(forTimeInterval: max(n[0] - Date().timeIntervalSince1970, 0)) // a moment of the clock
        case "has": say(find(rest, in: app) == nil ? "NO " + rest : "YES " + rest)
        default: say("unknown " + line)
        }
    }
}
