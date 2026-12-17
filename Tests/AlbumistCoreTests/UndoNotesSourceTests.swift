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

    /// Every note has the same button, "Rückgängig" with its arrow, and says where it is, so a tap on it is no "next tap".
    @Test func everyNoteHasTheSameButtonAndItsPlace() throws {
        let button = try #require(AppSource.body(of: "struct UndoNoteButton", in: try Self.code(Self.notes)))
        #expect(button.contains("Label(\"Rückgängig\", systemImage: \"arrow.uturn.backward\")"), "\(button)")
        #expect(button.contains(".minimumHitTarget()"), "44 pt to tap: \(button)")
        // The bar, its file and the key of its place (`undoNoteFrame`).
        let bars: [String: (path: String, key: String)] = [
            "struct QuickCreateBar": (Self.banner, "quickCreate"),
            "struct IgnoreUndoBar": (Self.library, "ignore"),
            "struct ChangeNoteBar": (Self.notes, "change"),
        ]
        for (type, bar) in bars {
            let body = try #require(AppSource.body(of: type, in: try Self.code(bar.path)), "\(type)")
            #expect(body.contains("UndoNoteButton"), "\(type) has its own button")
            #expect(body.contains(".undoNoteFrame(\"\(bar.key)\")"), "\(type) does not say where it is")
        }
    }

    /// "Widerrufen" is gone from the screen: one word, "Rückgängig" (the history says "Rückgängig machen").
    @Test func noScreenSaysWiderrufen() throws {
        for path in AppSource.swiftFiles(under: "App/Albumist") {
            let code = try Self.code(path)
            #expect(!code.contains("\"Widerrufen"), "\(path)")
        }
    }

    /// No note goes by itself after a few seconds any more: no timer for the banner, none for the note after "Ignorieren".
    @Test func noNoteGoesByItself() throws {
        let quickCreate = try Self.code(Self.quickCreate)
        for gone in ["bannerDuration", "expire", "Task.sleep", "expiry"] {
            #expect(!quickCreate.contains(gone), "\(gone) in \(Self.quickCreate)")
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
