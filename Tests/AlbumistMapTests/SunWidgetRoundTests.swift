import Foundation
import Synchronization
import Testing
@testable import AlbumistCore
@testable import AlbumistMap
@testable import AlbumistSunWidget

/// How often the widget was told to look again.
private final class Reloads: Sendable { let count = Locked(0) }

/// The order in which the sun widget's folder is changed (A254, E30-203): what may not show any more goes first, what is uncertain is not done,
/// and nobody writes after everything was wiped (BEFUNDE Z779, Z780, Z791).
@Suite("Sun widget: the order of the work on its folder")
struct SunWidgetRoundTests {
    typealias Days = SunWidgetTimelineTests
    typealias Source = SunWidgetSupply.Source

    /// A folder with its round; counts how often the widget was told to look again.
    private final class World: Sendable {
        let folder: SunWidgetFolder, round: SunWidgetRound
        let reloads: Reloads

        init() {
            let reloads = Reloads()
            folder = SunWidgetFolder(FileManager.default.temporaryDirectory.appending(path: "sun-round-\(UUID().uuidString)"))
            self.reloads = reloads
            round = SunWidgetRound(in: folder) { reloads.count.withLock { $0 += 1 } }
        }

        deinit { try? FileManager.default.removeItem(at: folder.root) }

        func made(_ source: Source, _ size: SunWidgetSize, _ day: Int) -> SunWidgetSupply.Outcome {
            var scene = Days.scene("\(size.rawValue)-\(day)-\(UUID().uuidString.prefix(4))")
            scene.source = source.name
            if case .landscape = source { scene.trip = nil }
            return (try? folder.add(scene: scene.name, files: [.init("back", 0, Data([1, 2, 3]))])) == nil ? .stopped : .made(scene)
        }

        /// A round as Albumist does it; `gone`: photos that are not in sight any more.
        func fill(gone: Set<String> = [], make: ((Source, SunWidgetSize, Int) async -> SunWidgetSupply.Outcome)? = nil) async {
            let old = folder.readPlan()
            let supply = SunWidgetSupply(from: old, at: Days.at(9), today: SunWidgetChoiceTests.today, inUse: [.large, .medium], ahead: 4,
                                         choice: SunWidgetChoice(SunWidgetChoiceTests.library(5, 3).filter { !gone.contains($0.photo.rawValue) }),
                                         landscapes: ["hills", "sea"], notes: folder.readNotes(), calendar: Days.calendar, isThere: folder.hasScene) {
                gone.contains($0.source) ? nil : $0.trip
            }
            await round.fill(supply, over: old, for: "today") {
                SunWidgetPlan(days: (28...31).map(Days.day), scenes: $0, firstDay: Days.at(0), showsAppointments: false, isGerman: true)
            } make: { source, size, day in
                if let make { await make(source, size, day) } else { self.made(source, size, day) }
            }
        }

        /// Whether every scene the plan names has its pictures.
        var isWhole: Bool { folder.readPlan().map { !$0.scenes.isEmpty && $0.sceneNames.allSatisfy(folder.hasScene) } ?? false }
        var isDone: Bool { round.isDone(folder.readPlan(), folder.readNotes(), for: "today") }
        func photo(_ size: SunWidgetSize, _ day: Int) throws -> SunWidgetPlan.Scene { try #require(folder.readPlan()?.scenes[size.rawValue]?[day]) }
    }

    @Test("A photo that is gone leaves plan and folder before the first new picture is worked out")
    func goneFirst() async throws {
        let world = World()
        await world.fill()
        #expect(world.isWhole && world.isDone && world.reloads.count.withLock { $0 } == 2)
        let gone = try world.photo(.large, 3)
        let calls = Locked(0), stillThere = Locked(0)
        await world.fill(gone: [gone.source]) { source, size, day in
            calls.withLock { $0 += 1 }
            if world.folder.hasScene(gone.name) || world.folder.readPlan()?.photos.contains(gone.source) != false { stillThere.withLock { $0 += 1 } }
            return world.made(source, size, day)
        }
        #expect(calls.withLock { $0 } > 0 && stillThere.withLock { $0 } == 0)
        #expect(world.isWhole && world.isDone && world.folder.readPlan()?.photos.contains(gone.source) == false)
    }

    @Test("Tidying takes away at once and makes nothing; what is lacking then is made by the next round")
    func tidies() async throws {
        let world = World()
        world.round.tidy(showsAppointments: true) { _ in false }
        #expect(world.folder.readPlan() == nil && world.reloads.count.withLock { $0 } == 0, "nothing there yet")
        await world.fill()
        let before = try #require(world.folder.readPlan()), gone = try world.photo(.large, 0), looked = world.reloads.count.withLock { $0 }
        world.round.tidy(showsAppointments: false) { _ in true }
        #expect(world.folder.readPlan() == before && world.isDone && world.reloads.count.withLock { $0 } == looked, "nothing changed, nothing to do")
        // The switch for the appointments: at once, and no picture is lacking for it.
        world.round.tidy(showsAppointments: true) { _ in true }
        #expect(world.folder.readPlan()?.showsAppointments == true && world.isDone && world.reloads.count.withLock { $0 } == looked + 1)
        world.round.tidy(showsAppointments: false) { $0.source != gone.source }
        #expect(!world.folder.hasScene(gone.name) && world.folder.readPlan()?.photos.contains(gone.source) == false)
        #expect(world.isWhole && !world.isDone && world.reloads.count.withLock { $0 } == looked + 2)
        #expect(world.folder.readPlan()?.scenes["large"]?.count == before.scenes["large"]?.count, "no day is without a picture")
        await world.fill(gone: [gone.source])
        #expect(world.isWhole && world.isDone && Set(world.folder.readPlan()?.scenes["large"]?.map(\.name) ?? []).count == 4)
    }

    @Test("A plan whose pictures are gone heals: they are made again, and until then nothing counts as done")
    func heals() async throws {
        let world = World()
        await world.fill()
        for name in try #require(world.folder.readPlan()).sceneNames.sorted().prefix(3) {
            try FileManager.default.removeItem(at: world.folder.root.appending(path: "scenes").appending(path: name))
        }
        #expect(!world.isWhole && !world.isDone)
        await world.fill()
        #expect(world.isWhole && world.isDone)
    }

    @Test("Where the plan cannot be written, the photo goes all the same, and nothing counts as done")
    func full() async throws {
        let world = World()
        await world.fill()
        let gone = try world.photo(.large, 0), old = try #require(world.folder.readPlan())
        try Days.blocks("plan.json", in: world.folder)
        let supply = SunWidgetSupply(from: old, at: Days.at(9), today: SunWidgetChoiceTests.today, inUse: [.large], ahead: 4, choice: SunWidgetChoice([]),
                                     landscapes: [], notes: world.folder.readNotes(), calendar: Days.calendar, isThere: world.folder.hasScene) {
            $0.source == gone.source ? nil : $0.trip
        }
        await world.round.fill(supply, over: old, for: "today") { scenes in
            // It stays impossible to write, all the time.
            try? Days.blocks("plan.json", in: world.folder)
            return SunWidgetPlan(days: old.days, scenes: scenes, firstDay: old.firstDay, showsAppointments: false, isGerman: true)
        } make: { _, _, _ in .notHere }
        #expect(!world.folder.hasScene(gone.name) && !world.isDone && world.folder.readNotes().done == nil)
        // With room again the next opening puts it right.
        await world.fill(gone: [gone.source])
        #expect(world.isWhole && world.isDone)
    }

    /// „Analyse neu aufbauen“ while pictures were made: the plan came back after the wiping, and its scenes had no pictures for up to a week.
    @Test("Wiped while pictures are made, the folder stays empty, and the next round makes everything anew")
    @MainActor func wiped() async throws {
        let world = World(), turns = SunWidgetTurns(), (began, begin) = AsyncStream.makeStream(of: Void.self)
        let making = Task {
            await turns.run(mayStop: true) {
                let calls = Locked(0)
                await world.fill { source, size, day in
                    // In the middle of a scene: it notices after its picture that it is to stop.
                    if calls.withLock({ $0 += 1; return $0 }) == 5 {
                        begin.yield()
                        while !Task.isCancelled { await Task.yield() }
                        return .stopped
                    }
                    return world.made(source, size, day)
                }
            }
        }
        for await _ in began { break }
        await turns.run(mayStop: false) { try? world.folder.clear() }
        #expect(world.folder.readPlan() == nil && world.folder.bytes == 0 && world.folder.readNotes() == SunWidgetNotes())
        await making.value
        #expect(world.folder.readPlan() == nil)
        await turns.run(mayStop: true) { await world.fill() }
        #expect(world.isWhole && world.isDone)
    }

    @Test("One after the other: making stops for what comes next, taking away never stops")
    @MainActor func turns() async {
        let turns = SunWidgetTurns(), log = Locked<[String]>([]), (began, begin) = AsyncStream.makeStream(of: Void.self)
        let first = Task {
            await turns.run(mayStop: true) {
                begin.yield()
                while !Task.isCancelled { await Task.yield() }
                for _ in 0..<50 { await Task.yield() }
                log.withLock { $0.append("made") }
            }
        }
        for await _ in began { break }
        let second = Task {
            await turns.run(mayStop: false) {
                log.withLock { $0.append("tidies") }
                for _ in 0..<50 { await Task.yield() }
                log.withLock { $0.append(Task.isCancelled ? "was stopped" : "tidied") }
            }
        }
        // Albumist is left: what takes away goes on all the same.
        while log.withLock({ $0.count }) < 2 { await Task.yield() }
        second.cancel()
        await turns.run(mayStop: true) { log.withLock { $0.append("next") } }
        await first.value
        await second.value
        #expect(log.withLock { $0 } == ["made", "tidies", "tidied", "next"])
    }
}
