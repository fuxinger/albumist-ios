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
        // In `Theme.onAccent` on the teal (A144, D-64, `ContrastAndAccessibilitySourceTests`).
        #expect(before.contains("Text(\"Weiter\").onAccentLabel().frame(maxWidth: .infinity)"), "\(before)")
        #expect(view.contains("Text(\"Danach fragt iOS, ob Albumist deine Fotos lesen darf.\")"))
    }

    /// A159 point 19 (Fuchs 17.12.2026, E30-90): without access the way to the Settings app is as big as "Weiter" (it was
    /// about 28 pt high), and where to tap there is a picture (`PhotoAccessSettingsPicture`), here and on the onboarding's
    /// access page; the path in words is gone from both.
    @Test func noAccessShowsTheWayAsAPicture() throws {
        let view = AppSource.code(try #require(AppSource.body(of: "struct NoPhotoAccessView",
                                                              in: try AppSource.read("App/Albumist/Views/RootView.swift"))),
                                  keepStrings: true)
        let words = try #require(view.range(of: "Text(\"Einstellungen öffnen\")"), "\(view)")
        let button = try #require(view.range(of: ".accessibilityIdentifier(\"access.settings\")"), "\(view)")
        let chain = String(view[words.lowerBound..<button.lowerBound])
        #expect(chain.contains("Text(\"Einstellungen öffnen\").onAccentLabel().frame(maxWidth: .infinity)"), "\(chain)")
        #expect(chain.contains(".controlSize(.large)"), "\(chain)")
        #expect(view[button.upperBound...].contains("PhotoAccessSettingsPicture()"), "\(view)")
        let onboarding = AppSource.code(try AppSource.read("App/Albumist/Views/OnboardingView.swift"), keepStrings: true)
        #expect(onboarding.contains("PhotoAccessSettingsPicture()"))
        for code in [view, onboarding] { #expect(!code.contains("Apps › Albumist › Fotos"), "\(code)") }
        let picture = AppSource.code(try AppSource.read("App/Albumist/Views/PhotoAccessSettingsPicture.swift"), keepStrings: true)
        #expect(picture.contains("Text(\"Fotos\")") && picture.contains("Text(\"Voller Zugriff\")"), "\(picture)")
        #expect(picture.contains(".accessibilityElement(children: .ignore)"), "\(picture)")
        #expect(picture.contains(".accessibilityLabel(Text(\"In den Einstellungen: Fotos, dann Voller Zugriff\"))"), "\(picture)")
    }

    /// U-12: a history row offers "Rückgängig machen" by swipe and long press, by the receipt's
    /// rule and with the receipt's question; the receipt's button asks the same rule. One row at a
    /// time, the question on the row it is about, and the swiped row stays (second check, M1, M2).
    @Test func aHistoryRowTakesAChangeBack() throws {
        let settings = try Self.code("App/Albumist/Views/SettingsView.swift")
        let list = try #require(AppSource.body(of: "struct HistoryView: View", in: settings))
        let row = try #require(AppSource.body(of: "struct HistoryRow: View", in: settings))
        let undo = try #require(AppSource.body(of: "struct HistoryRowUndo: ViewModifier", in: settings))
        // The list keeps the one question and hands it to every row; leaving it drops a running check.
        #expect(list.contains("@State private var undoQuestion = HistoryUndoQuestion()"), "\(list)")
        #expect(list.contains("HistoryRow(plan: plan, cover: covers[plan.id], undoQuestion: $undoQuestion)"), "\(list)")
        #expect(list.contains(".onDisappear { undoQuestion.checking = nil }"), "\(list)")
        #expect(row.contains(".modifier(HistoryRowUndo(plan: plan, question: $undoQuestion))"), "\(row)")
        #expect(settings.contains("var isBusy: Bool { checking != nil || ask != nil }"))
        #expect(undo.contains("PlanReceipt.offersUndo(plan, undone: model.undonePlans.contains(plan.id))"))
        #expect(undo.contains(".contextMenu"))
        // The swipe's button has no role: a destructive one made iOS take the row away at the tap,
        // and the question with it (smoke run 46547347846).
        let swipe = try #require(AppSource.body(of: ".swipeActions(edge: .trailing, allowsFullSwipe: false)", in: undo))
        #expect(!AppSource.code(swipe).contains("role:"), "\(swipe)")
        #expect(swipe.contains("Button { ask() } label: {") && swipe.contains(".tint(.red)"), "\(swipe)")
        // One row at a time; asked only if still offered when the check ends and the list is still there.
        #expect(undo.contains("guard !question.isBusy else { return }"))
        #expect(undo.contains("guard question.checking == plan.id else { return }"))
        #expect(undo.contains("guard offered else { return nil }"))
        #expect(undo.contains("guard await model.changesHaveFullAccess() else { return nil }"))
        #expect(undo.contains("let deletes = await model.undoDeletesCollections(plan)"))
        // Taken back in part before: the question is about the rest (second check of U-12).
        #expect(undo.contains("let rest = await model.undoneInPart(plan)"))
        #expect(undo.contains("return HistoryUndoAsk(plan: plan, deletes: deletes, rest: rest)"))
        // The receipt's question, on its own row; closing it without an answer clears it.
        #expect(undo.contains(".confirmationDialog(UndoQuestion.title(rest: question.ask?.rest ?? false), isPresented: asked,"))
        #expect(undo.contains("titleVisibility: .visible, presenting: question.ask) { ask in"))
        #expect(undo.contains("Binding(get: { question.ask?.plan.id == plan.id },"))
        #expect(undo.contains("set: { if !$0, question.ask?.plan.id == plan.id { question.ask = nil } })"))
        #expect(undo.contains("UndoQuestion.button(rest: ask.rest)"))
        #expect(undo.contains("DeleteQuestionNote.message(UndoQuestion.note(rest: ask.rest), deletes: ask.deletes)"))
        // The undo itself only from the question's button: once in the whole file.
        #expect(AppSource.code(settings).components(separatedBy: "model.undo(").count - 1 == 1)
        #expect(undo.contains("await model.undo(ask.plan)"))
        let receipt = try Self.code("App/Albumist/Views/PlanReceiptView.swift")
        #expect(receipt.contains(".confirmationDialog(UndoQuestion.title(rest: partlyUndone)"))
        #expect(receipt.contains("UndoQuestion.button(rest: partlyUndone)"))
        #expect(receipt.contains("DeleteQuestionNote.message(UndoQuestion.note(rest: partlyUndone), deletes: undoDeletes)"))
        let question = try #require(AppSource.body(of: "enum UndoQuestion", in: receipt))
        #expect(question.contains("rest ? Text(\"Den Rest rückgängig machen?\") : Text(\"Diese Änderungen rückgängig machen?\")"))
        #expect(question.contains("rest ? Text(\"Rest rückgängig machen\") : Text(\"Rückgängig machen\")"))
        #expect(receipt.contains("} else if PlanReceipt.offersUndo(plan, undone: model.undonePlans.contains(plan.id)) {"))
    }

    /// The UI tests confirm the question about the rest with its own button, "Rest rückgängig
    /// machen" (`UndoQuestion`): UI run 46569163299 looked for "Rückgängig machen" and stopped there.
    @Test func theUITestsConfirmTheRestWithItsOwnWords() throws {
        let receipt = try Self.code("App/Albumist/Views/PlanReceiptView.swift")
        let question = try #require(AppSource.body(of: "enum UndoQuestion", in: receipt))
        #expect(question.contains("rest ? Text(\"Rest rückgängig machen\") : Text(\"Rückgängig machen\")"))
        let device = try Self.code("App/AlbumistUITests/DeviceConditionUITests.swift")
        #expect(device.contains("confirm(\"Rest rückgängig machen\", \"confirm undo of the rest of"))
        #expect(!device.contains("confirm(\"Rückgängig machen\", \"confirm undo of the rest of"))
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

    /// Z425: a start in another language of the iPhone names the suggestions again, once the app is on
    /// screen and never without the user's choices, on the guarded path of a change of the settings.
    @Test func aStartInAnotherLanguageNamesTheSuggestionsAgain() throws {
        let model = try Self.code("App/Albumist/Model/AppModel.swift")
        let ready = try #require(model.range(of: "case .main: phase = .ready"))
        #expect(String(model[ready.upperBound...].prefix(200)).contains("await nameSuggestionsInTheirLanguage()"))
        let names = try #require(AppSource.body(of: "func nameSuggestionsInTheirLanguage", in: model))
        #expect(names.contains("restoreFailed == nil"), "\(names)")
        #expect(names.contains("suggestionsAreInAnotherLanguage() == true"), "\(names)")
        let remade = try #require(names.range(of: "await remakeSuggestionsForSettings()"))
        #expect(names[remade.upperBound...].contains("await refreshDerived()"), "\(names)")
        #expect(!names.contains("resuggest("), "only through the guarded path")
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
