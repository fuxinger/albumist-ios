import Foundation
import Testing
import AlbumistTestSupport

/// U-01 in the App (decision Fuchs 29.11.2026): the overview hands the open suggestions to
/// `SortedCountCard` and shows "N Vorschläge bereit · Ansehen", which scrolls to them. The rule is
/// tested in `SuggestionsReadyCardTests`; the App does not build on Linux, so this reads its code.
@Suite("Overview before the first album (U-01)")
struct SuggestionsReadySourceTests {
    static let file = "App/Albumist/Views/OverviewView.swift"

    @Test func theCardGetsTheOpenSuggestions() throws {
        let code = AppSource.code(try AppSource.read(Self.file))
        // The card's facts, in one place for the card and the analysis line below it (D-19).
        let make = try #require(AppSource.calls(of: "SortedCountCard.Input(", in: code).first)
        #expect(make.contains("openSuggestions: model.startOpenCount"), "\(make)")
        #expect(make.contains("recounted: model.recountNote != nil"), "\(make)")
        // The start page's count, from the same open suggestions and areas as its cards.
        let start = AppSource.code(try AppSource.read("App/Albumist/Model/AppModel+Start.swift"))
        let count = try #require(AppSource.body(of: "var startOpenCount: Int", in: start))
        #expect(count.contains("StartPage.openCount(proposals: proposals, open: startOpenIDs, areas: startAreas)"), "\(count)")
        let page = try #require(AppSource.body(of: "func startPage(_ page: StartPageState) -> StartPage", in: start))
        #expect(page.contains("open: startOpenIDs"), "\(page)")
        #expect(page.contains("areas: startAreas"), "\(page)")
    }

    @Test func theRowNamesThemAndScrollsToThem() throws {
        let source = try AppSource.read(Self.file)
        let code = AppSource.code(source, keepStrings: true)
        let card = try #require(code.range(of: "case .suggestionsReady(let count):"))
        let next = try #require(code.range(of: "case .ring(let ring):", range: card.upperBound..<code.endIndex))
        let row = String(code[card.upperBound..<next.lowerBound])
        #expect(row.contains("Vorschläge bereit"), "\(row)")
        #expect(row.contains("Text(\"Ansehen\")"), "\(row)")
        #expect(row.contains("showSuggestions += 1"), "\(row)")
        #expect(row.contains("chevron: true"), "\(row)")
        #expect(row.contains(".accessibilityIdentifier(\"overview.suggestionsReady\")"), "\(row)")
        #expect(code.contains("proxy.scrollTo(StartPageAnchor.suggestions, anchor: .top)"))
        // Since the start page "Reisen" (draft 1 of A95) the ring card is at the top of "Vorschläge": "Ansehen"
        // brings what is under it to the top, the part of the page the anchor marks.
        let sections = AppSource.code(try AppSource.read("App/Albumist/Views/Start/StartSections.swift"), keepStrings: true)
        let page = try #require(AppSource.body(of: ["struct StartSections", "var body: some View"], in: sections))
        let ring = try #require(page.range(of: "StartSuggestionsHeader()"), "no title of „Vorschläge“ above the ring")
        let anchor = try #require(page.range(of: ".id(StartPageAnchor.suggestions)"), "no anchor for „Ansehen“")
        #expect(ring.upperBound < anchor.lowerBound, "the anchor is not under the ring card")
        #expect(page.contains(".accessibilityIdentifier(\"overview.suggestions\")"))
        let anchors = AppSource.code(try AppSource.read("App/Albumist/Views/Start/StartSectionHeader.swift"), keepStrings: true)
        #expect(anchors.contains("static let suggestions = \"overview.suggestions\""), "the anchor (`StartPageAnchor`)")
        // VoiceOver goes with the scroll to the suggestions (review Fable 29.11., M2).
        let change = try #require(AppSource.body(of: ".onChange(of: showSuggestions)", in: source))
        #expect(change.contains("suggestionsFocused = true"), "\(change)")
        #expect(code.contains("suggestionsFocus: $suggestionsFocused"))
        #expect(page.contains(".accessibilityFocused(suggestionsFocus)"))
    }
}
