import Foundation
import Testing
@testable import AlbumistCore

/// Two at a time, the newest first, and nobody who left (`TakeTurns`, A194).
/// The limit only catches a hang: beside the whole suite milliseconds of work waited 132 s for a thread (run 52203680179, Z663).
@Suite("Taking turns", .timeLimit(.minutes(10)))
struct TakeTurnsTests {
    /// Holds the work until the test opens it, and remembers who worked and how many at once.
    private actor Door {
        private(set) var order: [Int] = []
        private(set) var most = 0
        private var inside = 0
        private var open = false
        private var held: [CheckedContinuation<Void, Never>] = []

        func pass(_ name: Int) async {
            order.append(name)
            inside += 1
            most = max(most, inside)
            if !open { await withCheckedContinuation { held.append($0) } }
            inside -= 1
        }

        func openUp() {
            open = true
            for one in held { one.resume() }
            held = []
        }
    }

    private func until(_ done: @Sendable () async -> Bool) async {
        while !(await done()) { await Task.yield() }
    }

    @Test func theNewestWaitingComesNextAndNeverMoreThanAllowed() async {
        let turns = TakeTurns(most: 1), door = Door()
        var tasks: [Task<Int?, Never>] = []
        for name in 0..<4 {
            tasks.append(Task { await turns.run { await door.pass(name); return name } })
            await until { await (name == 0 ? door.order.count == 1 : turns.waitingCount == name) }
        }
        await door.openUp()
        for (name, task) in tasks.enumerated() { #expect(await task.value == name) }
        #expect(await door.order == [0, 3, 2, 1])
        #expect(await door.most == 1)
        // Everyone gone: the next one starts at once.
        #expect(await turns.run { 7 } == 7)
    }

    @Test func whoLeavesWhileWaitingIsNeverStarted() async {
        let turns = TakeTurns(most: 2), door = Door()
        let first = [0, 1].map { name in Task { await turns.run { await door.pass(name); return name } } }
        await until { await door.order.count == 2 }
        let gone = Task { await turns.run { await door.pass(2); return 2 } }
        await until { await turns.waitingCount == 1 }
        gone.cancel()
        #expect(await gone.value == nil)
        #expect(await turns.waitingCount == 0)
        await door.openUp()
        for task in first { _ = await task.value }
        #expect(await door.order.sorted() == [0, 1])
        #expect(await door.most == 2)
    }

    @Test func aScreenfulAllComesThrough() async {
        let turns = TakeTurns(most: 3)
        let sum = await withTaskGroup(of: Int?.self) { group in
            for name in 1...200 { group.addTask { await turns.run { await Task.yield(); return name } } }
            return await group.reduce(0) { $0 + ($1 ?? 0) }
        }
        #expect(sum == 20_100)
        #expect(await turns.waitingCount == 0)
    }
}
