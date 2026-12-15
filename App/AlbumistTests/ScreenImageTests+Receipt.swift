import Foundation
import SwiftUI
import Testing
import UIKit
import AlbumistCore
import AlbumistTestSupport
@testable import Albumist

/// The receipt of an undo that kept an album for the user's photos (BEFUNDE Z208), in the suite
/// "Screen images" (serialized: one window drawn at a time), in a file of its own for the length
/// of `ScreenImageTests.swift`.
extension ScreenImageTests {
    /// An undo as the executor leaves it (Linux `UndoKeptFolderTests` runs the real one): it
    /// deleted "Lisboa 2025"; "Roma 2024" holds a photo the user added since and stays, and so
    /// does the folder "Italia" around it. With the albums as they are afterwards.
    static func undoThatKeptAnAlbum() -> (plan: ChangePlan, inventory: CollectionInventory) {
        let italia = CollectionID("screen-kept-italia")
        let roma = CollectionID("screen-kept-roma")
        let lisboa = CollectionID("screen-kept-lisboa")
        let inventory = CollectionInventory([
            CollectionSnapshot(id: italia, title: "Italia", kind: .folder, childIDs: [roma]),
            CollectionSnapshot(id: roma, title: "Roma 2024", parentID: italia, assetIDs: ["screen-kept-own-photo"]),
        ])
        var undo = OrganizationPlanner(rootFolderTitle: "").makePlan(from: [], inventory: CollectionInventory())
        undo.reverts = AlbumistID("screen-kept-change")
        undo.status = .completed
        let keptAlbum = "kept: the album holds photos added meanwhile; only Albumist's photos were taken out"
        undo.steps = [
            PlanStep(id: "d0", operation: .deleteCollection(lisboa, title: "Lisboa 2025"), sourceID: nil,
                     state: .succeeded(createdID: nil, verifiedAt: .now)),
            PlanStep(id: "d1", operation: .deleteCollection(roma, title: "Roma 2024"), sourceID: nil, state: .skipped(reason: keptAlbum)),
            PlanStep(id: "d2", operation: .deleteCollection(italia, title: "Italia"), sourceID: nil,
                     state: .skipped(reason: StepState.folderNotEmptyReason)),
        ]
        return (undo, inventory)
    }

    /// The receipt of that undo says "Rückgängig gemacht, 1 Album bleibt", never "vollständig",
    /// names the album and the folder under "Zum Schutz deiner Fotos behalten" with why, and the
    /// album's row says "Behalten"; nothing under "Nicht erledigt", nothing to try again. Drawn in
    /// every variant of the run for the pictures of the PR (`PREVIEW_JPEG screen-receipt-kept-…`)
    /// and checked on the whole page as every screen; the words are checked in
    /// `UndoKeptMessageTests`, the counts on Linux (`UndoKeptFolderTests+Receipt`).
    @Test(arguments: ScreenVariant.forThisRun)
    func theReceiptNamesWhatStaysForYourPhotos(_ variant: ScreenVariant) async throws {
        let undo = Self.undoThatKeptAnAlbum()
        let model = AppModel()
        model.inventory = undo.inventory
        let receipt = PlanReceipt(plan: undo.plan, inventory: undo.inventory)
        #expect(receipt.ending == .keptOnPurpose && receipt.keptAlbums == 1, "the fixture is no undo that kept one album")
        let expected = ["Roma 2024"]
        let shown = try await ScreenRendering.render(ScreenTabs(selected: 2) { PlanReceiptView(plan: undo.plan) }, variant,
                                                     model: model, expecting: expected)
        ScreenRendering.emit("screen-receipt-kept-\(variant.name)", shown)
        shown.close()

        let page = try await ScreenRendering.render(ScreenTabs(selected: 2) { PlanReceiptView(plan: undo.plan) }, variant,
                                                    height: Self.pageHeight, model: model, expecting: expected)
        defer { page.close() }
        let elements = page.elements()
        print("SCREEN_TREE receipt-kept \(variant.name): \(elements.map { "'\($0.label)' #\($0.identifier)" })")
        #expect(ScreenTree.shows(elements, expected), "receipt-kept \(variant.name): the receipt did not draw")
        let labels = elements.map(\.label)
        let stays = ReceiptText.undone(keptAlbums: 1)
        #expect(labels.contains { $0.contains(stays) }, "receipt-kept \(variant.name): the top does not say \"\(stays)\"")
        for line in ReceiptText.keptLines(receipt.keptCollections, reasons: receipt.keptReasons) {
            #expect(labels.contains { $0.contains(line) }, "receipt-kept \(variant.name): \"\(line)\" is not on the receipt")
        }
        let complete = String(localized: "Vollständig rückgängig gemacht")
        #expect(!labels.contains { $0.contains(complete) }, "receipt-kept \(variant.name): it says \"\(complete)\"")
        #expect(!elements.contains { $0.identifier.hasPrefix("receipt.retry") || $0.identifier == "receipt.undoRest" },
                "receipt-kept \(variant.name): it offers to try again what was kept on purpose")
        let findings = ScreenChecks.findings(in: elements, screen: page.bounds, english: variant.english,
                                             shelves: page.shelves(), bars: page.bars(), fonts: ScreenRendering.lineFonts(variant),
                                             pinnedFonts: ScreenRendering.lineFonts(variant, upTo: .accessibilityMedium))
        for finding in findings {
            print("SCREEN_FAIL receipt-kept \(variant.name) | \(finding)")
            Issue.record("receipt-kept \(variant.name): \(finding)")
        }
        if findings.isEmpty { print("SCREEN_OK receipt-kept \(variant.name)") }
    }
}
