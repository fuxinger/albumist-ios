import Foundation
import Testing
@testable import AlbumistEngine
@testable import AlbumistCore
import AlbumistStore
import AlbumistTestSupport

/// A second look that is held up: previews that cannot be read, a Pause, the end of the background time, Photos or Vision that do not
/// answer, access taken away, and many photos. No photo is tried twice, and none is given up for what is not its fault.
@Suite("The second look, held up")
struct SecondLookHeldUpTests {
    typealias World = SecondLook.World

    // MARK: Previews that cannot be read

    @Test("A preview that is not on the iPhone is tried once, and the photo stays hidden")
    func previewsThatAreGone() async throws {
        let w = try await World(["good": 6]), gone = Set(w.all.prefix(2))
        w.eyes.onLook.withLock { $0 = { if gone.contains($0) { throw AnalysisError.unreadable } } }
        for _ in 0..<3 { #expect(try await w.pipeline.run().isComplete) }
        #expect(w.looked().count == 6)
        let texts = try await w.texts()
        #expect(Set(texts.filter { $0.value.nothingOnIt == false }.keys) == gone && texts.values.count { $0.nothingOnIt == true } == 4)
    }

    @Test("Vision fails on some previews, wherever they are: each is tried once, the others are looked at", arguments: [1, 5, 7], [0, 3])
    func brokenPreviews(_ count: Int, from first: Int) async throws {
        let w = try await World(["good": 10]), broken = Set(w.all[first..<(first + count)])
        w.eyes.onLook.withLock { $0 = { if broken.contains($0) { throw SecondLook.VisionFailed() } } }
        for run in 1...2 {
            let report = try await w.pipeline.run()
            #expect(report.isComplete && !report.analyzerUnavailable, "run \(run)")
        }
        #expect(broken.allSatisfy { w.eyes.looks(at: $0) == 1 })
        let texts = try await w.texts()
        #expect(Set(texts.filter { $0.value.nothingOnIt == false }.keys) == broken && texts.values.count { $0.nothingOnIt == true } == 10 - count)
    }

    @Test("Vision reads nothing any more: the run goes on to its suggestions, nothing is held against the photos, the next run looks")
    func visionIsGone() async throws {
        let w = try await World(["good": 30])
        w.eyes.onLook.withLock { $0 = { _ in throw SecondLook.VisionFailed() } }
        let report = try await w.pipeline.run()
        #expect(report.isComplete && report.completedStages.contains(.proposals))
        #expect(w.looked().count <= AnalysisPipeline.analyzerFailureLimit + 4, "it went through every photo")
        #expect(try await w.state("good") == .waits)
        w.eyes.onLook.withLock { $0 = { _ in } }
        #expect(try await w.pipeline.run().isComplete)
        #expect(try await w.state("good") == .shows)
    }

    @Test func photosDoesNotAnswer() async throws {
        let w = try await World(["good": 8]), silent = w.all[3]
        w.eyes.onLook.withLock { $0 = { if $0 == silent { throw PhotosNotResponding(lane: .read, what: "image", notSent: false) } } }
        await #expect(throws: PhotosNotResponding.self) { try await w.pipeline.run() }
        #expect(try await w.texts()[silent]?.nothingOnIt == nil)
        w.eyes.onLook.withLock { $0 = { _ in } }
        #expect(try await w.pipeline.run().isComplete)
        #expect(try await w.state("good") == .shows)
    }

    @Test func accessTakenAway() async throws {
        let w = try await World(["good": 8]), reader = w.reader
        w.eyes.onLook.withLock { $0 = { id in
            guard ["good-4", "good-5", "good-6", "good-7"].contains(id.rawValue) else { return }
            await reader.set(access: .denied)
            throw AnalysisError.unreadable
        } }
        #expect(try await w.pipeline.run().pausedBecause == .accessRevoked)
        let texts = try await w.texts()
        #expect(!texts.values.contains { $0.nothingOnIt == false }, "counted against a photo")
        w.eyes.onLook.withLock { $0 = { _ in } }
        await reader.set(access: .full)
        #expect(try await w.pipeline.run().isComplete)
        #expect(try await w.state("good") == .shows)
    }

    // MARK: Pause and the numbers

    /// A look that hangs ends with the Pause; the next run goes on where this one was, and its number never falls back.
    @Test(.timeLimit(.minutes(5))) func aPauseEndsTheLookAtOnce() async throws {
        let w = try await World(["good": 60, "bill": 5, "lake": 5]), control = AnalysisRunControl(), started = Locked(0)
        w.eyes.onLook.withLock { $0 = { _ in
            let number = started.withLock { $0 += 1; return $0 }
            guard number > 30 else { return }
            control.pause()
            try await Task.sleep(for: .seconds(3_600))
        } }
        let shown = Locked<[AnalysisPipeline.Progress]>([])
        let first = try await w.pipeline.run(control: control) { progress in if progress.stage == .text { shown.withLock { $0.append(progress) } } }
        #expect(first.pausedBecause == .userPaused && !first.completedStages.contains(.text))
        let kept = try await w.texts().values.count { $0.nothingOnIt == true }
        // Two look side by side: the thirtieth may still be looking when the next one brings the Pause, and is then given up too.
        #expect((29...30).contains(kept))
        w.eyes.onLook.withLock { $0 = { _ in } }
        #expect(try await w.pipeline.run { progress in if progress.stage == .text { shown.withLock { $0.append(progress) } } }.isComplete)
        let numbers = shown.withLock { $0 }
        #expect(numbers.allSatisfy { $0.total == 65 } && numbers.map(\.completed) == numbers.map(\.completed).sorted(), "\(numbers.map(\.completed))")
        #expect(numbers.first?.completed == 5 && numbers.last?.completed == 65)
        #expect(try await w.state("good") == .shows)
        #expect(w.looked().count == 60 + started.withLock { $0 } - kept, "a photo was looked at again")
    }

    /// Stopped by the system (the background time is over), not by a Pause.
    @Test(.timeLimit(.minutes(5))) func aCancelledRunCountsNothing() async throws {
        let w = try await World(["good": 12]), hangs = Locked(false)
        w.eyes.onLook.withLock { $0 = { _ in
            hangs.withLock { $0 = true }
            try await Task.sleep(for: .seconds(3_600))
        } }
        let run = Task { try await w.pipeline.run() }
        while !hangs.withLock({ $0 }) { try await Task.sleep(for: .milliseconds(1)) }
        run.cancel()
        _ = try? await run.value
        #expect(try await w.state("good") == .waits)
        w.eyes.onLook.withLock { $0 = { _ in } }
        #expect(try await w.pipeline.run().isComplete)
        #expect(try await w.state("good") == .shows)
    }

    /// More than any page or chunk of the store: all in one run, the number moving all the way.
    @Test func aBigLibrary() async throws {
        let w = try await World(["good": 3_100, "lake": 200]), shown = Locked<[Int]>([])
        #expect(try await w.pipeline.run { progress in if progress.stage == .text { shown.withLock { $0.append(progress.completed) } } }.isComplete)
        let numbers = shown.withLock { $0 }
        #expect(w.looked().count == 3_100 && Set(w.looked()).count == 3_100)
        #expect(numbers.first == 0 && numbers.last == 3_100 && numbers == numbers.sorted() && zip(numbers, numbers.dropFirst()).allSatisfy { $1 - $0 <= 20 })
        #expect(try await w.state("good") == .shows)
    }

    @Test func anEmptyLibrary() async throws {
        let w = try await World([:])
        #expect(try await w.pipeline.run().pausedBecause == nil)
        #expect(w.looked().isEmpty)
    }
}
