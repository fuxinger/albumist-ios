import Foundation
import Testing
import AlbumistCore
@testable import AlbumistOwnerCheck
@testable import AlbumistStore
import AlbumistTestSupport

/// The real test albums when something comes in between (second check of 28.12.2026, S1, M1, M2, K1 to K3): the app ends for good, Photos does
/// not answer, the iPhone is full, the access goes, he changes something meanwhile. The trial never says that nothing is left while something is.
struct OwnerAlbumTrialEndsTests {
    static let photos = (0..<900).map { AssetID("9F983DBA-EC35-42B8-8773-B597CF78\(1_000 + $0)/L0/001") }
    static let own = [
        CollectionSnapshot(id: "folder", title: "Urlaube", kind: .folder, childIDs: ["mine"]),
        CollectionSnapshot(id: "mine", title: "Albumist Test 1", parentID: "folder", assetIDs: Set(photos.prefix(12))),
        CollectionSnapshot(id: "other", title: "Hochzeit", assetIDs: Set(photos.suffix(30))),
    ]
    static let trips = trips([40, 300, 8, 200, 150, 120], of: photos)

    /// One after the other, no photo in two.
    static func trips(_ counts: [Int], of photos: [AssetID]) -> [AlbumProposal] {
        var start = 0
        return counts.enumerated().map { index, count in
            defer { start += count }
            return .init(id: AlbumistID("trip-\(index)"), kind: .trip, title: "Rom \(index)", assetIDs: Set(photos[start..<start + count]))
        }
    }

    /// One iPhone: Photos, and the file of the journal, which every start of the app opens again.
    private struct Phone {
        let library: InMemoryPhotoLibrary
        let before: CollectionInventory
        let file: URL

        init(_ photos: [AssetID] = OwnerAlbumTrialEndsTests.photos) async throws {
            library = InMemoryPhotoLibrary(assets: Set(photos), collections: OwnerAlbumTrialEndsTests.own)
            before = await library.inventory
            let folder = FileManager.default.temporaryDirectory.appendingPathComponent("owner-albums-\(UUID().uuidString)", isDirectory: true)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            file = folder.appendingPathComponent("journal.sqlite")
        }

        func start(_ photos: (any PhotoLibraryWriting)? = nil) throws -> OwnerAlbumTrial {
            .init(library: photos ?? library, journal: try AlbumistStore(url: file))
        }

        /// What is there that was not before.
        func left() async -> [String] { await library.inventory.collections.values.filter { before[$0.id] == nil }.map(\.title).sorted() }
        func isAsBefore() async -> Bool { await library.inventory == before }
        func close() { try? FileManager.default.removeItem(at: file.deletingLastPathComponent()) }
    }

    /// The app ends in a write, before or after Photos carried it out: no error comes back, and the next start opens the same journal.
    @Test(arguments: 0..<8, [false, true])
    func theAppEndsForGood(_ write: Int, _ isCarriedOut: Bool) async throws {
        let phone = try await Phone(), photos = Interposed(phone.library, at: write, .ends(carriedOut: isCarriedOut))
        defer { phone.close() }
        let first = try phone.start(photos), run = Task { await first.run(Self.trips, build: "7") }
        try await photos.turn.standing()
        let next = try phone.start()
        // Until it was settled it counts as left; only when the last write went through is there nothing to settle.
        let isAsBefore = await phone.isAsBefore()
        #expect(await next.isLeft() == !(write == 7 && isCarriedOut) && isAsBefore == (write == 7 && isCarriedOut || write == 0 && !isCarriedOut))
        await next.tidyUp()
        #expect(await phone.isAsBefore())
        #expect(await !next.isLeft())
        #expect(await next.run(Self.trips, build: "7").isSound)
        run.cancel()
    }

    /// The identifier of the folder was not written down when the app ended: nothing proves that the folder is Albumist's. It stays, is said to be
    /// there, and once he removed it himself all is well.
    @Test func aFolderWithoutAProofStays() async throws {
        let phone = try await Phone(), photos = Interposed(phone.library, at: 0, .ends(carriedOut: true), isDeaf: true)
        defer { phone.close() }
        let first = try phone.start(photos), run = Task { await first.run(Self.trips, build: "7") }
        try await photos.turn.standing()
        let next = try phone.start()
        await next.tidyUp()
        #expect(await phone.left() == [OwnerAlbumTrial.folder])
        #expect(await next.isLeft())
        #expect(await next.run(Self.trips, build: "7").end == .leftBehind)
        let folder = try #require(await phone.library.inventory.folders.first { $0.title == OwnerAlbumTrial.folder })
        try await phone.library.deleteCollection(folder.id)
        #expect(await !next.isLeft())
        #expect(await next.run(Self.trips, build: "7").isSound)
        run.cancel()
    }

    /// Photos does not answer one of the writes, the app goes on.
    @Test(arguments: 0..<8, [false, true])
    func photosDoesNotAnswer(_ write: Int, _ isCarriedOut: Bool) async throws {
        let phone = try await Phone(), trial = try phone.start(Interposed(phone.library, at: write, .noAnswer(carriedOut: isCarriedOut)))
        defer { phone.close() }
        let outcome = await trial.run(Self.trips, build: "7")
        #expect(outcome.end == .stopped && !outcome.isSound && outcome.isLeft == !(write == 7 && isCarriedOut), "\(outcome)")
        await trial.tidyUp()
        let now = await phone.left(), isLeft = await trial.isLeft()
        #expect(now.isEmpty || isLeft, "\(now)")
        // An album whose request got no answer may still come for ten minutes: only then is it settled (`ChangeExecutor.lateCreateWait`).
        var later = try phone.start()
        later.now = { Date().addingTimeInterval(ChangeExecutor.lateCreateWait + 1) }
        await later.tidyUp()
        #expect(await phone.isAsBefore())
        #expect(await !later.isLeft())
    }

    /// The iPhone is full somewhere in the middle: once there is room again everything goes.
    @Test func theIPhoneIsFull() async throws {
        var stops = 0
        for room in stride(from: 0, to: 80, by: 2) {
            let phone = try await Phone(), journal = try AlbumistStore(url: phone.file)
            defer { phone.close() }
            try await journal.hasRoom(for: room)
            let trial = OwnerAlbumTrial(library: phone.library, journal: journal), outcome = await trial.run(Self.trips, build: "7")
            if await !phone.left().isEmpty { #expect(outcome.isLeft, "room for \(room)") }
            if outcome.end == .stopped { stops += 1 }
            try await journal.hasRoom(for: nil)
            await trial.tidyUp()
            #expect(await phone.left().isEmpty, "room for \(room)")
            #expect(await !trial.isLeft(), "room for \(room)")
        }
        #expect(stops > 5, "only \(stops) times was there too little room")
    }

    /// He said no to iOS, the albums are there. Without full access Photos lists none, and iCloud may send an empty list for a moment: no proof.
    @Test func whatIsNotListedIsNotGone() async throws {
        let phone = try await Phone(), trial = try phone.start()
        defer { phone.close() }
        await phone.library.setDeletionBehavior(.declined, times: 1)
        #expect(await trial.run(Self.trips, build: "7").isLeft)
        await phone.library.setBlankInventoryReads(1)
        #expect(await trial.isLeft())
        await trial.tidyUp()
        #expect(await trial.isLeft(), "nothing is done after an empty list")
        await trial.tidyUp()
        #expect(await !trial.isLeft())
        #expect(await phone.isAsBefore())

        await phone.library.setDeletionBehavior(.declined, times: 1)
        _ = await trial.run(Self.trips, build: "7")
        await phone.library.setWriteAllowed(false)
        await phone.library.setBlankInventoryReads(.max)
        await trial.tidyUp()
        #expect(await trial.isLeft())
        let again = await trial.run(Self.trips, build: "7")
        #expect(again.end == .noAccess && again.isLeft)
        await phone.library.setWriteAllowed(true)
        await phone.library.setBlankInventoryReads(0)
        await trial.tidyUp()
        #expect(await !trial.isLeft())
        #expect(await phone.isAsBefore())
    }

    enum Edit: CaseIterable, Sendable {
        case addsAPhoto, takesSomeOut, takesOutAndPutsBack, deletesAnAlbum, movesHisIn, movesOneOut, renamesAnAlbum, renamesTheFolder, deletesTheFolder
    }

    /// He changes something in Photos after any of the writes: his photos and albums stay, and of the trial only what he put something into.
    @Test(arguments: Edit.allCases)
    func heChangesSomethingMeanwhile(_ edit: Edit) async throws {
        let extra = try #require(Self.photos.last)
        for write in 0..<8 {
            for number in 1...3 {
                let phone = try await Phone()
                defer { phone.close() }
                let trial = try phone.start(Interposed(phone.library, at: write, .then { await edit.change($0, album: number, extra) }))
                let outcome = await trial.run(Self.trips, build: "7"), name = "\(edit) after write \(write), album \(number)"
                let left = await phone.left()
                #expect(outcome.isLeft == !left.isEmpty, "\(name)")
                await trial.tidyUp()
                let now = await phone.library.inventory, there = await phone.library.assets, stays = await phone.left(), isLeft = await trial.isLeft()
                #expect(isLeft == !stays.isEmpty, "\(name)")
                #expect(there == Set(Self.photos) && now["mine"] == Self.own[1] && now["other"]?.assetIDs == Self.own[2].assetIDs, "\(name)")
                for id in now.collections.keys where phone.before[id] == nil {
                    #expect(now[id]?.kind == .folder ? now.collections.values.contains { $0.parentID == id } : now[id]?.assetIDs == [extra], "\(name)")
                }
            }
        }
    }

    /// No trip of the app finds itself in a test album, should an analysis read Photos while they are there: every match stays as it was.
    @Test(arguments: [[8, 60, 700, 120, 40], [5], [7, 9], [3_000], [2_000, 1_500], [3_000, 6, 6]])
    func theAppDoesNotTakeThemForItsOwn(_ counts: [Int]) async throws {
        let photos = (0..<4_000).map { AssetID("d\($0)") }, trips = Self.trips(counts, of: photos), all = photos.prefix(counts.reduce(0, +))
        let place = AlbumProposal(id: AlbumistID("place"), kind: .placeCollection(.country), title: "Italien", assetIDs: Set(all),
                                  placeKeys: [PlaceKey(level: .country, path: "IT")])
        let phone = try await Phone(photos), trial = try phone.start()
        defer { phone.close() }
        func decisions() async throws -> [ProposalDecision] {
            let now = try await phone.library.currentInventory()
            let matches = AlbumMatcher().match(trips + [place], against: now, overrides: OverrideSet(), assignments: [:])
            return (trips + [place]).map { ProposalDecision.recommended(for: $0, match: matches[$0.id]) }
        }
        let before = try await decisions()
        await phone.library.setDeletionBehavior(.declined, times: 1)
        #expect(await trial.run(trips, build: "7").isLeft)
        let now = try await decisions()
        #expect(now == before)
        let chosen = OwnerAlbumTrial.chosen(trips)
        for trip in trips { #expect(chosen.allSatisfy { $0.assetIDs.intersection(trip.assetIDs).count <= max(trip.assetIDs.count / 5, 1) }) }
    }

    /// Few, huge, equal, empty and vanished trips.
    @Test func everyKindOfTrips() async throws {
        let many = (0..<4_000).map { AssetID("m\($0)") }, gone = (0..<8).map { AssetID("gone\($0)") }
        func trip(_ id: String, _ photos: some Sequence<AssetID>) -> AlbumProposal {
            AlbumProposal(id: AlbumistID(id), kind: .trip, title: id, assetIDs: Set(photos))
        }
        struct Case {
            let name: String, trips: [AlbumProposal], end: OwnerAlbumTrial.End, albums: Int
        }
        let cases = [
            Case(name: "one", trips: [trip("a", many.prefix(5))], end: .whole, albums: 1),
            Case(name: "huge", trips: [trip("a", many), trip("b", many.prefix(3_100)), trip("c", many.suffix(700))], end: .whole, albums: 3),
            Case(name: "equal", trips: [trip("a", many.prefix(90)), trip("b", many.prefix(90))], end: .whole, albums: 1),
            Case(name: "empty", trips: [trip("a", [AssetID]())], end: .noTrips, albums: 0),
            Case(name: "vanished", trips: [trip("a", gone)], end: .whole, albums: 1),
            Case(name: "half", trips: [trip("a", many.prefix(80) + gone), trip("b", many.suffix(900))], end: .whole, albums: 1),
        ]
        for one in cases {
            let library = InMemoryPhotoLibrary(assets: Set(many)), trial = OwnerAlbumTrial(library: library, journal: try AlbumistStore(url: nil))
            let outcome = await trial.run(one.trips, build: "7")
            #expect(await library.inventory.collections.isEmpty, "\(one.name)")
            #expect(!outcome.isLeft, "\(one.name)")
            #expect(OwnerAlbumTrial.chosen(one.trips).count == one.albums, "\(one.name)")
            if one.name != "vanished" { #expect(outcome.end == one.end, "\(one.name): \(outcome)") }
        }
    }

    /// A trial that is over is not read again: the hundredth run asks Photos as often as the first.
    @Test func everyRunReadsAsMuch() async throws {
        let phone = try await Phone(), trial = try phone.start()
        defer { phone.close() }
        var reads: [Int] = []
        for _ in 0..<20 {
            let before = await phone.library.inventoryReads
            #expect(await trial.run(Self.trips, build: "7").isSound)
            reads.append(await phone.library.inventoryReads - before)
        }
        #expect(Set(reads).count == 1 && reads[0] <= 10, "\(reads)")
    }
}

extension OwnerAlbumTrialEndsTests.Edit {
    func change(_ library: InMemoryPhotoLibrary, album number: Int, _ extra: AssetID) async {
        let now = await library.inventory
        if let folder = now.folders.first(where: { $0.title == OwnerAlbumTrial.folder }) { try? await change(library, folder: folder.id) }
        let title = "\(OwnerAlbumTrial.folder) \(number)"
        if let album = now.albums.first(where: { $0.title == title && $0.id != "mine" }) { try? await change(library, album: album, extra) }
    }

    private func change(_ library: InMemoryPhotoLibrary, album: CollectionSnapshot, _ extra: AssetID) async throws {
        let some = Array(album.assetIDs.sorted().prefix(3))
        switch self {
        case .addsAPhoto: try await library.addAssets([extra], to: album.id)
        case .takesSomeOut: try await library.removeAssets(some, from: album.id)
        case .takesOutAndPutsBack:
            try await library.removeAssets(some, from: album.id)
            try await library.addAssets(some, to: album.id)
        case .deletesAnAlbum: try await library.deleteCollection(album.id)
        case .movesOneOut: try await library.moveCollection(album.id, from: album.parentID, to: "folder")
        case .renamesAnAlbum: try await library.renameCollection(album.id, to: "Mein Rom")
        case .movesHisIn, .renamesTheFolder, .deletesTheFolder: break
        }
    }

    private func change(_ library: InMemoryPhotoLibrary, folder: CollectionID) async throws {
        switch self {
        case .movesHisIn: try await library.moveCollection("other", from: nil, to: folder)
        case .renamesTheFolder: try await library.renameCollection(folder, to: "Urlaub")
        case .deletesTheFolder: try await library.deleteCollection(folder)
        case .addsAPhoto, .takesSomeOut, .takesOutAndPutsBack, .deletesAnAlbum, .movesOneOut, .renamesAnAlbum: break
        }
    }
}

private extension AlbumistStore {
    /// The file may grow by `pages` only (the iPhone is full); nil: there is room again.
    func hasRoom(for pages: Int?) throws {
        let now: Int = if case .integer(let count)? = try db.query("PRAGMA page_count").first?.values.first { Int(count) } else { 0 }
        _ = try db.query("PRAGMA max_page_count = \(pages.map { now + $0 } ?? 1_000_000)")
    }
}

/// Photos where something happens in one of the writes, counted from 0.
struct Interposed: PhotoLibraryWriting {
    enum Event: Sendable {
        /// The app ends: the write never comes back.
        case ends(carriedOut: Bool)
        /// Photos does not answer in time.
        case noAnswer(carriedOut: Bool)
        case then(@Sendable (InMemoryPhotoLibrary) async -> Void)
    }

    actor Turn {
        private(set) var isStanding = false
        private var count = 0
        func next() -> Int { defer { count += 1 }; return count }
        func stands() { isStanding = true }
        func standing() async throws {
            for _ in 0..<2_000 where !isStanding { try await Task.sleep(for: .milliseconds(5)) }
            try #require(isStanding, "it never came to that write")
        }
    }

    let library: InMemoryPhotoLibrary
    let turn = Turn()
    private let at: Int
    private let event: Event
    /// The identifier of a new album is not written down.
    private let isDeaf: Bool

    init(_ library: InMemoryPhotoLibrary, at: Int, _ event: Event, isDeaf: Bool = false) {
        (self.library, self.at, self.event, self.isDeaf) = (library, at, event, isDeaf)
    }

    private func write<T>(_ work: () async throws -> T) async throws -> T {
        guard await turn.next() == at else { return try await work() }
        switch event {
        case .ends(let carriedOut):
            if carriedOut { _ = try await work() }
            await turn.stands()
            try await Task.sleep(for: .seconds(100_000))
            throw CancellationError()
        case .noAnswer(let carriedOut):
            if carriedOut { _ = try await work() }
            throw PhotosNotResponding(lane: .write, what: "test", notSent: false)
        case .then(let more):
            let result = try await work()
            await more(library)
            return result
        }
    }

    private func heard(_ noted: @escaping @Sendable (CollectionID) async -> Void) -> @Sendable (CollectionID) async -> Void {
        guard isDeaf else { return noted }
        return { _ in }
    }

    func canWrite() async -> Bool { await library.canWrite() }
    func currentInventory() async throws -> CollectionInventory { try await library.currentInventory() }
    func collection(_ id: CollectionID) async throws -> CollectionSnapshot? { try await library.collection(id) }
    func availableAssets(_ ids: [AssetID]) async throws -> Set<AssetID> { try await library.availableAssets(ids) }
    func createFolder(title: String, parent: CollectionID?) async throws -> CollectionID { try await library.createFolder(title: title, parent: parent) }
    func createAlbum(title: String, parent: CollectionID?) async throws -> CollectionID { try await library.createAlbum(title: title, parent: parent) }
    func createFolder(title: String, parent: CollectionID?, noted: @escaping @Sendable (CollectionID) async -> Void) async throws -> CollectionID {
        try await write { try await library.createFolder(title: title, parent: parent, noted: heard(noted)) }
    }
    func createAlbum(title: String, parent: CollectionID?, noted: @escaping @Sendable (CollectionID) async -> Void) async throws -> CollectionID {
        try await write { try await library.createAlbum(title: title, parent: parent, noted: heard(noted)) }
    }
    func addAssets(_ assets: [AssetID], to album: CollectionID) async throws { try await write { try await library.addAssets(assets, to: album) } }
    func removeAssets(_ assets: [AssetID], from album: CollectionID) async throws { try await write { try await library.removeAssets(assets, from: album) } }
    func renameCollection(_ id: CollectionID, to title: String) async throws { try await library.renameCollection(id, to: title) }
    func moveCollection(_ id: CollectionID, from oldParent: CollectionID?, to newParent: CollectionID?) async throws {
        try await library.moveCollection(id, from: oldParent, to: newParent)
    }
    func deleteCollection(_ id: CollectionID) async throws { try await library.deleteCollection(id) }
    func deleteCollections(_ ids: [CollectionID]) async throws { try await write { try await library.deleteCollections(ids) } }
    func deleteCollections(_ ids: [CollectionID], onlyHolding allowed: [CollectionID: Set<AssetID>]) async throws {
        try await write { try await library.deleteCollections(ids, onlyHolding: allowed) }
    }
}
