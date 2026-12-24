import Foundation
import Testing
@testable import AlbumistCore

/// Work that holds its thread takes none of Swift's shared pool, and the wait beside it ends on time (A180, Mac proof 51508520759:
/// a tap waited 2.5 s instead of one, because Apple's Vision held every thread the timer could have woken on).
///
/// Beside the other tests a task may get its first thread only after a minute (62 s in CI, 24.12.2026). So nothing here counts how soon the
/// work begins or the test goes on, only what the wait's own thread sees.
@Suite("Threads of its own")
struct OwnThreadsTests {
    @Test("The wait ends on time although the work holds more threads than the device has cores")
    func theWaitEndsOnTime() async {
        let threads = OwnThreads(label: "test")
        let (told, took) = await threads.wait {
            let start = ContinuousClock.now
            let told = await threads.told(by: start + .milliseconds(200)) { (tell: @escaping @Sendable (Int) -> Void) in
                tell(0)
                await withTaskGroup(of: Void.self) { group in
                    for number in 1...(ProcessInfo.processInfo.activeProcessorCount * 2) {
                        group.addTask {
                            Self.holdTheThread(for: 4)
                            tell(number)
                        }
                    }
                }
            }
            return (told, ContinuousClock.now - start)
        }
        #expect(told.allSatisfy { $0 == 0 }, "nothing of what came later")
        #expect(took < .seconds(2))
    }

    @Test("The work and its child tasks run on threads of their own, the wait on another: none of them on the shared pool")
    func nothingRunsOnTheSharedPool() async {
        let threads = OwnThreads(label: "test")
        #expect(!threads.isWorking && !threads.isWaiting)
        let waited = await threads.wait {
            let before = threads.isWaiting
            let own = await threads.told(by: .now + .seconds(600)) { tell in
                tell(threads.isWorking)
                await withTaskGroup(of: Void.self) { group in
                    for _ in 0..<8 {
                        group.addTask {
                            tell(threads.isWorking)
                            await Task.yield()
                            tell(threads.isWorking)
                        }
                    }
                }
            }
            return (before: before, own: own, after: threads.isWaiting)
        }
        #expect(waited.before && waited.after)
        #expect(waited.own == Array(repeating: true, count: 17))
    }

    @Test("Work that is done sooner is not waited for until the end")
    func doneSooner() async {
        let end = ContinuousClock.now + .seconds(600)
        let told = await OwnThreads(label: "test").told(by: end) { tell in
            for number in 1...3 { tell(number) }
        }
        #expect(told == [1, 2, 3])
        #expect(ContinuousClock.now < end)
    }

    @Test("At the end the work is told to stop, also when the end has passed already")
    func theWorkIsCancelled() async {
        for end in [ContinuousClock.now + .milliseconds(50), .now - .seconds(1)] {
            let (stopped, stop) = AsyncStream.makeStream(of: Bool.self)
            let told: [Int] = await OwnThreads(label: "test").told(by: end) { _ in
                try? await Task.sleep(for: .seconds(600))
                stop.yield(Task.isCancelled)
                stop.finish()
            }
            #expect(told.isEmpty)
            #expect(await stopped.first { _ in true } == true)
        }
    }

    /// As a call into Vision does: the thread is held, not given back as `Task.sleep` would.
    private static func holdTheThread(for seconds: TimeInterval) { Thread.sleep(forTimeInterval: seconds) }
}
