/// Every thread's stack once the app's main thread has not answered for 10 s (Z158): in UI run 48337978925 the
/// main thread stood 53 minutes in a type metadata accessor of Foundation, and only its own stack was known, so
/// nothing said what it waited for. Apple's `sample` of the app from the Mac read no stack on GitHub's Macs (an
/// empty call graph with and without `sudo`, Mac proofs 48411928218 and 48432122568, 9./10.12.2026), so the hang
/// watch of the app reads the threads itself (`MainThreadWatch.reportThreads`, DEBUG and UI runs only). This says
/// when and what a line shows; pure, so it is tested on Linux (`StallThreadsTests`).
public enum StallThreads {
    /// The second reading of the same stall, to see whether anything moved.
    public static let againAfter = 150.0
    /// Readings in one launch of the app at most (a few dozen lines each).
    public static let perLaunch = 3
    /// The deepest frames of a thread (what it waits in) and the app's own frames above them (where in Albumist).
    public static let deepestFrames = 8
    public static let ownFrames = 3

    /// At the stall's first "has not answered" line (10 s) and once more from `againAfter` s on.
    public static func due(waited: Double, takenInStall: Int, takenInLaunch: Int) -> Bool {
        guard takenInLaunch < perLaunch, waited >= 10 else { return false }
        return takenInStall == 0 || (takenInStall == 1 && waited >= againAfter)
    }

    /// The frames of one thread's line (`frames` deepest first, as `MainThreadWatch.symbol` names them): the
    /// deepest `deepestFrames`, then "…" and up to `ownFrames` of Albumist's frames above them; without offsets
    /// and at most about 100 characters each.
    public static func shown(_ frames: [String]) -> [String] {
        let deepest = frames.prefix(deepestFrames).map(short)
        let own = frames.dropFirst(deepestFrames).filter(HangKind.isAppFrame).prefix(ownFrames).map(short)
        return own.isEmpty ? deepest : deepest + ["…"] + own
    }

    /// "UI_STALL_THREADS after 10.0 s of the stall from 16:11:15.2 UTC: 24 threads besides the watch"
    public static func head(waited: Double, since: String, threads: Int) -> String {
        "UI_STALL_THREADS after \(seconds(waited)) s of the stall from \(since) UTC: \(threads) threads besides the watch"
    }

    /// A step of the app's start that has run this long without the next one gets one reading of every thread, once
    /// a launch (Z12: after a relaunch the step "derived" took 45 s with the main thread free, job 148277308090, and
    /// nothing said what it waited for; `MainThreadWatch.watchStartStep`).
    public static let startStepAfter = 10.0

    /// Whether a start step that began at `since` is read at `now`: once it has run `startStepAfter` s, and only
    /// one reading a launch (`taken`).
    public static func startStepDue(since: Double, now: Double, taken: Bool) -> Bool {
        !taken && now - since >= startStepAfter
    }

    /// Whether the start goes on after `step` (`AppModel.load`): not once it is "ready" or "failed".
    public static func watchesStart(after step: String) -> Bool {
        step != "ready" && step != "failed"
    }

    /// "UI_STALL_THREADS after 10.0 s of the start step after derived-albums from 12:33:17.6 UTC: 22 threads besides
    /// the reader": a reading because a step of the start ran long, with the main thread free or not.
    public static func startHead(after step: String, waited: Double, since: String, threads: Int) -> String {
        "UI_STALL_THREADS after \(seconds(waited)) s of the start step after \(step) from \(since) UTC: \(threads) threads besides the reader"
    }

    /// "'Albumist stall proof' qos user-initiated waiting cpu 0.0 %" (`main` for the main thread, `-` for a thread
    /// without a name).
    public static func describe(name: String, qos: String, state: String, cpuPercent: Double) -> String {
        "\(name.isEmpty ? "-" : "'\(name)'") qos \(qos) \(state) cpu \(seconds(cpuPercent)) %"
    }

    /// "UI_STALL_THREAD 2/24 <describe>: frame | frame"; at most `lineLimit` characters, so the system log keeps
    /// it whole.
    public static func line(index: Int, of count: Int, thread: String, frames: [String]) -> String {
        let stack = frames.isEmpty ? "no frames" : shown(frames).joined(separator: " | ")
        let text = "UI_STALL_THREAD \(index)/\(count) \(thread): \(stack)"
        return text.count > lineLimit ? String(text.prefix(lineLimit - 1)) + "…" : text
    }

    public static let lineLimit = 1000

    /// Mach's run state of a thread (`thread_basic_info.run_state`).
    public static func stateName(_ runState: Int32) -> String {
        switch runState {
        case 1: "running"
        case 2: "stopped"
        case 3: "waiting"
        case 4: "uninterruptible"
        case 5: "halted"
        default: "state \(runState)"
        }
    }

    /// A thread's quality of service (`qos_class_t`, from `pthread_get_qos_class_np`).
    public static func qosName(_ raw: UInt32) -> String {
        switch raw {
        case 0x21: "user-interactive"
        case 0x19: "user-initiated"
        case 0x15: "default"
        case 0x11: "utility"
        case 0x09: "background"
        case 0x00: "unspecified"
        default: "0x\(String(raw, radix: 16))"
        }
    }

    private static func short(_ frame: String) -> String {
        HangKind.shortSymbol(HangKind.withoutOffset(frame), limit: 100)
    }

    private static func seconds(_ value: Double) -> String {
        let tenths = Int((value * 10).rounded())
        return "\(tenths / 10).\(abs(tenths % 10))"
    }
}
