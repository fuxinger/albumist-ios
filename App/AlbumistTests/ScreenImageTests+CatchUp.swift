import Foundation
import SwiftUI
import Testing
import UIKit
import AlbumistEngine
import AlbumistTestSupport
@testable import Albumist

/// The analysis card while a run that goes on catches up (Z122), in the suite "Screen images"
/// (serialized: one window drawn at a time), in a file of its own for the length of
/// `ScreenImageTests.swift`.
extension ScreenImageTests {
    /// After "Fortsetzen" the card holds the count where the analysis stopped ("Die Analyse macht da
    /// weiter, wo sie aufgehört hat", 210 of 50,247 photos) while it checks the steps before that again;
    /// at 50,000 photos nothing on it moved for 13.6 to 14.7 s (Z122, UI stress runs of 22.11.,
    /// 29.11. and 6.12.). Its short line now names that step with the step's own count ("Vorher
    /// noch: Reisen werden erkannt · 12.000 von 38.234 Fotos"). Drawn in every variant of the run
    /// for the pictures of the PR (`PREVIEW_JPEG screen-catch-up-…`) and checked as every screen;
    /// what VoiceOver says is checked on Linux (`AnalysisCardGlanceTests`), when the line shows
    /// in `CatchUpLineTests`.
    @Test(arguments: ScreenVariant.forThisRun)
    func theCatchingUpCardNamesTheStepItChecksAgain(_ variant: ScreenVariant) async throws {
        let model = AppModel()
        let held = AnalysisCardState.Position(step: .content, completed: 210, total: 50_247)
        let recheck = AnalysisCardState.Position(step: .trips, completed: 12_000, total: 38_234)
        model.analysisRecheck = recheck
        let state = AnalysisCardState.running(held, slower: nil, appleWait: false, catchingUp: AnalysisStep.content.number)
        let card = AnalysisProgressCard(state: state)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 26, style: .continuous))
            .padding(Theme.Spacing.l)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .background(Color(uiColor: .systemGroupedBackground))
        let shown = try await ScreenRendering.render(card, variant, model: model, expecting: ["analysis.progress"])
        defer { shown.close() }
        ScreenRendering.emit("screen-catch-up-\(variant.name)", shown)
        let elements = shown.elements()
        print("SCREEN_TREE catch-up \(variant.name): \(elements.map { "'\($0.label)' #\($0.identifier) \($0.frame)" })")
        #expect(model.analysisRecheck == recheck, "catch-up \(variant.name): the line went away while it was drawn")
        #expect(elements.contains { $0.identifier == "analysis.progress" }, "catch-up \(variant.name): the progress was not read back")
        let findings = ScreenChecks.findings(in: elements, screen: shown.bounds, english: variant.english,
                                             fonts: ScreenRendering.lineFonts(variant))
        for finding in findings {
            print("SCREEN_FAIL catch-up \(variant.name) | \(finding)")
            Issue.record("catch-up \(variant.name): \(finding)")
        }
        if findings.isEmpty { print("SCREEN_OK catch-up \(variant.name) | \(AnalysisText.rechecking(recheck))") }
    }
}
