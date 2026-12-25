import Foundation
import Testing
@testable import AlbumistCore

/// Two pages that load the same thing at once froze the app for good (second check of the passport, 22.12.2026, S1): the start
/// page's globe and the passport opened right after it.
@Suite(.timeLimit(.minutes(15))) struct OneLoadingTests {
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

    /// Watched from outside the main thread: there a freeze could not be noticed. A frozen main thread answers no more; one that only
    /// has much to do answers late. So its answer counts, not how long the work takes: beside 3,237 other tests that was 10 s on a slow
    /// runner (51263926881, 23.12.2026) and more than 120 s on a Mac (51746908886, 25.12.2026), and nothing was stuck.
    private func ends(_ work: @escaping @MainActor () async -> Void) async -> Bool {
        let done = Locked(false)
        Task { @MainActor in
            await work()
            done.withLock { $0 = true }
        }
        let asked = Locked<ContinuousClock.Instant?>(nil)
        while !done.withLock({ $0 }) {
            if let since = asked.withLock({ $0 }) {
                if ContinuousClock.now - since > .seconds(120) { return false }
            } else {
                asked.withLock { $0 = .now }
                DispatchQueue.main.async { asked.withLock { $0 = nil } }
            }
            // Ended by the time limit: someone waits for ever, with a free main thread.
            do { try await Task.sleep(for: .milliseconds(5)) } catch { return false }
        }
        return true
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
