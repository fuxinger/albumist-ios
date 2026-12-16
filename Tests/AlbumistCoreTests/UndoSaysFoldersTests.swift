import Foundation
import Testing
@testable import AlbumistCore
import AlbumistTestSupport

/// What "Rückgängig machen" says before and after it runs names everything it takes away (design
/// panel A144, D-47; "Jede Änderung sieht der Nutzer vorher"): the note under the button said
/// "Entfernt die 2 neuen Alben. Deine Fotos bleiben." while the receipt counted "Neue Ordner 1",
/// and the undo takes that folder away with the albums once nothing else is in it (`UndoPlanner`,
/// E30-23). The receipt of an undo that kept an album for the user's photos (Z208) bore the seal
/// of "Vollständig angelegt" and led with "Fotos einsortiert 0"; why the album stays came last.
@Suite("Undo names the folders it takes away")
struct UndoSaysFoldersTests {
    static let lisbon = AlbumProposal(id: AlbumistID("lisbon"), kind: .trip, title: "Lissabon, Mai 2023", folderPath: ["Reisen"],
                                      assetIDs: ["own"])

    /// The change made the folders "Albumist" and "Reisen" in it for its two trips: the headline hands
    /// them to the note, and the undo really takes them away with the albums. The undo names none.
    @Test func theNoteNamesTheFolderTheUndoTakesAway() async throws {
        let library = InMemoryPhotoLibrary(assets: ResultHeadlineTests.assets)
        let made = try await ResultHeadlineTests.make([ConfirmedProposal(proposal: ResultHeadlineTests.kyoto, decision: ResultHeadlineTests.new),
                                                       ConfirmedProposal(proposal: ResultHeadlineTests.rom, decision: ResultHeadlineTests.new)],
                                                      in: library)
        let madeInventory = try await library.currentInventory()
        let headline = ResultHeadline(plan: made, inventory: madeInventory)
        #expect(headline.undoNote == .removesNewAlbums(2))
        #expect(headline.newFolders == ["Albumist", "Reisen"], "\(headline.newFolders)")
        #expect(madeInventory.collections.values.filter { $0.kind == .folder }.count == 2)

        let states = ManagedAlbumTracker().record(made, into: [], inventory: madeInventory)
        let undo = try await ResultHeadlineTests.run(UndoPlanner().undoPlan(for: made, albums: states, current: madeInventory,
                                                                             earlierUndos: []), in: library)
        let after = try await library.currentInventory()
        #expect(!after.collections.values.contains { $0.kind == .folder }, "the note named a folder the undo left")
        #expect(after.albums.isEmpty, "\(after.albums.map(\.title))")
        let undone = ResultHeadline(plan: undo, inventory: after)
        #expect(undone.undoNote == nil && undone.newFolders.isEmpty, "\(undone)")
    }

    /// A change into a folder that is there already made none: its note names no folder, and its
    /// undo leaves the folder to what else lies in it.
    @Test func aChangeIntoAFolderThatIsThereNamesNone() async throws {
        let library = InMemoryPhotoLibrary(assets: ResultHeadlineTests.assets)
        _ = try await ResultHeadlineTests.make([ConfirmedProposal(proposal: ResultHeadlineTests.kyoto, decision: ResultHeadlineTests.new)],
                                               in: library)
        let into = try await ResultHeadlineTests.make([ConfirmedProposal(proposal: Self.lisbon, decision: ResultHeadlineTests.new)],
                                                      in: library)
        let inventory = try await library.currentInventory()
        let headline = ResultHeadline(plan: into, inventory: inventory)
        #expect(headline.undoNote == .removesNewAlbums(1))
        #expect(headline.newFolders.isEmpty, "\(headline.newFolders)")
        let states = ManagedAlbumTracker().record(into, into: [], inventory: inventory)
        _ = try await ResultHeadlineTests.run(UndoPlanner().undoPlan(for: into, albums: states, current: inventory, earlierUndos: []),
                                              in: library)
        let after = try await library.currentInventory()
        #expect(after.collections.values.contains { $0.kind == .folder && $0.title == "Reisen" }, "the folder of Kyoto went")
        #expect(after.albums.map(\.title) == [ResultHeadlineTests.kyoto.title], "\(after.albums.map(\.title))")
    }

    // MARK: The App says it (the App does not build on Linux: its code is read)

    /// The card hands the folders to the note, which names one ("den neuen Ordner") or several
    /// ("die neuen Ordner") in every sentence that removes; the question before the undo says what
    /// the receipt's and the history's say, in the same words.
    @Test func theAppNamesTheFolders() throws {
        let (body, file) = try ResultHeadlineTests.resultCard()
        #expect(body.contains("ResultText.undoNote($0, folders: headline.newFolders.count)"), "\(body)")
        let note = try #require(AppSource.body(of: "static func undoNote(", in: file))
        for words in [#""Entfernt die \(count) neuen Alben und den neuen Ordner. Deine Fotos bleiben.""#,
                      #""Entfernt die \(count) neuen Alben und die neuen Ordner. Deine Fotos bleiben.""#,
                      #""Entfernt die neuen Alben und Ordner und nimmt die hinzugefügten Fotos wieder aus deinen Alben. Deine Fotos bleiben.""#,
                      #""Entfernt nur die neuen Alben, Ordner und Zuordnungen dieser Änderungen. Deine Fotos bleiben.""#] {
            #expect(note.contains(words), "the note does not say \(words)")
        }
        let sentence = "Alben, Zuordnungen und leere Ordner von Albumist werden entfernt."
        let question = try #require(AppSource.body(of: "static func undoQuestion(", in: file))
        #expect(question.contains("\"\(sentence)\""), "\(question)")
        let receipt = AppSource.code(try AppSource.read("App/Albumist/Views/PlanReceiptView.swift"), keepStrings: true)
        let asked = try #require(AppSource.body(of: ["enum UndoQuestion", "static func note(rest: Bool)"], in: receipt))
        #expect(asked.contains("\"\(sentence)\""), "the receipt asks in other words: \(asked)")

        // One and several albums in both languages, as the note without folders.
        for key in ["Entfernt die %lld neuen Alben und den neuen Ordner. Deine Fotos bleiben.",
                    "Entfernt die %lld neuen Alben und die neuen Ordner. Deine Fotos bleiben."] {
            for language in ["de", "en"] {
                let forms = try Self.plural(key, language)
                #expect(Set(forms.keys) == ["one", "other"], "\(key) \(language): \(forms)")
                #expect(forms["one"]?.contains("%lld") == false && forms["other"]?.contains("%lld") == true, "\(key) \(language): \(forms)")
            }
        }
    }

    /// The receipt of a change that kept an album for the user's photos has the shield, not the
    /// seal of a complete one; what stays and why comes right below it; no row says 0, and no
    /// section of changes stands empty.
    @Test func theReceiptSaysWhatStaysFirstAndNoRowOfNothing() throws {
        let file = AppSource.code(try AppSource.read("App/Albumist/Views/PlanReceiptView.swift"), keepStrings: true)
        let symbol = try #require(AppSource.body(of: "static func settledSymbol(", in: file))
        #expect(symbol.contains(#"ending == .keptOnPurpose ? "checkmark.shield.fill" : "checkmark.seal.fill""#), "\(symbol)")
        let header = try #require(AppSource.body(of: ["struct PlanReceiptView", "private func header(_ receipt: PlanReceipt)"], in: file))
        #expect(header.contains("systemImage: ReceiptText.settledSymbol(receipt.ending)"), "\(header)")
        #expect(!header.contains("systemImage: \"checkmark.seal.fill\""), "a settled receipt still always bears the seal")

        let body = try #require(AppSource.body(of: ["struct PlanReceiptView", "var body: some View"], in: file))
        let flat = body.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        #expect(flat.contains("header(receipt) if !receipt.keptCollections.isEmpty { kept(receipt) } "
                              + "if ReceiptText.showsChanges(receipt) { changes(receipt) }"), "\(flat)")
        let changes = try #require(AppSource.body(of: ["struct PlanReceiptView", "private func changes(_ receipt: PlanReceipt)"], in: file))
        #expect(changes.contains(#"if receipt.photosAdded > 0 { row("photo", "Fotos einsortiert", receipt.photosAdded) }"#), "\(changes)")
        // Every row the section can show makes it show; none other.
        let shows = try #require(AppSource.body(of: "static func showsChanges(", in: file))
        for condition in ["receipt.albumsCreated > 0", "receipt.albumsExtended > 0", "!receipt.createdFolders.isEmpty", "receipt.photosAdded > 0",
                          "receipt.assignmentsAdded != receipt.photosAdded", "receipt.renamed > 0", "receipt.moved > 0",
                          "receipt.membershipsRemoved > 0", "receipt.containersDeleted > 0"] {
            #expect(changes.contains(condition), "the section has no row for \(condition)")
            #expect(shows.contains(condition), "a row the section shows does not make it show: \(condition)")
        }
        #expect(changes.components(separatedBy: "row(").count - 1 == 9, "a row was added without showsChanges: \(changes)")
    }

    /// The forms of a plural catalog entry in one language.
    static func plural(_ key: String, _ language: String) throws -> [String: String] {
        let url = AppSource.root.appendingPathComponent("App/Albumist/Resources/Localizable.xcstrings")
        let catalog = try #require(try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any])
        let entry = try #require((catalog["strings"] as? [String: Any])?[key] as? [String: Any], "\(key) is not in the catalog")
        let localized = (entry["localizations"] as? [String: Any])?[language] as? [String: Any]
        let forms = (localized?["variations"] as? [String: Any])?["plural"] as? [String: Any] ?? [:]
        return forms.compactMapValues { (($0 as? [String: Any])?["stringUnit"] as? [String: Any])?["value"] as? String }
    }
}
