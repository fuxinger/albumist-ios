import XCTest

/// The big review of the four featuring criteria (A219): walks through the app as a script says and keeps pictures,
/// recordings and what VoiceOver reads. Only on this branch, never in main: it judges nothing and never fails.
/// The script is a text file read at run time, so another walk needs no new build. The Mac beside it (tour_host.py)
/// starts and stops the recordings and changes light, dark and text size.
@MainActor
final class ReviewTourUITests: XCTestCase {
    private var app = XCUIApplication()
    private let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
    private var out = URL(fileURLWithPath: "/tmp/tour")
    private var number = 0
    private var asked = 0
    private var began = Date()

    func testTour() throws {
        let environment = ProcessInfo.processInfo.environment
        guard let script = environment["TOUR_SCRIPT"], let folder = environment["TOUR_OUT"] else {
            throw XCTSkip("The review's walk only (TOUR_SCRIPT, TOUR_OUT)")
        }
        continueAfterFailure = true
        executionTimeAllowance = 7200
        out = URL(fileURLWithPath: folder)
        try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
        let text = try String(contentsOfFile: script, encoding: .utf8)
        began = Date()
        run(text.components(separatedBy: "\n"))
        note("end")
    }

    // MARK: The script

    private func run(_ lines: [String]) {
        var skipping = 0
        var depth = 0
        for raw in lines {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.isEmpty || line.hasPrefix("#") { continue }
            let words = line.split(separator: " ", maxSplits: 1).map(String.init)
            let command = words[0], rest = words.count > 1 ? words[1] : ""
            if command == "if" || command == "unless" {
                depth += 1
                if skipping == 0 {
                    let there = found(rest, wait: 2)
                    note("\(line) -> \(there)")
                    if there != (command == "if") { skipping = depth }
                }
                continue
            }
            if command == "end" {
                if skipping == depth { skipping = 0 }
                depth -= 1
                continue
            }
            if skipping > 0 { continue }
            let started = Date()
            let answer = perform(command, rest)
            note("\(line) -> \(answer) (\(String(format: "%.1f", Date().timeIntervalSince(started))) s)")
        }
    }

    private func perform(_ command: String, _ rest: String) -> String {
        let parts = rest.split(separator: " ").map(String.init)
        switch command {
        case "scene": return "scene"
        case "launch":
            app = XCUIApplication()
            app.launchArguments = ["-AppleLanguages", "(de)", "-AppleLocale", "de_DE"] + parts
            for key in ["TOUR_LOOKS", "TOUR_SEEN"] { app.launchEnvironment[key] = ProcessInfo.processInfo.environment[key] }
            app.launch()
            return "launched"
        case "activate":
            app.activate()
            return "active"
        case "app":
            app = parts.isEmpty ? XCUIApplication() : XCUIApplication(bundleIdentifier: parts[0])
            if parts.count > 1 { app.activate() }
            return "now \(rest)"
        case "home":
            XCUIDevice.shared.press(.home)
            return "home"
        case "wait":
            Thread.sleep(forTimeInterval: Double(rest) ?? 1)
            return "waited"
        case "waitFor": return found(parts[0], wait: seconds(parts, 1, 10)) ? "there" : "MISSING"
        case "waitGone": return gone(parts[0], wait: seconds(parts, 1, 10)) ? "gone" : "STILL THERE"
        case "tap": return tap(element(parts[0]), wait: seconds(parts, 1, 8))
        case "tapNth": return tap(all(parts[0]).element(boundBy: Int(parts[1]) ?? 0), wait: seconds(parts, 2, 8))
        case "tapText": return tap(labelled(rest), wait: 6)
        case "tab": return tap(app.tabBars.buttons[rest].firstMatch, wait: 8)
        case "search": return search(rest)
        case "reach": return reach(element(parts[0]), swipes: Int(seconds(parts, 1, 8)))
        case "reachText": return reach(labelled(rest), swipes: 8)
        case "alert": return answerAlert(rest)
        case "type":
            app.typeText(rest)
            return "typed"
        case "retitle": return retitle(parts[0], String(rest.dropFirst(parts[0].count + 1)))
        case "back":
            app.navigationBars.buttons.firstMatch.tap()
            return "back"
        case "swipe": return swipe(parts)
        case "drag": return drag(parts)
        case "tapAt":
            point(parts, 0).tap()
            return "tapped"
        case "pinch":
            app.pinch(withScale: CGFloat(Double(parts[0]) ?? 2), velocity: CGFloat(Double(parts[1]) ?? 2))
            return "pinched"
        case "press":
            let target = element(parts[0])
            guard target.waitForExistence(timeout: 6) else { return "MISSING" }
            target.press(forDuration: seconds(parts, 1, 1.2))
            return "pressed"
        case "shot":
            shot(rest)
            return "shot"
        case "shots": return shots(parts)
        case "pages": return pages(parts)
        case "dump":
            dump(rest)
            return "dumped"
        case "host": return host(rest)
        default: return "UNKNOWN"
        }
    }

    private func seconds(_ parts: [String], _ index: Int, _ fallback: Double) -> Double {
        parts.count > index ? Double(parts[index]) ?? fallback : fallback
    }

    // MARK: Elements

    /// An identifier; "a|b" is the first of them that is there.
    private func element(_ id: String) -> XCUIElement {
        let ids = id.split(separator: "|").map(String.init)
        for one in ids.dropLast() where all(one).firstMatch.exists { return all(one).firstMatch }
        return all(ids.last ?? id).firstMatch
    }

    private func all(_ id: String) -> XCUIElementQuery {
        app.descendants(matching: .any).matching(identifier: id)
    }

    /// The first button, else anything, whose words contain one of "a|b".
    private func labelled(_ words: String) -> XCUIElement {
        let choices = words.split(separator: "|").map(String.init)
        for word in choices {
            let named = NSPredicate(format: "label CONTAINS %@", word)
            let button = app.buttons.matching(named).firstMatch
            if button.exists { return button }
            let other = app.descendants(matching: .any).matching(named).firstMatch
            if other.exists { return other }
        }
        return app.buttons.matching(NSPredicate(format: "label CONTAINS %@", choices.last ?? words)).firstMatch
    }

    private func found(_ what: String, wait: Double) -> Bool {
        let end = Date().addingTimeInterval(wait)
        repeat {
            if what.hasPrefix("text:") {
                if labelled(String(what.dropFirst(5)).replacingOccurrences(of: "_", with: " ")).exists { return true }
            } else if element(what).exists {
                return true
            }
            Thread.sleep(forTimeInterval: 0.4)
        } while Date() < end
        return false
    }

    private func gone(_ id: String, wait: Double) -> Bool {
        let end = Date().addingTimeInterval(wait)
        repeat {
            if !element(id).exists { return true }
            Thread.sleep(forTimeInterval: 0.5)
        } while Date() < end
        return false
    }

    private func tap(_ target: XCUIElement, wait: Double) -> String {
        guard target.exists || target.waitForExistence(timeout: wait) else { return "MISSING" }
        if !target.isHittable { _ = reach(target, swipes: 6) }
        if target.isHittable {
            target.tap()
            return "tapped"
        }
        guard target.exists, target.frame.width > 0, app.frame.intersects(target.frame) else { return "NOT IN REACH" }
        target.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        return "tapped its place"
    }

    /// Scrolls slowly until the element lies clear of the bars.
    private func reach(_ target: XCUIElement, swipes: Int) -> String {
        let screen = app.frame
        var count = 0
        while count < swipes {
            if target.exists {
                let frame = target.frame
                if frame.midY > screen.height * 0.16, frame.maxY < screen.height * 0.86, target.isHittable { return "in reach after \(count)" }
                if frame.midY <= screen.height * 0.16 {
                    slowDrag(from: 0.4, to: 0.62)
                } else {
                    slowDrag(from: 0.68, to: 0.42)
                }
            } else {
                slowDrag(from: 0.75, to: 0.3)
            }
            count += 1
        }
        return target.exists ? "at the end of \(count) drags" : "MISSING after \(count) drags"
    }

    private func slowDrag(from: CGFloat, to: CGFloat) {
        let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.96, dy: from))
        start.press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.96, dy: to)),
                    withVelocity: .slow, thenHoldForDuration: 0.2)
    }

    private func answerAlert(_ words: String) -> String {
        let end = Date().addingTimeInterval(12)
        repeat {
            for source in [springboard, app] {
                for word in words.split(separator: "|").map(String.init) {
                    let button = source.alerts.buttons.matching(NSPredicate(format: "label CONTAINS %@", word)).firstMatch
                    if button.exists {
                        shot("systemfrage")
                        let label = button.label
                        button.tap()
                        return "tapped \(label)"
                    }
                }
            }
            Thread.sleep(forTimeInterval: 0.4)
        } while Date() < end
        return "NO ALERT"
    }

    private func search(_ text: String) -> String {
        let field = app.searchFields.firstMatch
        guard field.waitForExistence(timeout: 8) else { return "MISSING" }
        field.tap()
        Thread.sleep(forTimeInterval: 1)
        app.typeText(text)
        return "typed"
    }

    private func retitle(_ id: String, _ text: String) -> String {
        let field = element(id)
        guard field.waitForExistence(timeout: 6) else { return "MISSING" }
        field.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.5)).tap()
        Thread.sleep(forTimeInterval: 1)
        let old = (field.value as? String) ?? ""
        app.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: old.count) + text)
        return "'\(old)' is now '\(text)'"
    }

    // MARK: Hands

    private func swipe(_ parts: [String]) -> String {
        for _ in 0..<max(1, Int(seconds(parts, 1, 1))) {
            switch parts.first ?? "up" {
            case "down": app.swipeDown()
            case "left": app.swipeLeft()
            case "right": app.swipeRight()
            default: app.swipeUp()
            }
        }
        return "swiped"
    }

    private func point(_ parts: [String], _ index: Int) -> XCUICoordinate {
        app.coordinate(withNormalizedOffset: CGVector(dx: seconds(parts, index, 0.5), dy: seconds(parts, index + 1, 0.5)))
    }

    private func drag(_ parts: [String]) -> String {
        point(parts, 0).press(forDuration: 0.05, thenDragTo: point(parts, 2), withVelocity: .default, thenHoldForDuration: 0.1)
        return "dragged"
    }

    // MARK: Pictures

    private func shot(_ name: String) {
        number += 1
        let file = String(format: "%03d-%@.jpg", number, name.replacingOccurrences(of: " ", with: "-"))
        let picture = XCUIScreen.main.screenshot().image
        try? picture.jpegData(compressionQuality: 0.88)?.write(to: out.appendingPathComponent(file))
    }

    /// "shots name count every": a picture every so many seconds.
    private func shots(_ parts: [String]) -> String {
        let count = Int(seconds(parts, 1, 5)), every = seconds(parts, 2, 2)
        for index in 0..<count {
            let next = Date().addingTimeInterval(every)
            shot("\(parts[0])-\(index + 1)")
            let left = next.timeIntervalSinceNow
            if left > 0 { Thread.sleep(forTimeInterval: left) }
        }
        return "\(count) shots"
    }

    /// "pages name count": a picture, then one screen further down, until the end or `count`.
    private func pages(_ parts: [String]) -> String {
        let count = Int(seconds(parts, 1, 3))
        for index in 0..<count {
            Thread.sleep(forTimeInterval: 1)
            shot("\(parts[0])-\(index + 1)")
            if index < count - 1 { slowDrag(from: 0.8, to: 0.25) }
        }
        return "\(count) pages"
    }

    /// What VoiceOver reads, in its order, with the frames.
    private func dump(_ name: String) {
        number += 1
        let file = String(format: "%03d-%@.txt", number, name)
        try? app.debugDescription.write(to: out.appendingPathComponent(file), atomically: true, encoding: .utf8)
    }

    // MARK: The Mac beside it

    private func host(_ request: String) -> String {
        asked += 1
        let answer = out.appendingPathComponent("answer-\(asked).txt")
        try? request.write(to: out.appendingPathComponent("request-\(asked).txt"), atomically: true, encoding: .utf8)
        let end = Date().addingTimeInterval(90)
        while Date() < end {
            if let text = try? String(contentsOf: answer, encoding: .utf8) { return text }
            Thread.sleep(forTimeInterval: 0.2)
        }
        return "NO ANSWER"
    }

    private func note(_ line: String) {
        let text = String(format: "%7.1f %03d ", Date().timeIntervalSince(began), number) + line + "\n"
        print("TOUR \(text)", terminator: "")
        let file = out.appendingPathComponent("log.txt")
        if let handle = try? FileHandle(forWritingTo: file) {
            _ = try? handle.seekToEnd()
            try? handle.write(contentsOf: Data(text.utf8))
            try? handle.close()
        } else {
            try? Data(text.utf8).write(to: file)
        }
    }
}
