import Foundation

/// When iOS moved the app between active, inactive and background, as the app saw it. Plain
/// Foundation, so SwiftPM also builds it on Linux (target `AlbumistUITestLogic`, tests in
/// `UITestLifecycleTests`).
///
/// Why: in every full UI run since 18.11. the first Home press of a launch left the app in the
/// foreground (state 4 after 8 s) and the second worked within 1.4 s (docs/IMPROVEMENTS.md,
/// "Home-Druck kommt nicht an"); a system alert in front was ruled out on 21.11. Whether the
/// first press reached the app at all (it resigned active and came back: a gesture that iOS
/// cancelled) or never arrived (nothing until the second press) tells the app from the
/// simulator. The app (`MainThreadWatch`, with `-AlbumistUITestWatchMainLog`) writes each change
/// as "^ <seconds since 1970> <event>" into the runner's file; `UITestStalls.report` prints it
/// next to the test's `UI_FACT clock … Home press` line.
enum UITestLifecycle {
    /// The events the app writes: UIApplication's willResignActive, didEnterBackground,
    /// willEnterForeground and didBecomeActive.
    static let events: Set<String> = ["resign-active", "background", "foreground", "active"]

    /// The line the app writes for `event` at `seconds` since 1970.
    static func line(_ event: String, at seconds: Double) -> String {
        "^ " + String(format: "%.1f", seconds) + " " + event + "\n"
    }

    /// `UI_FACT app lifecycle background at 03:43:07.4 UTC` for such a line, nil for any other.
    static func fact(_ line: Substring) -> String? {
        let parts = line.split(separator: " ")
        guard parts.count == 3, parts[0] == "^", let seconds = Double(parts[1]), events.contains(String(parts[2])) else {
            return nil
        }
        return "UI_FACT app lifecycle \(parts[2]) at \(clock(seconds)) UTC"
    }

    /// The steps of the app's start the app writes (`MainThreadWatch.noteStartStep`, `AppModel.load`), with
    /// the parts of "derived" (`AppModel.refreshDerived`: the album check, the matches, the plans; Z12).
    static let loadSteps: Set<String> = ["begin", "store", "restore", "settings-map", "pipeline", "finalize",
                                         "derived-albums", "derived-matches", "derived-plans", "derived", "ready", "failed"]

    /// The demo library's steps the app writes the same way (`DemoLibrary.seed`,
    /// `AnalysedLibraryCheck.run`): every photo written, the check of the analysed library begun,
    /// the photos it fetched ("demo-check-fetched-747"), each hundredth photo it read with its file
    /// name ("demo-check-read-200"), its result ("demo-check-ok", or "demo-check-refused" just before
    /// the refusal ends the app); in the other launches with the analysed library the photos at the
    /// table's capture dates ("demo-count-240-of-240", `AnalysedLibraryCheck.count`). BEFUNDE Z44: the
    /// seed of night run 46722226192 showed "Beispielfotos werden angelegt" for 600 s, and the log did
    /// not say which of its steps took the time.
    static let demoSteps: Set<String> = ["demo-written", "demo-check-begin", "demo-check-ok", "demo-check-refused"]

    /// A step of `demoSteps`, "demo-check-fetched-<count>" (0 or more), "demo-check-read-<count>"
    /// (above 0) or "demo-count-<photos>-of-<entries>" (photos 0 or more, entries above 0).
    static func isDemoStep(_ step: String) -> Bool {
        if demoSteps.contains(step) { return true }
        if step.hasPrefix("demo-count-") {
            let numbers = step.dropFirst("demo-count-".count).components(separatedBy: "-of-")
            guard numbers.count == 2, number(numbers[0]) != nil, let entries = number(numbers[1]) else { return false }
            return entries >= 1
        }
        for (prefix, least) in [("demo-check-fetched-", 0), ("demo-check-read-", 1)] where step.hasPrefix(prefix) {
            guard let count = number(String(step.dropFirst(prefix.count))) else { return false }
            return count >= least
        }
        return false
    }

    /// Only ASCII digits, as the app writes them.
    private static func number(_ digits: String) -> Int? {
        guard !digits.isEmpty, digits.allSatisfy(\.isASCII), digits.allSatisfy(\.isNumber) else { return nil }
        return Int(digits)
    }

    /// The result of the check of the demo library (`AnalysedLibraryCheck.run`) in the launch whose
    /// watch file is `text`: true for a line "~ <seconds since 1970> demo-check-ok", false for one
    /// with "demo-check-refused" (written just before the refusal ends the app), nil while neither is
    /// there. Once per run (A100 1a), the test that asks for the check fails without "ok": a check
    /// that never ran is no check that passed. Second review of 1a-1c, K2: the line "demo-check-end"
    /// came before a refusal, and the log said OK before the test failed at another step.
    static func demoCheckResult(_ text: String) -> Bool? {
        for line in text.split(separator: "\n") {
            let parts = line.split(separator: " ")
            guard parts.count == 3, parts[0] == "~", Double(parts[1]) != nil else { continue }
            if parts[2] == "demo-check-refused" { return false }
            if parts[2] == "demo-check-ok" { return true }
        }
        return nil
    }

    /// `UI_FACT app load derived at 03:43:07.4 UTC, cpu 3.42 s` for a line "~ <seconds since 1970> <step>
    /// <CPU seconds>" of the app's start (the CPU seconds of the process so far; without them, as
    /// before Z12, the line ends after "UTC"), `UI_FACT app demo-written at 03:43:07.4 UTC` for one of the
    /// demo library, nil for any other: where the app's start (device test03, UI runs 46194213066 and
    /// 48290667486) and the demo library (BEFUNDE Z44) spent their time, and whether the app worked or
    /// waited in a step (its CPU seconds against its clock).
    static func loadFact(_ line: Substring) -> String? {
        let parts = line.split(separator: " ")
        guard parts.count == 3 || parts.count == 4, parts[0] == "~", let seconds = Double(parts[1]) else { return nil }
        let step = String(parts[2])
        if loadSteps.contains(step) {
            guard parts.count == 4 else { return "UI_FACT app load \(step) at \(clock(seconds)) UTC" }
            guard let cpu = cpuSeconds(parts[3]) else { return nil }
            return "UI_FACT app load \(step) at \(clock(seconds)) UTC, cpu \(cpu) s"
        }
        if parts.count == 3, isDemoStep(step) { return "UI_FACT app \(step) at \(clock(seconds)) UTC" }
        return nil
    }

    /// The CPU seconds as the app writes them ("%.2f": digits, a point, two digits), else nil.
    private static func cpuSeconds(_ text: Substring) -> Substring? {
        let pieces = text.split(separator: ".", omittingEmptySubsequences: false)
        guard pieces.count == 2, !pieces[0].isEmpty, pieces[1].count == 2,
              pieces.allSatisfy({ $0.allSatisfy { $0.isASCII && $0.isNumber } }) else { return nil }
        return text
    }

    /// When the app last entered the background at or after `since` (seconds since 1970), from the
    /// watch file's `text`; nil when it has not, or came back to the foreground since. In UI run
    /// 44880878362 (device test03) the first Home press reached the app (background 1.1 s after
    /// it) while XCTest still read the app in the foreground 8 s later: the app's own line is the
    /// earlier and surer answer (`UITestWait.toBackground`).
    static func inBackground(_ text: String, since: Double) -> Double? {
        var entered: Double?
        for line in text.split(separator: "\n") {
            let parts = line.split(separator: " ")
            guard parts.count == 3, parts[0] == "^", let seconds = Double(parts[1]), seconds >= since - 0.05 else { continue }
            switch parts[2] {
            case "background": entered = seconds
            case "foreground", "active": entered = nil
            default: break
            }
        }
        return entered
    }

    /// When the app last became active at or after `since` (seconds since 1970), from the watch
    /// file's `text`; nil when it has not, or went to the background again since. In UI run
    /// 45552393361 (device test03) the app was back at 05:53:49.5 UTC, a second after the test
    /// brought it to the front, while XCTest read state 3 (running in the background) for 15 s
    /// more and the test brought it to the front a second time (`UITestWait.toForeground`).
    static func inForeground(_ text: String, since: Double) -> Double? {
        var active: Double?
        for line in text.split(separator: "\n") {
            let parts = line.split(separator: " ")
            guard parts.count == 3, parts[0] == "^", let seconds = Double(parts[1]), seconds >= since - 0.05 else { continue }
            switch parts[2] {
            case "active": active = seconds
            case "resign-active", "background": active = nil
            default: break
            }
        }
        return active
    }

    /// "HH:MM:SS.s" (UTC) of seconds since 1970, the clock of `UITestOnboarding.clock`.
    static func clock(_ seconds: Double) -> String {
        let day = seconds.truncatingRemainder(dividingBy: 86_400)
        return String(format: "%02d:%02d:%04.1f", Int(day / 3600), Int(day.truncatingRemainder(dividingBy: 3600) / 60),
                      day.truncatingRemainder(dividingBy: 60))
    }
}
