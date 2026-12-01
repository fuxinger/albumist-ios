import Foundation
import Testing
import AlbumistTestSupport

/// The rest of the usability review of 28.11.2026 (U-07 to U-14, draft for Fuchs 30.11.): what
/// only the App's screens show. The App does not build on Linux, so these read its code; the
/// rules behind them have their own tests in the core.
@Suite("Usability review, U-07 to U-14")
struct UsabilityRestSourceTests {
    static func code(_ path: String) throws -> String {
        AppSource.code(try AppSource.read(path), keepStrings: true)
    }

    /// U-14: without access, "Weiter" is as big as a main button and says what comes next.
    @Test func noAccessSaysWhatWeiterDoes() throws {
        let view = AppSource.code(try #require(AppSource.body(of: "struct NoPhotoAccessView",
                                                              in: try AppSource.read("App/Albumist/Views/RootView.swift"))),
                                  keepStrings: true)
        let button = try #require(view.range(of: ".accessibilityIdentifier(\"access.continue\")"))
        let before = String(view[..<button.lowerBound])
        #expect(before.contains(".controlSize(.large)"), "\(before)")
        #expect(before.contains("Text(\"Weiter\").frame(maxWidth: .infinity)"), "\(before)")
        #expect(view.contains("Text(\"Danach fragt iOS, ob Albumist deine Fotos lesen darf.\")"))
    }

    /// U-12: a history row offers "Rückgängig machen" by swipe and long press, by the receipt's
    /// rule and with the receipt's question; the receipt's button asks the same rule.
    @Test func aHistoryRowTakesAChangeBack() throws {
        let settings = try Self.code("App/Albumist/Views/SettingsView.swift")
        let row = try #require(AppSource.body(of: "struct HistoryRow: View", in: settings))
        #expect(row.contains(".modifier(HistoryRowUndo(plan: plan, onUndo: onUndo))"), "\(row)")
        let undo = try #require(AppSource.body(of: "struct HistoryRowUndo: ViewModifier", in: settings))
        // The list asks, not the row: a question on the swiped row did not show (smoke run 46547347846).
        let list = try #require(AppSource.body(of: "struct HistoryView: View", in: settings))
        #expect(list.contains("HistoryRow(plan: plan, cover: covers[plan.id]) { undoAsk = $0 }"), "\(list)")
        #expect(!undo.contains(".confirmationDialog"), "\(undo)")
        #expect(undo.contains("PlanReceipt.offersUndo(plan, undone: model.undonePlans.contains(plan.id))"))
        #expect(undo.contains(".swipeActions(edge: .trailing, allowsFullSwipe: false)"))
        #expect(undo.contains(".contextMenu"))
        // The receipt's question, also for the rest of a plan taken back in part (second check of U-12).
        #expect(list.contains(".confirmationDialog(UndoQuestion.title(rest: undoAsk?.rest ?? false), isPresented: undoAsked,"))
        #expect(list.contains("UndoQuestion.button(rest: ask.rest)"))
        #expect(list.contains("DeleteQuestionNote.message(UndoQuestion.note(rest: ask.rest), deletes: ask.deletes)"))
        #expect(undo.contains("let rest = await model.undoneInPart(plan)"))
        #expect(undo.contains("onUndo(HistoryUndoAsk(plan: plan, deletes: deletes, rest: rest))"))
        let receipt = try Self.code("App/Albumist/Views/PlanReceiptView.swift")
        #expect(receipt.contains(".confirmationDialog(UndoQuestion.title(rest: partlyUndone)"))
        #expect(receipt.contains("UndoQuestion.button(rest: partlyUndone)"))
        #expect(receipt.contains("DeleteQuestionNote.message(UndoQuestion.note(rest: partlyUndone), deletes: undoDeletes)"))
        let question = try #require(AppSource.body(of: "enum UndoQuestion", in: receipt))
        #expect(question.contains("rest ? Text(\"Den Rest rückgängig machen?\") : Text(\"Diese Änderungen rückgängig machen?\")"))
        #expect(question.contains("rest ? Text(\"Rest rückgängig machen\") : Text(\"Rückgängig machen\")"))
        #expect(undo.contains("await model.changesHaveFullAccess()"))
        #expect(undo.contains("let deletes = await model.undoDeletesCollections(plan)"))
        // The undo itself only from the dialog's button.
        #expect(!undo.contains("await model.undo("))
        #expect(list.components(separatedBy: "await model.undo(ask.plan)").count - 1 == 1)
        #expect(receipt.contains("} else if PlanReceipt.offersUndo(plan, undone: model.undonePlans.contains(plan.id)) {"))
    }

    /// U-11: the tab "Unsortiert" does not say "Unsortiert" twice; the chosen filter says in a
    /// sentence what it shows, "Unsicher" too.
    @Test func theUnsortedTabsFiltersSayWhatTheyShow() throws {
        let words = try Self.code("App/Albumist/DesignSystem/Presentation.swift")
        let label = try #require(AppSource.body(of: ["extension InboxBucket", "var label: LocalizedStringKey"], in: words))
        #expect(label.contains("case .unorganized: \"Offen\""), "\(label)")
        let note = try #require(AppSource.body(of: ["extension InboxBucket", "var filterNote: LocalizedStringKey?"], in: words))
        for filter in [".unorganized: \"", ".uncertain: \"", ".ignored: \""] {
            #expect(note.contains("case \(filter)"), "\(filter): \(note)")
        }
        let library = try Self.code("App/Albumist/Views/LibraryView.swift")
        #expect(library.contains("if let note = bucket.filterNote { Text(note) }"))
        #expect(library.contains(".navigationTitle(\"Unsortiert\")"))
    }

    /// U-13: at the accessibility text sizes the scaled scene made the album's name a few points
    /// high; there the name stands in the header (capped at AX1, not scaled) and not under the cover.
    @Test func theSortingShowNamesTheAlbumReadablyAtTheLargestText() throws {
        let show = try Self.code("App/Albumist/Views/SortingShow.swift")
        #expect(show.contains("private var namesAbove: Bool { typeSize.isAccessibilitySize }"))
        let header = try #require(AppSource.body(of: "private var header: some View", in: show))
        #expect(header.contains("if namesAbove { currentName }"), "\(header)")
        #expect(header.contains(".dynamicTypeSize(...DynamicTypeSize.accessibility1)"), "\(header)")
        let name = try #require(AppSource.body(of: "private var currentName: some View", in: show))
        #expect(name.contains("Text(verbatim: albums[current].title)"), "\(name)")
        #expect(show.contains("focused: index == current && !namesAbove"))
    }

    /// U-08: the privacy sentences one per line with a symbol (access page) and under the switch
    /// they belong to (settings), in the same words (`PromiseWordingTests` checks those).
    @Test func thePrivacySentencesStandApart() throws {
        let onboarding = try Self.code("App/Albumist/Views/OnboardingView.swift")
        let access = try #require(AppSource.body(of: "private var access: some View", in: onboarding))
        for symbol in ["lock.iphone", "mappin.and.ellipse", "checkmark.shield"] {
            #expect(access.contains("Image(systemName: \"\(symbol)\")"), "\(symbol)")
        }
        #expect(access.contains("Text(\"Die Analyse passiert nur auf diesem Gerät.\").fontWeight(.semibold)"))
        let settings = try Self.code("App/Albumist/Views/SettingsView.swift")
        let icloud = try #require(settings.range(of: "Toggle(isOn: $model.settings.privacy.allowNetworkForAnalysis)"))
        let below = String(settings[icloud.upperBound...].prefix(400))
        #expect(below.contains("Text(\"Nur Screenshots und Dokumente, nie Videos. Standardmäßig nur im WLAN.\")"), "\(below)")
        #expect(!settings.contains("Aus iCloud lädt Albumist nur Screenshots"))
    }

    /// U-15: saving the settings makes the suggestions again at once for every change the
    /// engine names (home and cities), unless the change starts a run that makes them anyway.
    @Test func theCitySwitchRemakesTheSuggestionsAtOnce() throws {
        let model = try Self.code("App/Albumist/Model/AppModel.swift")
        let save = try #require(AppSource.body(of: "func saveSettings", in: model))
        let rule = try #require(save.range(of: "AnalysisPipeline.settingsChangeRemakesSuggestions(from: previous, to: settings)"))
        let after = String(save[rule.upperBound...].prefix(300))
        #expect(after.contains("!AnalysisPipeline.settingsChangeNeedsRun(from: previous, to: settings)"), "\(after)")
        #expect(after.contains("await remakeSuggestionsForSettings()"), "\(after)")
        #expect(!save.contains("previous.frequentPlaces.suggestHome != settings.frequentPlaces.suggestHome"))
        #expect(!save.contains("resuggest("), "only through the guarded path")

        // Second check of U-15: the guard of a change in "Dein Zuhause" (no analysis, plan or
        // rebuild busy, none starting meanwhile); while one is busy they are owed.
        // The rule is `OwedSuggestions` (core tests); here only that the app follows it.
        let saved = try #require(AppSource.body(of: "private func remakeSuggestionsForSettings()", in: model))
        #expect(saved.contains("guard owedSuggestions.saved(free: canChangeHome && pipeline != nil), let pipeline else { return }"), "\(saved)")
        let owed = try #require(AppSource.body(of: "private func makeOwedSuggestions()", in: model))
        #expect(owed.contains("guard owedSuggestions.ended(free: canChangeHome && pipeline != nil), let pipeline else { return }"), "\(owed)")
        let remake = try #require(AppSource.body(of: "private func remakeSuggestions(_ pipeline: AnalysisPipeline)", in: model))
        #expect(remake.contains("homeChangeRunning = true"))
        #expect(remake.contains("startAnalysisAfterHomeChange()"))
        let stored = try #require(remake.range(of: "storedDecisions(decisions)"))
        let resuggest = try #require(remake.range(of: "pipeline.resuggest(always: true)"))
        #expect(stored.lowerBound < resuggest.lowerBound, "the choices as they are now first")
        // Made when what held them back ends: a run in the app, one in the background, a plan
        // without a run after it, a remake or a change in "Dein Zuhause" without a queued run.
        #expect(model.components(separatedBy: "await makeOwedSuggestions()").count - 1 == 4, "two run ends, the plan's release, the queue")
        let release = try #require(AppSource.body(of: "private func releaseExecution()", in: model))
        #expect(release.contains("if owedSuggestions.owed { Task { await makeOwedSuggestions() } }"))
        let queue = try #require(AppSource.body(of: "private func startAnalysisAfterHomeChange()", in: model))
        #expect(queue.contains("} else if owedSuggestions.owed {"))
        let guardRule = try #require(AppSource.body(of: "var canChangeHome: Bool", in: model))
        for busy in ["!analysis.isRunning", "!execution.isRunning", "!executionClaimed", "!homeChangeRunning", "!analysisResetting"] {
            #expect(guardRule.contains(busy), "\(busy)")
        }
    }
}
