import Foundation
import Testing
import AlbumistTestSupport

/// A28, the contrast audit that never completes (UI run 46279077039, PR #42): it hung where a
/// row showed 7 pt at the screen's top and completed once 22 pt showed. The accessibility test
/// pulls such a sliver into view before it checks a screen. It builds only on a Mac, so this
/// reads its code (`AppSource`).
@Suite("Accessibility test: no sliver at the top before the audit (A28)")
struct ContrastSliverSourceTests {
    static let file = "App/AlbumistUITests/AccessibilityUITests.swift"

    /// Before the screen is waited at rest, shot, read and audited: so all of them see the same
    /// position, and the first audit is the one that counts (not a retry).
    @Test func everyCheckPullsASliverIntoViewFirst() throws {
        let check = AppSource.code(try #require(AppSource.body(of: "func check(", in: try AppSource.read(Self.file))))
        let pull = try #require(check.range(of: "pullSliverIntoView(screen)"), "\(check)")
        for later in ["UITestWait.screenAtRest(", "shot(", "inspectTree(", "audit(screen"] {
            let at = try #require(check.range(of: later), "\(later) not in check")
            #expect(pull.upperBound < at.lowerBound, "\(later) comes before the sliver is pulled into view")
        }
    }

    /// Only texts and images, cut by the screen's top so that less than 12 pt shows (7 pt hung,
    /// 14 and 22 pt completed); a held pull that cannot fling, at most twice, each logged.
    @Test func theRuleIsTheMeasuredOne() throws {
        let source = try AppSource.read(Self.file)
        #expect(AppSource.code(source).contains("static let sliver: CGFloat = 12"))
        let find = AppSource.code(try #require(AppSource.body(of: "func sliverAtTop(", in: source)))
        #expect(find.contains("node.elementType == .staticText || node.elementType == .image"), "\(find)")
        #expect(find.contains("frame.minY < top, frame.maxY > top, frame.maxY - top < Self.sliver"), "\(find)")
        let pull = AppSource.code(try #require(AppSource.body(of: "func pullSliverIntoView(", in: source)))
        #expect(pull.contains("for pull in 1...2"), "\(pull)")
        #expect(pull.contains("withVelocity: .slow, thenHoldForDuration: 0.4"), "\(pull)")
        #expect(AppSource.code(source, keepStrings: true).contains("A11Y_CONTRAST_SLIVER"))
    }
}
