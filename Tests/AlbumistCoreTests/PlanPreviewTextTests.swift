import Foundation
import Testing
@testable import AlbumistCore
import AlbumistTestSupport

/// The texts of the plan preview say what really happens (review 18.11.2026):
/// P2-02: a new album named like an album already in its place got the note "Das neue bekommt
/// einen Zusatz", but Albumist makes it under the very same name, so there are two.
/// P3-15: the title said "Vorschau" during the sorting show and over the result too.
@Suite("Plan preview texts")
struct PlanPreviewTextTests {
    static let view = "App/Albumist/Views/PlanReviewView.swift"

    // MARK: P2-02 Same name in the same place

    /// What the note has to say: the planner keeps the title the user gave as it is, and the new album
    /// lands next to the old one under the same name (without one it says its period, `SameNameAlbumTests`).
    @Test func aNewAlbumNamedLikeAnExistingOneKeepsItsNameAndMakesASecondOne() async throws {
        let library = InMemoryPhotoLibrary(assets: ["a", "b", "c"], collections: [
            CollectionSnapshot(id: "old", title: "Paris", assetIDs: ["c"]),
        ])
        let item = ConfirmedProposal(proposal: AlbumProposal(id: AlbumistID("p"), kind: .trip, title: "Paris", assetIDs: ["a", "b"]),
                                     decision: .createNew(title: "Paris", folderPath: nil))
        var plan = OrganizationPlanner(rootFolderTitle: "").makePlan(from: [item], inventory: try await library.currentInventory())
        #expect(plan.conflicts == [.titleExistsInFolder(title: "Paris", existing: "old")])
        let titles = plan.steps.compactMap { step -> String? in
            if case .createAlbum(_, let title, _) = step.operation { title } else { nil }
        }
        #expect(titles == ["Paris"])
        plan.confirmedAt = Date()
        plan.status = .confirmed
        let done = try await ChangeExecutor(library: library, store: InMemoryPlanStore()).execute(plan)
        #expect(done.status == .completed)
        let paris = try await library.currentInventory().albums.filter { $0.title == "Paris" }
        #expect(paris.count == 2)
        #expect(Set(paris.map(\.parentID)) == [nil])
    }

    /// The note in the preview says that, and no longer promises a suffix.
    @Test func theNoteForAnExistingNameSaysThereWillBeTwo() throws {
        let source = AppSource.code(try AppSource.read(Self.view), keepStrings: true)
        let texts = try #require(AppSource.body(of: "enum ConflictText", in: source))
        let line = try #require(texts.split(separator: "\n").drop { !$0.contains("case .titleExistsInFolder") }.dropFirst()
            .first { !$0.allSatisfy(\.isWhitespace) })
        #expect(line.contains("String(localized: \"Es gibt schon ein anderes Album „\\(title)“. Danach hast du zwei Alben mit diesem Namen.\")"), "\(line)")
        #expect(!source.contains("Zusatz"))
    }

    // MARK: P3-15 The title follows the screen

    @Test func previewWhileNothingRunsAndNothingEnded() {
        #expect(PlanReviewPhase(running: false, runningPlan: nil, previewedPlan: AlbumistID("p"), hasResult: false) == .preview)
        #expect(PlanReviewPhase(running: false, runningPlan: nil, previewedPlan: nil, hasResult: false) == .preview)
        // A plan that was refused before it ran (an interrupted plan first) is still the preview.
        #expect(PlanReviewPhase(running: false, runningPlan: AlbumistID("p"), previewedPlan: AlbumistID("p"), hasResult: false) == .preview)
    }

    @Test func creatingWhileThePreviewedPlanRuns() {
        #expect(PlanReviewPhase(running: true, runningPlan: AlbumistID("p"), previewedPlan: AlbumistID("p"), hasResult: false) == .creating)
        // Its result is written a moment before the run ends: still running.
        #expect(PlanReviewPhase(running: true, runningPlan: AlbumistID("p"), previewedPlan: AlbumistID("p"), hasResult: true) == .creating)
    }

    /// An undo of the result shown here, or a plan continued from the overview, also removes
    /// albums: never "Alben werden angelegt".
    @Test func changingWhileAnotherPlanRuns() {
        #expect(PlanReviewPhase(running: true, runningPlan: AlbumistID("undo"), previewedPlan: nil, hasResult: false) == .changing)
        #expect(PlanReviewPhase(running: true, runningPlan: AlbumistID("other"), previewedPlan: AlbumistID("p"), hasResult: false) == .changing)
        #expect(PlanReviewPhase(running: true, runningPlan: nil, previewedPlan: nil, hasResult: false) == .changing)
    }

    @Test func resultOnceARunEnded() {
        #expect(PlanReviewPhase(running: false, runningPlan: AlbumistID("p"), previewedPlan: nil, hasResult: true) == .result)
        #expect(PlanReviewPhase(running: false, runningPlan: AlbumistID("undo"), previewedPlan: nil, hasResult: true) == .result)
    }

    /// Two tabs with a preview each, one run for the app (Z813): the result left open in one stays when the other makes an album, and its
    /// „Rückgängig machen“ takes back its own. Taken back, here or in the history, it says so, also after the next run elsewhere.
    @Test func eachPreviewKeepsItsOwnResult() {
        func plan(_ id: String) -> ChangePlan {
            ChangePlan(id: AlbumistID(id), createdAt: Date(), confirmedAt: nil, status: .completed, baseline: [:], baselineCollectionIDs: [],
                       steps: [], conflicts: [], notes: [], resolvedKeys: [:])
        }
        let trip = plan("trip"), album = plan("album")
        var undone = plan("undone")
        undone.reverts = trip.id
        var trips = PlanReviewRun(), albums = PlanReviewRun()
        #expect(trips.result(album) == nil && !trips.owns(nil, reverts: nil) && !trips.owns(album.id, reverts: nil))
        trips.begin(trip)
        #expect(trips.result(nil) == nil && trips.owns(trip.id, reverts: nil))
        #expect(trips.result(trip) == trip)
        trips.keep(trip)
        albums.begin(album)
        // The other tab's run, and that a new visit clears the app's last result.
        for last in [album, nil] {
            trips.keep(last)
            #expect(trips.result(last) == trip)
        }
        #expect(albums.result(trip) == nil && albums.result(undone) == nil && albums.result(album) == album)
        #expect(trips.owns(undone.id, reverts: trip.id) && !albums.owns(undone.id, reverts: trip.id))
        #expect(trips.result(undone) == undone)
        trips.keep(undone)
        #expect(trips.result(album) == undone)
        trips.begin(plan("again"))
        #expect(trips.result(undone) == nil && trips.result(nil) == nil)
    }

    /// The preview shows, says and takes back nothing but its own run's result.
    @Test func thePreviewShowsNoOtherResult() throws {
        let code = AppSource.code(try AppSource.read(Self.view))
        let uses = code.split(separator: "\n").filter { $0.contains("model.execution.finished") || $0.contains("model.execution.failure") }
            .map { $0.trimmingCharacters(in: .whitespaces) }
        #expect(uses == [
            ".onChange(of: model.execution.finished) { _, finished in ownRun.keep(finished) }",
            "if model.execution.finished != nil { model.execution.finished = nil }",
            "if model.execution.failure != nil { model.execution.failure = nil }",
            "private var result: ChangePlan? { ownRun.result(model.execution.finished) }",
            "ownRun.owns(model.execution.planID, reverts: model.execution.reverts) ? model.execution.failure : nil",
            "ownRun.keep(model.execution.finished)",
            "if model.execution.finished?.id != plan.id { endMoment() }",
        ])
        let model = AppSource.code(try AppSource.read("App/Albumist/Model/AppModel.swift"))
        let states = AppSource.calls(of: "ExecutionState(", in: model).filter { !$0.isEmpty }
        #expect(states.count == 4 && states.allSatisfy { $0.contains("reverts:") })
    }

    /// The screen's title is the phase's, and each phase has its own words.
    @Test func theScreenTitleFollowsThePhase() throws {
        let code = AppSource.code(try AppSource.read(Self.view), keepStrings: true)
        let titles = AppSource.calls(of: "navigationTitle(", in: code)
        #expect(titles == ["phase.title"], "\(titles)")
        let phase = try #require(AppSource.body(of: "var phase: PlanReviewPhase", in: code))
        #expect(phase.contains("PlanReviewPhase("))
        let words = try #require(AppSource.body(of: "extension PlanReviewPhase", in: code))
        for expected in [
            "case .preview: LocalizedStringKey(\"Vorschau\")",
            "case .creating: LocalizedStringKey(\"Alben werden angelegt\")",
            "case .changing: LocalizedStringKey(\"Alben werden geändert\")",
            "case .result: LocalizedStringKey(\"Ergebnis\")",
        ] {
            #expect(words.contains(expected), "\(expected)")
        }
        // The card under the title says the same while a plan runs.
        let running = try #require(AppSource.body(of: "private var runningCard", in: code))
        #expect(running.contains("Text(phase.title)"), "\(running)")
    }
}
