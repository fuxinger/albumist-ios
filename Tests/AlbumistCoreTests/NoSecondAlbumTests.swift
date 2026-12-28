import Foundation
import AlbumistCore
import AlbumistTestSupport
import Testing

/// A trip never gets a second album (BEFUNDE Z644, what the review of 27.12. left open): whatever the user does in Photos with the album
/// Albumist made for it, and whatever else the library and the suggestions hold. 600 made-up libraries.
@Suite("No second album of a trip")
struct NoSecondAlbumTests {
    static func pick(_ count: ClosedRange<Int>, of photos: Set<AssetID>, _ random: inout SeededRandom) -> Set<AssetID> {
        Set(photos.sorted().shuffled(using: &random).prefix(Int.random(in: count, using: &random)))
    }

    /// Its album after the user's changes: `album` nil when it was made for other photos by now, which only new photos of the trip do.
    @Test("The album Albumist made stays the trip's", arguments: 1...300)
    func theAlbumStays(seed: Int) throws {
        var random = SeededRandom(seed: UInt64(seed))
        let before = ids("p", 0..<Int.random(in: 1...60, using: &random))
        // Taken out by hand, deleted from the library, new in the trip, the user's own in the album.
        let takenOut = Self.pick(0...12, of: before, &random), deleted = Self.pick(0...5, of: before, &random)
        let new = ids("n", 0..<Int.random(in: 0...80, using: &random)), own = ids("o", 0..<Int.random(in: 0...90, using: &random))
        let photos = before.subtracting(deleted).union(new)
        guard !photos.isEmpty else { return }
        let title = "Rom, Mai 2024", name = [title, "Rom", "Unser Urlaub", "Italien 2019", ""].randomElement(using: &random) ?? ""
        let album = CollectionSnapshot(id: "made", title: name, assetIDs: before.subtracting(takenOut).subtracting(deleted).union(own))
        // Other albums: one of the same name, one with the trip's photos, one with everything.
        var albums = [album]
        if Bool.random(using: &random) {
            albums.append(CollectionSnapshot(id: "same", title: title, assetIDs: Self.pick(0...30, of: photos, &random).union(ids("x", 0..<5))))
        }
        if Bool.random(using: &random) { albums.append(CollectionSnapshot(id: "copy", title: "Rom", assetIDs: photos.union(takenOut))) }
        if Bool.random(using: &random) { albums.append(CollectionSnapshot(id: "all", title: "Alle", assetIDs: photos.union(own).union(ids("y", 0..<200)))) }
        let trip = AlbumProposal(id: AlbumistID("trip"), kind: .trip, title: title, folderPath: ["Italien"], assetIDs: photos,
                                 optionalAssetIDs: Bool.random(using: &random) ? ids("m", 0..<20) : [])
        // The country with more photos, another trip, a period of the same days.
        let country = AlbumProposal(id: AlbumistID("land"), kind: .placeCollection(.country), title: "Italien", folderPath: ["Reisen"],
                                    assetIDs: photos.union(ids("i", 0..<Int.random(in: 0...40, using: &random))))
        let other = AlbumProposal(id: AlbumistID("other"), kind: .trip, title: name, folderPath: ["Italien"],
                                  assetIDs: Self.pick(0...10, of: own, &random).union(ids("z", 0..<10)))
        let overrides = OverrideSet(takenOut.map { UserOverride(scope: .assetInAlbum($0, "made"), decision: .neverAdd) })
        let suggestions = [trip, country, other].shuffled(using: &random)
        let matches = AlbumMatcher().match(suggestions, against: CollectionInventory(albums), overrides: overrides, assignments: [trip.id: "made"],
                                           trips: [photos], unlocated: ids("m", 0..<20))
        let match = try #require(matches[trip.id]), decision = ProposalDecision.recommended(for: trip, match: match)
        let isItsAlbum = !album.assetIDs.isDisjoint(with: photos) || album.assetIDs.isEmpty || !takenOut.isDisjoint(with: photos)
        if isItsAlbum { #expect(decision == .extendExisting("made") || decision == .keepExisting("made"), "\(seed): \(match.status) \(decision)") }
        for suggestion in [country, other] {
            #expect(ProposalDecision.recommended(for: suggestion, match: matches[suggestion.id]).extendedAlbum != "made", "\(seed): \(suggestion.title)")
        }
        // Applied and looked at again: complete, and nothing more is made or added.
        guard isItsAlbum else { return }
        func plan(_ decision: ProposalDecision, _ albums: [CollectionSnapshot]) -> ChangePlan {
            OrganizationPlanner(rootFolderTitle: "Reisen").makePlan(from: [ConfirmedProposal(proposal: trip, decision: decision)],
                                                                   inventory: CollectionInventory(albums), overrides: overrides)
        }
        let steps = plan(decision, albums).steps.map(\.operation)
        let missing = photos.subtracting(album.assetIDs).subtracting(takenOut)
        #expect(steps.isEmpty == missing.isEmpty && !steps.contains { if case .createAlbum = $0 { true } else { false } }, "\(seed)")
        var full = album
        full.assetIDs.formUnion(missing)
        albums[0] = full
        let again = AlbumMatcher().match(suggestions, against: CollectionInventory(albums), overrides: overrides, assignments: [trip.id: "made"],
                                         trips: [photos], unlocated: ids("m", 0..<20))[trip.id]
        #expect(again?.status == .alreadyComplete && again?.best?.albumID == "made", "\(seed): \(String(describing: again?.status))")
        #expect(plan(ProposalDecision.recommended(for: trip, match: again), albums).steps.isEmpty, "\(seed)")
    }

    /// Without Albumist's record (another iPhone, a new installation): the album holds the trip, with photos of the user's beside it.
    @Test("An album that holds the whole trip is enough", arguments: 301...600)
    func anAlbumOfTheUserIsEnough(seed: Int) throws {
        var random = SeededRandom(seed: UInt64(seed))
        let photos = ids("p", 0..<Int.random(in: 5...80, using: &random))
        // Up to a fifth of the album is something else (`extendablePurity`).
        let own = ids("o", 0..<Int.random(in: 0...(photos.count / 4), using: &random))
        let title = "Rom, Mai 2024", name = [title, "Rom", "Unser Urlaub", "2019"].randomElement(using: &random) ?? ""
        var albums = [CollectionSnapshot(id: "whole", title: name, assetIDs: photos.union(own))]
        if Bool.random(using: &random) {
            albums.append(CollectionSnapshot(id: "part", title: "Rom", assetIDs: Self.pick(1...40, of: photos, &random)))
        }
        let trip = AlbumProposal(id: AlbumistID("trip"), kind: .trip, title: title, folderPath: ["Italien"], assetIDs: photos)
        let country = AlbumProposal(id: AlbumistID("land"), kind: .placeCollection(.country), title: "Italien", folderPath: ["Reisen"],
                                    assetIDs: photos.union(ids("i", 0..<Int.random(in: 0...40, using: &random))))
        let match = AlbumMatcher().match([trip, country], against: CollectionInventory(albums), trips: [photos])[trip.id]
        let decision = ProposalDecision.recommended(for: trip, match: match)
        #expect(match?.status == .alreadyComplete && decision.isKeepExisting, "\(seed): \(String(describing: match?.status)) \(decision)")
    }
}
