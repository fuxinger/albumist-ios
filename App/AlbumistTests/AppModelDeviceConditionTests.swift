import Foundation
import Testing
import AlbumistCore
import AlbumistEngine
import AlbumistStore
@testable import Albumist

/// DeviceConditionUITests test01 (heat) and test02 (battery, Low Power Mode) without a screen
/// (rebuild stage S6, plan of 26.11.2026 section 4): the model's part of what the card shows.
/// The pipeline's waits and how the tick feeds them to the card are tested on Linux
/// (`DeviceConditionCardTests`, `DeviceConditionRunTests`), the card's words for each state too
/// (`DeviceConditionCardWordsTests`); here `AppModel.updateCard` turns the model's state into the
/// card the screen draws. A break it catches: `updateCard` no longer passing `analysis.waiting`
/// to the card's inputs (the card says "Bildinhalte werden erkannt" while the run waits).
@Suite("AppModel: the analysis card while the device makes the run wait")
@MainActor
struct AppModelDeviceConditionTests {
    static let position = AnalysisCardState.Position(step: AnalysisStep(.content), completed: 40, total: 150)

    /// A run in the image step, 40 of 150 photos, waiting for `waiting` (nil: working).
    func running(waiting: PauseReason?) -> AppModel {
        let model = AppModel()
        model.analysis.isRunning = true
        model.analysis.stage = .content
        model.analysis.completed = 40
        model.analysis.total = 150
        model.analysis.waiting = waiting
        model.updateCard()
        return model
    }

    /// "A hot iPhone did not show that the analysis waits": the card waits for cooling, keeps the
    /// position, and goes back to the running card when the pipeline says the wait is over.
    @Test func aHotPhoneShowsTheWaitAndThenTheRunAgain() {
        let model = running(waiting: .thermal)
        #expect(model.analysisCard == .waiting(.cooling, Self.position))
        model.analysis.waiting = nil
        model.updateCard()
        guard case .running(let position, _, _, _)? = model.analysisCard else {
            Issue.record("The analysis kept waiting after the iPhone cooled down: \(String(describing: model.analysisCard))")
            return
        }
        #expect(position == Self.position)
    }

    /// "Low battery was worded as heat": the battery has its own wait.
    @Test func aNearlyEmptyBatteryShowsItsOwnWait() {
        let model = running(waiting: .batteryLow)
        #expect(model.analysisCard == .waiting(.charging, Self.position))
        model.analysis.waiting = nil
        model.updateCard()
        #expect(model.analysisCard != .waiting(.charging, Self.position), "The analysis kept waiting for the charger")
    }

    /// "A hot iPhone ended the analysis" / "The analysis waits for a tap after low battery": a
    /// run that ended without the user's Pause is never the paused card with "Fortsetzen".
    @Test(arguments: [PauseReason.thermal, .batteryLow])
    func aRunThatEndedAfterAWaitIsNotPaused(waited: PauseReason) {
        let model = running(waiting: waited)
        model.analysis.isRunning = false
        model.analysis.waiting = nil
        model.analysis.stage = nil
        model.updateCard()
        #expect(!model.analysis.isPausedByUser)
        if case .paused? = model.analysisCard { Issue.record("The run ended as paused after waiting for \(waited)") }
    }
}

/// DeviceConditionUITests.test06 asserted "Speicher deines iPhone ist voll" in the alert of the
/// analysis and on the plan: both say the error's `localizedDescription`
/// (`AppModel.startAnalysis`, `execute`), which for SQLite's full disk is the sentence of
/// StorageFullMessage.swift. The rest of test06 is on Linux: `DiskFullPlanTests`,
/// `DeviceConditionRunTests.fullDiskDuringTheAnalysisThenSpaceAgainEndsWithEveryPhoto`.
@Suite("A full disk is said in words")
struct StorageFullMessageTests {
    static let key = "Der Speicher deines iPhone ist voll, darum konnte Albumist gerade nichts sichern. "
        + "Gib etwas Speicher frei, dann geht es dort weiter, wo es aufgehört hat."

    @Test func aFullDiskGetsTheSentenceTheUserCanActOn() throws {
        let full = SQLiteError(code: 13, message: "database or disk is full")
        #expect(full.localizedDescription == Bundle.main.localizedString(forKey: Self.key, value: nil, table: nil))
        // In English too (the catalog has it).
        let path = try #require(Bundle.main.path(forResource: "en", ofType: "lproj"))
        let english = try #require(Bundle(path: path)).localizedString(forKey: Self.key, value: nil, table: nil)
        #expect(english != Self.key && english.lowercased().contains("full"))
    }

    /// Every other database error keeps its technical words for the diagnostic report.
    @Test func otherDatabaseErrorsKeepTheirOwnWords() {
        let busy = SQLiteError(code: 5, message: "database is locked")
        #expect(busy.localizedDescription != Bundle.main.localizedString(forKey: Self.key, value: nil, table: nil))
        #expect(busy.errorDescription == nil)
    }
}
