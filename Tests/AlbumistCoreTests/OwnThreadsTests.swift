import Dispatch
import Foundation
import Testing
import AlbumistCore

/// Work that holds its threads, as Apple's Vision does, holds none of Swift's shared pool (A180, Z537).
@Suite("Threads of its own")
struct OwnThreadsTests {
    /// Not how long it took: every thread is held until a task has run in the pool; if they were the pool's, nobody would let go.
    @Test("Tasks and their child tasks that hold more threads than the device has cores leave Swift's shared pool free", .timeLimit(.minutes(10)))
    func thePoolStaysFree() async {
        let many = ProcessInfo.processInfo.activeProcessorCount * 2
        let letGo = DispatchSemaphore(value: 0)
        let (holding, holds) = AsyncStream.makeStream(of: Void.self)
        let work = Task.detached(executorPreference: OwnThreads(label: "test"), priority: .userInitiated) {
            await withTaskGroup(of: Bool.self) { group in
                for _ in 0..<many {
                    group.addTask {
                        holds.yield()
                        return Self.hold(until: letGo)
                    }
                }
                return await group.allSatisfy { $0 }
            }
        }
        var held = 0
        for await _ in holding {
            held += 1
            if held == many { break }
        }
        for priority in [TaskPriority.userInitiated, .medium] { await Task.detached(priority: priority) {}.value }
        for _ in 0..<many { letGo.signal() }
        #expect(await work.value, "a thread was held until the time ran out: the pool had none left to let it go")
    }

    /// False when nobody let go in time. Five minutes, only the way out should the pool be held: beside the whole suite a task waits for
    /// a thread of the pool as long as the tests before it work, up to 70 s (measured 24.12.2026), and the 30 s this had ran out. The
    /// first whose time runs out lets the next one go, so that they do not run out one after the other.
    private static func hold(until letGo: DispatchSemaphore) -> Bool {
        let inTime = letGo.wait(timeout: .now() + 300) == .success
        if !inTime { letGo.signal() }
        return inTime
    }
}
