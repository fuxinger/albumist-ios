#if ALBUMIST_OWNER
import Foundation
import Synchronization
import AlbumistCore

/// How much memory and how many addresses the app has while a part of the big self-test runs, and whether iOS has little left for it. Build 133
/// crashed in the middle of a pass (28.12.2026, 19:23): the app asked for 10 MB more and got none, and nothing said who had taken it all. Since then
/// every part writes down what it found, had at most and left behind, on the iPhone at once, so that it is there after a crash too.
struct OwnerMemory: Sendable {
    /// What iOS counts against the app's limit, MB.
    var used: Int
    /// What iOS still gives before it ends the app; nil: it does not say.
    var left: Int?
    /// The addresses, and who has them; nil: the system does not say.
    var space: AddressSpace?

    /// A pass needs about 270 MB on top with 50,000 photos (`OwnerCheckLoadTests`), and the app beside it as much again: `room` is the largest piece of
    /// addresses that has to be free for it.
    static let leastLeft = 600, room = 512

    var isShort: Bool { (left ?? .max) < Self.leastLeft || (space?.largest ?? .max) < Self.room }

    /// What the app has taken, in bytes: read in microseconds, before and after a single question to Apple (`OwnerMemoryWatch.measures`).
    struct Glance: Sendable {
        var used: Int
        var addresses: Int
    }
}

/// What the parts of the big self-test found and left of the memory, for the last few starts of the app: in the diagnostic report. Numbers only.
struct OwnerMemoryLog: Codable, Equatable, Sendable {
    /// One part, from its beginning to its end; megabytes.
    struct Part: Codable, Equatable, Sendable {
        var name: String
        var begun: Date
        /// nil: it runs, or the app ended in the middle of it.
        var ended: Date?
        /// Used as it began, at most, and last.
        var first: Int
        var most: Int
        var last: Int
        /// The least that iOS still gave.
        var left: Int?
        /// The addresses as it began, only while it runs.
        var space: AddressSpace?
        /// Whose addresses became more or fewer since then (`AddressSpace.change`).
        var change: String?
        /// When all this was last read.
        var seen: Date
        /// iOS had little memory left, or warned.
        var wasShort = false
        /// Addresses that came back when malloc was asked for what it still kept of pieces given back long ago; nil: it was never asked.
        var relieved: Int?
        /// What single questions to Apple took and did not give back.
        var asked: [Asked] = []

        init(_ name: String, _ memory: OwnerMemory, at now: Date) {
            (self.name, begun, seen) = (name, now, now)
            (first, most, last, left, space) = (memory.used, memory.used, memory.used, memory.left, memory.space)
        }
    }

    /// The same question again and again; bytes, all of them together.
    struct Asked: Codable, Equatable, Sendable {
        var what: String
        var times = 0
        var used = 0
        var addresses = 0
    }

    struct Start: Codable, Equatable, Sendable {
        var launched: Date
        var build: String
        /// The addresses as the first part began, and who had them (`AddressSpace.line`): also what was there before the self-test.
        var addresses: String?
        var parts: [Part] = []
    }

    private(set) var starts: [Start] = []

    /// Every line begins with it.
    static let mark = "self-test memory"
    /// Starts of the app, and parts of one, that are kept.
    static let kept = 3, partsKept = 80

    mutating func begins(_ name: String, _ memory: OwnerMemory, at now: Date, launched: Date, build: String) {
        if starts.last?.launched != launched {
            starts = starts.suffix(Self.kept - 1) + [Start(launched: launched, build: build, addresses: memory.space?.line)]
        }
        let index = starts.count - 1
        starts[index].parts = starts[index].parts.suffix(Self.partsKept - 1) + [Part(name, memory, at: now)]
    }

    mutating func sees(_ memory: OwnerMemory, at now: Date, in name: String, ends: Bool = false, isShort: Bool = false) {
        change(name) { part in
            (part.last, part.most, part.seen) = (memory.used, max(part.most, memory.used), now)
            if let left = memory.left { part.left = min(part.left ?? left, left) }
            if let space = memory.space, let first = part.space { part.change = space.change(since: first) }
            if isShort { part.wasShort = true }
            if ends { (part.ended, part.space) = (now, nil) }
        }
    }

    mutating func relieved(_ addresses: Int, in name: String) { change(name) { $0.relieved = ($0.relieved ?? 0) + addresses } }

    mutating func asked(_ what: String, _ before: OwnerMemory.Glance, _ after: OwnerMemory.Glance, in name: String) {
        change(name) { part in
            let index = part.asked.firstIndex { $0.what == what } ?? part.asked.endIndex
            if index == part.asked.endIndex { part.asked.append(.init(what: what)) }
            part.asked[index].times += 1
            part.asked[index].used += after.used - before.used
            part.asked[index].addresses += after.addresses - before.addresses
        }
    }

    private mutating func change(_ name: String, _ step: (inout Part) -> Void) {
        guard let start = starts.indices.last, let index = starts[start].parts.lastIndex(where: { $0.name == name && $0.ended == nil }) else { return }
        step(&starts[start].parts[index])
    }

    /// "self-test memory, start 2026-12-28T18:12:59Z build 133, addresses free 5120 MB, …: pass pictures 212 s, 377 to 690 MB, at most 812, left at least
    /// 2265, addresses free -2300 MB, …, asked text 212 times +3 MB, addresses +2100; pass edits … (the app ended here)". The start that runs is the last.
    func lines(running launched: Date) -> [String] {
        let day = ISO8601DateFormatter()
        return starts.filter { !$0.parts.isEmpty }.map { start in
            "\(Self.mark), start \(day.string(from: start.launched)) build \(start.build)\(start.addresses.map { ", addresses \($0)" } ?? ""): "
                + start.parts.map { Self.words($0) + ($0.ended == nil ? start.launched == launched ? " (runs)" : " (the app ended here)" : "") }
                .joined(separator: " | ")
        }
    }

    private static func words(_ part: Part) -> String {
        let seconds = Int((part.ended ?? part.seen).timeIntervalSince(part.begun).rounded())
        var words = "\(part.name) \(seconds) s, \(part.first) to \(part.last) MB, at most \(part.most)"
        if let left = part.left { words += ", left at least \(left)" }
        if let change = part.change { words += ", addresses \(change)" }
        for one in part.asked { words += ", asked \(one.what) \(one.times) times \(signed(one.used)) MB, addresses \(signed(one.addresses))" }
        if let relieved = part.relieved { words += ", malloc gave back \(relieved) MB" }
        return words + (part.wasShort ? ", memory ran short" : "")
    }

    private static func signed(_ bytes: Int) -> String {
        let megabytes = bytes / 1_048_576
        return megabytes < 0 ? "\(megabytes)" : "+\(megabytes)"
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
    private let glance: @Sendable () -> OwnerMemory.Glance?
    private let relieve: @Sendable () -> Void
    private let keep: @Sendable (OwnerMemoryLog) -> Void
    /// Asked all the time by the checks: the iPhone itself is asked at most this often, and the log is kept at most that often.
    private let looksEvery: Duration, keepsEvery: Duration

    init(_ log: OwnerMemoryLog = .init(), launched: Date, build: String, looksEvery: Duration = .milliseconds(500), keepsEvery: Duration = .seconds(1),
         read: @escaping @Sendable () -> OwnerMemory?, glance: @escaping @Sendable () -> OwnerMemory.Glance? = { nil },
         relieve: @escaping @Sendable () -> Void = {}, keep: @escaping @Sendable (OwnerMemoryLog) -> Void = { _ in }) {
        state = Mutex(State(log: log))
        (self.launched, self.build, self.looksEvery, self.keepsEvery) = (launched, build, looksEvery, keepsEvery)
        (self.read, self.glance, self.relieve, self.keep) = (read, glance, relieve, keep)
    }

    var lines: [String] { state.withLock { $0.log.lines(running: launched) } }

    /// The next part; the one before is over, and what malloc still keeps of it goes back. The same one again is no news.
    func enters(_ part: String) {
        guard state.withLock({ $0.part != part }), let memory = relieved(read()) else { return }
        change { state in
            guard state.part != part else { return false }
            if let before = state.part { state.log.sees(memory, at: Date(), in: before, ends: true) }
            state.part = part
            state.log.begins(part, memory, at: Date(), launched: launched, build: build)
            return true
        }
    }

    /// Everything is over: finished, stopped or failed. What malloc still keeps goes back, so the app has its room again.
    func ends() {
        guard state.withLock({ $0.part != nil }) else { return }
        let memory = relieved(read())
        change { state in
            if let part = state.part, let memory { state.log.sees(memory, at: Date(), in: part, ends: true) }
            (state.part, state.isShort, state.looked) = (nil, false, nil)
            return true
        }
    }

    /// Asks one question and writes down what is still taken after its answer. Apple's own work goes on beside the app's, so a single number says little; the
    /// sum over hundreds of photos says who does not give back. It is kept with the next look (`isShort`).
    nonisolated(nonsending) func measures<Answer>(_ what: String, _ question: () async throws -> Answer) async rethrows -> Answer {
        guard state.withLock({ $0.part != nil }), let before = glance() else { return try await question() }
        defer {
            if let after = glance() { state.withLock { state in if let part = state.part { state.log.asked(what, before, after, in: part) } } }
        }
        return try await question()
    }

    /// Whether what runs has to stop: iOS has little memory left for the app, or it warned (`warned`). Cheap enough to be asked at each photo.
    func isShort() -> Bool {
        let now = ContinuousClock.now
        let isDue = state.withLock { state in
            guard state.part != nil, !state.isShort, state.looked.map({ now - $0 >= looksEvery }) ?? true else { return false }
            state.looked = now
            return true
        }
        guard isDue, var memory = read() else { return state.withLock { $0.isShort } }
        if memory.isShort { memory = relieved(memory) ?? memory }
        return hears(memory, isShort: memory.isShort)
    }

    /// Each photo read large leaves a piece of 16 MB behind that is empty and still counts as taken: up to 840 MB of addresses in the simulator (Mac run
    /// 52378533526). Asked for, malloc gives such pieces back.
    private func relieved(_ memory: OwnerMemory?) -> OwnerMemory? {
        guard let memory, let part = state.withLock({ $0.part }) else { return memory }
        relieve()
        guard let after = read() else { return memory }
        if let before = memory.space?.free, let free = after.space?.free { state.withLock { $0.log.relieved(free - before, in: part) } }
        return after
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
