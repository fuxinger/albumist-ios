import Foundation
import Testing
@testable import AlbumistCore
import AlbumistTestSupport

/// Fuchs' iPhone, 17.12.2026 (A160 F13, „Völlig bescheuert“): a trip of 83 photos with a place and 34 without one from
/// the same days („Vielleicht passend“). His own album already held all 83 and 37 more; the suggestion said „Ähnliches
/// Album gefunden … Albumist legt ein neues Album an“ and offered to make a second album of the same trip. The photos
/// Albumist itself counts as maybe belonging to the trip counted against his album as photos of something else.
@Suite("Matching: the maybe photos of a trip are not other photos (A160 F13)")
struct MatchingMaybePhotosTests {
    let matcher = AlbumMatcher()

    func trip(optional: Set<AssetID>, located: Range<Int> = 0..<83) -> AlbumProposal {
        AlbumProposal(id: AlbumistID("trip-stadt"), kind: .trip, title: "Stadt 2025", folderPath: ["Reisen", "Land"],
                      assetIDs: ids("trip", located), optionalAssetIDs: optional)
    }

    /// His case: the album is the trip with its photos without a place, and 3 more: complete, 3 other photos.
    @Test func anAlbumWithTheTripAndItsMaybePhotosIsTheTrip() throws {
        let proposal = trip(optional: ids("maybe", 0..<34))
        let album = CollectionSnapshot(id: "own", title: "Land - Stadt",
                                       assetIDs: ids("trip", 0..<83).union(ids("maybe", 0..<34)).union(ids("x", 0..<3)))
        let result = try #require(matcher.match([proposal], against: CollectionInventory([album]))[proposal.id])
        #expect(result.status == .alreadyComplete)
        #expect(result.best?.albumID == "own")
        #expect(result.reasons == [.albumContains(album: "Land - Stadt", contained: 83, total: 83),
                                   .albumHasOtherItems(album: "Land - Stadt", count: 3)])
    }

    /// The album misses three photos of the trip: it is the trip's album, and Albumist adds them (it was a possible
    /// match, and a second album of the trip).
    @Test func anAlbumWithMostOfTheTripAndItsMaybePhotosIsExtended() throws {
        let proposal = trip(optional: ids("maybe", 0..<34))
        let album = CollectionSnapshot(id: "own", title: "Land - Stadt", assetIDs: ids("trip", 0..<80).union(ids("maybe", 0..<34)))
        let result = try #require(matcher.match([proposal], against: CollectionInventory([album]))[proposal.id])
        #expect(result.status == .extendable)
        #expect(result.reasons.contains(.missingItems(count: 3)))
    }

    /// The control: an album with the trip and 37 photos of other times stays a broader album (a new trip album is right).
    @Test func anAlbumWithTheTripAndOtherTimesStaysBroader() throws {
        let proposal = trip(optional: ids("maybe", 0..<34))
        let album = CollectionSnapshot(id: "own", title: "Land", assetIDs: ids("trip", 0..<83).union(ids("other", 0..<37)))
        let result = try #require(matcher.match([proposal], against: CollectionInventory([album]))[proposal.id])
        #expect(result.status == .possibleMatch)
        #expect(result.reasons.contains(.albumHasOtherItems(album: "Land", count: 37)))
    }

    /// Without maybe photos in the album nothing changes: 83 and 3 others is complete as before.
    @Test func anAlbumWithoutTheMaybePhotosIsJudgedAsBefore() throws {
        let proposal = trip(optional: ids("maybe", 0..<34))
        let album = CollectionSnapshot(id: "own", title: "Stadt", assetIDs: ids("trip", 0..<83).union(ids("x", 0..<3)))
        let result = try #require(matcher.match([proposal], against: CollectionInventory([album]))[proposal.id])
        #expect(result.status == .alreadyComplete)
        #expect(result.best?.metrics == OverlapMetrics(proposalCount: 83, albumCount: 86, intersection: 83))
    }
}
