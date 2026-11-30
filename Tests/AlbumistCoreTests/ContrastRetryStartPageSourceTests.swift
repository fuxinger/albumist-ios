import Foundation
import Testing
import AlbumistTestSupport

/// BEFUNDE A70-K10 (PR #54, 30.11.2026): the contrast audit of "xxxl start page lower" hung twice,
/// and its one retry (`contrastHangRetry`, coordinator's rule of 27.11.) never ran: coming back
/// from the background began a new visit of the start page, which made it 56 pt taller (6233 to
/// 6289 pt), and the retry needs the same screen. The accessibility test keeps the visit with a
/// debug switch; the app and every other test keep the new visit. Built only on a Mac, so this
/// reads the code (`AppSource`).
@Suite("Accessibility test: the contrast retry can run on the start page (A70-K10)")
struct ContrastRetryStartPageSourceTests {
    static let flag = "\"-AlbumistUITestKeepVisit\""

    @Test func comingBackKeepsTheVisitOnlyUnderTheSwitch() throws {
        let start = AppSource.code(try AppSource.read("App/Albumist/Views/Start/StartSections.swift"))
        let back = try #require(start.range(of: "case .active where wasInBackground:"))
        let tail = start[back.upperBound...].prefix { $0 != "}" }
        #expect(tail.contains("!UITestSupport.keepsStartVisit { beginVisit()"), "\(tail)")
        // Appearing and coming back on top still begin a visit, switch or not.
        #expect(start.contains("if navigator?.path.isEmpty != false { beginVisit() }"))
        #expect(start.contains("if onTop { beginVisit() }"))
        // A UI test switch: only in a debug build started with -AlbumistUITestUnlocked (`flag`).
        let switches = AppSource.code(try AppSource.read("App/Albumist/Platform/UITestSwitches.swift"), keepStrings: true)
        #expect(switches.contains("static let keepsStartVisit = flag(\(Self.flag))"))
    }

    @Test func onlyTheAccessibilityTestAsksForIt() throws {
        var askers: [String] = []
        for path in AppSource.swiftFiles(under: "App") where !path.hasSuffix("UITestSwitches.swift") {
            if AppSource.code(try AppSource.read(path), keepStrings: true).contains(Self.flag) { askers.append(path) }
        }
        #expect(askers == ["App/AlbumistUITests/AccessibilityUITests.swift"], "\(askers)")
        let launch = AppSource.code(try #require(AppSource.body(of: "private func launch(",
                                                                in: try AppSource.read("App/AlbumistUITests/AccessibilityUITests.swift"))),
                                    keepStrings: true)
        #expect(launch.contains(Self.flag))
    }
}
