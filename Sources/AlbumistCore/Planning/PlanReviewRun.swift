/// The run a plan preview began, and its result. Every tab keeps its preview open, and the app has one run for all of them: a result left open
/// showed what another preview had made since, and its „Rückgängig machen“ took that back instead (BEFUNDE Z813).
public struct PlanReviewRun: Hashable, Sendable {
    /// Its plan, once it went to its run.
    private var planID: AlbumistID?
    private var kept: ChangePlan?

    public init() {}

    public mutating func begin(_ plan: ChangePlan) {
        planID = plan.id
        kept = nil
    }

    /// Whether a run belongs here: that of its plan, also gone on with after an interruption, or the one that takes it back (`reverts`).
    public func owns(_ plan: AlbumistID?, reverts: AlbumistID?) -> Bool {
        guard let planID else { return false }
        return plan == planID || reverts == planID
    }

    /// Keeps `finished`, the app's last result, if it belongs here: the next run anywhere replaces it.
    public mutating func keep(_ finished: ChangePlan?) {
        if let finished, owns(finished.id, reverts: finished.reverts) { kept = finished }
    }

    /// What the preview shows of its run; nil when none has a result.
    public func result(_ finished: ChangePlan?) -> ChangePlan? {
        guard let finished, owns(finished.id, reverts: finished.reverts) else { return kept }
        return finished
    }
}
