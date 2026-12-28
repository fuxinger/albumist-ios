import Foundation
import Testing
import AlbumistCore
@testable import Albumist

/// AlbumistFlowUITests.test7_PersonalPlaceAsksForName without a screen (rebuild stage S6, plan
/// of 26.11.2026 section 4): what a place only the user can name offers, through the model the
/// page reads (`AppModel.proposalCard(for:typedTitle:)`, the page passes its field as
/// `typedTitle`). How the page wires the field (the keyboard, Return, "Anpassen", when a name is
/// stored) is read from its code on Linux (`PersonalPlaceNameSourceTests`); the card's words
/// without the model are `ProposalCardTextTests`. A break it catches: `proposalCard` ignoring
/// `typedTitle` (the button would stay "Namen eingeben" after a name was typed).
@Suite("AppModel: a place only the user can name")
@MainActor
struct AppModelPersonalPlaceTests {
    /// The demo library's second frequent place (`DemoLibraryPlan.grandma`): no name of its own.
    static let place = AlbumProposal(id: AlbumistID("place-grandma"), kind: .frequentPlace, title: "Häufiger Ort in Musterstadt",
                                     folderPath: ["Orte"], assetIDs: Set((0..<12).map { AssetID("g\($0)") }), reliability: .likely,
                                     isSensitive: true, requiresUserName: true)

    /// The card says "Name fehlt" and "Benennen …", the page's main button "Namen eingeben".
    @Test func withoutANameItAsksForOne() {
        let model = AppModel()
        let card = model.proposalCard(for: Self.place)
        #expect(card.outcome == .needsName(folderPath: ["Orte"]))
        #expect(card.action == .name)
        #expect(card.status == .nameMissing)
        // The field left blank is no name.
        #expect(model.proposalCard(for: Self.place, typedTitle: "   ").outcome == .needsName(folderPath: ["Orte"]))
    }

    /// "With a name the suggestion does not offer an enabled \"Album anlegen\"": the name typed
    /// makes it a new album of that name ("Album „Bei Oma“ anlegen"), with its photos.
    @Test func aTypedNameMakesItANewAlbumOfThatName() {
        let model = AppModel()
        let card = model.proposalCard(for: Self.place, typedTitle: "Bei Oma")
        #expect(card.outcome == .newAlbum(title: "Bei Oma", folderPath: ["Orte"]))
        #expect(card.title == "Bei Oma")
        #expect(card.photoCount == 12)
    }

    /// A name chosen under "Anpassen" (a new album, "Fertig") gives way to the field, and the
    /// field changed there is the name (owner's device test 18.11.: "Dahoam").
    @Test func theFieldWinsOverANameChosenBefore() {
        let model = AppModel()
        model.setDecision(.createNew(title: "Dahoam", folderPath: nil), for: Self.place)
        #expect(model.proposalCard(for: Self.place, typedTitle: "Bei Oma und Opa").outcome == .newAlbum(title: "Bei Oma und Opa", folderPath: ["Orte"]))
        #expect(model.proposalCard(for: Self.place, typedTitle: "").outcome == .needsName(folderPath: ["Orte"]))
    }

    /// "Going back from the named place stored the name": typing asks the model nothing it
    /// keeps; the card the list shows afterwards still says "Name fehlt" and "Benennen …".
    @Test func typingStoresNothing() {
        let model = AppModel()
        _ = model.proposalCard(for: Self.place, typedTitle: "Bei Oma")
        #expect(model.userTitles[Self.place.id] == nil)
        #expect(model.decisions[Self.place.id] == nil)
        let list = model.proposalCard(for: Self.place)
        #expect(list.action == .name)
        #expect(list.status == .nameMissing)
    }
}
