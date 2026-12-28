import Foundation
import Testing
@testable import AlbumistEngine

/// A crash in the diagnostic report of Fuchs' own builds: when, which build, what kind and where in the program (the crash of 28.12.2026).
@Suite("Crashes in the diagnostic report")
struct EnergyMetricsCrashTests {
    /// As `MXCallStackTree.jsonRepresentation()` writes it: the thread that crashed is not the first one, and each call holds the one that made it.
    static let tree = Data("""
        {"callStackPerThread":true,"callStacks":[
          {"threadAttributed":false,"callStackRootFrames":[{"binaryUUID":"0","offsetIntoBinaryTextSegment":7,"sampleCount":1,
            "binaryName":"libsystem_kernel.dylib","address":4300}]},
          {"threadAttributed":true,"callStackRootFrames":[{"binaryUUID":"1","offsetIntoBinaryTextSegment":4300,"sampleCount":1,
            "binaryName":"libsystem_kernel.dylib","address":11,"subFrames":[{"binaryUUID":"2","offsetIntoBinaryTextSegment":2097152,
            "binaryName":"/private/var/containers/Bundle/Application/1234/Albumist.app/Albumist","address":12,"subFrames":[{"address":13}]}]}]}]}
        """.utf8)

    @Test func aCrashSaysWhereItWas() throws {
        let calls = CrashCalls.read(Self.tree)
        // Never the path of the app, and a call without a name is no reason to say nothing.
        #expect(calls == ["libsystem_kernel.dylib+4300", "Albumist+2097152", "?+0"])
        var log = EnergyMetricsLog()
        log.add(EnergyMetricsLog.Crash(date: Date(timeIntervalSince1970: 1_798_482_204), build: "133", kind: "EXC_CRASH SIGABRT", calls: calls))
        #expect(log.reportLines == ["crash 2026-12-28T18:23:24Z build 133 EXC_CRASH SIGABRT: libsystem_kernel.dylib+4300, Albumist+2097152, ?+0"])
        let again = try JSONDecoder().decode(EnergyMetricsLog.self, from: JSONEncoder().encode(log))
        #expect(again == log)
    }

    @Test func theLastThreeCrashesStayEachOnce() {
        var log = EnergyMetricsLog()
        func crash(_ day: Int) -> EnergyMetricsLog.Crash {
            .init(date: Date(timeIntervalSince1970: Double(day) * 86_400), build: nil, kind: "unknown", calls: [])
        }
        for day in [4, 1, 3, 4, 2, 4] { log.add(crash(day)) }
        #expect(log.crashes == [crash(2), crash(3), crash(4)])
        #expect(log.reportLines.last == "crash 1970-01-05T00:00:00Z build ? unknown: no calls told")
    }

    /// An endless recursion is thousands of calls deep; nonsense is no call at all. Neither ends the app.
    @Test(arguments: [60, 200, 20_000]) func aTreeWithoutEndOrSenseEndsTheReading(deep: Int) {
        let frames = String(repeating: #"{"binaryName":"A","offsetIntoBinaryTextSegment":1,"subFrames":["#, count: deep)
            + #"{"binaryName":"B"}"# + String(repeating: "]}", count: deep)
        let calls = CrashCalls.read(Data(#"{"callStacks":[{"callStackRootFrames":[\#(frames)]}]}"#.utf8))
        #expect(calls.count == (deep > 1_000 ? 0 : CrashCalls.kept) && !calls.contains("B+0"), "\(calls.count)")
        for text in ["", "{}", "[]", #"{"callStacks":[]}"#, #"{"callStacks":[{"callStackRootFrames":[]}]}"#] {
            #expect(CrashCalls.read(Data(text.utf8)) == [], "\(text)")
        }
    }
}
