import Dispatch
import Foundation
import Testing
@testable import AlbumistCore

/// Work that holds its thread never holds one of Swift's shared ones (`OwnQueue`, UI run 51527758400).
/// The limit only catches a hang: beside the whole suite milliseconds of work waited 132 s for a thread (run 52203680179, Z663).
@Suite("A queue of its own", .timeLimit(.minutes(10)))
struct OwnQueueTests {
    /// What the work did, noted from its queue.
    private final class Notes: Sendable {
        private let kept = Locked((now: 0, most: 0, started: [String]()))
        var most: Int { kept.withLock { $0.most } }
        var started: [String] { kept.withLock { $0.started } }
        func start(_ name: String) { kept.withLock { $0.started.append(name) } }
        func goIn() { kept.withLock { $0.now += 1; $0.most = max($0.most, $0.now) } }
        func goOut() { kept.withLock { $0.now -= 1 } }
    }

    /// More callers at once than there are shared threads: one after the other, each on the queue, and each gets its answer.
    @Test func oneAfterTheOtherAndNeverOnASharedThread() async {
        let queue = OwnQueue(label: "test"), notes = Notes(), callers = ProcessInfo.processInfo.activeProcessorCount + 4
        let answers = await withTaskGroup(of: (Int, Bool)?.self) { group in
            for name in 0..<callers {
                group.addTask {
                    await queue.run {
                        notes.goIn()
                        defer { notes.goOut() }
                        Thread.sleep(forTimeInterval: 0.005)
                        return (name, queue.isCurrent)
                    }
                }
            }
            return await group.reduce(into: [(Int, Bool)]()) { if let answer = $1 { $0.append(answer) } }
        }
        #expect(answers.map(\.0).sorted() == Array(0..<callers))
        #expect(answers.filter { !$0.1 }.isEmpty, "work ran on a shared thread")
        #expect(notes.most == 1)
        #expect(!queue.isCurrent)
    }

    /// The page asks again at another size and leaves the first question: it is not worked on when its turn comes.
    @Test func whoLeavesBeforeItsTurnIsNeverStarted() async {
        let queue = OwnQueue(label: "test"), notes = Notes(), door = DispatchSemaphore(value: 0)
        let first = Task { await queue.run { notes.start("first"); door.wait(); return 1 } }
        while notes.started.isEmpty { await Task.yield() }
        let left = Task { await queue.run { notes.start("left"); return 2 } }
        let last = Task { await queue.run { notes.start("last"); return 3 } }
        left.cancel()
        door.signal()
        #expect(await first.value == 1)
        #expect(await left.value == nil)
        #expect(await last.value == 3)
        #expect(notes.started == ["first", "last"])
    }
}
