import Darwin
import Foundation
import AlbumistCore

#if DEBUG
// MARK: Every thread's stack in a stall (Z158)

/// Every thread's stack when the main thread stalls (Z158) or a step of the start runs long (Z12), read by the watch.
/// A stall is read at 10 s and again from 150 s, a start step once a launch after 10 s.
/// In UI run 48337978925 the main thread stood 53 minutes in a type metadata accessor of Foundation, and only its
/// own stack was known. Apple's `sample` from the Mac read no stack on GitHub's Macs (Mac proofs 48411928218 and
/// 48432122568), so the watch reads every thread itself once the main thread has not answered for 10 s, and once
/// more from 150 s on (`StallThreads.due`): `UI_STALL_THREADS` and one `UI_STALL_THREAD` line per thread with its
/// name, quality of service, run state, processor use and deepest frames (`StallThreads.line`). DEBUG builds of UI
/// runs only; `ui_tests.py` echoes the lines from the system log while the pass runs (`StallThreadEcho`), and the
/// test prints them from the runner's file too (`UITestStalls.report`, Z107: the system log lost a whole reading).
extension MainThreadWatch {
    /// One thread as read: its name, quality of service and run state before it was suspended, its return
    /// addresses (the deepest first) while it was.
    struct ThreadReading: Sendable {
        let isMain: Bool
        let name: String
        let qos: String
        let state: String
        let cpuPercent: Double
        let addresses: [UInt]
    }

    /// Reads the threads on the watch thread now and names their frames on `threadNaming` (`dladdr` and demangling
    /// are slow when cold), so the watch keeps its tick.
    func reportThreads(waited: Double, since: Double) {
        let readings = readThreads()
        reportReadings(readings, head: StallThreads.head(waited: waited, since: Self.clock(since), threads: readings.count))
    }

    /// Z12 (job 148277308090): after a relaunch the start's step "derived" took 45 s with the main thread free, and
    /// nothing said what it waited for. A step of the start that runs `StallThreads.startStepAfter` s without the
    /// next one gets one reading of every thread, once a launch, on the watch thread as the stall's
    /// (`noteStartStep` notes when each step began).
    func watchStart(now: Double) {
        guard let step = Self.startSteps.due(now: now) else { return }
        let readings = readThreads()
        reportReadings(readings, head: StallThreads.startHead(after: step.after, waited: now - step.since,
                                                              since: Self.clock(step.since), threads: readings.count))
    }

    /// The step of the start that runs now (`StartStepWatch`).
    static let startSteps = StartStepWatch()

    /// Where the threads of a reading are named and written; serial, so the lines keep their order. Not `hangNaming`
    /// (Z107, UI run 48946434811, job 150543733968): there the naming of a hang never ended in one launch (no
    /// `UI_MAIN_HANG` line after its 2.7 s stall, the only one of 26 launches), and the reading of its start step
    /// that ran 28 s waited behind it and never came.
    static let threadNaming = DispatchQueue(label: "app.albumist.uitest.thread-naming", qos: .utility)

    /// The reading into the runner's file first ("! " lines, `UI_FACT UI_STALL_THREAD…` in the test's log), then into
    /// the system log as before. The head at once, from the watch thread: it needs no names, so the file says that a
    /// reading was taken even when naming its frames stalls. Z107: in that launch the lines through the file (the
    /// start's steps, the stall, the main thread's stack) came, those through the system log did not; the main thread's
    /// stack showed it waiting in the log's own sending (`_os_log_impl` > `_os_activity_stream_reflect` > `mach_msg`).
    private func reportReadings(_ readings: [ThreadReading], head: String) {
        writeLine("! " + head + "\n")
        Self.threadNaming.async { [self] in
            let lines = readings.enumerated().map { index, reading in
                let frames = reading.addresses.enumerated().map { Self.symbol($0.element, isReturnAddress: $0.offset > 0) }
                let thread = StallThreads.describe(name: reading.isMain ? "main" : reading.name, qos: reading.qos,
                                                   state: reading.state, cpuPercent: reading.cpuPercent)
                return StallThreads.line(index: index + 1, of: readings.count, thread: thread, frames: frames)
            }
            for line in lines { writeLine("! " + line + "\n") }
            report(head)
            for line in lines { report(line) }
        }
    }

    /// Every thread but the watch's own, the main thread first. A thread's name, quality of service and stack
    /// bounds are read before it is suspended (`pthread_from_mach_thread_np` and `pthread_getname_np` take
    /// libpthread's list lock, which a suspended thread may hold); while it is suspended only its registers and
    /// stack are read, into `frameBuffer`, without allocating (it may hold the allocator's lock).
    func readThreads() -> [ThreadReading] {
        // The task's port is a C global that Swift 6 lets only a @preconcurrency import of Darwin read (ThreadPorts).
        let ports = ThreadPorts.all()
        let watch = mach_thread_self()
        defer { ThreadPorts.release(ports + [watch]) }
        var readings: [ThreadReading] = []
        for port in ports where port != watch {
            var name = ""
            var qos = "unknown"
            var low: UInt = 0
            var high: UInt = 0
            if let thread = pthread_from_mach_thread_np(port) {
                name = Self.name(of: thread)
                var qosClass = QOS_CLASS_UNSPECIFIED
                var relative: Int32 = 0
                if pthread_get_qos_class_np(thread, &qosClass, &relative) == 0 { qos = StallThreads.qosName(qosClass.rawValue) }
                high = UInt(bitPattern: pthread_get_stackaddr_np(thread))
                let size = UInt(pthread_get_stacksize_np(thread))
                low = high > size ? high - size : 0
            }
            let info = Self.basicInfo(port)
            let addresses = readFrames(of: port, low: low, high: high)
            readings.append(ThreadReading(isMain: port == mainPort, name: name, qos: qos,
                                          state: StallThreads.stateName(info.run_state),
                                          cpuPercent: Double(info.cpu_usage) * 100 / Double(TH_USAGE_SCALE), addresses: addresses))
        }
        return readings.filter(\.isMain) + readings.filter { !$0.isMain }
    }

    /// The thread's return addresses, the deepest first, read while it is suspended: the program counter, the
    /// link register, then the frame records ([previous frame pointer, return address]) between `low` and `high`
    /// (only the first two when its stack is unknown).
    private func readFrames(of port: thread_act_t, low: UInt, high: UInt) -> [UInt] {
        guard thread_suspend(port) == KERN_SUCCESS else { return [] }
        var count = 0
        var fp: UInt = 0
        #if arch(arm64)
        var state = arm_thread_state64_t()
        var stateCount = mach_msg_type_number_t(MemoryLayout<arm_thread_state64_t>.size / MemoryLayout<natural_t>.size)
        let result = withUnsafeMutablePointer(to: &state) { pointer in
            pointer.withMemoryRebound(to: natural_t.self, capacity: Int(stateCount)) {
                thread_get_state(port, thread_state_flavor_t(6) /* ARM_THREAD_STATE64 */, $0, &stateCount)
            }
        }
        if result == KERN_SUCCESS {
            frameBuffer[0] = Self.strip(UInt(state.__pc))
            frameBuffer[1] = Self.strip(UInt(state.__lr))
            count = 2
            fp = UInt(state.__fp)
        }
        #elseif arch(x86_64)
        var state = x86_thread_state64_t()
        var stateCount = mach_msg_type_number_t(MemoryLayout<x86_thread_state64_t>.size / MemoryLayout<natural_t>.size)
        let result = withUnsafeMutablePointer(to: &state) { pointer in
            pointer.withMemoryRebound(to: natural_t.self, capacity: Int(stateCount)) {
                thread_get_state(port, thread_state_flavor_t(4) /* x86_THREAD_STATE64 */, $0, &stateCount)
            }
        }
        if result == KERN_SUCCESS {
            frameBuffer[0] = UInt(state.__rip)
            count = 1
            fp = UInt(state.__rbp)
        }
        #endif
        while count > 0, count < Self.maxFrames, fp >= low, fp + 16 <= high, fp % 8 == 0 {
            guard let record = UnsafePointer<UInt>(bitPattern: fp) else { break }
            let next = record[0]
            let returnAddress = Self.strip(record[1])
            if returnAddress == 0 { break }
            frameBuffer[count] = returnAddress
            count += 1
            if next <= fp { break }
            fp = next
        }
        thread_resume(port)
        return Array(UnsafeBufferPointer(start: frameBuffer, count: count))
    }

    /// Run state and processor use (`thread_basic_info`); zero when Mach does not say.
    private static func basicInfo(_ port: thread_act_t) -> thread_basic_info {
        var info = thread_basic_info()
        var count = mach_msg_type_number_t(MemoryLayout<thread_basic_info>.size / MemoryLayout<natural_t>.size)
        let result = withUnsafeMutablePointer(to: &info) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                thread_info(port, thread_flavor_t(THREAD_BASIC_INFO), $0, &count)
            }
        }
        return result == KERN_SUCCESS ? info : thread_basic_info()
    }

    /// The thread's name ("Albumist stall proof", "com.apple.uikit.eventfetch-thread"), empty without one.
    private static func name(of thread: pthread_t) -> String {
        var buffer = [CChar](repeating: 0, count: 64)
        guard pthread_getname_np(thread, &buffer, buffer.count) == 0 else { return "" }
        return buffer.withUnsafeBufferPointer { $0.baseAddress.map { String(cString: $0) } ?? "" }
    }
}

/// The step of the app's start that runs now, as `MainThreadWatch.noteStartStep` notes each one (Z12): the step it
/// follows and since when, until the start is over; read once a launch (`StallThreads.startStepDue`).
final class StartStepWatch: @unchecked Sendable {
    private let lock = NSLock()
    private var running: (after: String, since: Double)?
    private var taken = false

    func noted(_ step: String, at time: Double) {
        lock.lock()
        defer { lock.unlock() }
        running = StallThreads.watchesStart(after: step) ? (step, time) : nil
    }

    /// The step to read for, once it has run long enough; then none for the rest of the launch.
    func due(now: Double) -> (after: String, since: Double)? {
        lock.lock()
        defer { lock.unlock() }
        guard let running, StallThreads.startStepDue(since: running.since, now: now, taken: taken) else { return nil }
        taken = true
        return running
    }
}
#endif
