import Foundation
import Testing
@testable import AlbumistCore
import AlbumistTestSupport

/// The dark mode's light as the App uses it (E30-148). What it looks like and that every word on it stays readable is core
/// (`PageLightTests`); these tests read the App's code, which does not build on Linux.
@Suite("Page light in the App")
struct PageLightSourceTests {
    static let view = "App/Albumist/DesignSystem/PageLight/PageLightView.swift"

    /// The core checks the light against the App's own `Theme.secondaryText` of dark mode.
    @Test func theCoreHasTheAppsSecondaryText() throws {
        let theme = try PhotoTintSourceTests.code(PhotoTintSourceTests.theme)
        let block = theme[try #require(theme.range(of: "static let secondaryText")).upperBound...]
        let found = try #require(block.firstMatch(of: /red: high \? [\d.]+ : ([\d.]+), green: high \? [\d.]+ : ([\d.]+), blue: high \? [\d.]+ : ([\d.]+)/))
        let (red, green, blue) = (Double(found.output.1)!, Double(found.output.2)!, Double(found.output.3)!)
        #expect(SRGB(red: red, green: green, blue: blue) == PageLight.secondaryText)
    }

    /// Light comes only from a page's large photo (E30-148): a suggestion's and a trip's cover, the start page's stage and a
    /// country's photo; every other page has the calm ground alone. Only in dark mode, never with Increase Contrast or Reduce
    /// Transparency, never read out.
    @Test func onlyAPagesLargePhotoShines() throws {
        let file = try PhotoTintSourceTests.code(Self.view)
        let shows = try PhotoTintSourceTests.body(["struct ShowsPageLight", "var wrappedValue: Bool"], in: file)
        #expect(shows.contains("scheme == .dark && contrast != .increased && !reduceTransparency"), "\(shows)")
        let view = try PhotoTintSourceTests.body(["struct PageLightView", "var body: some View"], in: file)
        #expect(view.contains("if shows, let image {") && view.contains(".accessibilityHidden(true)") && view.contains(".allowsHitTesting(false)"), "\(view)")
        var places: Set<String> = []
        for path in AppSource.swiftFiles(under: "App/Albumist") where !path.hasSuffix("PageLightView.swift") {
            let code = try PhotoTintSourceTests.code(path)
            if code.contains("PageLightView(") || code.contains(".shinesOntoPage(") { places.insert(URL(fileURLWithPath: path).lastPathComponent) }
        }
        #expect(places == ["ProposalViews.swift", "TravelStagePage.swift", "PhotoGlow.swift"], "\(places.sorted())")
        let page = try PhotoTintSourceTests.code(PhotoTintSourceTests.page)
        let cover = try PhotoTintSourceTests.body(["struct ProposalDetailView", "private func cover("], in: page)
        #expect(cover.contains(".shinesOntoPage(tint)"), "\(cover)")
    }

    /// While the photo passes under the bar its light stays there, and only as long the system's own edge is off
    /// (blind review of 24.12.2026, S1); on the scroll view itself, before it reaches up under the bar.
    @Test func theLightStaysUnderTheBar() throws {
        let bar = try PhotoTintSourceTests.body(["struct PageLightBar", "func body(content: Content)"], in: PhotoTintSourceTests.code(Self.view))
        #expect(bar.contains("let isOn = shows && colours?.above != nil && !way.isOver"), "\(bar)")
        #expect(bar.contains(".scrollEdgeEffectHidden(isOn, for: .top)") && bar.contains("if isOn && way.isUnderBar {"), "\(bar)")
        let page = try PhotoTintSourceTests.body(["struct ProposalDetailView", "var body: some View"], in: PhotoTintSourceTests.code(PhotoTintSourceTests.page))
        let lit = try #require(page.range(of: ".modifier(PageLightBar(colours: tint, top: coverTop, aspectRatio: coverRatio))"), "\(page)")
        let reaches = try #require(page.range(of: ".ignoresSafeArea(edges: .top)"), "\(page)")
        #expect(lit.upperBound < reaches.lowerBound, "\(page)")
    }
}
