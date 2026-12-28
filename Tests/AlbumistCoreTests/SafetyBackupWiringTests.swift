import Foundation
import Testing
import AlbumistTestSupport

/// Where the app wires the copy of the decisions (audit 9.12.2026, PRIV-14, N-03, N-04, N-07),
/// read from the App's source (`AppSource`; the App needs a Mac, these rules run on Linux in
/// seconds). What the store and the start do: `SafetyBackupRestoreFailureTests`,
/// `UnreadableValuesTests`, `StartValuesTests`. Breaks these catch: the copy written before the start
/// checked it, from a start that failed or while a restore did not get through; the rule set before
/// the outcome of a try is known; a run starting while the decisions are missing; no new try at a
/// return to the app; the values a start reads read before unreadable ones were set aside; a
/// failure of the restore swallowed again; the refinement or a change to Photos while the copy is not
/// all back (second review).
@Suite("The copy of the decisions: where the app wires it")
struct SafetyBackupWiringTests {
    static let model = "App/Albumist/Model/AppModel.swift"
    static let launch = "Sources/AlbumistStore/SafetyBackupLaunch.swift"
    static let overview = "App/Albumist/Views/OverviewView.swift"

    static func modelCode() throws -> String { AppSource.code(try AppSource.read(Self.model)) }

    /// `text` holds `first` and, after it, `then`.
    static func order(_ text: String, _ first: String, _ then: String) -> Bool {
        guard let a = text.range(of: first), let b = text.range(of: then, range: a.upperBound..<text.endIndex) else { return false }
        return a.upperBound <= b.lowerBound
    }

    /// N-03, N-04, PRIV-14: the copy is written only through the one rule, before any snapshot.
    @Test func theCopyIsWrittenOnlyAfterACheckedStart() throws {
        let write = try #require(AppSource.body(of: "private func writeSafetyBackup()", in: try Self.modelCode()))
        let rule = "SafetyBackupWriter.mayWrite(startChecked: restoreChecked, startFailed: startFailed, restoreFailed: restoreFailed != nil)"
        #expect(write.contains(rule))
        #expect(Self.order(write, rule, "store.safetyBackupSnapshot()"), "a snapshot is taken before the rule")
        let failed = try #require(AppSource.body(of: "private var startFailed: Bool", in: try Self.modelCode()))
        #expect(failed.contains("if case .failed = phase { return true }"))
    }

    /// Every start checks the copy anew, and the rule changes only from the outcome of a try, after
    /// its awaits (N-07).
    @Test func theRuleChangesOnlyFromTheOutcomeOfATry() throws {
        let code = try Self.modelCode()
        let load = try #require(AppSource.body(of: "private func load()", in: code))
        #expect(Self.order(load, "guard phase == .loading else { return }", "restoreChecked = false"))
        #expect(Self.order(load, "restoreChecked = false", "self.store = store"), "the database is open before the start forgot the last check")
        let restore = try #require(AppSource.body(of: "private func restoreFromBackupIfNeeded(", in: code))
        let outcome = "let outcome = await SafetyBackup.restoreAtLaunch(from: url, into: store)"
        #expect(restore.contains(outcome))
        for line in ["restoreChecked = true\n        restoreFailed = outcome.failed", "libraryRestoreWaits = outcome.albums == .waiting"] {
            #expect(Self.order(restore, outcome, line), "\(line) is not set from the outcome")
        }
        // Set in two places only: forgotten at the start of `load`, and from an outcome.
        #expect(code.components(separatedBy: "restoreFailed = ").count == 3, "the rule is set elsewhere as well")
        #expect(!code.contains("pendingLibraryRestore"))
    }

    /// PRIV-14: no run while what of the copy did not come back is missing. The run asked for waits
    /// (one the user asked for keeps its cause, so it still ends a Pause) and starts once everything is
    /// in; a return to the app (also to "Kein Zugriff") and a run the user asks for try again.
    @Test func noRunWhileTheRestoreIsNotDone() throws {
        let code = try Self.modelCode()
        let start = try #require(AppSource.body(of: "private func startAnalysisNow(", in: code))
        #expect(Self.order(start, "if restoreFailed != nil {\n            holdUntilRestored(scope: scope, mode: mode, cause: cause)\n            return",
                           "analysis.isRunning = true"))
        let hold = try #require(AppSource.body(of: "private func holdUntilRestored(", in: code))
        #expect(hold.contains("cause: cause.joined(with: queued?.cause)"), "a request held before is lost")
        #expect(hold.contains("if cause.isUserInitiated { Task { await retryRestore() } }"))
        let held = try #require(AppSource.body(of: "private func startAnalysisAfterRestore()", in: code))
        for line in ["guard restoreFailed == nil, let queued = analysisAfterRestore else { return }", "analysisAfterRestore = nil",
                     "startAnalysis(scope: queued.scope, mode: queued.mode, cause: queued.cause)"] {
            #expect(held.contains(line), "\(line)")
        }
        let retry = try #require(AppSource.body(of: "func retryRestore()", in: code))
        #expect(retry.contains("guard restoreFailed != nil, !restoreRetrying else { return }"), "a tap during a try says it failed")
        // The message names what is still missing after the try, not what was missing before (K2).
        #expect(Self.order(retry, "await restoreAgain()", "switch restoreFailed {"))
        let again = try #require(AppSource.body(of: "private func restoreAgain()", in: code))
        #expect(Self.order(again, "if outcome.restored { await reloadRestoredState(store) }", "startAnalysisAfterRestore()"))
        let load = try #require(AppSource.body(of: "private func load()", in: code))
        #expect(Self.order(load, "guard phase == .loading else { return }", "analysisAfterRestore = nil"), "a run held before a rebuild starts later")
        let active = try #require(AppSource.body(of: "func sceneBecameActive()", in: code))
        #expect(Self.order(active, "await refreshAccess()\n                if restoreFailed != nil { await restoreAgain() }", "return"))
        #expect(Self.order(active, "if restoreFailed != nil {\n            Task { await restoreAgain() }\n            return", "analysis.isRunning"))
    }

    /// Second review of PRIV-14: what else waits while the copy is not all back. The refinement at
    /// night tries the restore first and does not run while it failed (S2: it would analyse with the
    /// standard settings, place names online included). No change to Photos while album records of
    /// the copy wait or a try failed (S3: a plan's own records would keep the copy's out for good):
    /// said, and the access is read anew and a failed try made again, also at each return to the app.
    /// "Neu aufbauen" forgets the check of the failed start before anything can write the copy (K5),
    /// and a copy without a date keeps the day the card named (K3).
    @Test func refinementAndChangesWaitAsWell() throws {
        let code = try Self.modelCode()
        let refine = try #require(AppSource.body(of: "private func refine()", in: code))
        #expect(Self.order(refine, "if phase == .loading { await bootstrap() }", "if restoreFailed != nil { await restoreAgain() }"))
        #expect(Self.order(refine, "if restoreFailed != nil { await restoreAgain() }", "refinePass("))
        let pass = try #require(AppSource.body(of: "private func refinePass(", in: code))
        #expect(Self.order(pass, "restoreFailed == nil", "pipeline.run("), "the refinement runs while the restore failed")
        let claim = try #require(AppSource.body(of: "private func claimExecution()", in: code))
        let gate = "if libraryRestoreWaits || restoreFailed != nil {"
        #expect(Self.order(claim, gate, "Task { await restoreBeforeChanges() }\n            return false"))
        #expect(Self.order(claim, gate, "executionClaimed = true"))
        let before = try #require(AppSource.body(of: "private func restoreBeforeChanges()", in: code))
        #expect(Self.order(before, "await refreshAccess()", "if restoreFailed != nil { await retryRestore() }"))
        let access = try #require(AppSource.body(of: "func refreshAccess()", in: code))
        #expect(access.contains("await restoreWaitingLibraryState()"))
        let active = try #require(AppSource.body(of: "func sceneBecameActive()", in: code))
        #expect(Self.order(active, "if libraryRestoreWaits { Task { await refreshAccess() } }", "analysis.isRunning"))
        // "Erneut versuchen" too (finding Z636).
        let over = try #require(AppSource.body(of: "private func startOver()", in: code))
        #expect(Self.order(over, "restoreChecked = false", "phase = .loading"))
        for way in ["func rebuildAfterFailure()", "func startAgain()"] {
            #expect(try #require(AppSource.body(of: way, in: code)).contains("await startOver()"), "\(way)")
        }
        let restore = try #require(AppSource.body(of: "private func restoreFromBackupIfNeeded(", in: code))
        #expect(restore.contains("let date = outcome.copyDate ?? restoredFromBackup?.date ?? Date()"))
    }

    /// N-03: the values a start reads are checked right after the restore, before the first of them
    /// is read; the app's keys are the checked ones. A new try reads them the same way and keeps a
    /// more private choice the app holds.
    @Test func unreadableValuesAreSetAsideBeforeTheStartReadsThem() throws {
        let code = try Self.modelCode()
        let load = try #require(AppSource.body(of: "private func load()", in: code))
        #expect(Self.order(load, "await restoreFromBackupIfNeeded(store)", "try await setAsideUnreadableValues(store)"))
        #expect(Self.order(load, "try await setAsideUnreadableValues(store)", "store.value(OrganizationSettings.self"))
        #expect(Self.order(load, "try await setAsideUnreadableValues(store)", "pipeline = AnalysisPipeline("))
        for key in ["settings", "decisions", "titles"] {
            #expect(code.contains("static let \(key) = StartValues.key(.\(key))"), "\(key)")
        }
        let reload = try #require(AppSource.body(of: "private func reloadRestoredState(", in: code))
        #expect(Self.order(reload, "try await setAsideUnreadableValues(store)", "store.value(OrganizationSettings.self"))
        // A more private choice the app holds stays over the copy's, also when storing it failed, before
        // the analysis gets the settings, and is stored anew (round 2, N3).
        #expect(Self.order(reload, "let chosen = settings", "store.value(OrganizationSettings.self"))
        let kept = "let privacy = settings.privacy.keepingStricterChoices(of: chosen.privacy)"
        #expect(Self.order(reload, "store.value(OrganizationSettings.self", kept))
        #expect(Self.order(reload, kept, "await pipeline?.update(settings: settings)"))
        #expect(Self.order(reload, "await pipeline?.update(settings: settings)", "if keepsChoice || keepsReminders { saveSettings() }"))
    }

    /// The restore never swallows a failure again (`try?` in the launch code hid PRIV-14).
    @Test func theRestoreSwallowsNoFailure() throws {
        let launch = AppSource.code(try AppSource.read(Self.launch))
        #expect(!launch.contains("try?"))
    }

    /// The card: its states and words, "Erneut versuchen" (and no "OK") while something is missing.
    /// The new states say it in two lines, the rest behind "Mehr erfahren" (decision 8A, `LearnMore`;
    /// the length is `check_strings.py`'s).
    @Test func theCardSaysWhatIsMissingAndOffersANewTry() throws {
        let card = AppSource.code(try #require(AppSource.body(of: "struct RestoredFromBackupCard", in: try AppSource.read(Self.overview))),
                                  keepStrings: true)
        for words in ["Label(\"Sicherung nicht lesbar\"", "Label(\"Entscheidungen noch nicht zurückgeholt\"", "Label(\"Noch nicht alles zurückgeholt\"",
                      "LearnMore(short: Text(\"Albumist startet ohne die Sicherung. Sie bleibt unverändert aufbewahrt.\")",
                      "LearnMore(short: Text(\"Die Sicherung bleibt unverändert. Die Analyse wartet, bis deine Entscheidungen zurück sind.\")",
                      "LearnMore(short: Text(\"Die Alben von Albumist und der Verlauf fehlen noch. Die Analyse wartet, bis alles zurück ist.\")",
                      "Albumist konnte die Sicherung deiner Entscheidungen nicht lesen und beginnt darum ohne sie.",
                      "Albumist konnte deine Entscheidungen aus der Sicherung vom \\(date) noch nicht übernehmen",
                      "Die Alben von Albumist und der Verlauf aus der Sicherung vom \\(date) ließen sich noch nicht",
                      "Albumist versucht es jedes Mal neu, wenn du die App öffnest."] {
            #expect(card.contains(words), "\(words)")
        }
        // While album records are missing, the card does not say the decisions came back: they may
        // not have been due at all (K3).
        let albums = try #require(card.range(of: "} else if restore.notYet == .albums {"))
        let rest = card[albums.upperBound...]
        let missing = rest[..<(rest.range(of: "} else {")?.lowerBound ?? rest.endIndex)]
        #expect(!missing.contains("hat deine Entscheidungen"))
        let retry = "Button(\"Erneut versuchen\") { Task { await model.retryRestore() } }"
        #expect(Self.order(card, "if restore.notYet != nil {", retry))
        #expect(Self.order(card, retry, ".accessibilityIdentifier(\"overview.restoredFromBackup.retry\")"))
        #expect(Self.order(card, ".accessibilityIdentifier(\"overview.restoredFromBackup.retry\")", "} else {\n                Button(\"OK\")"))
    }
}
