import Foundation
import Testing
@testable import AlbumistCore

/// The passport's cover and its page wanted the engraving of the same photo at once: it was made twice (Z392 K7).
///
/// The limit only ends a test that waits for ever. It counts the wait for a free thread too: these tests end with the whole run
/// (46 to 94 s in six CI runs of 23.12.2026), so one minute turned them red by chance (run 51294771927).
@Suite(.timeLimit(.minutes(10))) struct MakingOnceTests {
    @MainActor
    private final class Workshop {
        let making = MakingOnce<String, Int>()
        var made: [String] = []

        func picture(_ name: String) async -> Int {
            await making.make(name) {
                await Task.detached { try? await Task.sleep(for: .milliseconds(20)) }.value
                self.made.append(name)
                return self.made.count
            }
        }
    }

    @Test("Ten at once get the one that is made, another picture is made beside it")
    func atOnce() async {
        let workshop = await Workshop()
        let all = (0..<10).map { number in Task { await workshop.picture(number == 9 ? "FR" : "IT") } }
        var got: [Int] = []
        for one in all { got.append(await one.value) }
        #expect(await workshop.made.sorted() == ["FR", "IT"])
        #expect(Set(got.prefix(9)).count == 1 && got[9] != got[0])
    }

    @Test("Whoever comes afterwards has it made anew: nothing is kept here")
    func afterwards() async {
        let workshop = await Workshop()
        #expect(await workshop.picture("IT") == 1)
        #expect(await workshop.picture("IT") == 2)
    }

    @Test("One who leaves takes it from nobody")
    func oneLeaves() async {
        let workshop = await Workshop()
        let first = Task { await workshop.picture("IT") }, second = Task { await workshop.picture("IT") }
        await Task.yield()
        first.cancel()
        #expect(await second.value == 1)
        #expect(await workshop.made == ["IT"])
    }
}
