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
