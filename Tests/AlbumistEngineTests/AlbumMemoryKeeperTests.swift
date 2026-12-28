import Foundation
import Testing
@testable import AlbumistCore
@testable import AlbumistEngine
@testable import AlbumistStore
import AlbumistTestSupport

/// A173, the keychain's side: it may be locked, stuck, damaged, or written by another version, and none of it may cost an
/// album, stop a change, or make Albumist forget.
@Suite("A173: a memory that does not answer, is damaged, or is new")
struct AlbumMemoryKeeperTests {
    private typealias Album = ReinstallWorld.NewAlbum

    // MARK: Locked

    @Test func aLockedMemoryStopsNoChangeAndIsMadeUpForLater() async throws {
        let world = try await ReinstallWorld()
        await world.memory.set(isLocked: true)
        let change = try await world.make([Album("Rom", in: ["Italien"], [1, 2, 3])])
        #expect(try await world.albums() == ["Italien/Rom": [1, 2, 3]])
        #expect(await world.memory.items.isEmpty)
        #expect(await world.keeper.report.isUnreachable)
        await world.memory.set(isLocked: false)
        try await world.open()
        #expect(await !world.keeper.report.isUnreachable)
        try await world.deleteApp()
        try await world.installAgain()
        #expect(try await world.history().map(\.change) == [change])
        try await world.undo(change)
        #expect(try await world.albums().isEmpty)
    }

    /// Installed again while the memory gives no answer: nothing is concluded, and what is made meanwhile stands beside it.
    @Test func lockedAtTheFirstStartNothingIsForgotten() async throws {
        let world = try await ReinstallWorld()
        let before = try await world.make([Album("Rom", [1, 2, 3])])
        let there = await world.memory.items.keys.sorted()
        try await world.deleteApp()
        await world.memory.set(isLocked: true)
        try await world.installAgain()
        #expect(try await world.history().isEmpty)
        #expect(try await !world.store.memoryState().isSettled)
        await world.memory.set(isLocked: false)
        let after = try await world.make([Album("Paris", [4, 5])])
        #expect(Set(await world.memory.items.keys).isSuperset(of: there), "a new change must not remove what was not read yet")
        try await world.open()
        #expect(Set(try await world.history().map(\.change)) == [before, after])
        try await world.undo(before)
        #expect(try await world.albums() == ["Paris": [4, 5]])
    }

    /// It says what it holds but gives nothing out: like one that does not answer, nothing is concluded from it.
    @Test func whatIsListedButNotGivenOutIsAskedForAgain() async throws {
        let world = try await ReinstallWorld()
        let change = try await world.make([Album("Rom", [1, 2, 3])])
        try await world.deleteApp()
        await world.memory.set(isUnreadable: true)
        try await world.installAgain()
        #expect(try await !world.store.memoryState().isSettled)
        #expect(await world.memory.items.count == 1)
        await world.memory.set(isUnreadable: false)
        try await world.open()
        #expect(try await world.history().map(\.change) == [change])
    }

    // MARK: Stuck

    /// The limit only ends a test that waits for ever: the wait for a free thread counts too, 78 to 204 s in six CI runs (23.12.2026).
    @Test(.timeLimit(.minutes(10))) func aStuckMemoryCostsOneWaitAndAnswersLater() async throws {
        let base = InMemoryAlbumMemory()
        let patient = PatientAlbumMemory(base, limit: .milliseconds(200))
        #expect(await patient.write(Data([1]), digest: "d", account: "a"))
        await base.set(hangs: true)
        let before = await base.calls
        #expect(await patient.list() == nil)
        for _ in 0..<500 { #expect(await !patient.write(Data([2]), digest: "e", account: "b")) }
        #expect(await patient.read(["a"]).isEmpty)
        #expect(await !patient.remove("a"))
        // Counted, not timed: a busy computer makes any time limit red.
        #expect(await base.calls == before + 1, "500 albums must not wait 500 times")
        await base.set(hangs: false)
        for _ in 0..<200 where await patient.list() == nil { try await Task.sleep(for: .milliseconds(20)) }
        #expect(await patient.list() == ["a": "d"])
        #expect(await patient.read(["a"]) == ["a": Data([1])])
    }

    /// A long history is read in parts, each with a limit of its own: 1,050 entries, of which every call answers 100 at most.
    @Test func aLongHistoryIsReadInParts() async throws {
        actor Strict: AlbumMemoryStoring {
            var asked: [Int] = []
            func list() -> [String: String]? { [:] }
            func read(_ accounts: [String]) -> [String: Data] {
                asked.append(accounts.count)
                return accounts.count > 100 ? [:] : Dictionary(uniqueKeysWithValues: accounts.map { ($0, Data($0.utf8)) })
            }
            func write(_ data: Data, digest: String, account: String) -> Bool { false }
            func remove(_ account: String) -> Bool { false }
        }
        let base = Strict(), patient = PatientAlbumMemory(base)
        let all = (0..<1050).map { "entry-\($0)" }
        #expect(await patient.read(all) == Dictionary(uniqueKeysWithValues: all.map { ($0, Data($0.utf8)) }))
        #expect(await base.asked == Array(repeating: 100, count: 10) + [50])
        #expect(await patient.read([]).isEmpty)
    }

    // MARK: Damaged, or from another version

    @Test(arguments: ["damaged", #"{"v":2,"a":"x","t":0,"o":"m"}"#])
    func anEntryThatCannotBeReadTakesNoOtherAlong(_ bytes: String) async throws {
        let world = try await ReinstallWorld()
        let rome = try await world.make([Album("Rom", [1, 2, 3])]), paris = try await world.make([Album("Paris", [4, 5])])
        let account = AlbumMemoryEntry.account(rome, try await world.find("Rom"))
        try await world.deleteApp()
        await world.memory.replace(account, with: Data(bytes.utf8))
        try await world.installAgain()
        #expect(try await world.history().map(\.change) == [paris])
        try await world.undo(paris)
        try await world.open()
        #expect(try await world.albums() == ["Rom": [1, 2, 3]], "an album nobody can vouch for stays")
        #expect(await world.memory.items[account]?.data == Data(bytes.utf8), "left alone: a later version may read it")
    }

    // MARK: The first start with the memory

    @Test func theFirstStartAfterTheUpdateRemembersEverythingTheDatabaseKnows() async throws {
        let world = try await ReinstallWorld()
        let made = try await world.make([Album("Rom", in: ["Italien"], [1, 2, 3]), Album("Paris", [4, 5])])
        try await world.userMakes("Mein Album", [6])
        let added = try await world.add([7, 8], to: "Mein Album")
        await world.memory.forgetEverything()
        try await world.store.removeValue(forKey: AlbumistStore.memoryStateKey)
        try await world.open()
        try await world.deleteApp()
        try await world.installAgain()
        #expect(Set(try await world.history().map(\.change)) == [made, added])
        try await world.undo(made)
        try await world.undo(added)
        #expect(try await world.albums() == ["Mein Album": [6]])
        #expect(try await world.folders().isEmpty)
    }

    /// The database came back by itself (the copy of the user's decisions, a backup of the iPhone): it is the newer truth.
    @Test func aDatabaseThatIsBackTakesNothingTwice() async throws {
        let world = try await ReinstallWorld()
        let change = try await world.make([Album("Rom", [1, 2, 3])])
        let plan = try await world.store.plan(change), records = try await world.store.managedAlbums()
        try await world.store.removeValue(forKey: AlbumistStore.memoryStateKey)
        try await world.open()
        #expect(try await world.store.plan(change) == plan)
        #expect(try await world.store.managedAlbums() == records)
        #expect(try await world.store.memoryState().isSettled)
    }

    // MARK: Writing

    @Test func onlyWhatChangedIsWritten() async throws {
        let world = try await ReinstallWorld()
        _ = try await world.make([Album("Rom", [1, 2, 3]), Album("Paris", [4, 5])])
        await world.memory.clearLog()
        for _ in 0..<3 { try await world.open() }
        #expect(await world.memory.log.isEmpty)
        let wien = try await world.make([Album("Wien", [6])])
        let account = AlbumMemoryEntry.account(wien, try await world.find("Wien"))
        #expect(Set(await world.memory.log) == ["write \(account)"])
        await world.memory.clearLog()
        try await world.undo(wien)
        #expect(await world.memory.log == ["remove \(account)"])
    }

    /// The keychain said at the first start that it holds nothing, and was wrong: what it holds comes back at a later start.
    @Test func whatTurnsUpLaterComesBackLater() async throws {
        let world = try await ReinstallWorld()
        let before = try await world.make([Album("Rom", in: ["Italien"], [1, 2, 3])])
        let items = await world.memory.items
        try await world.deleteApp()
        await world.memory.forgetEverything()
        try await world.installAgain()
        let after = try await world.make([Album("Paris", [4])])
        #expect(try await world.history().map(\.change) == [after])
        for (account, item) in items { #expect(await world.memory.write(item.data, digest: item.digest, account: account)) }
        try await world.open()
        #expect(Set(await world.memory.items.keys).isSuperset(of: items.keys), "never removed: this database does not know them")
        try await world.open()
        #expect(Set(try await world.history().map(\.change)) == [before, after])
        try await world.undo(before)
        #expect(try await world.albums() == ["Paris": [4]])
        #expect(try await world.folders().isEmpty)
        #expect(await world.memory.items.count == 1)
    }

    /// "Rückgängig" of "Album entfernen" made the album anew: no change in the history stands for it, only its record does. The
    /// album check drops the record while Photos does not show the album; the memory keeps it.
    @Test func anAlbumNoChangeStandsForIsNotForgottenWhileItIsMissing() async throws {
        let world = try await ReinstallWorld()
        try await world.userMakes("Rom", [1, 2, 3])
        let album = try await world.find("Rom")
        try await world.store.replaceManagedAlbums([ManagedAlbumState(albumID: album, sourceID: AlbumistID("s"), lastKnownTitle: "Rom", lastKnownParentID: nil,
                                                                      lastKnownMembers: [ReinstallWorld.photo(1), ReinstallWorld.photo(2)],
                                                                      addedByAlbumist: [ReinstallWorld.photo(1), ReinstallWorld.photo(2)],
                                                                      createdByAlbumist: true)])
        try await world.open()
        let account = AlbumMemoryEntry.account(nil, album)
        #expect(await world.memory.items.keys.sorted() == [account])
        try await world.photosHides("Rom", true)
        for _ in 0..<2 { try await world.open() }
        #expect(await world.memory.items.keys.sorted() == [account])
        try await world.photosHides("Rom", false)
        try await world.deleteApp()
        try await world.installAgain()
        #expect(try await world.ownAlbums() == ["Rom"])
        #expect(try await world.store.managedAlbums().first?.addedByAlbumist == [ReinstallWorld.photo(1), ReinstallWorld.photo(2)])
    }

    /// Before Photos is asked for the next step, the album is remembered: an app that ends there and is deleted knows it.
    @Test func anAlbumIsRememberedBeforeItsPhotosArePutIn() async throws {
        let world = try await ReinstallWorld()
        let change = try await world.makeInterrupted([Album("Rom", [1, 2, 3])], afterWrites: 1)
        let account = AlbumMemoryEntry.account(change, try await world.find("Rom"))
        #expect(await world.memory.items.keys.contains(account))
    }

    @Test func nothingAboutTheUserStandsInTheMemory() async throws {
        let world = try await ReinstallWorld()
        _ = try await world.make([Album("Geburtstag Oma", in: ["Reisen", "Italien"], [1, 2, 3])])
        try await world.userMakes("Mein Tagebuch", [6])
        _ = try await world.add([7, 8], to: "Mein Tagebuch")
        let items = await world.memory.items
        #expect(items.count == 4)
        for (account, item) in items {
            let text = account + (try #require(String(bytes: item.data, encoding: .utf8)))
            for word in ["Geburtstag", "Oma", "Reisen", "Italien", "Mein", "Tagebuch", "photo-", "Suggestion"] {
                #expect(!text.contains(word), "\(word) in \(text)")
            }
        }
    }

    // MARK: Size and time

    /// 200 albums with 300 photos each: small enough for the keychain (Mac proof 51075704229: 500 entries of 2,600 bytes
    /// written in under a second), and quick to work out.
    @Test func hundredsOfAlbumsStaySmallAndQuick() async throws {
        let world = try await ReinstallWorld(photos: 20_000)
        for part in 0..<5 {
            _ = try await world.make((0..<40).map { n in
                Album("Album \(part * 40 + n)", in: ["Ordner \(part)"], (0..<300).map { (part * 40 + n) * 97 + $0 })
            })
        }
        let report = await world.keeper.report
        #expect(report.entries == 205)
        #expect(report.failed == 0)
        #expect(report.bytes < 600_000, "\(report.bytes) bytes")
        let clock = ContinuousClock()
        let sync = await clock.measure { await world.keeper.sync() }
        try await world.deleteApp()
        let back = try await clock.measure { try await world.installAgain() }
        #expect(try await world.history().map(\.albums.count) == Array(repeating: 40, count: 5))
        #expect(TimingLimit.holds(sync, under: .seconds(10), "album memory, 200 albums, sync"))
        #expect(TimingLimit.holds(back, under: .seconds(20), "album memory, 200 albums, first start after reinstalling"))
        print("A173 size: \(report.bytes) bytes for \(report.entries) entries, sync \(sync), first start after reinstalling \(back)")
    }
}
