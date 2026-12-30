import AlbumistSunWidget
import Foundation

/// What Albumist does in the folder it shares with the sun widget, and in which order (A254, E30-203): first goes what may not show any more,
/// then what is lacking is made. It stands here and not in the app so that the order is tested without an iPhone (BEFUNDE Z779, Z780, Z791).
public struct SunWidgetRound: Sendable {
    let folder: SunWidgetFolder
    /// The widget is to look into the folder again.
    let reload: @Sendable () -> Void

    public init(in folder: SunWidgetFolder, reload: @escaping @Sendable () -> Void) { (self.folder, self.reload) = (folder, reload) }

    /// Takes away at once what may not show any more, and says whether appointments may. Nothing is made for it, so it is done on every
    /// opening, also while an analysis runs. Those scenes then lack, so the next `fill` has something to do.
    public func tidy(showsAppointments: Bool, mayShow: (SunWidgetPlan.Scene) -> Bool) {
        guard let old = folder.readPlan() else { return }
        let new = old.tidied(showsAppointments: showsAppointments, mayShow: mayShow)
        guard new != old else { return }
        if new.scenes != old.scenes {
            var notes = folder.readNotes()
            notes.done = nil
            folder.write(notes)
        }
        try? folder.put(new)
        reload()
    }

    /// Whether everything is prepared for `mark` (the day, the trips, the sizes in use) and lies there.
    public func isDone(_ plan: SunWidgetPlan?, _ notes: SunWidgetNotes, for mark: String) -> Bool {
        notes.done == mark && plan?.sceneNames.allSatisfy(folder.hasScene) ?? false
    }

    /// Makes what is lacking. What the supply does not take over goes before the first scene is made.
    /// - Parameters:
    ///   - old: the plan there is.
    ///   - plan: the plan with these scenes.
    ///   - make: see `SunWidgetSupply.fill`.
    public func fill(_ start: SunWidgetSupply, over old: SunWidgetPlan?, for mark: String, plan: ([SunWidgetSize: [SunWidgetPlan.Scene]]) -> SunWidgetPlan,
                     make: (SunWidgetSupply.Source, SunWidgetSize, Int) async -> SunWidgetSupply.Outcome) async {
        var supply = start, written = old, isWritten = true
        func write(_ supply: SunWidgetSupply) {
            let new = plan(supply.scenes)
            guard new != written else { return }
            isWritten = (try? folder.put(new)) != nil
            written = isWritten ? new : nil
            reload()
        }
        if old != nil { write(supply) }
        let clock = ContinuousClock()
        var seconds: [Double] = []
        let isDone = await supply.fill { source, size, day in
            let start = clock.now, outcome = await make(source, size, day)
            if case .made = outcome { seconds.append((clock.now - start) / .seconds(1)) }
            return outcome
        } isUsable: { write($0) }
        // Stopped halfway: what is made shows, and the next opening goes on.
        if !isDone { write(supply) }
        var notes = supply.notes
        for time in seconds { notes.took(time) }
        // Only what is certain counts as done: without the plan nothing of it shows.
        notes.done = isDone && isWritten ? mark : nil
        folder.write(notes)
    }
}

/// One after the other: whatever touches the folder waits for what was begun before it. Two rounds at once took each other's pictures away, and
/// one that was cancelled wrote its plan again after everything had been wiped (BEFUNDE Z779).
@MainActor
public final class SunWidgetTurns {
    private var last: (task: Task<Void, Never>, mayStop: Bool)?

    public init() {}

    /// Stops what may stop, waits for its end and then does `job`.
    /// - Parameter mayStop: making pictures: it ends early where its caller is cancelled or something else comes. What takes something away runs
    ///   to its end, also when Albumist is left meanwhile.
    public func run(mayStop: Bool, _ job: @escaping @Sendable () async -> Void) async {
        let before = last
        if let before, before.mayStop { before.task.cancel() }
        let task = Task.detached(priority: .utility) {
            await before?.task.value
            await job()
        }
        last = (task, mayStop)
        await withTaskCancellationHandler { await task.value } onCancel: { if mayStop { task.cancel() } }
    }
}
