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

    /// The steps of the app's start the app writes (`MainThreadWatch.noteLoadStep`, `AppModel.load`).
    static let loadSteps: Set<String> = ["begin", "store", "restore", "settings-map", "pipeline", "finalize", "derived", "ready", "failed"]

    /// The demo library's steps the app writes the same way (`DemoLibrary.seed`,
    /// `AnalysedLibraryCheck.run`): every photo written, the check of the analysed library begun,
    /// the photos it fetched ("demo-check-fetched-747"), each hundredth photo it read with its file
    /// name ("demo-check-read-200"), the check ended. BEFUNDE Z44: the seed of night run
    /// 46722226192 showed "Beispielfotos werden angelegt" for 600 s, and the log did not say which
    /// of its steps took the time.
    static let demoSteps: Set<String> = ["demo-written", "demo-check-begin", "demo-check-end"]

    /// A step of `demoSteps`, "demo-check-fetched-<count>" (0 or more) or "demo-check-read-<count>"
    /// (above 0).
    static func isDemoStep(_ step: String) -> Bool {
        if demoSteps.contains(step) { return true }
        for (prefix, least) in [("demo-check-fetched-", 0), ("demo-check-read-", 1)] where step.hasPrefix(prefix) {
            let digits = step.dropFirst(prefix.count)
            guard !digits.isEmpty, digits.allSatisfy(\.isASCII), digits.allSatisfy(\.isNumber), let count = Int(digits) else { return false }
            return count >= least
        }
        return false
    }

    /// The check of the demo library (`AnalysedLibraryCheck`) ended in the launch whose watch file
    /// is `text`: a line "~ <seconds since 1970> demo-check-end". Once per run (A100 1a), the test
    /// that asks for the check fails without it: a check that never ran is no check that passed.
    static func demoCheckEnded(_ text: String) -> Bool {
        text.split(separator: "\n").contains { line in
            let parts = line.split(separator: " ")
            return parts.count == 3 && parts[0] == "~" && Double(parts[1]) != nil && parts[2] == "demo-check-end"
        }
    }

    /// `UI_FACT app load derived at 03:43:07.4 UTC` for a line "~ <seconds since 1970> <step>" of
    /// the app's start, `UI_FACT app demo-written at 03:43:07.4 UTC` for one of the demo library,
    /// nil for any other: where the app's start (device test03, UI run 46194213066) and the demo
    /// library (BEFUNDE Z44) spent their time.
    static func loadFact(_ line: Substring) -> String? {
        let parts = line.split(separator: " ")
        guard parts.count == 3, parts[0] == "~", let seconds = Double(parts[1]) else { return nil }
        let step = String(parts[2])
        if loadSteps.contains(step) { return "UI_FACT app load \(step) at \(clock(seconds)) UTC" }
        if isDemoStep(step) { return "UI_FACT app \(step) at \(clock(seconds)) UTC" }
        return nil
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
