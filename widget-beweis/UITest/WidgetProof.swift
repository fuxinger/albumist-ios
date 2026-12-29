import XCTest

/// A throwaway driver (A254): finds the sun widgets on the Home Screen, lets each sun set with a tap and opens the film with the next, by day
/// and with the moon. A picture of every state. No part of Albumist.
@MainActor
final class WidgetProof: XCTestCase {
    private let board = XCUIApplication(bundleIdentifier: "com.apple.springboard")
    private let albumist = XCUIApplication(bundleIdentifier: "app.albumist.ios")
    private let out = "/tmp/probe/out/"

    private func say(_ text: String) { print(String(format: "PROOF %.3f ", Date().timeIntervalSince1970) + text) }

    private func shot(_ name: String) {
        do {
            try XCUIScreen.main.screenshot().pngRepresentation.write(to: URL(fileURLWithPath: out + name + ".png"))
        } catch { say("no picture \(name): \(error)") }
    }

    /// What is read aloud of our widgets begins with the day, „Dienstag, 29. Dezember“; the widest first, one for each place.
    private func ours() -> [(label: String, frame: CGRect)] {
        let form = DateFormatter()
        (form.locale, form.dateFormat) = (Locale(identifier: "de_DE"), "d. MMMM")
        var found: [(label: String, frame: CGRect)] = []
        for element in board.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", form.string(from: Date()))).allElementsBoundByIndex {
            let label = element.label, frame = element.frame
            guard frame.width > 120, frame.height > 120, !found.contains(where: { abs($0.frame.midX - frame.midX) < 8 && abs($0.frame.midY - frame.midY) < 8 })
            else { continue }
            found.append((label, frame))
        }
        return found.sorted { $0.frame.width * $0.frame.height > $1.frame.width * $1.frame.height }
    }

    private func tap(_ frame: CGRect) {
        board.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: frame.midX, dy: frame.midY)).tap()
    }

    private func label(at frame: CGRect) -> String {
        ours().first { abs($0.frame.midX - frame.midX) < 8 && abs($0.frame.midY - frame.midY) < 8 }?.label ?? "nothing"
    }

    private func goHome() {
        XCUIDevice.shared.press(.home)
        sleep(2)
    }

    /// One tap lets the sun set, the next opens Albumist.
    private func play(_ widget: (label: String, frame: CGRect), _ name: String) {
        say("TAP \(name), before: \(widget.label)")
        tap(widget.frame)
        sleep(3)
        let sunk = label(at: widget.frame)
        say("SUNK \(name): \(sunk)")
        shot("\(name)-gesunken")
        XCTAssertTrue(sunk.contains("Film ansehen"), "\(name): the sun set and offers the film")
        guard sunk.contains("Film ansehen") else { return }
        tap(widget.frame)
        let isOpen = albumist.wait(for: .runningForeground, timeout: 20)
        say("FILM \(name): Albumist \(isOpen ? "opened" : "did not open")")
        XCTAssertTrue(isOpen, "\(name): the second tap opens Albumist")
        sleep(4)
        shot("\(name)-film")
        goHome()
    }

    func testTheSunSetsAndOpensTheFilm() throws {
        continueAfterFailure = true
        goHome(); goHome()
        let limit = Date().addingTimeInterval(60)
        while ours().count < 2, Date() < limit { sleep(1) }
        shot("1-tag")
        try board.debugDescription.write(toFile: out + "baum.txt", atomically: true, encoding: .utf8)
        let day = ours()
        for widget in day { say("FOUND \(widget.frame) \(widget.label)") }
        XCTAssertEqual(day.count, 2, "the large and the medium widget are on the Home Screen")
        for (widget, name) in zip(day, ["2-gross", "3-mittel"]) { play(widget, name) }
        shot("4-nach-dem-film")
        for widget in ours() { say("AFTER \(widget.label)") }

        board.swipeLeft()
        sleep(2)
        shot("5-klein")
        let small = ours()
        for widget in small { say("SMALL \(widget.frame) \(widget.label)") }
        XCTAssertEqual(small.count, 2, "two small widgets on the second page")
        goHome(); goHome()

        // The moon rises at the time the plan was given.
        let night = (try? String(contentsOfFile: "/tmp/probe/nacht.txt", encoding: .utf8)).flatMap(Double.init) ?? 0
        let wait = night - Date().timeIntervalSince1970 + 5
        say("the moon in \(Int(wait)) s")
        if wait > 0, wait < 600 { sleep(UInt32(wait)) }
        shot("6-nacht")
        if let medium = ours().last {
            say("TAP night: \(medium.label)")
            tap(medium.frame)
            sleep(3)
            say("SUNK night: \(label(at: medium.frame))")
            shot("7-nacht-gesunken")
        }
    }

    /// Started again with the largest type and by dark, only to look.
    func testLook() throws {
        goHome(); goHome()
        sleep(4)
        shot("8-" + ((try? String(contentsOfFile: "/tmp/probe/look.txt", encoding: .utf8)) ?? "look"))
        for widget in ours() { say("LOOK \(widget.label)") }
    }
}
