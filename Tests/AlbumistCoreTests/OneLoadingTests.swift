import Foundation
import Testing
@testable import AlbumistCore

/// Two pages that load the same thing at once froze the app for good (second check of the passport, 22.12.2026, S1): the start
/// page's globe and the passport opened right after it.
@Suite struct OneLoadingTests {
    @MainActor
    private final class Shelf {
        let loading = OneLoading()
        var has: Set<String> = []
        var loads: [[String]] = []
        var atOnce = 0, mostAtOnce = 0

        func load(_ wanted: [String]) async {
            await loading.load {
                let missing = wanted.filter { !has.contains($0) }
                guard !missing.isEmpty else { return nil }
                return { await self.fetch(missing) }
            }
        }

        private func fetch(_ missing: [String]) async {
            atOnce += 1
            mostAtOnce = max(mostAtOnce, atOnce)
            await Task.detached { try? await Task.sleep(for: .milliseconds(20)) }.value
            loads.append(missing)
            has.formUnion(missing)
            atOnce -= 1
        }
    }

    /// Watched from outside the main thread: there a freeze could not be noticed.
    private func ends(_ work: @escaping @MainActor () async -> Void) async -> Bool {
        let done = Locked(false)
        Task { @MainActor in
            await work()
            done.withLock { $0 = true }
        }
        // A freeze never ends, so the wait may be long; a green test is over at once. 10 s were too few (run 51263926881,
        // 23.12.2026): beside 2,712 other tests on a slow runner the main thread was only busy that long, not stuck.
        let deadline = ContinuousClock.now + .seconds(120)
        while ContinuousClock.now < deadline {
            if done.withLock({ $0 }) { return true }
            try? await Task.sleep(for: .milliseconds(5))
        }
        return done.withLock { $0 }
    }

    @Test("Two, three and ten callers at once: nobody freezes, one loads after the other", arguments: [2, 3, 10])
    func callersAtOnce(_ callers: Int) async {
        let shelf = await Shelf()
        let ended = await ends {
            let all = (0..<callers).map { number in Task { await shelf.load(["IT", number.isMultiple(of: 2) ? "FR" : "JP"]) } }
            for one in all { await one.value }
        }
        #expect(ended, "The main thread is stuck")
        guard ended else { return }
        #expect(await shelf.has == ["IT", "FR", "JP"])
        #expect(await shelf.mostAtOnce == 1)
        // The first brings Italy and France, the next the rest, and nobody loads anything twice.
        #expect(await shelf.loads.flatMap { $0 }.count == 3)
    }

    @Test("A caller who leaves meanwhile stops nobody")
    func aCallerLeaves() async {
        let shelf = await Shelf()
        let ended = await ends {
            let first = Task { await shelf.load(["IT"]) }, second = Task { await shelf.load(["IT", "FR"]) }
            await Task.yield()
            first.cancel()
            await second.value
        }
        #expect(ended, "The main thread is stuck")
        guard ended else { return }
        #expect(await shelf.has.isSuperset(of: ["IT", "FR"]))
    }

    @Test("What is there loads nothing")
    func nothingMissing() async {
        let shelf = await Shelf()
        #expect(await ends {
            await shelf.load(["IT"])
            await shelf.load(["IT"])
        })
        #expect(await shelf.loads == [["IT"]])
    }
}
