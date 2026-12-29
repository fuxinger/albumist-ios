import Foundation
import Testing
import AlbumistTestSupport

/// What the load test makes of the machine's speed (Z739), in every run, not only where the load test itself runs. A second check found
/// the limit of the self-check at 15 instead of 5 s on nearly every Linux machine: it took "slower than 1" for "a Mac" (28.12.2026).
@Suite("The load test's limits and the speed of the machine")
struct MachinePaceTests {
    @Test(arguments: [(0, 1), (20, 1), (34, 1), (51, 1.5), (68, 2), (500, 2)])
    func theRoomFollowsTheMachineAndEndsAtTwice(measured: Int, pace: Double) {
        #expect(abs(LoadTests.pace(of: .milliseconds(measured)) - pace) < 0.001)
    }

    @Test func theSelfCheckHasItsOwnLimit() {
        #if os(macOS)
        #expect(LoadTests.selfCheckLimit == .seconds(15))
        #else
        #expect(LoadTests.selfCheckLimit == .seconds(5))
        #endif
    }

    /// The pace is a factor of a limit, never a question.
    @Test func noTestAsksThePaceForTheKindOfMachine() throws {
        let folder = URL(filePath: #filePath).deletingLastPathComponent()
        let files = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil).filter { $0.pathExtension == "swift" }
        #expect(files.contains { $0.lastPathComponent == "LoadTests+SelfCheck.swift" })
        for file in files where file.lastPathComponent != "MachinePaceTests.swift" {
            let source = try String(contentsOf: file, encoding: .utf8)
            #expect(source.firstMatch(of: /machinePace\)?\s*(?:[<>=!]=|[<>?])/) == nil, "\(file.lastPathComponent)")
        }
    }
}
