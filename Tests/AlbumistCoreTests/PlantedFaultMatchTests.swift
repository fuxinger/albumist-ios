import Foundation
import Testing
@testable import AlbumistCore
import AlbumistTestSupport

/// As `PlantedFaultAlbumTests`, for the question which album of the user's a suggestion belongs to and what Albumist remembers as its own.
@Suite("Planted faults: which album is whose")
struct PlantedFaultMatchTests {
    let matcher = AlbumMatcher()
    static let photos = ids("a", 0..<30)

    func rom(_ id: String = "rom", _ assets: Set<AssetID> = photos) -> AlbumProposal {
        AlbumProposal(id: AlbumistID(id), kind: .trip, title: "Rom", assetIDs: assets)
    }

    // MARK: Two suggestions, one album

    /// Fault: of two suggestions with the album's name, the one that is complete in it has to give it up to the other.
    @Test func theSuggestionCompleteInTheAlbumOfItsNameKeepsIt() throws {
        let album = CollectionSnapshot(id: "users", title: "Rom", assetIDs: Self.photos)
        let more = rom("more", Self.photos.union(ids("b", 0..<5)))
        let results = matcher.match([rom(), more], against: CollectionInventory([album]))
        let whole = try #require(results[AlbumistID("rom")]), other = try #require(results[more.id])
        #expect(whole.status == .alreadyComplete && whole.best?.albumID == "users", "\(whole.status)")
        #expect(other.status != .extendable && other.status != .alreadyComplete, "\(other.status)")
    }

    // MARK: Complete in another album

    /// Faults: whether the other album is the user's to fill, and whether it is about this suggestion, is no longer asked. "Rom" holds five
    /// of the 30 photos; only an album that is mostly this suggestion and can be edited makes it complete elsewhere.
    @Test(arguments: [(CollectionKind.userAlbum, 0, true), (.userAlbum, 5, true), (.userAlbum, 25, false), (.restrictedAlbum, 0, false)])
    func anotherAlbumMakesItCompleteOnlyWhenItIsThisSuggestion(_ kind: CollectionKind, _ others: Int, _ isComplete: Bool) throws {
        let named = CollectionSnapshot(id: "named", title: "Rom", assetIDs: ids("a", 0..<5))
        let whole = CollectionSnapshot(id: "whole", title: "Unterwegs", kind: kind, assetIDs: Self.photos.union(ids("x", 0..<others)))
        let result = try #require(matcher.match([rom()], against: CollectionInventory([named, whole]))[AlbumistID("rom")])
        #expect(result.status == (isComplete ? .alreadyComplete : .extendable), "\(result.status)")
        #expect(result.best?.albumID == (isComplete ? "whole" : "named"))
        let saysOthers = result.reasons.contains { if case .albumHasOtherItems("Unterwegs", others) = $0 { true } else { false } }
        #expect(saysOthers == (isComplete && others > 0), "\(result.reasons)")
    }

    /// Fault: a photo the user took out of the album of the name by hand counts as missing again. It would be offered, and put back.
    @Test func aPhotoTakenOutOfTheAlbumOfTheNameIsNotMissing() throws {
        let named = CollectionSnapshot(id: "named", title: "Rom", assetIDs: ids("a", 0..<29))
        let inventory = CollectionInventory([named])
        #expect(matcher.match([rom()], against: inventory)[AlbumistID("rom")]?.status == .extendable)
        let takenOut = OverrideSet([UserOverride(scope: .assetInAlbum("a-29", "named"), decision: .neverAdd)])
        let result = try #require(matcher.match([rom()], against: inventory, overrides: takenOut)[AlbumistID("rom")])
        #expect(result.status == .alreadyComplete, "\(result.status)")
        #expect(!result.reasons.contains { if case .missingItems = $0 { true } else { false } })
    }

    /// Faults in "the name says nothing more": of an album without a year, or of one that is only a year.
    @Test(arguments: [("Italien", "Italien", true), ("2019", "2019", true), ("Italien", "Italien 2019", true), ("Italien 2019", "Italien", false),
                      ("Italien mit Oma", "Italien", false), ("", "Italien", false), ("…", "Italien", false)])
    func anAlbumsNameSaysNothingMore(_ album: String, _ proposal: String, _ expected: Bool) {
        #expect(AlbumMatcher.nameAddsNothing(album: album, proposal: proposal) == expected)
    }

    // MARK: Albums to merge

    /// Faults: albums that share little, tiny ones and those that are not the user's are offered for merging.
    @Test func onlyAlbumsThatShareMuchAreOfferedForMerging() {
        func offered(_ a: Set<AssetID>, _ b: Set<AssetID>, kind: CollectionKind = .userAlbum) -> Bool {
            let albums = [CollectionSnapshot(id: "a", title: "A", assetIDs: a), CollectionSnapshot(id: "b", title: "B", kind: kind, assetIDs: b)]
            return !AlbumOverlapAnalyzer().suggestions(in: CollectionInventory(albums)).isEmpty
        }
        let hundred = ids("a", 0..<100)
        #expect(offered(hundred, ids("a", 50..<150)))                               // a third of both together, half of each
        #expect(offered(hundred, ids("a", 0..<8).union(ids("b", 0..<2))))           // most of the small one, little of both together
        #expect(!offered(hundred, ids("a", 70..<170)))
        let tiny = ids("a", 0..<3).union(ids("b", 0..<1)), alike = ids("a", 0..<99).union(ids("b", 0..<1))
        #expect(!offered(hundred, tiny) && offered(hundred, alike))
        #expect(!offered(hundred, alike, kind: .smartAlbum) && !offered(hundred, alike, kind: .restrictedAlbum))
    }

    // MARK: What Albumist remembers as its own

    /// Faults: while a change runs, an album of the user's it adds to, or one only found by its name, is remembered as made by Albumist. After
    /// a new installation "Rückgängig" would delete it.
    @Test func theUsersAlbumIsNeverRememberedAsAlbumists() throws {
        let now = Date(), done = StepState.succeeded(createdID: nil, verifiedAt: now)
        var plan = ChangePlan(id: AlbumistID("p"), createdAt: now, confirmedAt: now, status: .running, baseline: [:], baselineCollectionIDs: [],
                              steps: [], conflicts: [], notes: [], resolvedKeys: ["made": "made", "found": "found", "folder": "folder"])
        plan.steps = [PlanStep(id: "0", operation: .createFolder(key: "folder", title: "Reisen", parent: .topLevel), sourceID: nil, state: done),
                      PlanStep(id: "1", operation: .createAlbum(key: "made", title: "Rom", parent: .topLevel), sourceID: nil, state: done),
                      PlanStep(id: "2", operation: .createAlbum(key: "found", title: "Oslo", parent: .topLevel), sourceID: nil, state: done),
                      PlanStep(id: "3", operation: .addAssets(album: .existing("users"), assets: ["a"]), sourceID: nil, state: done)]
        var record = ExecutionRecord()
        (record.adoptedKeys, record.media) = (["found", "folder"], ["3": ["a"]])
        plan.record = record
        let entries = AlbumMemory(plans: [plan], records: [], undone: []).part(of: plan).entries
        #expect(Dictionary(uniqueKeysWithValues: entries.map { ($0.collection, $0.isOwn) }) == ["made": true, "found": false, "users": false])
    }

    /// Fault: photos a change took out of an album still count as taken out after that change was taken back.
    @Test func aRemovalTakenBackNoLongerCounts() {
        let now = Date()
        func plan(_ id: String, _ at: Date, _ operation: PlannedOperation) -> ChangePlan {
            var plan = ChangePlan(id: AlbumistID(id), createdAt: at, confirmedAt: at, status: .completed, baseline: [:], baselineCollectionIDs: [],
                                  steps: [PlanStep(id: id, operation: operation, sourceID: nil, state: .succeeded(createdID: nil, verifiedAt: at))],
                                  conflicts: [], notes: [], resolvedKeys: [:])
            plan.record = ExecutionRecord()
            plan.record?.media[id] = ["a"]
            return plan
        }
        let added = plan("add", now, .addAssets(album: .existing("x"), assets: ["a"]))
        let removed = plan("remove", now.addingTimeInterval(60), .removeAssets(album: "x", assets: ["a"]))
        #expect(AlbumRemovals(in: [added, removed], undone: []).still(["a"], of: added, in: "x").isEmpty)
        #expect(AlbumRemovals(in: [added, removed], undone: [removed.id]).still(["a"], of: added, in: "x") == ["a"])
    }

    // MARK: Going on after an interruption

    /// Faults: an album the user deleted since, the folder that would only have held it, or its photos are made after all when an interrupted
    /// change goes on. "Oslo" and the folder it shares stay.
    @Test func whatTheUserDeletedIsNotMadeWhenAChangeGoesOn() {
        let now = Date(), rom = AlbumistID("rom"), oslo = AlbumistID("oslo")
        let steps: [(PlannedOperation, AlbumistID?)] = [
            (.createFolder(key: "trips", title: "Reisen", parent: .topLevel), nil),
            (.createFolder(key: "italy", title: "Italien", parent: .planned("trips")), nil),
            (.createFolder(key: "lazio", title: "Latium", parent: .planned("italy")), nil),
            (.createAlbum(key: "rom", title: "Rom", parent: .planned("lazio")), rom),
            (.createAlbum(key: "oslo", title: "Oslo", parent: .planned("trips")), oslo),
            (.addAssets(album: .planned("rom"), assets: ["a"]), rom),
            (.addAssets(album: .planned("oslo"), assets: ["b"]), oslo),
        ]
        let plan = ChangePlan(id: AlbumistID("p"), createdAt: now, confirmedAt: now, status: .running, baseline: [:], baselineCollectionIDs: [],
                              steps: steps.enumerated().map { PlanStep(id: "\($0)", operation: $1.0, sourceID: $1.1) },
                              conflicts: [], notes: [], resolvedKeys: [:])
        let gone = ManagedAlbumState(albumID: "old", sourceID: rom, lastKnownTitle: "Rom", lastKnownParentID: nil, lastKnownMembers: ["a"],
                                     addedByAlbumist: ["a"], createdByAlbumist: true)
        let overrides = OverrideSet(ManagedAlbumTracker().reconcile([gone], with: CollectionInventory([])).newOverrides)
        let skipped = StepState.skipped(reason: StepState.deletedByUserReason)
        #expect(plan.respecting(overrides).steps.map(\.state) == [.pending, skipped, skipped, skipped, .pending, skipped, .pending])
    }
}
