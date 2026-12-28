import Foundation
import Testing
@testable import AlbumistCore
@testable import AlbumistEngine
@testable import AlbumistOwnerCheck
@testable import AlbumistStore
import AlbumistTestSupport

/// The edits of the big self-test (A228, part 2): on a copy only, quiet where the app keeps its word, and each rule red once the app
/// breaks it. The faults are planted as triggers in the database, which the copy takes along: an app that forgets something when it
/// stores something (each value is an INSERT OR REPLACE). `OwnerCheckCampaignTests` runs many more on random libraries.
@Suite("Edits on a copy (A228)")
struct OwnerEditsTests {
    typealias Act = OwnerEdits.Act

    /// A library in a file of its own, and the place for its copies.
    struct Place: ~Copyable {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("owner-edits-\(UUID().uuidString)", isDirectory: true)
        var database: URL { folder.appendingPathComponent("app.sqlite") }
        var copies: URL { folder.appendingPathComponent("copies", isDirectory: true) }
        init() throws { try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true) }
        deinit { try? FileManager.default.removeItem(at: folder) }

        func world() async throws -> OwnerCheckWorld { try await OwnerCheckWorld(OwnerEditsTests.trips(), storeURL: database) }

        func copy(_ world: OwnerCheckWorld) async throws -> OwnerCopy {
            try await OwnerCopy(of: world.store, in: copies, setting: .init(
                settings: world.settings, managed: world.managed, calendar: Fixture.calendar, now: { Fixture.date("2026-01-05 14:00") }))
        }

        /// Plants `sql` in the app's database.
        func plant(_ sql: String) throws { try SQLiteDatabase(path: database.path).execute(sql) }
    }

    /// Four trips a few days apart, the first one with an album of its own (`OwnerCheckWorld` makes it of the first nine photos), a photo
    /// without a place in each and one between two, and home around them.
    static func trips() -> [AssetSnapshot] {
        var library = LibraryBuilder()
        let stays = [("2025-04-22", "2025-04-24", Fixture.Places.naples), ("2025-04-02", "2025-04-05", Fixture.Places.rome),
                     ("2025-04-12", "2025-04-15", Fixture.Places.florence), ("2025-05-10", "2025-05-14", Fixture.Places.sydney)]
        for (first, last, place) in stays { library.daily(from: first, to: last, at: place, perDay: 3) }
        for (first, last, _) in stays.dropFirst() {
            _ = library.photo(at: Fixture.date("\(first) 20:00"), nil)
            _ = library.photo(at: Fixture.date("\(last) 21:00"), nil)
        }
        library.daily(from: "2025-02-01", to: "2025-06-30", at: Fixture.Places.munichHome, everyNthDay: 2,
                      skipping: stays.map { ($0.0, $0.1) } + [("2025-04-06", "2025-04-11")])
        _ = library.photo(at: Fixture.date("2025-04-08 12:00"), nil)
        return library.assets
    }

    /// `decided`: the user took a photo out of a trip, set another aside, ignored a photo and said where home is.
    @Test(arguments: [false, true])
    func quietWhereTheAppKeepsItsWord(decided: Bool) async throws {
        let place = try Place()
        let world = decided ? try await OwnerCheckWorld(storeURL: place.database, decided: true) : try await place.world(), copy = try await place.copy(world)
        let outcome = await OwnerEdits.tried(on: copy, firstSeed: 1, seconds: 600, most: 6, stoppingWhen: { false })
        #expect(outcome.faults.map(\.story) == [])
        #expect(outcome.sequences == 6 && outcome.why == nil)
        #expect(outcome.edits > 30, "\(outcome.edits) edits")
    }

    /// A large library is edited in parts: photos one after the other around a trip, albums and all.
    @Test func aPartOfALargeLibrary() async throws {
        let place = try Place(), world = try await place.world(), trips = try await world.trips()
        var setting = try await place.copy(world).setting
        setting.trips = trips.compactMap(\.assetIDs.first)
        #expect(setting.trips.count == 4)
        setting.part = 60
        let copy = try await OwnerCopy(of: world.store, in: place.copies, setting: setting)
        let inOrder = world.assets.filter { $0.creationDate != nil }.sorted { ($0.creationDate!, $0.id) < ($1.creationDate!, $1.id) }.map(\.id)
        var dice = OwnerEdits.Dice(seed: 1), starts = Set<Int>()
        for _ in 0..<20 {
            let part = try #require(copy.aPart(&dice)), start = try #require(inOrder.firstIndex { part.contains($0) })
            #expect(part == Set(inOrder[start..<start + 60]))
            starts.insert(start)
        }
        #expect(starts.count > 5, "\(starts)")
        let part = try #require(copy.aPart(&dice)), opened = try await copy.opened(.init { false }, part: part)
        #expect(Set(try await opened.store.allAssets().map(\.id)) == part)
        #expect(try await opened.store.loadInventory().albums.allSatisfy { $0.assetIDs.isSubset(of: part) })
        #expect(try await copy.opened(.init { false }).store.assetCount() == world.assets.count)

        let outcome = await OwnerEdits.tried(on: copy, firstSeed: 1, seconds: 600, most: 8, stoppingWhen: { false })
        #expect(outcome.faults.map(\.story) == [] && outcome.sequences == 8 && outcome.edits > 20, "\(outcome)")
        setting.part = world.assets.count
        #expect(try await OwnerCopy(of: world.store, in: place.copies, setting: setting).aPart(&dice) == nil)
    }

    /// Without room beside the copies none is made, and the look for it leaves nothing behind.
    @Test func theRoomIsLookedForFirst() throws {
        let place = try Place()
        try FileManager.default.createDirectory(at: place.copies, withIntermediateDirectories: true)
        #expect(OwnerCopy.fits(5_000_000, in: place.copies))
        #expect(!OwnerCopy.fits(Int(Int64.max / 4), in: place.copies))
        #expect(!OwnerCopy.fits(1, in: place.copies.appendingPathComponent("nowhere")))
        #expect(try FileManager.default.contentsOfDirectory(atPath: place.copies.path).isEmpty)
    }

    /// Every kind of edit comes about, and none of them reaches the app's own database.
    @Test func theAppsDatabaseStaysAsItIs() async throws {
        let place = try Place(), world = try await place.world()
        let before = place.folder.appendingPathComponent("before.sqlite"), after = place.folder.appendingPathComponent("after.sqlite")
        try await world.store.copy(to: before)
        await #expect(throws: SQLiteError.self, "a copy never goes over a file") { try await world.store.copy(to: before) }
        let copy = try await place.copy(world)
        for act in Act.allCases {
            let first: [Act] = switch act {
            case .putBack: [.takeOut, .takeOut]
            case .undoOne, .undoAll: [.split, .split]
            default: []
            }
            var edits = 0
            for seed in 1...6 where edits <= first.count {
                let played = await OwnerEdits.sequence(seed, on: copy, acts: first + [act])
                #expect(played.faults.map(\.story) == [])
                edits = played.edits
            }
            #expect(edits == first.count + 1, "\(act) never came about")
        }
        try await world.store.copy(to: after)
        #expect(try Data(contentsOf: before) == Data(contentsOf: after))
        #expect(FileManager.default.fileExists(atPath: copy.folder.path))
        copy.remove()
        #expect(!FileManager.default.fileExists(atPath: copy.folder.path))
    }

    /// What the app would have to forget for each rule to break.
    static let planted: [OwnerEdits.Rule: (acts: [Act], sql: String)] = [
        // Z594: the photos taken out are in the trips again once a trip was split.
        .takenOut: ([.takeOut, .split], """
            CREATE TRIGGER planted AFTER INSERT ON settings WHEN NEW.key = 'user.tripCorrections' BEGIN DELETE FROM overrides; END;
            """),
        // An album a suggestion stands for is not there any more.
        .rules: ([.split], """
            CREATE TRIGGER planted AFTER INSERT ON settings WHEN NEW.key = 'analysis.proposals'
            AND EXISTS (SELECT 1 FROM settings WHERE key = 'user.tripCorrections') BEGIN DELETE FROM collections; END;
            """),
        // The trips are not the old ones when all of it is taken back.
        .takenBack: ([.takeOut], """
            CREATE TRIGGER planted AFTER DELETE ON overrides BEGIN
            UPDATE assets SET latitude = NULL, longitude = NULL WHERE id IN (SELECT id FROM assets WHERE latitude < 0 LIMIT 6); END;
            """),
        // Each analysis loses a photo.
        .twice: ([.analyse], """
            CREATE TRIGGER planted AFTER INSERT ON settings WHEN NEW.key = 'analysis.proposals' BEGIN
            UPDATE assets SET latitude = NULL, longitude = NULL WHERE id IN (SELECT id FROM assets WHERE latitude < 0 LIMIT 1); END;
            """),
        // A split cannot be stored.
        .ended: ([.split], """
            CREATE TRIGGER planted BEFORE INSERT ON settings WHEN NEW.key = 'user.tripCorrections' BEGIN SELECT RAISE(ABORT, 'Rechnung'); END;
            """),
    ]

    @Test(arguments: OwnerEdits.Rule.allCases)
    func anAppThatForgetsIsFound(rule: OwnerEdits.Rule) async throws {
        let fault = try #require(Self.planted[rule])
        let place = try Place(), world = try await place.world()
        try place.plant(fault.sql)
        let copy = try await place.copy(world)
        var found: [OwnerEdits.Fault] = []
        for seed in 1...12 where found.isEmpty { found = await OwnerEdits.sequence(seed, on: copy, acts: fault.acts).faults }
        #expect(found.map(\.rule).contains(rule), "\(found.map(\.story))")
        let story = found.map(\.story).joined()
        #expect(story.hasPrefix("seed "))
        for word in OwnerCheckWorld.secrets + ["Rom", "Sydney", "2025"] { #expect(!story.contains(word), "\(word) in \(story)") }
    }

    @Test func theReportSaysWhatWasTried() async throws {
        let place = try Place(), world = try await place.world()
        var surroundings = world.surroundings()
        surroundings.edits = .init(firstSeed: 7, seconds: 600, most: 2, folder: place.copies, calendar: Fixture.calendar,
                                   now: { Fixture.date("2026-01-05 14:00") })
        let report = try await world.work.run(surroundings, made: OwnerCheckWorld.made)
        let lines = report.checks.filter { $0.code.hasPrefix("E") }
        #expect(lines.map(\.code) == OwnerEdits.Rule.allCases.map(\.rawValue))
        #expect(lines.allSatisfy { $0.isFault && $0.count == 0 && $0.how == nil && $0.tried?.hasPrefix("seeds 7 to 8, ") == true }, "\(lines)")
        #expect(!FileManager.default.fileExists(atPath: place.copies.path), "the copies stay on the iPhone")
        #expect(try OwnerReport.decoded(report.encoded()) == report)
    }

    @Test func aBrokenRuleSaysHow() async throws {
        let place = try Place(), world = try await place.world()
        try place.plant(#require(Self.planted[.takenOut]).sql)
        var surroundings = world.surroundings()
        surroundings.edits = .init(seconds: 600, most: 12, folder: place.copies, calendar: Fixture.calendar, now: { Fixture.date("2026-01-05 14:00") })
        let report = try await world.work.run(surroundings, made: OwnerCheckWorld.made)
        let line = try #require(report.checks.first { $0.code == OwnerEdits.Rule.takenOut.rawValue })
        #expect((line.count ?? 0) > 0 && line.how?.isEmpty == false && (line.how?.count ?? 0) <= OwnerEdits.storiesKept, "\(line)")
        #expect(OwnerCheckSummary(report, seconds: 1, bytes: 1).faults[line.code] == line.count)
    }

    /// Not checked is never a 0: the iPhone got hot, the pass was stopped, there is no trip, no copy could be made.
    @Test func whatWasNotTriedSaysWhy() async throws {
        let place = try Place(), world = try await place.world(), copy = try await place.copy(world)
        let stopped = await OwnerEdits.tried(on: copy, firstSeed: 1, seconds: 600, stoppingWhen: { true })
        #expect(stopped.why == SelfCheckKind.Skip.stopped.rawValue && stopped.faults.isEmpty)
        let checks = Locked(0)
        let inTheMiddle = await OwnerEdits.tried(on: copy, firstSeed: 1, seconds: 600, stoppingWhen: { checks.withLock { $0 += 1; return $0 > 60 } })
        #expect(inTheMiddle.faults.isEmpty, "\(inTheMiddle.faults)")

        var none = LibraryBuilder()
        none.daily(from: "2025-01-01", to: "2025-03-01", at: Fixture.Places.munichHome)
        let atHome = try await OwnerCheckWorld(none.assets)
        var surroundings = atHome.surroundings()
        surroundings.edits = .init(seconds: 600, most: 1, folder: place.copies, calendar: Fixture.calendar, now: { Fixture.date("2026-01-05 14:00") })
        func why() async throws -> Set<String?> {
            Set(try await atHome.work.run(surroundings).checks.filter { $0.code.hasPrefix("E") }.map { $0.count == nil ? $0.why : "checked" })
        }
        #expect(try await why() == [SelfCheckKind.Skip.notWithThisLibrary.rawValue])
        // A file is in the way where the copies go.
        surroundings.edits?.folder = place.database.appendingPathComponent("copies")
        #expect(try await why() == ["no copy could be made"])
        surroundings.settings.enabledAreas.remove(.trips)
        #expect(try await why() == [SelfCheckKind.Skip.tripsOff.rawValue])
    }
}
