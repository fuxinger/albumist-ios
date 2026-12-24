/// A few pieces of the same work at a time, the newest first: what the user just scrolled to comes before what may be gone
/// again (the photos' HDR pictures, `BrightCopies`: each is made from the whole photo, a screenful at once would take the
/// processor from the scrolling). A caller that goes away while it waits is never started.
public actor TakeTurns {
    private let most: Int
    private var running = 0
    private var nextTicket = 0
    private var waiting: [(ticket: Int, go: CheckedContinuation<Bool, Never>)] = []

    public init(most: Int) { self.most = max(most, 1) }

    /// What `work` gives, once it is its turn; nil when the caller went away before.
    public func run<Value: Sendable>(_ work: @Sendable () async -> Value) async -> Value? {
        guard await turn() else { return nil }
        defer { pass() }
        guard !Task.isCancelled else { return nil }
        return await work()
    }

    /// How many wait for their turn (for the tests).
    var waitingCount: Int { waiting.count }

    private func turn() async -> Bool {
        if Task.isCancelled { return false }
        if running < most {
            running += 1
            return true
        }
        let ticket = nextTicket
        nextTicket += 1
        return await withTaskCancellationHandler {
            await withCheckedContinuation { go in
                if Task.isCancelled { go.resume(returning: false) } else { waiting.append((ticket, go)) }
            }
        } onCancel: {
            Task { await self.leave(ticket) }
        }
    }

    private func leave(_ ticket: Int) {
        guard let index = waiting.firstIndex(where: { $0.ticket == ticket }) else { return }
        waiting.remove(at: index).go.resume(returning: false)
    }

    /// The turn goes to the one that came last.
    private func pass() {
        if let next = waiting.popLast() { next.go.resume(returning: true) } else { running -= 1 }
    }
}
