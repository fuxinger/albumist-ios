import Foundation
import Testing
import AlbumistTestSupport

/// Every wait of the UI tests for an element looks quickly first (A100 1c), read as source: the UI
/// tests build only on a Mac. XCTest's own waits (`waitForExistence`, about one look a second) are
/// called in one place each, after the quick looks; `UITestPollingTests` (Linux) checks the looks.
@Suite("Element waits in the UI tests (source)")
struct UITestPollingSourceTests {
    static let wait = "App/AlbumistUITests/UITestWait.swift"
    static let elements = "App/AlbumistUITests/UITestWait+Elements.swift"

    /// A body of one statement (`AppSource.body`, with its braces) as that statement.
    static func statement(_ body: String) -> String {
        body.trimmingCharacters(in: .whitespacesAndNewlines).dropFirst().dropLast().trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// No UI test calls XCTest's waits for an element itself: they call `waitUntilExists`,
    /// `UITestWait.appears`, `disappears`, `exists` or `gone`.
    @Test func noTestCallsXCTestsElementWaitsItself() throws {
        var renamed = 0
        for file in AppSource.swiftFiles(under: "App/AlbumistUITests") where file != Self.elements {
            let code = AppSource.code(try AppSource.read(file))
            for call in ["waitForExistence(", "waitForNonExistence(", "XCTNSPredicateExpectation(", "XCTWaiter("] {
                #expect(!code.contains(call), "\(file): \(call)")
            }
            renamed += code.components(separatedBy: ".waitUntilExists(timeout: ").count - 1
        }
        // 209 on 2.12.2026: the scan reads code, and the waits of the whole suite go through here.
        #expect(renamed >= 200, "\(renamed)")
    }

    /// Quick looks first, XCTest's own wait for the rest; `appears`, `disappears` and the
    /// extension go through `exists` and `gone`, and every poll of `UITestWait` is
    /// `UITestPolling.poll`.
    @Test func theWaitsLookQuicklyBeforeXCTestsOwnWait() throws {
        let source = try AppSource.read(Self.elements)
        let code = AppSource.code(source)
        #expect(code.components(separatedBy: "waitForExistence(").count == 2, "XCTest's wait in one place")
        #expect(code.components(separatedBy: "XCTNSPredicateExpectation(").count == 2, "XCTest's wait in one place")
        for (name, look, xctest) in [("static func exists(", "quickly(within: timeout, { element.exists })",
                                      "return rest > 0 && element.waitForExistence(timeout: rest)"),
                                     ("static func gone(", "quickly(within: timeout, { !element.exists })",
                                      "XCTWaiter().wait(for: [gone], timeout: rest) == .completed")] {
            let body = AppSource.code(try #require(AppSource.body(of: name, in: source), "\(name)"))
            let quick = try #require(body.range(of: look), "\(name): \(body)")
            let rest = try #require(body.range(of: "let rest = timeout - Date().timeIntervalSince(start)"), "\(name): \(body)")
            let slow = try #require(body.range(of: xctest), "\(name): \(body)")
            #expect(quick.upperBound < rest.lowerBound && rest.upperBound < slow.lowerBound, "\(name): \(body)")
        }
        let quickly = AppSource.code(try #require(AppSource.body(of: "private static func quickly(", in: source)))
        #expect(Self.statement(quickly) == "poll(timeout: min(timeout, UITestPolling.quickFor), pause: UITestPolling.quickPause(afterLook:), look)",
                "\(quickly)")
        let extended = AppSource.code(try #require(AppSource.body(of: "func waitUntilExists(timeout: TimeInterval) -> Bool", in: source)))
        #expect(Self.statement(extended) == "UITestWait.exists(self, timeout: timeout)", "\(extended)")

        let wait = try AppSource.read(Self.wait)
        let appears = AppSource.code(try #require(AppSource.body(of: "static func appears(", in: wait)))
        #expect(appears.contains("let shown = exists(element, timeout: timeout)"), "\(appears)")
        let disappears = AppSource.code(try #require(AppSource.body(of: "static func disappears(", in: wait)))
        #expect(disappears.contains("let done = gone(element, timeout: timeout)"), "\(disappears)")
        // One poll: the condition waits keep their fixed interval, its pause is the only sleep.
        let holds = AppSource.code(try #require(AppSource.body(of: "static func holds(", in: wait)))
        #expect(Self.statement(holds) == "poll(timeout: timeout, pause: { _ in interval }, condition)", "\(holds)")
        let poll = AppSource.code(try #require(AppSource.body(of: "static func poll(", in: wait)))
        #expect(poll.contains("UITestPolling.poll(timeout: timeout, pause: pause, idle: { seconds in")
                && poll.contains("usleep(UInt32(seconds * 1_000_000))"), "\(poll)")
        #expect(AppSource.calls(of: "UITestPolling.poll", in: wait).count == 1)
    }

    /// The flow and device tests' own waits for an element to go are `UITestWait.gone`.
    @Test func theTestsOwnWaitsForAnElementToGoAreGone() throws {
        for file in ["App/AlbumistUITests/AlbumistFlowUITests.swift", "App/AlbumistUITests/DeviceConditionUITests.swift"] {
            let source = try AppSource.read(file)
            let body = AppSource.code(try #require(AppSource.body(of: "private func waitGone(", in: source), "\(file)"))
            #expect(Self.statement(body) == "UITestWait.gone(element, timeout: timeout)", "\(file): \(body)")
        }
    }
}
