import Foundation
import Testing
@testable import AlbumistCore
import AlbumistTestSupport

/// The photos a suggestion knows but does not offer because they came through a messenger (`AlbumProposal.unofferedAssetIDs`, E30-117):
/// they change neither which album belongs to the trip nor what the user already took, and old suggestions still read.
@Suite("Forwarded photos: albums, plans and stored suggestions")
struct ForwardedOfferTests {
    private func trip(_ optional: Set<AssetID>, forwarded: Set<AssetID> = [], kind: ProposalKind = .trip) -> AlbumProposal {
        AlbumProposal(id: AlbumistID("trip-stadt"), kind: kind, title: "Stadt 2025", folderPath: ["Reisen", "Land"],
                      assetIDs: ids("trip", 0..<40), optionalAssetIDs: optional, unofferedAssetIDs: forwarded)
    }

    /// Whatever albums there are and whichever of the maybe photos were sent by somebody: the same album fits, for the same reasons.
    /// The case that matters: one's own album of the trip with the pictures of the others in it stays the trip's (A160 F13).
    @Test(arguments: 0..<40) func whichOfThemWereForwardedChangesNoMatch(seed: Int) {
        var random = SeededRandom(seed: UInt64(seed) &* 7_349 &+ 3)
        let maybe = ids("maybe", 0..<30), kinds: [ProposalKind] = [.trip, .placeCollection(.locality)]
        let albums = (0..<Int.random(in: 1...4, using: &random)).map { number in
            func some(_ prefix: String, _ range: Range<Int>) -> Set<AssetID> {
                let share = [0, 0.1, 0.5, 0.9, 1].randomElement(using: &random)!
                return ids(prefix, range).filter { _ in Double.random(in: 0..<1, using: &random) < share }
            }
            let title = ["Stadt 2025", "Land", "Familienchat", "WhatsApp"].randomElement(using: &random)!
            return CollectionSnapshot(id: CollectionID("album-\(number)"), title: title,
                                      assetIDs: some("trip", 0..<40).union(some("maybe", 0..<30)).union(some("x", 0..<50)))
        }
        for kind in kinds {
            let before = trip(maybe, kind: kind), sent = maybe.filter { _ in Bool.random(using: &random) }
            let now = trip(maybe.subtracting(sent), forwarded: sent, kind: kind)
            let assigned: [AlbumistID: CollectionID] = Bool.random(using: &random) ? [before.id: "album-0"] : [:]
            func result(_ proposal: AlbumProposal) -> MatchResult? {
                AlbumMatcher().match([proposal], against: CollectionInventory(albums), assignments: assigned, unlocated: maybe)[proposal.id]
            }
            #expect(result(now) == result(before))
        }
    }

    /// The user's album with the whole trip and 25 pictures the others sent: complete, no second album.
    @Test func theOwnAlbumWithTheOthersPicturesStaysTheTrips() throws {
        let sent = ids("sent", 0..<25)
        let album = CollectionSnapshot(id: "own", title: "Sommer", assetIDs: ids("trip", 0..<40).union(sent))
        let proposal = trip([], forwarded: sent)
        let result = try #require(AlbumMatcher().match([proposal], against: CollectionInventory([album]))[proposal.id])
        #expect(result.status == .alreadyComplete && result.best?.albumID == "own")
        #expect(result.reasons == [.albumContains(album: "Sommer", contained: 40, total: 40)])
    }

    /// One already taken stays taken, one excluded stays out, and none comes in by itself.
    @Test func whatTheUserTookStaysTaken() {
        let sent = ids("sent", 0..<3), own = ids("own", 0..<2)
        let taken: Set<AssetID> = [sent.sorted()[0], own.sorted()[0]]
        let item = ConfirmedProposal(proposal: trip(own, forwarded: sent), decision: .createNew(title: nil, folderPath: nil), acceptedOptional: taken)
        #expect(item.selectedAssets == ids("trip", 0..<40).union(taken))
        let less = ConfirmedProposal(proposal: item.proposal, decision: item.decision, acceptedOptional: taken, excluded: taken)
        #expect(less.selectedAssets == ids("trip", 0..<40))
        #expect(ConfirmedProposal(proposal: item.proposal, decision: item.decision).selectedAssets == ids("trip", 0..<40))
        let stranger = ConfirmedProposal(proposal: item.proposal, decision: item.decision, acceptedOptional: ids("x", 0..<2))
        #expect(stranger.selectedAssets == ids("trip", 0..<40), "only what the suggestion knows")
    }

    /// A sure photo is never among them; photos no longer there or not shared leave them, as they leave the offer.
    @Test func theyFollowThePhotosOfTheSuggestion() {
        let sent = ids("sent", 0..<6), own = ids("own", 0..<4)
        #expect(trip(own, forwarded: sent.union(ids("trip", 0..<3))).unofferedAssetIDs == sent)
        #expect(trip(own, forwarded: ids("trip", 0..<3)).unofferedAssetIDs == nil)
        var album = trip(own, forwarded: sent)
        album.offerOnly(ids("own", 0..<1).union(ids("sent", 0..<2)))
        #expect(album.optionalAssetIDs == ids("own", 0..<1) && album.unofferedAssetIDs == ids("sent", 0..<2))
        album.offerOnly(ids("own", 0..<1))
        #expect(album.unofferedAssetIDs == nil)
        let more = trip([]).offering(own, unoffered: sent.union(ids("trip", 0..<3)))
        #expect(more.optionalAssetIDs == own && more.unofferedAssetIDs == sent)
        #expect(more.reasons == [.inferredWithoutLocation(count: 4)])
        let onlySent = trip([]).offering([], unoffered: sent)
        #expect(onlySent.unofferedAssetIDs == sent && onlySent.reasons.isEmpty && onlySent.optionalAssetIDs.isEmpty)
        #expect(trip(own).offering([], unoffered: []) == trip(own))
    }

    /// Suggestions stored by an earlier version have none of it, and those without one store nothing new.
    @Test func storedSuggestionsRead() throws {
        let plain = trip(ids("own", 0..<2)), encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        let stored = try encoder.encode(plain)
        #expect(String(data: stored, encoding: .utf8)?.contains("unoffered") == false)
        #expect(try JSONDecoder().decode(AlbumProposal.self, from: stored) == plain)
        let with = trip([], forwarded: ids("sent", 0..<2))
        #expect(try JSONDecoder().decode(AlbumProposal.self, from: encoder.encode(with)) == with)
    }
}
