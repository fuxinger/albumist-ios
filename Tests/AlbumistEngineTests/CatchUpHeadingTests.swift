import Foundation
import Testing
import AlbumistTestSupport

/// The analysis card while a run that goes on catches up (design review A144, 16.12.2026, D-25).
/// Its heading said "Macht da weiter, wo sie aufgehört hat": a sentence without a subject, so a
/// newcomer could not tell who goes on and who "sie" is (LAIE-45). On the 375 pt screen that long
/// heading pushed Pause under it to the left, while on the larger screen and in English Pause stood
/// beside it (HIG-4). Now the heading names the analysis, and the round Pause keeps its place at the
/// top right with the heading wrapping beside it; only a text button ("Fortsetzen", "Jetzt
/// versuchen") and the largest text sizes still move under the heading when the line has no room
/// (B5). Test gap: no test looked at the heading's words or at where Pause stands.
///
/// The App does not build on Linux, so this reads its code (`AppSource`); the card is drawn on the
/// Mac in every variant by `ScreenImageTests.theCatchingUpCardNamesTheStepItChecksAgain`.
@Suite("Catch-up heading")
struct CatchUpHeadingTests {
    private static func code(_ declaration: String, keepStrings: Bool = false) throws -> String {
        AnalysisCardGlanceTests.plain(try AnalysisCardGlanceTests.code(["struct AnalysisProgressCard", declaration],
                                                                        keepStrings: keepStrings))
    }

    @Test func theHeadingSaysWhoGoesOn() throws {
        let title = try Self.code("private var title: String", keepStrings: true)
        let catchingUp = AnalysisCardGlanceTests.plain(
            #"if catchingUp != nil { return String(localized: "Die Analyse macht da weiter, wo sie aufgehört hat") }"#)
        #expect(title.contains(catchingUp), "the heading while it catches up has no subject: \(title)")
        let card = AppSource.code(try AppSource.read(AnalysisCardGlanceTests.file), keepStrings: true)
        #expect(!card.contains("\"Macht da weiter"), "a heading without its subject is left in the card")
    }

    /// Outside the largest text sizes the round Pause shares one row with the heading, which takes
    /// the rest of the width and wraps; `ViewThatFits` decides only for a text button and the largest
    /// sizes. Which button is round is the same switch as the button itself: every case that shows
    /// a text button is not round, Pause is.
    @Test func pauseKeepsItsPlaceBesideTheHeading() throws {
        let header = try Self.code("private var header: some View")
        let row = AnalysisCardGlanceTests.plain("""
            if controlIsRound, !typeSize.isAccessibilitySize {
                HStack(alignment: .center, spacing: Theme.Spacing.s) {
                    heading
                        .frame(maxWidth: .infinity, alignment: .leading)
                    control
                }
            } else {
                ViewThatFits(in: .horizontal) {
            """)
        #expect(header.contains(row), "Pause does not keep its place beside the heading: \(header)")

        let round = try Self.code("private var controlIsRound: Bool")
        let control = try Self.code("private var control: some View")
        // Each case of the switch with what it shows, up to the next case.
        let starts = control.ranges(of: /case\.|default:/).map(\.lowerBound) + [control.endIndex]
        let cases = zip(starts, starts.dropFirst()).map { String(control[$0..<$1]) }
        #expect(cases.count == 4, "\(control)")
        for part in cases {
            let label = String(part.prefix { $0 != ":" })
            if part.contains("CardTextButton(") {
                #expect(round.contains(label + ":false"), "a text button counts as round: \(label)")
            } else if part.contains("PauseSymbol()") {
                #expect(label == "default" && round.contains("default:true"), "Pause does not count as round: \(label)")
            }
        }
    }
}
