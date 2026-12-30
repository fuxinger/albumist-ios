import Foundation
import Testing
import AlbumistCore
@testable import AlbumistOwnerCheck
import AlbumistTestSupport

/// A pass of the big self-test that has to leave out something (BEFUNDE Z803): it does what needs little room first, and says why the rest is missing.
struct OwnerStopTests {
    private static func lines() -> [OwnerReport.CheckResult] {
        [.init(code: "A", isFault: true, count: nil, why: "stopped", suggestions: [], tried: "0 of 9 photos"),
         .init(code: "B", isFault: true, count: 2, suggestions: [], tried: "seeds 1 to 3, 30 edits"),
         .init(code: "C", isFault: true, count: 0, suggestions: []),
         .init(code: "D", isFault: true, count: nil, why: "trips are off", suggestions: [])]
    }

    @Test func aLineSaysWhyItStopped() {
        let reason = Locked<OwnerStop.Reason?>(nil), stop = OwnerStop { reason.withLock { $0 } }
        #expect(!stop.isNow() && stop.named(Self.lines()) == Self.lines(), "nothing stopped it")
        reason.withLock { $0 = .room }
        #expect(stop.isNow())
        let named = stop.named(Self.lines())
        #expect(named.map(\.why) == ["stopped: memory ran short", nil, nil, "trips are off"])
        #expect(named.map(\.tried) == ["0 of 9 photos", "seeds 1 to 3, 30 edits, then memory ran short", nil, nil])
        // The next part has reasons of its own.
        reason.withLock { $0 = nil }
        #expect(!stop.isNow() && stop.named(Self.lines()) == Self.lines())
    }

    /// Stopped by himself, nobody gets the report; the iPhone is not asked then.
    @Test func whoStopsThePassNeedsNoReason() async {
        let asked = Locked(0)
        let stopped = Task {
            while !Task.isCancelled { await Task.yield() }
            let stop = OwnerStop { asked.withLock { $0 += 1 }; return .heat }
            return stop.isNow() && stop.named(Self.lines()) == Self.lines()
        }
        stopped.cancel()
        #expect(await stopped.value && asked.withLock { $0 } == 0)
    }

    /// As on 30.12.2026: reading the photos takes the room. The edits were tried before, and only the photos' lines say what was missing.
    @Test func theEditsComeBeforeThePhotos() async throws {
        let world = try await OwnerCheckWorld(), isShort = Locked(false), folder = OwnerCopy.usualFolder.appendingPathExtension(UUID().uuidString)
        var work = world.work, surroundings = world.surroundings()
        work.halts = { isShort.withLock { $0 } ? .room : nil }
        surroundings.edits = .init(seconds: 60, most: 1, folder: folder, calendar: Fixture.calendar, now: { OwnerCheckWorld.made })
        surroundings.pictures = .init(shown: ["a", "b", "c"].map { .init(photo: AssetID($0), suggestion: AlbumistID("trip"), place: .cover) },
                                      kept: .init(build: "1"), seconds: 60, look: { _ in isShort.withLock { $0 = true }; return .init(pixels: 2_400) },
                                      keep: { _ in })
        let way = Locked<[(stage: OwnerCheckWork.Stage, fraction: Double)]>([])
        let report = try await work.run(surroundings, made: OwnerCheckWorld.made) { stage, part in way.withLock { $0.append((stage, stage.fraction(part))) } }
        let edits = report.checks.filter { line in OwnerEdits.Rule.allCases.contains { $0.rawValue == line.code } }
        #expect(edits.count == OwnerEdits.Rule.allCases.count && edits.allSatisfy { $0.count == 0 && $0.tried?.contains("then") == false }, "\(edits)")
        let photos = try #require(report.checks.first { $0.code == OwnerPicture.Rule.kind.rawValue })
        #expect(photos.tried == "1 of 3 photos, then memory ran short", "\(photos)")
        // What the page shows never goes back.
        let fractions = way.withLock { $0.map(\.fraction) }, stages = way.withLock { $0.map(\.stage) }
        #expect(fractions == fractions.sorted() && fractions.last ?? 0 >= 0.95)
        #expect(stages.reduce(into: []) { if $0.last != $1 { $0.append($1) } } == OwnerCheckWork.Stage.allCases)
        let ends = OwnerCheckWork.Stage.allCases.map { ($0.fraction(0), $0.fraction(1)) }
        #expect(ends.first?.0 == 0 && ends.last?.1 == 1 && zip(ends, ends.dropFirst()).allSatisfy { abs($0.1 - $1.0) < 1e-9 }, "\(ends)")
    }

    /// The five minutes for the photos were over: that is neither heat nor memory.
    @Test func noMoreTimeForThePhotosIsSaid() {
        let shown = ["a", "b"].map { OwnerPicture.Shown(photo: AssetID($0), suggestion: AlbumistID("trip"), place: .cover) }
        var kept = OwnerKept<OwnerPicture>(build: "1")
        kept.keep(.init(photo: "a", build: "1", look: .init(pixels: 2_400), seconds: 0.1, isBehind: false))
        func tried(_ isOver: Bool) -> String? {
            let numbers = OwnerNumbers(OwnerLibrary(facts: []))
            let lines = OwnerPictures.checks(shown, kept, facts: [], numbers: numbers, isOver: isOver).checks
            return lines.first { $0.code == OwnerPicture.Rule.kind.rawValue }?.tried
        }
        #expect(tried(true) == "1 of 2 photos, time over" && tried(false) == "1 of 2 photos")
        kept.keep(.init(photo: "b", build: "1", look: .init(pixels: 2_400), seconds: 0.1, isBehind: false))
        #expect(tried(true) == "2 of 2 photos")
    }
}
