import Foundation
import Testing
import AlbumistTestSupport

/// The bars fixed at the bottom of a screen at the largest text size (finding U-02, decision
/// Fuchs 29.11.2026: "Knopftext begrenzen (wie Apple)"). On a small iPhone the button alone took
/// two lines of 53 pt and, with the tab bar, about 40 % of the screen: the plan showed two lines
/// above it. The text in such a bar now grows only up to the first accessibility size, as in
/// Apple's tab bar and toolbars, and each button shows its words large on a long press. The App
/// does not build on Linux, so this reads its code (`AppSource`).
@Suite("Bars at the bottom: text capped, large on a long press (U-02)")
struct PinnedBarSourceTests {
    /// The cap: up to the first accessibility size, no further.
    @Test func theCapIsTheFirstAccessibilitySize() throws {
        let theme = try AppSource.read("App/Albumist/DesignSystem/Theme.swift")
        let body = try #require(AppSource.body(of: "func pinnedBar(", in: theme))
        #expect(body.contains("dynamicTypeSize(...DynamicTypeSize.accessibility1)"), "\(body)")
    }

    /// Every bar with a filled button at the bottom: the preview's, the suggestion's, the trip
    /// workshop's and the onboarding's.
    static let bars: [(file: String, path: [String])] = [
        ("App/Albumist/Views/PlanReviewView.swift", ["func applyBar("]),
        ("App/Albumist/Views/ProposalViews.swift", ["func actionBar("]),
        ("App/Albumist/Views/TripWorkshopView.swift", ["func splitBar("]),
        ("App/Albumist/Views/OnboardingView.swift", ["struct OnboardingPage<", "var body"]),
    ]

    @Test(arguments: bars.map(\.file))
    func eachBarIsCapped(_ file: String) throws {
        let path = try #require(Self.bars.first { $0.file == file }?.path)
        let body = try #require(AppSource.body(of: path, in: try AppSource.read(file)), "\(path) not found in \(file)")
        #expect(AppSource.code(body).contains(".pinnedBar()"), "\(file): the bar's text grows past the cap")
    }

    /// The buttons in those bars, by identifier: each shows its words large on a long press.
    static let buttons: [(file: String, identifier: String)] = [
        ("App/Albumist/Views/PlanReviewView.swift", "plan.apply"),
        ("App/Albumist/Views/ProposalViews.swift", "proposal.notNow"),
        ("App/Albumist/Views/ProposalViews.swift", "proposal.create"),
        ("App/Albumist/Views/TripWorkshopView.swift", "workshop.split"),
    ]

    @Test(arguments: buttons.map(\.identifier))
    func eachButtonShowsItsWordsLarge(_ identifier: String) throws {
        let file = try #require(Self.buttons.first { $0.identifier == identifier }?.file)
        let chain = try #require(Self.chain(before: ".accessibilityIdentifier(\"\(identifier)\")", in: try AppSource.read(file)))
        #expect(chain.contains(".accessibilityShowsLargeContentViewer()"), "\(identifier): \(chain)")
    }

    /// The onboarding's footer holds one button at a time; the viewer sits on the footer.
    @Test func theOnboardingButtonShowsItsWordsLarge() throws {
        let source = try AppSource.read("App/Albumist/Views/OnboardingView.swift")
        let body = AppSource.code(try #require(AppSource.body(of: ["struct OnboardingPage<", "var body"], in: source)))
        let footer = try #require(body.range(of: "footer\n"), "\(body)")
        let viewer = try #require(body.range(of: ".accessibilityShowsLargeContentViewer()"), "\(body)")
        let cap = try #require(body.range(of: ".pinnedBar()"))
        #expect(footer.upperBound < viewer.lowerBound && viewer.upperBound < cap.lowerBound, "\(body)")
    }

    /// The modifier lines right above `line` (and comments between them): the chain it ends.
    static func chain(before line: String, in source: String) -> String? {
        let lines = source.components(separatedBy: "\n")
        guard let index = lines.firstIndex(where: { $0.trimmingCharacters(in: .whitespaces) == line }) else { return nil }
        var chain: [String] = []
        for above in lines[..<index].reversed() {
            let trimmed = above.trimmingCharacters(in: .whitespaces)
            guard trimmed.hasPrefix(".") || trimmed.hasPrefix("//") else { break }
            chain.append(trimmed)
        }
        return chain.reversed().joined(separator: "\n")
    }
}
