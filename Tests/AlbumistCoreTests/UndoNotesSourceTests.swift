import Foundation
import Testing
import AlbumistTestSupport

/// The notes with "Rückgängig" in the app (A159 points 7, 13, 15 and 20, Fuchs 17.12.2026, E30-90), read from the App's
/// code: one word and one button everywhere, no note that goes by itself, one watcher for the next tap, and "Anlegen" only
/// where the album is made at once. The rule of the next tap itself: `UndoNoteTests`.
@Suite("Undo notes in the app")
struct UndoNotesSourceTests {
    static let notes = "App/Albumist/Views/Frame/UndoNotes.swift"
    static let banner = "App/Albumist/Views/Frame/QuickCreateBar.swift"
    static let library = "App/Albumist/Views/LibraryView.swift"
    static let model = "App/Albumist/Model/AppModel.swift"
    static let quickCreate = "App/Albumist/Model/AppModel+QuickCreate.swift"
    static let changes = "App/Albumist/Model/AppModel+UndoNotes.swift"
    static let suggestions = "App/Albumist/Views/ProposalViews.swift"

    static func code(_ path: String) throws -> String {
        AppSource.code(try AppSource.read(path), keepStrings: true)
    }

    static func squeezed(_ text: String) -> String {
        String(text.unicodeScalars.filter { !CharacterSet.whitespacesAndNewlines.contains($0) }.map(Character.init))
    }

    /// The bars of the notes, by the file they are in.
    static let bars: [String: String] = [
        "struct QuickCreateBar": banner,
        "struct IgnoreUndoBar": library,
        "struct ChangeNoteBar": notes,
    ]

    /// Every note has the same button, "Rückgängig" with its arrow, says where it is, so a tap on it is no "next tap",
    /// and ends with VoiceOver's escape, which makes no touch (second review of A159 D1, B-M1).
    @Test func everyNoteHasTheSameButtonAndItsPlace() throws {
        let button = try #require(AppSource.body(of: "struct UndoNoteButton", in: try Self.code(Self.notes)))
        #expect(button.contains("Label(\"Rückgängig\", systemImage: \"arrow.uturn.backward\")"), "\(button)")
        #expect(button.contains(".minimumHitTarget()"), "44 pt to tap: \(button)")
        for (type, path) in Self.bars {
            let body = try #require(AppSource.body(of: type, in: try Self.code(path)), "\(type)")
            #expect(body.contains("UndoNoteButton"), "\(type) has its own button")
            #expect(body.contains(".undoNoteFrame()"), "\(type) does not say where it is")
            #expect(body.contains(".endsTheNotesOnEscape(model)"), "\(type) does not end with VoiceOver's escape")
        }
        let escape = Self.squeezed(try #require(AppSource.body(of: "func endsTheNotesOnEscape(", in: try Self.code(Self.notes))))
        #expect(escape.contains("accessibilityAction(.escape){model.undoNotesLeft()}"), "\(escape)")
    }

    /// The same note stands on several screens at once: each copy keeps and takes away only its own frame, a finger that
    /// came down on a note keeps the notes, and "Rückgängig" undoes the note its button showed, whatever the model holds
    /// by the time it runs (second review of A159 D1, S1 and B-M2). The frames themselves: `UndoNoteTests`.
    @Test func rückgängigUndoesTheNoteItShowed() throws {
        let notes = try Self.code(Self.notes)
        let frame = Self.squeezed(try #require(AppSource.body(of: "private struct UndoNoteFrame: ViewModifier", in: notes)))
        #expect(frame.contains("@Stateprivatevarcopy=UUID()"), "\(frame)")
        #expect(frame.contains("UndoNoteFrames.shared.set(frame,for:copy)"), "\(frame)")
        #expect(frame.contains(".onDisappear{UndoNoteFrames.shared.set(nil,for:copy)}"), "\(frame)")
        let watcher = Self.squeezed(try #require(AppSource.body(of: "private final class NextTapRecognizer", in: notes)))
        #expect(watcher.contains("downOnNote:UndoNoteFrames.shared.contains(start)"), "\(watcher)")
        let bar = Self.squeezed(try #require(AppSource.body(of: "struct ChangeNoteBar", in: notes)))
        #expect(bar.contains("Task{awaitmodel.undoChangeNote(note)}"), "\(bar)")
        let undo = Self.squeezed(try #require(AppSource.body(of: "func undoChangeNote(_ note: ChangeNote)", in: try Self.code(Self.changes))))
        #expect(!undo.contains("guardletnote=changeNote"), "the undo reads the note from the model again: \(undo)")
        #expect(undo.contains("guard!state.undoing,state.undone!=note.idelse{return}"), "\(undo)")
        // It cannot run: the note stays for another try.
        #expect(undo.contains("guarddoneelse{return}"), "\(undo)")
    }

    /// A "Rückgängig" that could not run says so in the app's alert; its "OK" is no tap elsewhere (second review of A159
    /// D1, M4): no note counts as shown while the alert is up.
    @Test func theAlertsOKIsNoTapElsewhere() throws {
        let shown = Self.squeezed(try #require(AppSource.body(of: "var undoNotesShown: Set<String>", in: try Self.code(Self.changes))))
        #expect(shown.hasPrefix("{guardmessage==nilelse{return[]}"), "\(shown)")
    }

    /// Taking photos out of a suggestion, putting them back and lifting "Nicht jetzt" are one write each, and a failure is
    /// said, not swallowed: the note says only what was stored (second review of A159 D1, M3).
    @Test func storeErrorsAreSaid() throws {
        let model = try Self.code(Self.model)
        for (function, write) in [("func removeFromProposal(", "store.changeOverrides("), ("func liftRejection(", "try await store.takeBackNotNow(")] {
            let body = try #require(AppSource.body(of: function, in: model), "\(function)")
            #expect(body.components(separatedBy: write).count == 2 && !body.contains("store.removeOverride("), "\(function) writes in more than one step")
            // Reading the stored choices again after the write swallows none: what was written is stored, and shown as before.
            let writes = body.replacingOccurrences(of: "try? await store.overrides()", with: "")
            #expect(!writes.contains("try? await store"), "\(function) swallows a store error")
        }
        // Taking back also what followed from it reads and writes in one step of the store (Z703).
        let pipeline = try Self.code("Sources/AlbumistEngine/AnalysisPipeline+TakenOut.swift")
        let takeBack = try #require(AppSource.body(of: "func takeBackNotNow(", in: pipeline))
        #expect(takeBack.components(separatedBy: "try changeOverrides(").count == 2 && !takeBack.contains("await") && !takeBack.contains("try?"))
        // Putting back asks the trips the photos were in since, in the same step of the store (Z594).
        let putBack = try #require(AppSource.body(of: "fileprivate func putBack(", in: pipeline))
        #expect(putBack.components(separatedBy: "try changeOverrides(").count == 2 && !putBack.contains("await") && !putBack.contains("try?"))
        #expect(try #require(AppSource.body(of: "func putBack(", in: model)).contains("try await pipeline.putBack("))
        for function in ["func removeFromProposal(", "func putBack(", "func reopenAfterNotNow(", "func restoreRejectedProposals("] {
            let body = try #require(AppSource.body(of: function, in: model), "\(function)")
            #expect(body.contains("message = .failure(error.localizedDescription)"), "\(function) does not say a failure")
        }
        // "Abgelehnte Vorschläge wieder zeigen" clears the choices only once every rejection is lifted (Fable review of
        // A159 D1, K8).
        let restore = Self.squeezed(try #require(AppSource.body(of: "func restoreRejectedProposals(", in: model)))
        #expect(restore.hasPrefix("{do{tryawaitliftRejection(of:nil)}catch{message=.failure(error.localizedDescription)return}"), "\(restore)")
        let takeOut = Self.squeezed(try #require(AppSource.body(of: "func takeOut(", in: try Self.code(Self.changes))))
        #expect(takeOut.hasPrefix("{guard!assets.isEmpty,awaitremoveFromProposal(assets,proposal:proposal)else{return}"), "\(takeOut)")
        let store = try Self.code("Sources/AlbumistStore/AlbumistStore.swift")
        let change = Self.squeezed(try #require(AppSource.body(of: "public func changeOverrides(", in: store)))
        #expect(change.contains("trydb.transaction{"), "\(change)")
    }

    /// "Rückgängig" after "Nicht jetzt" lifts the stored rejection first, and while an analysis runs it asks for one more
    /// run after it, which reads the lifted rejection (second review of A159 D1, M1: a tap's start was dropped, and the
    /// suggestion stayed away). The cause itself: `AnalysisStartCause.asksForARunAfter`; which runs count:
    /// `UndoNoteTests.undoAfterNichtJetztRunsWhereAnAnalysisMayHaveSetItAside`. No run starts next to a plan that writes
    /// albums: the undo waits, says so, and keeps its note (Fable review of A159 D1, M2); a choice made during the lift
    /// stays (K1); the decision that comes back is the stored one, never a pick only a preview showed (M1).
    @Test func undoAfterNichtJetztWaitsForTheRunningAnalysis() throws {
        let model = try Self.code(Self.model)
        let reopen = Self.squeezed(try #require(AppSource.body(of: "func reopenAfterNotNow(", in: model)))
        let waits = "guard!runNeeded(toShow:proposal,runs:runs)||(!executionClaimed&&!execution.isRunning)else{message=.busyreturnfalse}"
        let plan = try #require(reopen.range(of: waits), "\(reopen)")
        let lift = try #require(reopen.range(of: "tryawaitliftRejection(of:earlier.union([proposal.id]))"))
        let chosen = try #require(reopen.range(of: "guarddecisions[proposal.id]==.rejectelse{returntrue}decisions[proposal.id]=before"),
                                  "a choice made during the lift is overwritten: \(reopen)")
        #expect(plan.lowerBound < lift.lowerBound && lift.lowerBound < chosen.lowerBound, "\(reopen)")
        #expect(reopen.contains("ifrunNeeded(toShow:proposal,runs:runs),!executionClaimed,!execution.isRunning{startAnalysis(cause:.userChange)}"),
                "\(reopen)")
        let needed = Self.squeezed(try #require(AppSource.body(of: "private func runNeeded(toShow proposal:", in: model)))
        #expect(needed.contains("runs.runNeeded(started:analysisGeneration,running:analysis.isRunning,listed:proposals.contains{$0.id==proposal.id})"),
                "\(needed)")
        let notNow = Self.squeezed(try #require(AppSource.body(of: "func notNow(", in: try Self.code(Self.changes))))
        let runs = "letruns=UndoNote.NotNowRuns(started:analysisGeneration,running:analysis.isRunning)"
        #expect(notNow.hasPrefix("{letbefore=storedDecision(of:proposal)" + runs + "setDecision(.reject,for:proposal)"), "\(notNow)")
    }

    /// "Keine Reise" stored but its suggestions not made again still shows its note with "Rückgängig" (Fable review of
    /// A159 D1, K9), and the note after "Anlegen" sets a suggestion aside again only when its own undo ran (K6: a plan taken
    /// back in the history meanwhile left the choice made since overwritten).
    @Test func theWayBackFollowsWhatWasStored() throws {
        let notATrip = Self.squeezed(try #require(AppSource.body(of: "func notATrip(", in: try Self.code(Self.changes))))
        // The card's question about another destination and its name pass through (Z266, #178).
        let answer = "awaitanswerRecurringPlace(true,for:proposal,about:question,named:named)"
        #expect(notATrip.hasPrefix("{letbefore=recurringPlacesletanswered=" + answer), "\(notATrip)")
        #expect(!notATrip.contains("guardawaitanswerRecurringPlace"), "\(notATrip)")
        let undo = Self.squeezed(try #require(AppSource.body(of: "func undoQuickCreate(", in: try Self.code(Self.quickCreate))))
        #expect(undo.contains("letsetAside=state.setAside.undone(banner.proposalID)ifundoRan,letsetAside{setDecision(.reject,for:setAside)}"),
                "\(undo)")
    }

    /// "Widerrufen" is gone from the screen: one word, "Rückgängig" (the history says "Rückgängig machen").
    @Test func noScreenSaysWiderrufen() throws {
        for path in AppSource.swiftFiles(under: "App/Albumist") {
            let code = try Self.code(path)
            #expect(!code.contains("\"Widerrufen"), "\(path)")
        }
    }

    /// No note goes by itself after a few seconds any more: no timer for the banner, none for the note after "Ignorieren",
    /// none in the bars that show them (second review of A159 D1, C-K1: only the model was read).
    @Test func noNoteGoesByItself() throws {
        let quickCreate = try Self.code(Self.quickCreate)
        for gone in ["bannerDuration", "expire", "Task.sleep", "expiry"] {
            #expect(!quickCreate.contains(gone), "\(gone) in \(Self.quickCreate)")
        }
        for (type, path) in Self.bars {
            let body = try #require(AppSource.body(of: type, in: try Self.code(path)), "\(type)")
            for timer in ["sleep", "asyncAfter", "Timer", ".task", "expire"] {
                #expect(!body.contains(timer), "\(timer) in \(type)")
            }
        }
        let model = try Self.code(Self.model)
        let announce = try #require(AppSource.body(of: "private func announce(_ undo: IgnoreUndo)", in: model))
        #expect(!announce.contains("sleep") && !announce.contains("lastIgnored = nil"), "\(announce)")
        #expect(!model.contains("announceAndExpire"))
        let changes = try Self.code(Self.changes)
        #expect(!changes.contains("sleep"), "\(Self.changes)")
    }

    /// One watcher on the tabs ends the notes at the next tap; another tab ends them too (VoiceOver chooses one without a
    /// touch the watcher sees).
    @Test func theTabsWatchTheNextTap() throws {
        let root = Self.squeezed(try Self.code("App/Albumist/Views/RootView.swift"))
        #expect(root.components(separatedBy: ".watchesTheNextTap()").count == 2)
        #expect(root.contains(".onChange(of:tab){model.undoNotesLeft()}"))
        let watcher = try #require(AppSource.body(of: "private final class NextTapRecognizer", in: try Self.code(Self.notes)))
        // It never takes a touch from anything.
        for line in ["cancelsTouchesInView = false", "delaysTouchesBegan = false", "delaysTouchesEnded = false", "state = .failed"] {
            #expect(watcher.contains(line), "\(line)")
        }
        #expect(Self.squeezed(watcher).contains("shouldRecognizeSimultaneouslyWithother:UIGestureRecognizer)->Bool{true}"), "\(watcher)")
        #expect(!watcher.contains("state = .recognized") && !watcher.contains("state = .began") && !watcher.contains("state = .ended"))
    }

    /// "Nicht jetzt" goes through its note wherever it is tapped (the card's menu, the page, its menu); nothing else sets a
    /// suggestion aside without it.
    @Test func nichtJetztAlwaysHasItsNote() throws {
        for path in AppSource.swiftFiles(under: "App/Albumist/Views") {
            #expect(!Self.squeezed(try Self.code(path)).contains("setDecision(.reject,"), "\(path) sets a suggestion aside without its note")
        }
        let notNow = Self.squeezed(try #require(AppSource.body(of: "func notNow(", in: try Self.code(Self.changes))))
        let rejects = try #require(notNow.range(of: "setDecision(.reject,for:proposal)"))
        let notes = try #require(notNow.range(of: "changeNote=ChangeNote("))
        #expect(rejects.lowerBound < notes.lowerBound)
    }

    /// "Anlegen" only where the album is made at once (A159 point 20): where its preview comes first, a button says
    /// "ansehen" with its arrow.
    @Test func anlegenOnlyWhereTheAlbumIsMadeAtOnce() throws {
        let page = try Self.code(Self.suggestions)
        let title = Self.squeezed(try #require(AppSource.body(of: "private func primaryTitle(", in: page)))
        #expect(title.contains("case.newAlbum:createsAtOnce(card)?\"Albumanlegen\":\"Vorschauansehen\""), "\(title)")
        let create = Self.squeezed(try #require(AppSource.body(of: "private func create(_ card: ProposalCardText)", in: page)))
        #expect(create.contains("guardcreatesAtOnce(card)else{awaitapplyNow()return}"), "\(create)")
        #expect(page.contains("Text(\"\\(count) \\(count.formatted()) Alben ansehen\")"))
        #expect(page.contains("card: card.onStack(createsAtOnce: quickCreateAtOnce)"))
        let start = try Self.code("App/Albumist/Views/Start/StartPageCards.swift")
        #expect(start.contains("Text(\"\\(set.count) \\(set.count.formatted()) Alben ansehen\")"))
        for path in AppSource.swiftFiles(under: "App/Albumist/Views") {
            let code = try Self.code(path)
            #expect(!code.contains("Alben anlegen\")") && !code.contains("Alben kostenlos anlegen"), "\(path)")
        }
    }
}
