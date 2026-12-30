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
        let body = AppSource.code(try #require(AppSource.body(of: "func pinnedBar(", in: theme)))
        #expect(body.contains("dynamicTypeSize(...DynamicTypeSize.accessibility1)"), "\(body)")
    }

    /// Every bar with a filled button at the bottom: the preview's, the suggestion's, the trip
    /// workshop's, the onboarding's and the self-check's (two pages). The cap is the bar's outermost modifier (the last line
    /// before a closing brace), so it holds for the button too, not only for a note in the bar.
    static let bars: [(file: String, path: [String])] = [
        ("App/Albumist/Views/PlanReviewView.swift", ["func applyBar("]),
        ("App/Albumist/Views/ProposalViews.swift", ["func actionBar("]),
        ("App/Albumist/Views/TripWorkshopView.swift", ["func splitBar("]),
        ("App/Albumist/Views/OnboardingView.swift", ["struct OnboardingPage<", "var body"]),
        ("App/Albumist/Views/SelfCheck/SelfCheckTripView.swift", ["struct SelfCheckBar<", "var body"]),
        ("App/Albumist/Views/TripShare/TripShareView.swift", ["struct TripSharePreview", "var shareBar"]),
    ]

    @Test(arguments: bars.map(\.file))
    func eachBarIsCapped(_ file: String) throws {
        let path = try #require(Self.bars.first { $0.file == file }?.path)
        let body = try #require(AppSource.body(of: path, in: try AppSource.read(file)), "\(path) not found in \(file)")
        let lines = AppSource.code(body).components(separatedBy: "\n").map { $0.trimmingCharacters(in: .whitespaces) }
        let cap = try #require(lines.firstIndex(of: ".pinnedBar()"), "\(file): the bar's text grows past the cap")
        #expect(lines[(cap + 1)...].allSatisfy { $0.isEmpty || $0 == "}" }, "\(file): .pinnedBar() is not the bar's outermost modifier")
    }

    /// Every inset at the bottom of a screen, by what it holds: the bars above, or a note
    /// named here, which comes with one line and "Rückgängig" and no filled button, or says for the
    /// moment an album's undo runs that iOS asks (`iOSAsksNote`, E30-118), or which photos are only in
    /// iCloud (`cloudNote`, A68: at the accessibility sizes it scrolls with the photos instead).
    /// A new bar at the bottom shows up here and is capped or named.
    @Test func everyBarAtTheBottomIsCappedOrNamed() throws {
        let known = ["applyBar(", "actionBar(", "splitBar(", "footer", "IgnoreUndoBar()", "QuickCreateBar()", "ChangeNoteBar()", "iOSAsksNote",
                     "SelfCheckBar {", "shareBar", "cloudNote"]
        var held: [String] = []
        for path in AppSource.swiftFiles(under: "App/Albumist") {
            let source = try AppSource.read(path)
            let scalars = Array(source.unicodeScalars)
            for call in ["safeAreaInset(", "safeAreaBar("] {
                for site in AppSource.callSites(of: call, in: source) where site.arguments.hasPrefix("edge: .bottom") {
                    let range = try #require(AppSource.bodyRange(of: call, in: source, within: site.offset..<scalars.count))
                    let inset = AppSource.code(String(String.UnicodeScalarView(scalars[range])))
                    held.append(known.first { inset.contains($0) } ?? "\(URL(fileURLWithPath: path).lastPathComponent): \(inset)")
                }
            }
        }
        #expect(held.sorted() == ["ChangeNoteBar()", "IgnoreUndoBar()", "IgnoreUndoBar()", "IgnoreUndoBar()", "IgnoreUndoBar()",
                                  "QuickCreateBar()", "SelfCheckBar {", "SelfCheckBar {", "actionBar(", "applyBar(", "cloudNote", "footer", "iOSAsksNote",
                                  "shareBar", "splitBar("],
                "\(held.sorted())")
    }

    /// The buttons in those bars, by identifier: each shows its words large on a long press. The
    /// onboarding's four ("onboarding.letsGo", "onboarding.start", "access.settings",
    /// "access.continue") share one viewer on the footer (`theOnboardingButtonShowsItsWordsLarge`).
    static let buttons: [(file: String, identifier: String)] = [
        ("App/Albumist/Views/PlanReviewView.swift", "plan.apply"),
        ("App/Albumist/Views/ProposalViews.swift", "proposal.notNow"),
        ("App/Albumist/Views/ProposalViews.swift", "proposal.create"),
        ("App/Albumist/Views/TripWorkshopView.swift", "workshop.split"),
        ("App/Albumist/Views/SelfCheck/SelfCheckTripView.swift", "selfCheck.openTrip"),
        ("App/Albumist/Views/SelfCheck/SelfCheckTripView.swift", "selfCheck.confirm"),
        ("App/Albumist/Views/TripShare/TripShareView.swift", "tripShare.go"),
    ]

    @Test(arguments: buttons.map(\.identifier))
    func eachButtonShowsItsWordsLarge(_ identifier: String) throws {
        let file = try #require(Self.buttons.first { $0.identifier == identifier }?.file)
        let chain = try #require(Self.chain(before: ".accessibilityIdentifier(\"\(identifier)\")", in: try AppSource.read(file)))
        #expect(chain.contains { $0.hasPrefix(".accessibilityShowsLargeContentViewer") }, "\(identifier): \(chain)")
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

    /// The texts the image tests measure at the cap (`ScreenChecks.pinnedBarTexts`, PR #68) are
    /// texts of a capped bar, and the image tests take the styles at the cap: UIKit's
    /// `.accessibilityMedium` is the first accessibility size, `DynamicTypeSize.accessibility1`.
    @Test func theTextsMeasuredAtTheCapAreInACappedBar() throws {
        let onboarding = AppSource.code(try AppSource.read("App/Albumist/Views/OnboardingView.swift"), keepStrings: true)
        let access = try #require(AppSource.body(of: "private var access: some View", in: onboarding))
        let footer = try #require(access.range(of: "footer: {"), "\(access)")
        #expect(access[footer.upperBound...].trimmingCharacters(in: .whitespacesAndNewlines).hasPrefix("accessButton"), "\(access)")
        var bodies = [try #require(AppSource.body(of: "private var accessButton: some View", in: onboarding))]
        for bar in Self.bars where !bar.file.hasSuffix("OnboardingView.swift") {
            bodies.append(try #require(AppSource.body(of: bar.path, in: try AppSource.read(bar.file))))
        }
        for identifier in ScreenChecks.pinnedBarTexts {
            #expect(bodies.contains { $0.contains(".accessibilityIdentifier(\"\(identifier)\")") }, "\(identifier) is in no capped bar")
        }
        let images = try AppSource.read("App/AlbumistTests/ScreenImageTests.swift")
        #expect(images.contains("ScreenRendering.lineFonts(variant, upTo: .accessibilityMedium)"))
        #expect(images.contains("pinnedFonts: pinnedFonts)"))
    }

    /// The modifier lines right above `line` (comments between them are passed over, not kept):
    /// the chain it ends.
    static func chain(before line: String, in source: String) -> [String]? {
        let lines = source.components(separatedBy: "\n")
        guard let index = lines.firstIndex(where: { $0.trimmingCharacters(in: .whitespaces) == line }) else { return nil }
        var chain: [String] = []
        for above in lines[..<index].reversed() {
            let trimmed = above.trimmingCharacters(in: .whitespaces)
            guard trimmed.hasPrefix(".") || trimmed.hasPrefix("//") else { break }
            if trimmed.hasPrefix(".") { chain.append(trimmed) }
        }
        return chain.reversed()
    }
}
