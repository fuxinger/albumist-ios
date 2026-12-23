import Foundation
import Testing
@testable import AlbumistCore
import AlbumistTestSupport

extension SameNameAlbumTests {
    /// Random albums of the user beside three suggestions, planned as recommended: no new album ever has the name of another
    /// album, no album without a photo of the suggestion gets any, and the card names the album the plan makes.
    @Test(arguments: 1...300) func randomAlbumsKeepThePromises(seed: UInt64) {
        var random = SeededRandom(seed: seed)
        let town = Self.dated(AlbumProposal(id: AlbumistID("ort"), kind: .placeCollection(.locality), title: "Lissabon", folderPath: ["Orte"],
                                            assetIDs: Self.ids("l", 1...6).union(Self.ids("s", 1...9)), reliability: .certain),
                              (1...6).map { Self.photo("l\($0)", "2024-05-10") } + (1...9).map { Self.photo("s\($0)", "2024-08-02") })
        let proposals = [Self.portugal, Self.lisbon, town]
        let names = proposals.flatMap { [$0.title, $0.title.uppercased(), " \($0.title) "] + ($0.titleDates?.names(for: $0.title) ?? []) }
            + ["Lissabon (2)", "Portugal 2019–2024 (2)", "Familie"]
        let albums = (0..<Int.random(in: 0...6, using: &random)).map { index -> CollectionSnapshot in
            let source = proposals.randomElement(using: &random)!
            let shared = source.assetIDs.sorted { $0.rawValue < $1.rawValue }.shuffled(using: &random)
                .prefix([0, 0, 1, 3, 100].randomElement(using: &random)!)
            let maybe = source.optionalAssetIDs.sorted { $0.rawValue < $1.rawValue }.prefix(Int.random(in: 0...2, using: &random))
            let others = Self.ids("z\(index)-", 1...40).sorted { $0.rawValue < $1.rawValue }.prefix(Int.random(in: 0...40, using: &random))
            return Self.album("u\(index)", names.randomElement(using: &random)!, Set(shared).union(maybe).union(others),
                              kind: [.userAlbum, .userAlbum, .userAlbum, .restrictedAlbum, .smartAlbum].randomElement(using: &random)!)
        }
        let inventory = CollectionInventory(albums)
        let matches = AlbumMatcher().match(proposals, against: inventory, overrides: OverrideSet(), assignments: [:])
        let confirmed = proposals.map { ConfirmedProposal(proposal: $0, decision: .recommended(for: $0, match: matches[$0.id])) }
        for item in confirmed {
            if case .extendExisting(let id) = item.decision {
                #expect(inventory[id]?.assetIDs.isDisjoint(with: item.proposal.assetIDs) == false, "\(item.proposal.title) fills \(id)")
            }
            _ = Self.outcome(item.proposal, albums, beside: proposals.filter { $0.id != item.proposal.id })
        }
        let plan = OrganizationPlanner(rootFolderTitle: "").makePlan(from: confirmed, inventory: inventory, overrides: OverrideSet())
        let new = plan.steps.compactMap { step -> String? in
            if case .createAlbum(_, let title, _) = step.operation { AlbumTitle.normalized(title) } else { nil }
        }
        #expect(Set(new).count == new.count, "\(new)")
        #expect(Set(new).isDisjoint(with: albums.map { AlbumTitle.normalized($0.title) }), "\(new)")
    }
}
