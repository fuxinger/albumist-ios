import Foundation
import Testing
import AlbumistCore
import AlbumistEngine
import AlbumistStore
import AlbumistTestSupport
@testable import Albumist

/// "Rückgängig" in the note after a choice (A159 points 7, 13 and 15, Fuchs 17.12.2026, E30-90) takes back exactly that
/// choice, through the model on a temporary database (second review of A159 D1, C-M1: no test ran the undo of "Nicht
/// jetzt", of a name or of "Keine Reise", and the last one stored a "Nein" the user never gave, M2). Which photos come
/// back is Linux `TakenOutUndoTests`, the place as it was `LifePatternTripTests.undoingAnAnswerLeavesThePlaceAsItWas`,
/// when a note ends `UndoNoteTests`, and what the code must keep (store errors said, a run after a running one)
/// `UndoNotesSourceTests`.
@Suite("AppModel: Rückgängig in the note after a choice", .serialized)
@MainActor
struct AppModelUndoNoteTests {
    func suggestion(_ id: String, photos: Int = 6) -> AlbumProposal {
        AlbumProposal(id: AlbumistID(id), kind: .trip, title: id, folderPath: ["Reisen"],
                      assetIDs: Set((0..<photos).map { AssetID("\(id)-\($0)") }))
    }

    /// A model on a temporary database in `dir`, without photos.
    func makeModel(in dir: URL) throws -> (model: AppModel, store: AlbumistStore) {
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let store = try AlbumistStore(url: dir.appendingPathComponent("albumist.sqlite"))
        let model = AppModel()
        let pipeline = AnalysisPipeline(store: store, reader: InMemoryLibraryReader(assets: []), analyzer: FakeContentAnalyzer(),
                                        geocoder: nil, map: nil, conditions: FakeConditions(), settings: model.settings)
        model.attachForTesting(store: store, pipeline: pipeline)
        return (model, store)
    }

    func temporaryDirectory() -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("albumist-undo-note-\(UUID().uuidString)", isDirectory: true)
    }

    /// The suggestions set aside with a stored "Nicht jetzt".
    func rejections(_ store: AlbumistStore) async throws -> Set<AlbumistID> {
        Set(try await store.overrides().compactMap { o -> AlbumistID? in
            guard o.decision == .rejectProposal, case .source(let source) = o.scope else { return nil }
            return source
        })
    }

    /// The photos stored as taken out of `proposal`.
    func takenOut(_ store: AlbumistStore, of proposal: AlbumistID) async throws -> Set<AssetID> {
        Set(try await store.overrides().compactMap { o -> AssetID? in
            guard o.decision == .neverAdd, case .assetInSource(let asset, let source) = o.scope, source == proposal else { return nil }
            return asset
        })
    }

    /// Waits up to 10 s for `check`, as a user's next tap comes after the stores in the background.
    func eventually(_ what: String, _ check: () async throws -> Bool) async throws {
        let clock = ContinuousClock()
        let end = clock.now + .seconds(10)
        while clock.now < end {
            if try await check() { return }
            try await Task.sleep(for: .milliseconds(50))
        }
        Issue.record("Timed out waiting for \(what)")
    }

    /// "Nicht jetzt", then "Rückgängig": the suggestion is chosen as before, its stored rejection gone, the note gone.
    @Test func undoAfterNichtJetztOpensTheSuggestionAsItWas() async throws {
        let dir = temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }
        let (model, store) = try makeModel(in: dir)
        let rom = suggestion("rom")
        model.setDecision(.createNew(title: nil, folderPath: nil), for: rom)
        let before = model.decisions[rom.id]
        model.notNow(rom, says: false)
        #expect(model.decisions[rom.id] == .reject)
        try await eventually("the stored rejection") { try await rejections(store).contains(rom.id) }
        #expect(try await store.overrides().first?.photos == rom.assetIDs.sorted(), "said of the photos of the suggestion (Z648)")
        let note = try #require(model.changeNote)
        await model.undoChangeNote(note)
        #expect(model.decisions[rom.id] == before, "the suggestion did not come back as it was")
        #expect(try await rejections(store).isEmpty, "the stored rejection stayed: the next analysis sets it aside again")
        #expect(model.changeNote == nil)
        try await eventually("the analysis the undo may start") { !model.analysis.isRunning }
    }

    /// A pick only an open preview shows, then "Nicht jetzt" and "Rückgängig": the suggestion comes back as stored, never
    /// as a choice the user did not make (Fable review of A159 D1, M1: the preview's pick came back as a stored choice, and
    /// it stayed after the preview ended and after a restart).
    @Test func undoAfterNichtJetztStoresNoPickOfAPreview() async throws {
        let dir = temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }
        let (model, store) = try makeModel(in: dir)
        let rom = suggestion("rom")
        let preview = model.selectForPreview([(rom, .createNew(title: nil, folderPath: nil))])
        #expect(model.decisions[rom.id]?.isAccepted == true, "the preview shows its pick")
        model.notNow(rom, says: false)
        try await eventually("the stored rejection") { try await rejections(store).contains(rom.id) }
        let note = try #require(model.changeNote)
        await model.undoChangeNote(note)
        #expect(model.decisions[rom.id] == nil, "the preview's pick became a choice")
        #expect(model.storedDecision(of: rom) == nil)
        model.endPreview(preview)
        #expect(model.decisions[rom.id] == nil)
        #expect(try await rejections(store).isEmpty)
        try await eventually("the analysis the undo may start") { !model.analysis.isRunning }
    }

    /// "Aus Vorschlag entfernen" twice, then "Rückgängig" in the last note: only its photos come back, once.
    @Test func undoAfterTakingPhotosOutPutsBackExactlyThose() async throws {
        let dir = temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }
        let (model, store) = try makeModel(in: dir)
        let rom = suggestion("rom")
        let earlier: Set<AssetID> = [AssetID("rom-0")]
        let last: Set<AssetID> = [AssetID("rom-1"), AssetID("rom-2")]
        await model.takeOut(earlier, of: rom)
        await model.takeOut(last, of: rom)
        #expect(try await takenOut(store, of: rom.id) == earlier.union(last))
        #expect(model.removedFromProposals[rom.id] == earlier.union(last))
        let note = try #require(model.changeNote)
        await model.undoChangeNote(note)
        #expect(try await takenOut(store, of: rom.id) == earlier, "more or other photos than the last ones came back")
        #expect(model.removedFromProposals[rom.id] == earlier)
        #expect(model.changeNote == nil)
        // A second tap on a copy of the same note still on the screen changes nothing.
        await model.undoChangeNote(note)
        #expect(try await takenOut(store, of: rom.id) == earlier)
    }

    /// "Namen vorschlagen", then "Rückgängig": the name before comes back; a name given by hand since stays.
    @Test func undoAfterANameGivesBackTheOneBeforeButKeepsOneGivenSince() async throws {
        let dir = temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }
        let (model, _) = try makeModel(in: dir)
        let rom = suggestion("rom")
        model.suggestedName("Rom im Frühling", for: rom)
        #expect(model.userTitles[rom.id] == "Rom im Frühling")
        await model.undoChangeNote(try #require(model.changeNote))
        #expect(model.userTitles[rom.id] == nil, "the suggestion's own name did not come back")

        model.suggestedName("Rom im Mai", for: rom)
        let note = try #require(model.changeNote)
        model.setUserTitle("Unser Rom", for: rom)
        await model.undoChangeNote(note)
        #expect(model.userTitles[rom.id] == "Unser Rom", "the undo took away a name given by hand since")
    }

    /// A name kept with the choice ("Anpassen") goes before the user's: the suggested one takes its place, so the note says the name every
    /// view and the album have, and "Rückgängig" gives the first back.
    @Test func aSuggestedNameTakesThePlaceOfTheChosenOne() async throws {
        let dir = temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }
        let (model, _) = try makeModel(in: dir)
        let rom = suggestion("rom")
        model.setDecision(.createNew(title: "Rom mit Oma", folderPath: ["Reisen"]), for: rom)
        #expect(model.name(of: rom) == "Rom mit Oma")
        model.suggestedName("Rom im Frühling", for: rom)
        #expect(model.name(of: rom) == "Rom im Frühling")
        #expect(model.decisions[rom.id] == .createNew(title: nil, folderPath: ["Reisen"]))
        await model.undoChangeNote(try #require(model.changeNote))
        #expect(model.name(of: rom) == "Rom mit Oma")
    }

    /// "Keine Reise, hier bin ich öfter" on a place without an answer, then "Rückgängig": the place has no answer again,
    /// so its stays are trips and its question can come again; never a "Nein" the user did not give.
    @Test func undoAfterKeineReiseLeavesThePlaceWithoutAnAnswer() async throws {
        let dir = temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }
        let (model, _) = try makeModel(in: dir)
        let center = GeoCoordinate(latitude: 47.5, longitude: 10.5)
        #expect(await model.answerRecurringPlace(true, at: center, name: "Musterort"))
        let given = try #require(model.recurringPlaces.answer(near: center))
        #expect(given.oftenHere)
        let note = ChangeNote(text: "„Musterort“ ist jetzt ein häufiger Ort", symbol: "mappin.and.ellipse",
                              undo: .notATrip(given, before: nil))
        model.changeNote = note
        await model.undoChangeNote(note)
        #expect(model.recurringPlaces.answer(near: center) == nil, "the undo left an answer the user never gave")
        #expect(model.changeNote == nil)
    }

    /// "Hessen" got the name of its town while the note is on screen (Z508): the choice is the town's now, and "Rückgängig" takes back
    /// both what is stored of it and what is still stored of "Hessen" (check of 24.12.2026, M2).
    @Test func undoFollowsThePlaceToItsTown() async throws {
        let dir = temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }
        let (model, store) = try makeModel(in: dir)
        let (hessen, fulda) = (suggestion("hessen"), suggestion("fulda")), renamed = [RenamedPlace(before: hessen.id, now: fulda.id)]
        func show(_ proposal: AlbumProposal) {
            model.snapshot = ProposalSnapshot(generatedAt: .now, scope: .all, proposals: [proposal], matches: [:])
        }
        show(hessen)
        model.suggestedName("Bei Oma", for: hessen)
        show(fulda)
        model.goOn(with: renamed)
        #expect(model.userTitles[fulda.id] == "Bei Oma")
        await model.undoChangeNote(try #require(model.changeNote))
        #expect(model.userTitles[fulda.id]?.isEmpty != false && model.changeNote == nil)

        show(hessen)
        model.notNow(hessen, says: false)
        let drawn = try #require(model.changeNote)
        try await eventually("the stored rejection") { try await rejections(store).contains(hessen.id) }
        // As the analysis stores it.
        try await store.addOverride(UserOverride(scope: .source(fulda.id), decision: .rejectProposal))
        show(fulda)
        model.goOn(with: renamed)
        #expect(model.decisions[fulda.id] == .reject && model.changeNote?.id == drawn.id)
        await model.undoChangeNote(drawn)
        #expect(model.decisions[fulda.id] == nil && model.decisions[hessen.id] == nil)
        #expect(try await rejections(store).isEmpty)
        #expect(model.changeNote == nil)
        try await eventually("the analysis the undo may start") { !model.analysis.isRunning }
    }

    /// The app's alert (a "Rückgängig" that could not run) is up: its "OK" is no tap elsewhere, so no note counts as shown.
    @Test func theAlertsOKEndsNoNote() {
        let model = AppModel()
        model.suggestedName("Rom im Mai", for: suggestion("rom"))
        #expect(!model.undoNotesShown.isEmpty)
        model.message = .busy
        #expect(model.undoNotesShown.isEmpty)
        model.message = nil
        #expect(!model.undoNotesShown.isEmpty)
    }
}
