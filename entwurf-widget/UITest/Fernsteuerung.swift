import XCTest

/// Reads /tmp/probe/schritte.txt, one step per line, and does it on the simulator's Home Screen or in the probe app.
/// A throwaway driver for a draft: no part of Albumist.
@MainActor
final class Fernsteuerung: XCTestCase {
    private let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
    private let out = "/tmp/probe/out/"
    private var log = ""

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
        let text = try String(contentsOfFile: "/tmp/probe/schritte.txt", encoding: .utf8)
        var app = springboard
        for raw in text.split(separator: "\n") {
            let line = raw.trimmingCharacters(in: .whitespaces)
            guard !line.isEmpty, !line.hasPrefix("#") else { continue }
            let word = line.split(separator: " ", maxSplits: 1).map(String.init), rest = word.count > 1 ? word[1] : ""
            let n = rest.split(separator: " ").compactMap { Double($0) }
            say("> " + line)
            switch word[0] {
            case "home": XCUIDevice.shared.press(.home)
            case "sleep": Thread.sleep(forTimeInterval: n.first ?? 1)
            case "in": app = XCUIApplication(bundleIdentifier: rest)
            case "launch": XCUIApplication(bundleIdentifier: rest).activate()
            case "shot":
                try? XCUIScreen.main.screenshot().pngRepresentation.write(to: URL(fileURLWithPath: out + rest + ".png"))
            case "dump": try? app.debugDescription.write(toFile: out + rest + ".txt", atomically: true, encoding: .utf8)
            case "tap", "press", "double":
                var words = rest, long = 1.2
                if word[0] == "press", let last = rest.split(separator: " ").last, let s = Double(last) {
                    long = s
                    words = rest.split(separator: " ").dropLast().joined(separator: " ")
                }
                let limit = Date().addingTimeInterval(4)
                var found = find(words, in: app)
                while found == nil, Date() < limit { Thread.sleep(forTimeInterval: 0.3); found = find(words, in: app) }
                guard let found else { say("NOT FOUND " + words); continue }
                say("found \(found.elementType.rawValue) '\(found.label)' id '\(found.identifier)' \(found.frame)")
                if word[0] == "press" { found.press(forDuration: long) } else if found.isHittable { found.tap() } else {
                    found.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
                }
            case "tapxy": point(n[0], n[1]).tap()
            case "pressxy": point(n[0], n[1]).press(forDuration: n[2])
            case "drag":
                point(n[0], n[1]).press(forDuration: n.count > 4 ? n[4] : 0.05, thenDragTo: point(n[2], n[3]), withVelocity: .default,
                                        thenHoldForDuration: 0.1)
            case "type": app.typeText(rest)
            case "until": // the next moment the clock has this rest: until step phase
                let step = n[0], phase = n[1], now = Date().timeIntervalSince1970
                let next = (floor((now - phase) / step) + 1) * step + phase
                Thread.sleep(forTimeInterval: next - now)
            case "at": Thread.sleep(forTimeInterval: max(n[0] - Date().timeIntervalSince1970, 0)) // a moment of the clock
            case "has": say(find(rest, in: app) == nil ? "NO " + rest : "YES " + rest)
            default: say("unknown " + line)
            }
        }
        say("done")
    }
}
