#if ALBUMIST_OWNER
import Foundation
import Synchronization

/// How much memory and how many addresses the app has while a part of the big self-test runs, and whether iOS has little left for it. Build 133
/// crashed in the middle of a pass (28.12.2026, 19:23): the app asked for 10 MB more and got none, and nothing said who had taken it all. Since then
/// every part writes down what it found, had at most and left behind, on the iPhone at once, so that it is there after a crash too.
struct OwnerMemory: Codable, Equatable, Sendable {
    /// What iOS counts against the app's limit, MB.
    var used: Int
    /// What iOS still gives before it ends the app; nil: it does not say.
    var left: Int?
    /// The addresses that are taken, MB. Only what comes and goes says something: an app begins with hundreds of GB of them taken and has about 7 GB left
    /// (measured by others on iOS 27), and web pages, maps and graphics take them in large pieces.
    var addresses: Int?
    /// Whether one piece of `room` MB of them is still free.
    var hasRoom = true

    /// A pass needs about 270 MB on top with 50,000 photos (`OwnerCheckLoadTests`), and the app beside it as much again.
    static let leastLeft = 600, room = 512

    var isShort: Bool { !hasRoom || (left ?? .max) < Self.leastLeft }
}

/// What the parts of the big self-test found and left of the memory, for the last few starts of the app: in the diagnostic report. Numbers only.
struct OwnerMemoryLog: Codable, Equatable, Sendable {
    /// One part, from its beginning to its end.
    struct Part: Codable, Equatable, Sendable {
        var name: String
        var begun: Date
        /// nil: it runs, or the app ended in the middle of it.
        var ended: Date?
        var first: OwnerMemory
        /// With the most memory used.
        var most: OwnerMemory
        var last: OwnerMemory
        /// When `last` was.
        var seen: Date
        /// iOS had little memory left, or warned.
        var wasShort = false
    }

    struct Start: Codable, Equatable, Sendable {
        var launched: Date
        var build: String
        var parts: [Part] = []
    }

    private(set) var starts: [Start] = []

    /// Every line begins with it.
    static let mark = "self-test memory"
    /// Starts of the app, and parts of one, that are kept.
    static let kept = 3, partsKept = 40

    mutating func begins(_ name: String, _ memory: OwnerMemory, at now: Date, launched: Date, build: String) {
        if starts.last?.launched != launched { starts = starts.suffix(Self.kept - 1) + [Start(launched: launched, build: build)] }
        let part = Part(name: name, begun: now, first: memory, most: memory, last: memory, seen: now)
        let index = starts.count - 1
        starts[index].parts = starts[index].parts.suffix(Self.partsKept - 1) + [part]
    }

    mutating func sees(_ memory: OwnerMemory, at now: Date, in name: String, ends: Bool = false, isShort: Bool = false) {
        guard let start = starts.indices.last, let index = starts[start].parts.lastIndex(where: { $0.name == name && $0.ended == nil }) else { return }
        var part = starts[start].parts[index]
        (part.last, part.seen) = (memory, now)
        if memory.used > part.most.used { part.most = memory }
        if isShort { part.wasShort = true }
        if ends { part.ended = now }
        starts[start].parts[index] = part
    }

    /// "self-test memory 2026-12-28 18:12 build 133: pictures 212 s, 377 to 690 MB, at most 812, left at least 2100, addresses +310 MB; edits … (the app
    /// ended here)". The start that runs is the last.
    func lines(running launched: Date) -> [String] {
        let day = ISO8601DateFormatter()
        return starts.filter { !$0.parts.isEmpty }.map { start in
            let parts = start.parts.map { part in
                let seconds = Int((part.ended ?? part.seen).timeIntervalSince(part.begun).rounded())
                var words = "\(part.name) \(seconds) s, \(part.first.used) to \(part.last.used) MB, at most \(part.most.used)"
                if let left = [part.first.left, part.most.left, part.last.left].compactMap({ $0 }).min() { words += ", left at least \(left)" }
                if let first = part.first.addresses, let last = part.last.addresses { words += ", addresses \(last < first ? "" : "+")\(last - first) MB" }
                if !part.last.hasRoom { words += ", no large piece free" }
                if part.wasShort { words += ", memory ran short" }
                if part.ended == nil { words += start.launched == launched ? " (runs)" : " (the app ended here)" }
                return words
            }
            return "\(Self.mark), start \(day.string(from: start.launched)) build \(start.build): " + parts.joined(separator: "; ")
        }
    }
}

/// Follows the memory of the parts of the big self-test while they run, and says when to stop.
final class OwnerMemoryWatch: Sendable {
    private struct State {
        var log: OwnerMemoryLog
        var part: String?
        /// Once short, until all of it ends: what was given up does not begin again.
        var isShort = false
        var looked: ContinuousClock.Instant?
        var kept: ContinuousClock.Instant?
    }

    private let state: Mutex<State>
    private let launched: Date
    private let build: String
    private let read: @Sendable () -> OwnerMemory?
    private let keep: @Sendable (OwnerMemoryLog) -> Void
    /// Asked all the time by the checks: the iPhone itself is asked at most this often, and the log is kept at most that often.
    private let looksEvery: Duration, keepsEvery: Duration

    init(_ log: OwnerMemoryLog = .init(), launched: Date, build: String, looksEvery: Duration = .milliseconds(100), keepsEvery: Duration = .seconds(1),
         read: @escaping @Sendable () -> OwnerMemory?, keep: @escaping @Sendable (OwnerMemoryLog) -> Void = { _ in }) {
        state = Mutex(State(log: log))
        (self.launched, self.build, self.looksEvery, self.keepsEvery, self.read, self.keep) = (launched, build, looksEvery, keepsEvery, read, keep)
    }

    var lines: [String] { state.withLock { $0.log.lines(running: launched) } }

    /// The next part; the one before is over. The same one again is no news.
    func enters(_ part: String) {
        guard state.withLock({ $0.part != part }), let memory = read() else { return }
        change { state in
            guard state.part != part else { return false }
            if let before = state.part { state.log.sees(memory, at: Date(), in: before, ends: true) }
            state.part = part
            state.log.begins(part, memory, at: Date(), launched: launched, build: build)
            return true
        }
    }

    /// Everything is over: finished, stopped or failed.
    func ends() {
        let memory = read()
        change { state in
            if let part = state.part, let memory { state.log.sees(memory, at: Date(), in: part, ends: true) }
            (state.part, state.isShort, state.looked) = (nil, false, nil)
            return true
        }
    }

    /// Whether what runs has to stop: iOS has little memory left for the app, or it warned (`warned`). Cheap enough to be asked at each photo.
    func isShort() -> Bool {
        let now = ContinuousClock.now
        let isDue = state.withLock { state in
            guard state.part != nil, !state.isShort, state.looked.map({ now - $0 >= looksEvery }) ?? true else { return false }
            state.looked = now
            return true
        }
        guard isDue, let memory = read() else { return state.withLock { $0.isShort } }
        return hears(memory, isShort: memory.isShort)
    }

    /// iOS warned that memory runs low.
    func warned() {
        guard state.withLock({ $0.part != nil }), let memory = read() else { return }
        _ = hears(memory, isShort: true)
    }

    private func hears(_ memory: OwnerMemory, isShort: Bool) -> Bool {
        change { state in
            guard let part = state.part else { return false }
            state.isShort = state.isShort || isShort
            state.log.sees(memory, at: Date(), in: part, isShort: isShort)
            let now = ContinuousClock.now
            guard isShort || state.kept.map({ now - $0 >= keepsEvery }) ?? true else { return false }
            state.kept = now
            return true
        }
        return state.withLock { $0.isShort }
    }

    /// `step` says whether the log is to be kept now.
    private func change(_ step: (inout State) -> Bool) {
        let log = state.withLock { step(&$0) ? $0.log : nil }
        if let log { keep(log) }
    }
}
#endif
