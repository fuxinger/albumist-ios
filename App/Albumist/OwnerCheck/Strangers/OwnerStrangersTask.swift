#if ALBUMIST_OWNER
import BackgroundTasks
import Foundation
import os
import AlbumistCore

/// Asks iOS to let the check of the strangers' libraries go on behind other apps, as the analysis does it (`ContinuedAnalysis`): the bar on the
/// Lock Screen shows how far it is. Only after a tap and only from the screen. When iOS takes the time back nothing is lost.
enum OwnerStrangersTask {
    struct Shown: Equatable, Sendable {
        var isRunning = false
        /// 0 to 1.
        var fraction = 0.0
        var words = ""
        var isWhole = false
    }

    private static let shown = OSAllocatedUnfairLock(initialState: Shown())
    /// iOS was asked, and the time it gave has not ended.
    private static let isAsked = OSAllocatedUnfairLock(initialState: false)
    private static let title = "Fremde Mediathek prüfen"

    static func shows(_ now: Shown) { shown.withLock { $0 = now } }

    /// false: iOS refused, so it goes on only while the app is open.
    static func asks() -> Bool {
        guard !isAsked.withLock({ $0 }) else { return true }
        let identifier = ContinuedAnalysis.makeIdentifier()
        guard BGTaskScheduler.shared.register(forTaskWithIdentifier: identifier, using: nil, launchHandler: { runs($0) }) else { return false }
        let request = BGContinuedProcessingTaskRequest(identifier: identifier, title: title, subtitle: "Geht hinter anderen Apps weiter")
        request.strategy = .fail
        do { try BGTaskScheduler.shared.submit(request) } catch { return false }
        isAsked.withLock { $0 = true }
        return true
    }

    /// iOS calls it on a queue of its own.
    private static func runs(_ task: BGTask) {
        guard let task = task as? BGContinuedProcessingTask else {
            isAsked.withLock { $0 = false }
            return task.setTaskCompleted(success: false)
        }
        let box = Box(task: task)
        let bar = Task.detached(priority: .userInitiated) {
            box.task.progress.totalUnitCount = ContinuedTaskHeartbeat.units
            var heartbeat = ContinuedTaskHeartbeat(start: Date()), said = ""
            while !Task.isCancelled {
                let now = shown.withLock { $0 }
                switch heartbeat.step(now: Date(), running: now.isRunning, fraction: now.fraction) {
                case .report(let units):
                    box.task.progress.completedUnitCount = units
                    if now.words != said {
                        said = now.words
                        box.task.updateTitle(title, subtitle: said)
                    }
                case .finish:
                    box.task.updateTitle(title, subtitle: now.words)
                    if now.isWhole { box.task.progress.completedUnitCount = ContinuedTaskHeartbeat.units }
                    return box.ends()
                }
                try? await Task.sleep(for: .seconds(1))
            }
        }
        task.expirationHandler = {
            bar.cancel()
            // As the analysis: nothing is lost, so nothing failed.
            box.ends()
        }
    }

    /// Hands the task back once, whoever comes first.
    private final class Box: @unchecked Sendable {
        let task: BGContinuedProcessingTask
        private let isOver = OSAllocatedUnfairLock(initialState: false)

        init(task: BGContinuedProcessingTask) { self.task = task }

        func ends() {
            guard isOver.withLock({ over in defer { over = true }; return !over }) else { return }
            task.setTaskCompleted(success: true)
            isAsked.withLock { $0 = false }
        }
    }
}
#endif
