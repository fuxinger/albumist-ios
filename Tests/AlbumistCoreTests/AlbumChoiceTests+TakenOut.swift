import Foundation
import Testing
@testable import AlbumistCore
import AlbumistTestSupport

/// Second check of A101, round 2, N-1: the user's album "Toskana" holds a suggestion's photos
/// but two the user took out of it by hand. The matcher and the planner leave those two out
/// (`OverrideSet.mayAdd`), so the card said "Schon in deinem Album". "Anpassen" counted them and
/// said "2 Fotos kommen dazu", and "Fertig" stored an extension, after which the card said
/// "2 Fotos ergänzen" for a plan that adds none. Now the card and the sheet count as the planner
/// does (`ProposalOutcome`, `AlbumChoice.photosAdded`), and "Fertig" stores nothing.
extension AlbumChoiceTests {
    /// "Florenz, Mai 2023" (16 photos) and "Toskana", which holds 14 of them; `takenOut`: those
    /// of the other two the user took out of "Toskana" by hand.
    static func takenOut(_ takenOut: [AssetID]) -> (florence: Card.Matched, overrides: OverrideSet) {
        let proposal = Card.florence().proposal
        let held = Set((0..<14).map { AssetID("f\($0)") }).union(Card.ids("other", 30))
        let album = CollectionSnapshot(id: Self.toskana, title: "Toskana", assetIDs: held)
        let status: MatchStatus = takenOut.count == 2 ? .alreadyComplete : .extendable
        let match = Card.match(proposal, status, best: Card.candidate(Self.toskana, "Toskana", proposal: 16, albumCount: 44, shared: 14))
        let overrides = OverrideSet(takenOut.map { UserOverride(scope: .assetInAlbum($0, Self.toskana), decision: .neverAdd) })
        return (Card.Matched(proposal: proposal, match: match, inventory: CollectionInventory([album])), overrides)
    }

    /// The photos the plan adds for `decision`.
    static func planned(_ florence: Card.Matched, _ decision: ProposalDecision, overrides: OverrideSet) -> Int {
        let plan = OrganizationPlanner().makePlan(from: [ConfirmedProposal(proposal: florence.proposal, decision: decision)],
                                                  inventory: florence.inventory, overrides: overrides)
        return plan.steps.reduce(0) { sum, step in
            if case .addAssets(_, let assets) = step.operation { return sum + assets.count }
            return sum
        }
    }

    /// What the card says for "Toskana" with the photos added.
    static func onTheCard(_ florence: Card.Matched, overrides: OverrideSet) -> ProposalOutcome {
        ProposalCardText(proposal: florence.proposal, decision: .extendExisting(Self.toskana), userTitle: nil, match: florence.match,
                         inventory: florence.inventory, overrides: overrides).outcome
    }

    @Test func photosTakenOutOfTheAlbumByHandAreNoneToAdd() {
        let (florence, overrides) = Self.takenOut([AssetID("f14"), AssetID("f15")])
        let p = florence.proposal, m = florence.match
        let kept = ProposalDecision.keepExisting(Self.toskana)
        let opened = AlbumChoice.Opened(for: p, decision: kept, match: m, given: nil, name: "")
        let added = AlbumChoice.photosAdded(to: Self.toskana, proposal: p, match: m, inventory: florence.inventory,
                                            removed: [], overrides: overrides)
        // The sheet says "Alle Fotos sind schon darin", and "Fertig" stores nothing.
        #expect(added == 0)
        #expect(AlbumChoice.change(from: opened, to: .existing(Self.toskana), name: "", photosAdded: added) == nil)
        // Without them the sheet said 2, as before the correction.
        #expect(AlbumChoice.photosAdded(to: Self.toskana, proposal: p, match: m, inventory: florence.inventory, removed: []) == 2)
        // The card of an extension says what the plan does: nothing to add.
        #expect(Self.onTheCard(florence, overrides: overrides) == .alreadyIn(album: Self.toskana, title: "Toskana"))
        #expect(Self.planned(florence, .extendExisting(Self.toskana), overrides: overrides) == 0)
    }

    /// One of the two taken out by hand: the sheet, the card's button and the plan all say 1.
    @Test func theNumberIsThePlansNumber() {
        for takenOut in [[], [AssetID("f15")], [AssetID("f14"), AssetID("f15")]] {
            let (florence, overrides) = Self.takenOut(takenOut)
            let added = AlbumChoice.photosAdded(to: Self.toskana, proposal: florence.proposal, match: florence.match,
                                                inventory: florence.inventory, removed: [], overrides: overrides)
            let planned = Self.planned(florence, .extendExisting(Self.toskana), overrides: overrides)
            #expect(added == 2 - takenOut.count, "\(takenOut)")
            #expect(added == planned, "\(takenOut)")
            let card = Self.onTheCard(florence, overrides: overrides)
            if added > 0 {
                #expect(card == .addsTo(album: Self.toskana, title: "Toskana", newPhotos: added), "\(takenOut)")
            } else {
                #expect(card == .alreadyIn(album: Self.toskana, title: "Toskana"), "\(takenOut)")
            }
        }
    }

    /// A photo the user ignored or left out of the analysis is not counted either, as the
    /// planner leaves it out.
    @Test func anIgnoredPhotoIsNoneToAdd() {
        let (florence, _) = Self.takenOut([])
        let overrides = OverrideSet([UserOverride(scope: .asset(AssetID("f14")), decision: .ignoreAsset),
                                     UserOverride(scope: .asset(AssetID("f15")), decision: .excludeFromAnalysis)])
        #expect(AlbumChoice.photosAdded(to: Self.toskana, proposal: florence.proposal, match: florence.match,
                                        inventory: florence.inventory, removed: [], overrides: overrides) == 0)
        #expect(Self.planned(florence, .extendExisting(Self.toskana), overrides: overrides) == 0)
    }

    /// Without the album at hand (limited access, a sync) the number comes from the match:
    /// photos taken out by hand are left out there too.
    @Test func anAlbumOutOfReachLeavesThemOutToo() {
        let (florence, overrides) = Self.takenOut([AssetID("f15")])
        let added = AlbumChoice.photosAdded(to: Self.toskana, proposal: florence.proposal, match: florence.match,
                                            inventory: CollectionInventory(), removed: [], overrides: overrides)
        #expect(added == 1)
    }

    /// The app counts with the user's overrides wherever it says how many photos an album gets:
    /// every card (`ProposalCardText`) and every number under an album in "Anpassen"
    /// (`AlbumChoice.photosAdded`), with the overrides the last refresh read
    /// (`DerivedLibrary.overrides`).
    @Test func theAppCountsWithTheUsersOverrides() throws {
        var calls: [(path: String, arguments: String)] = []
        for path in AppSource.swiftFiles(under: "App/Albumist") {
            let source = try AppSource.read(path)
            for function in ["ProposalCardText(", "AlbumChoice.photosAdded(", "ProposalOutcome("] {
                calls += AppSource.calls(of: function, in: source).map { (path, $0) }
            }
        }
        #expect(calls.count >= 2)
        for call in calls {
            #expect(call.arguments.contains("overrides: userOverrides") || call.arguments.contains("overrides: model.userOverrides"),
                    "\(call.path): \(call.arguments)")
        }
        #expect(AppSource.code(try AppSource.read("App/Albumist/Model/AppModel.swift")).contains("userOverrides = derived.overrides"))
        #expect(AppSource.code(try AppSource.read("Sources/AlbumistEngine/DerivedLibrary.swift")).contains("result.overrides = overrides"))
    }

    /// The album out of reach (Fable K-1): an ignored photo may still be in it, so it is not
    /// left out as one taken out by hand is. "Toskana" holds 15 of the 16, among them the
    /// ignored "f14"; one photo is missing, and the card says so instead of a false "Schon in
    /// deinem Album".
    @Test func anIgnoredPhotoInTheAlbumIsNoFalseDoneOutOfReach() {
        let proposal = Card.florence().proposal
        let album = CollectionSnapshot(id: Self.toskana, title: "Toskana", assetIDs: Set((0..<15).map { AssetID("f\($0)") }))
        let match = Card.match(proposal, .extendable, best: Card.candidate(Self.toskana, "Toskana", proposal: 16, albumCount: 15, shared: 15))
        let overrides = OverrideSet([UserOverride(scope: .asset(AssetID("f14")), decision: .ignoreAsset)])
        let florence = Card.Matched(proposal: proposal, match: match, inventory: CollectionInventory([album]))
        let outOfReach = Card.Matched(proposal: proposal, match: match, inventory: CollectionInventory())
        #expect(Self.planned(florence, .extendExisting(Self.toskana), overrides: overrides) == 1)
        #expect(Self.onTheCard(florence, overrides: overrides) == .addsTo(album: Self.toskana, title: "Toskana", newPhotos: 1))
        #expect(Self.onTheCard(outOfReach, overrides: overrides) == .addsTo(album: Self.toskana, title: "Toskana", newPhotos: 1))
    }

    /// The same for a photo the user took out of the suggestion (Fable R2-1): it may still be in
    /// the album. "Toskana" holds 15 of the 16, among them "f14", which the user took out of the
    /// suggestion; one photo is missing, and the card says so with the album at hand or not.
    @Test func aPhotoTakenOutOfTheSuggestionInTheAlbumIsNoFalseDoneOutOfReach() {
        let proposal = Card.florence().proposal
        let album = CollectionSnapshot(id: Self.toskana, title: "Toskana", assetIDs: Set((0..<15).map { AssetID("f\($0)") }))
        let match = Card.match(proposal, .extendable, best: Card.candidate(Self.toskana, "Toskana", proposal: 16, albumCount: 15, shared: 15))
        let overrides = OverrideSet([UserOverride(scope: .assetInSource(AssetID("f14"), proposal.id), decision: .neverAdd)])
        let florence = Card.Matched(proposal: proposal, match: match, inventory: CollectionInventory([album]))
        #expect(Self.planned(florence, .extendExisting(Self.toskana), overrides: overrides) == 1)
        for inventory in [florence.inventory, CollectionInventory()] {
            let card = ProposalCardText(proposal: proposal, decision: .extendExisting(Self.toskana), userTitle: nil, match: match,
                                        inventory: inventory, removed: [AssetID("f14")], overrides: overrides).outcome
            #expect(card == .addsTo(album: Self.toskana, title: "Toskana", newPhotos: 1), "\(inventory.collections.count) albums")
        }
    }

    /// The other side of it: an ignored photo that is not in the album counts until the album is
    /// back, one too many rather than a false "fertig"; with the album at hand the number is the
    /// plan's again.
    @Test func anIgnoredPhotoOutOfReachCountsUntilTheAlbumIsBack() {
        let (florence, _) = Self.takenOut([])
        let overrides = OverrideSet([UserOverride(scope: .asset(AssetID("f15")), decision: .ignoreAsset)])
        func added(_ inventory: CollectionInventory) -> Int {
            AlbumChoice.photosAdded(to: Self.toskana, proposal: florence.proposal, match: florence.match, inventory: inventory,
                                    removed: [], overrides: overrides)
        }
        #expect(Self.planned(florence, .extendExisting(Self.toskana), overrides: overrides) == 1)
        #expect(added(florence.inventory) == 1)
        #expect(added(CollectionInventory()) == 2)
    }

    /// A photo taken out of the suggestion stays out by that decision alone, as the planner
    /// leaves it out (`OverrideSet.mayAdd(_:toSource:)`), even when the caller passes no
    /// `removed` (Fable K-4: nothing tested that part).
    @Test func aPhotoTakenOutOfTheSuggestionIsNoneToAdd() {
        let (florence, _) = Self.takenOut([])
        let overrides = OverrideSet([UserOverride(scope: .assetInSource(AssetID("f15"), florence.proposal.id), decision: .neverAdd)])
        let added = AlbumChoice.photosAdded(to: Self.toskana, proposal: florence.proposal, match: florence.match,
                                            inventory: florence.inventory, removed: [], overrides: overrides)
        #expect(added == 1)
        #expect(added == Self.planned(florence, .extendExisting(Self.toskana), overrides: overrides))
    }

    /// The photos a decision adds, as the card says them ("N Fotos ergänzen"), 0 for any other outcome.
    static func added(_ outcome: ProposalOutcome) -> Int {
        if case .addsTo(_, _, let count) = outcome { return count }
        return 0
    }

    /// Card and plan name the same number for any mix of decisions (Fable checked 64,000 random
    /// cases against the planner; 200 seeded ones stay here, also as the check that counting by
    /// the decisions, `OverrideSet.countAddable`, counts as `mayAdd` does): "Toskana" holds a
    /// random part of "Florenz" and other photos; photos are taken out of it by hand (only those
    /// not in it), out of the suggestion, ignored or left out of the analysis, at random. The
    /// card and the sheet get the photos taken out of the suggestion as `removed`, as the app
    /// passes them (Fable R2-1). With the album out of reach, the card never names fewer than
    /// the plan adds once it is back.
    @Test func theCardCountsAsThePlanForAnyMix() {
        var random = SeededRandom(seed: 101)
        let proposal = Card.florence().proposal
        let photos = proposal.assetIDs.sorted()
        let decisions: [ProposalDecision] = [.extendExisting(Self.toskana), .renameExisting(Self.toskana, newTitle: "Toskana neu", extend: true),
                                             .moveExisting(Self.toskana, folderPath: ["Reisen"], extend: true)]
        for round in 0..<200 {
            let held = Set(photos.filter { _ in random.next() % 2 == 0 })
            var decided: [UserOverride] = []
            for photo in photos {
                if !held.contains(photo) && random.next() % 4 == 0 {
                    decided.append(UserOverride(scope: .assetInAlbum(photo, Self.toskana), decision: .neverAdd))
                }
                switch random.next() % 10 {
                case 0: decided.append(UserOverride(scope: .asset(photo), decision: .ignoreAsset))
                case 1: decided.append(UserOverride(scope: .asset(photo), decision: .excludeFromAnalysis))
                case 2: decided.append(UserOverride(scope: .assetInSource(photo, proposal.id), decision: .neverAdd))
                default: break
                }
            }
            let overrides = OverrideSet(decided)
            let removed = Set(decided.compactMap { override -> AssetID? in
                if case .assetInSource(let photo, _) = override.scope { return photo }
                return nil
            })
            let album = CollectionSnapshot(id: Self.toskana, title: "Toskana", assetIDs: held.union(Card.ids("other", 5)))
            let match = Card.match(proposal, .extendable,
                                   best: Card.candidate(Self.toskana, "Toskana", proposal: 16, albumCount: held.count + 5, shared: held.count))
            let florence = Card.Matched(proposal: proposal, match: match, inventory: CollectionInventory([album]))
            let outOfReach = Card.Matched(proposal: proposal, match: match, inventory: CollectionInventory())
            for decision in decisions {
                let planned = Self.planned(florence, decision, overrides: overrides)
                let card = ProposalCardText(proposal: proposal, decision: decision, userTitle: nil, match: match,
                                            inventory: florence.inventory, removed: removed, overrides: overrides).outcome
                let away = ProposalCardText(proposal: proposal, decision: decision, userTitle: nil, match: match,
                                            inventory: outOfReach.inventory, removed: removed, overrides: overrides).outcome
                #expect(Self.added(card) == planned, "round \(round), \(decision)")
                #expect(Self.added(away) >= planned, "round \(round), \(decision)")
            }
            let sheet = AlbumChoice.photosAdded(to: Self.toskana, proposal: proposal, match: match, inventory: florence.inventory,
                                                removed: removed, overrides: overrides)
            #expect(sheet == Self.planned(florence, .extendExisting(Self.toskana), overrides: overrides), "round \(round)")
        }
    }

    /// An open suggestion whose album holds it all but two new photos ("Schon in deinem Album",
    /// an equivalent album counts as complete, `AlbumMatcher`): "Anpassen" says "2 Fotos kommen
    /// dazu" under the album with the check mark, and "Fertig" takes that, so the card then
    /// says "2 Fotos ergänzen" and its button shows the preview first (second check of A101,
    /// round 2, K-a; decided by the Design thread 2.12.2026: "Fertig" takes what the sheet shows).
    @Test func anOpenSuggestionTakesThePhotosTheSheetNames() {
        let (florence, _) = Self.takenOut([])
        var complete = florence.match
        complete.status = .alreadyComplete
        let opened = AlbumChoice.Opened(for: florence.proposal, decision: .undecided, match: complete, given: nil, name: "")
        #expect(opened.shown == .keepExisting(Self.toskana))
        #expect(opened.choice == .existing(Self.toskana))
        let added = AlbumChoice.photosAdded(to: Self.toskana, proposal: florence.proposal, match: complete,
                                            inventory: florence.inventory, removed: [], overrides: OverrideSet())
        #expect(added == 2)
        #expect(AlbumChoice.change(from: opened, to: .existing(Self.toskana), name: "", photosAdded: added)
                == AlbumChoice.Change(decision: .extendExisting(Self.toskana), title: nil))
    }
}
