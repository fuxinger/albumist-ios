import Testing
@testable import AlbumistCore

/// Z158: every thread's stack once the main thread has not answered for 10 s (`StallThreads`,
/// `MainThreadWatch.reportThreads`). Frames as `MainThreadWatch.symbol` writes them on the simulator.
@Suite("Stall threads")
struct StallThreadsTests {
    @Test func readAtTheFirstStuckLineAndOnceMoreLaterAtMostThreeTimesALaunch() {
        #expect(!StallThreads.due(waited: 9.9, takenInStall: 0, takenInLaunch: 0))
        #expect(StallThreads.due(waited: 10.0, takenInStall: 0, takenInLaunch: 0))
        // The stuck lines come at 10, 20, 40, 80, 160 s: the second reading at 160 s.
        #expect(!StallThreads.due(waited: 80.0, takenInStall: 1, takenInLaunch: 1))
        #expect(StallThreads.due(waited: 160.0, takenInStall: 1, takenInLaunch: 1))
        #expect(!StallThreads.due(waited: 320.0, takenInStall: 2, takenInLaunch: 2))
        // A new stall of the same launch, but three readings were taken already.
        #expect(StallThreads.due(waited: 10.0, takenInStall: 0, takenInLaunch: 2))
        #expect(!StallThreads.due(waited: 10.0, takenInStall: 0, takenInLaunch: 3))
    }

    @Test func aLineShowsWhatTheThreadWaitsInAndWhereInAlbumist() {
        // Shaped like Z158's main thread (job 148428345360); the frames below the metadata accessor are made up,
        // because its hang line had cut them off.
        let frames = [
            "libsystem_kernel.dylib __ulock_wait2 + 8",
            "libsystem_platform.dylib _os_unfair_lock_lock_slow + 180",
            "libswiftCore.dylib swift::MetadataWaitQueue::Worker::wait() + 64",
            "libswiftCore.dylib swift_getSingletonMetadata + 400",
            "Foundation type metadata accessor for Foundation.Date.FormatStyle.Symbol.Month + 52",
            "SwiftUICore x + 1", "SwiftUICore y + 2", "SwiftUICore z + 3", "SwiftUICore w + 4",
            "Albumist.debug.dylib static Albumist.AnalysisText.finish(_:now:calendar:) + 200",
            "Albumist.debug.dylib Albumist.AnalysisProgressCard.statusLines.getter + 88",
            "Albumist.debug.dylib Albumist.AnalysisProgressCard.body.getter + 12",
            "Albumist.debug.dylib Albumist.HomeView.body.getter + 12",
        ]
        let thread = StallThreads.describe(name: "main", qos: StallThreads.qosName(0x21), state: StallThreads.stateName(3),
                                           cpuPercent: 0)
        let line = StallThreads.line(index: 1, of: 24, thread: thread, frames: frames)
        #expect(line == "UI_STALL_THREAD 1/24 'main' qos user-interactive waiting cpu 0.0 %: libsystem_kernel.dylib __ulock_wait2"
            + " | libsystem_platform.dylib _os_unfair_lock_lock_slow | libswiftCore.dylib swift::MetadataWaitQueue::Worker::wait()"
            + " | libswiftCore.dylib swift_getSingletonMetadata"
            + " | Foundation type metadata accessor for Foundation.Date.FormatStyle.Symbol.Month"
            + " | SwiftUICore x | SwiftUICore y | SwiftUICore z | …"
            + " | Albumist.debug.dylib static Albumist.AnalysisText.finish(_:now:calendar:)"
            + " | Albumist.debug.dylib Albumist.AnalysisProgressCard.statusLines.getter"
            + " | Albumist.debug.dylib Albumist.AnalysisProgressCard.body.getter")
    }

    @Test func aThreadWithoutANameOrFramesStillHasALine() {
        let thread = StallThreads.describe(name: "", qos: StallThreads.qosName(0x09), state: StallThreads.stateName(1),
                                           cpuPercent: 97.25)
        #expect(StallThreads.line(index: 3, of: 3, thread: thread, frames: [])
            == "UI_STALL_THREAD 3/3 - qos background running cpu 97.3 %: no frames")
        #expect(StallThreads.head(waited: 10.04, since: "16:11:15.2", threads: 24)
            == "UI_STALL_THREADS after 10.0 s of the stall from 16:11:15.2 UTC: 24 threads besides the watch")
        #expect(StallThreads.qosName(0x19) == "user-initiated" && StallThreads.qosName(0x15) == "default")
        #expect(StallThreads.qosName(0x11) == "utility" && StallThreads.qosName(0) == "unspecified")
        #expect(StallThreads.qosName(0x30) == "0x30" && StallThreads.stateName(9) == "state 9")
    }

    @Test func aLineStaysShortEnoughForTheSystemLog() {
        let long = (1...12).map { "Albumist.debug.dylib Albumist.SomeVeryLongTypeName\($0).someEvenLongerMethodName(with:many:labels:) + 4" }
        let line = StallThreads.line(index: 1, of: 1, thread: "'x' qos default running cpu 1.0 %", frames: long)
        #expect(line.count == StallThreads.lineLimit)
        #expect(line.hasSuffix("…"))
    }

    @Test func onlyAlbumistsFramesFollowTheDeepestOnes() {
        let frames = (1...8).map { "libsystem_kernel.dylib f\($0) + 1" } + ["UIKitCore a + 1", "Albumist main + 4"]
        // `main` is the entry point at the bottom of every main-thread stack, not Albumist's work.
        #expect(StallThreads.shown(frames) == (1...8).map { "libsystem_kernel.dylib f\($0)" })
    }

    /// Z12 (job 148277308090): the start's step "derived" took 45 s after a relaunch with the main thread free. A
    /// step of the start that runs 10 s gets a reading of its own, said as such; none once the start is over.
    @Test func aLongStartStepIsReadAndSaidAsSuch() {
        #expect(StallThreads.startStepAfter == 10)
        #expect(StallThreads.watchesStart(after: "finalize") && StallThreads.watchesStart(after: "derived-albums"))
        #expect(StallThreads.watchesStart(after: "begin"))
        #expect(!StallThreads.watchesStart(after: "ready") && !StallThreads.watchesStart(after: "failed"))
        #expect(!StallThreads.startStepDue(since: 100, now: 109.9, taken: false))
        #expect(StallThreads.startStepDue(since: 100, now: 110, taken: false))
        #expect(!StallThreads.startStepDue(since: 100, now: 160, taken: true), "one reading a launch")
        let head = StallThreads.startHead(after: "derived-albums", waited: 10.04, since: "12:33:17.6", threads: 22)
        #expect(head == "UI_STALL_THREADS after 10.0 s of the start step after derived-albums from 12:33:17.6 UTC: 22 threads besides the reader")
        #expect(head.hasPrefix("UI_STALL_THREADS ") && head.count < StallThreads.lineLimit)
    }
}
