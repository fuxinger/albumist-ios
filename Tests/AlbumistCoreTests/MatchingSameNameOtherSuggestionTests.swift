import Foundation
import Testing
@testable import AlbumistCore
import AlbumistTestSupport

/// A160 F16 (Fuchs 17.12.2026, „Stimmt nicht“): a suggestion said „Gleicher Name, anderer Inhalt: Es gibt schon ein Album
/// „…“, aber mit anderem Inhalt (74 gemeinsame Fotos)“ although the album of that name holds every one of its 74 photos.
/// Albumist had made that album for another suggestion (`assignments`), so it was never this one's, and „Album anlegen“
/// would have made a second album of the same name with the same photos. Neutral names; the real place stays private.
@Suite("Matching: the album of the name that another suggestion owns (A160 F16)")
struct MatchingSameNameOtherSuggestionTests {
    let matcher = AlbumMatcher()

    func place(_ id: String, _ title: String, _ assets: Set<AssetID>) -> AlbumProposal {
        AlbumProposal(id: AlbumistID(id), kind: .placeCollection(.locality), title: title, folderPath: ["Reisen", "Land"], assetIDs: assets)
    }

    /// The album Albumist made for `owner`, named „Ort“, with its 120 photos.
    static let made = CollectionSnapshot(id: "made", title: "Ort", assetIDs: ids("p", 0..<120))

    /// Two suggestions of one name: the album made for the first holds all 74 photos of the second. The second is
    /// complete in it (its photos are sorted, nothing is added to the first's album, no second „Ort“), and the first
    /// keeps its album as before.
    @Test(arguments: ["Ort", "Ort (Bezirk)"])
    func aSuggestionWhoseEveryPhotoIsInTheAlbumOfItsNameIsCompleteThere(ownerTitle: String) throws {
        let owner = place("place-a", ownerTitle, ids("p", 0..<120))
        let second = place("place-b", "Ort", ids("p", 0..<74))
        let inventory = CollectionInventory([Self.made])
        let results = matcher.match([owner, second], against: inventory, assignments: [owner.id: "made"])
        let r = try #require(results[second.id])
        #expect(r.status == .alreadyComplete)
        #expect(r.best?.albumID == "made")
        #expect(r.reasons == [.albumContains(album: "Ort", contained: 74, total: 74), .albumHasOtherItems(album: "Ort", count: 46)])
        #expect(matcher.sortingAlbums(r, kind: second.kind, title: second.title) == ["made"])
        let alone = matcher.match([owner], against: inventory, assignments: [owner.id: "made"])
        #expect(results[owner.id] == alone[owner.id])
    }

    /// The album holds only 50 of the 74: the content differs, and it stays the other suggestion's album.
    @Test func anAlbumOfTheNameWithOnlyPartOfThePhotosStaysAConflict() throws {
        let owner = place("place-a", "Ort", ids("p", 0..<120))
        let second = place("place-b", "Ort", ids("p", 70..<120).union(ids("q", 0..<24)))
        let results = matcher.match([owner, second], against: CollectionInventory([Self.made]), assignments: [owner.id: "made"])
        let r = try #require(results[second.id])
        #expect(r.status == .nameConflict)
        #expect(r.reasons.contains(.sameNameDifferentContent(album: "Ort", sharedItems: 50)))
    }

    /// Fable review of F16 (M-B2-1): both suggestions grow by new photos before the album of the first is extended. The
    /// second's new photos are not in the album yet, so it is a conflict again until then, and it is never accepted unseen
    /// („Empfohlene auswählen“, Startpaket): that made a second „Ort“ with them. Once the album holds them it is complete;
    /// a conflict with an album of the name that shares nothing stays acceptable unseen, as before.
    @Test func aConflictWithAnAlbumOfTheNameThatHoldsSomeOfItsPhotosIsNeverAcceptedUnseen() throws {
        let owner = place("place-a", "Ort", ids("p", 0..<125))
        let second = place("place-b", "Ort", ids("p", 0..<74).union(ids("p", 120..<125)))
        let results = matcher.match([owner, second], against: CollectionInventory([Self.made]), assignments: [owner.id: "made"])
        let r = try #require(results[second.id])
        #expect(r.status == .nameConflict)
        #expect(r.reasons.contains(.sameNameDifferentContent(album: "Ort", sharedItems: 74)))
        #expect(!ProposalDecision.isSafeToAcceptUnseen(second, match: r))
        #expect(ProposalDecision.isSafeToAcceptUnseen(owner, match: results[owner.id]))

        let extended = CollectionSnapshot(id: "made", title: "Ort", assetIDs: ids("p", 0..<125))
        let later = matcher.match([owner, second], against: CollectionInventory([extended]), assignments: [owner.id: "made"])
        #expect(later[second.id]?.status == .alreadyComplete)

        let other = place("place-c", "Ort", ids("q", 0..<30))
        let apart = try #require(matcher.match([owner, other], against: CollectionInventory([Self.made]), assignments: [owner.id: "made"])[other.id])
        #expect(apart.status == .nameConflict)
        #expect(apart.reasons.contains(.sameNameDifferentContent(album: "Ort", sharedItems: 0)))
        #expect(ProposalDecision.isSafeToAcceptUnseen(other, match: apart))
    }

    /// Fable review of A160 (M-B3-1): „Album anlegen“ chosen for the second under the old rules („Gleicher Name, anderer
    /// Inhalt“ then) goes back to open now that it is complete in the album of its name, as it would make a second „Ort“;
    /// also with the name written otherwise or another folder. Not a new album the user named otherwise, not one of a plan
    /// already started, not while it is still a conflict.
    @Test func aNewAlbumChosenBeforeForASuggestionNowCompleteGoesBackToOpen() throws {
        let owner = place("place-a", "Ort", ids("p", 0..<120))
        let second = place("place-b", "Ort", ids("p", 0..<74))
        let matches = matcher.match([owner, second], against: CollectionInventory([Self.made]), assignments: [owner.id: "made"])
        let chosen: [AlbumistID: ProposalDecision] = [second.id: .createNew(title: nil, folderPath: nil)]
        func reopened(_ decisions: [AlbumistID: ProposalDecision], _ proposals: [AlbumProposal], _ matches: [AlbumistID: MatchResult],
                      protected: Set<AlbumistID> = []) -> Set<AlbumistID> {
            ProposalDecision.newAlbumsOfCompleteSuggestions(decisions, proposals: proposals, matches: matches, protected: protected)
        }
        #expect(reopened(chosen, [owner, second], matches) == [second.id])
        #expect(reopened([second.id: .createNew(title: "ORT", folderPath: ["Orte"])], [owner, second], matches) == [second.id])
        #expect(reopened([second.id: .createNew(title: "Mein Ort", folderPath: nil)], [owner, second], matches).isEmpty)
        #expect(reopened(chosen, [owner, second], matches, protected: [second.id]).isEmpty)
        let partial = place("place-b", "Ort", ids("p", 70..<120).union(ids("q", 0..<24)))
        let conflict = matcher.match([owner, partial], against: CollectionInventory([Self.made]), assignments: [owner.id: "made"])
        #expect(reopened(chosen, [owner, partial], conflict).isEmpty)
    }

    /// An album of the user's own that holds the suggestion exactly stays its album; the album of the name gets nothing.
    @Test func theUsersOwnCompleteAlbumComesFirst() throws {
        let owner = place("place-a", "Ort", ids("p", 0..<120))
        let second = place("place-b", "Ort", ids("p", 0..<74))
        let own = CollectionSnapshot(id: "own", title: "Urlaub", assetIDs: ids("p", 0..<74))
        let results = matcher.match([owner, second], against: CollectionInventory([Self.made, own]), assignments: [owner.id: "made"])
        let r = try #require(results[second.id])
        #expect(r.status == .alreadyComplete)
        #expect(r.best?.albumID == "own")
    }

    /// The user said the album does not fit this suggestion („passt nicht“): it is never its album, also when complete.
    @Test func anAlbumTheUserSaidDoesNotFitIsNeverComplete() throws {
        let owner = place("place-a", "Ort", ids("p", 0..<120))
        let second = place("place-b", "Ort", ids("p", 0..<74))
        let rejected = OverrideSet([UserOverride(scope: .albumForSource("made", second.id), decision: .notMatchingAlbum)])
        let results = matcher.match([owner, second], against: CollectionInventory([Self.made]), overrides: rejected,
                                    assignments: [owner.id: "made"])
        let r = try #require(results[second.id])
        #expect(r.status != .alreadyComplete)
        #expect(r.best?.albumID != "made")
    }
}
