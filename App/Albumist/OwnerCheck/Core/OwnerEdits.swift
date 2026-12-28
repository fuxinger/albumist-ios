#if ALBUMIST_OWNER
import Foundation
import AlbumistCore
import AlbumistEngine
import AlbumistStore

/// Edits nobody made, on a copy of the database (`OwnerCopy`): someone takes photos out of trips, puts some back, splits and merges
/// trips, takes that back, sets trips aside, ignores photos, analyses again, starts the app anew, in any order, as the dice fall. After
/// each one what the app would show is held against what they said (A228, part 2; the gap Z594 came through). Never on the real
/// database, never in Photos.
///
/// Its rules are those of the tests on Linux: `TakenOutCheck` (Z594) and `SelfCheck` (A157), and that all of it taken back leaves the
/// library as it was.
struct OwnerEdits: Sendable {
    enum Rule: String, CaseIterable, Sendable {
        /// A photo taken out is in no trip's page, album, count or map until it is put back, and no other one is missing there.
        case takenOut = "E1 taken out stays out"
        /// No rule of the self-test is broken more often than before the edits.
        case rules = "E2 rules after edits"
        /// All of it taken back: the trips are those from before.
        case takenBack = "E3 taken back as before"
        /// A second analysis changes nothing.
        case twice = "E4 analysed twice"
        /// Every analysis ended, and no edit failed.
        case ended = "E5 every edit ended"
    }

    enum Act: String, CaseIterable, Sendable {
        case takeOut, takeOutDays, putBack, split, merge, undoOne, undoAll, notNow, ignore, analyse, startAnew

        /// Mostly the edits it is about.
        static let often: [Act] = [.takeOut, .takeOut, .takeOutDays, .putBack, .putBack, .split, .split, .merge, .merge, .undoOne] + allCases
    }

    /// The same seed, the same edits.
    struct Dice: RandomNumberGenerator, Sendable {
        var state: UInt64
        init(seed: Int) { state = UInt64(truncatingIfNeeded: seed) &* 0x9E37_79B9_7F4A_7C15 ^ 0xA228_E301 }
        mutating func next() -> UInt64 {
            state &+= 0x9E37_79B9_7F4A_7C15
            var z = state
            z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
            z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
            return z ^ (z >> 31)
        }
    }

    /// A rule an edit broke: which, the trips it is about, and the edits up to there in fixed words and numbers.
    struct Fault: Equatable, Sendable {
        var rule: Rule
        var trips: Set<AlbumistID> = []
        var story: String
    }

    struct Outcome: Equatable, Sendable {
        /// The first seed, how many sequences and edits there were.
        var firstSeed: Int, sequences = 0, edits = 0
        var faults: [Fault] = []
        /// Why nothing was tried.
        var why: String?
    }

    /// How many edits one sequence has.
    static let length = 12
    /// So many stories of one rule are kept.
    static let storiesKept = 5

    /// Tries one sequence after the other, each on a fresh copy of a part of the library (`OwnerCopy.aPart`), until `seconds` are over (the one that
    /// runs is finished), `most` are done or `stop` says so.
    static func tried(on copy: OwnerCopy, firstSeed: Int, seconds: Double, most: Int = .max, stoppingWhen stop: @escaping @Sendable () -> Bool,
                      progress: (Double) -> Void = { _ in }) async -> Outcome {
        var outcome = Outcome(firstSeed: firstSeed)
        let begun = ContinuousClock.now
        for seed in firstSeed..<firstSeed.advanced(by: min(most, 1_000_000)) {
            let spent = begun.duration(to: .now) / .seconds(1)
            if stop() || (outcome.sequences > 0 && spent >= seconds) { break }
            progress(min(1, spent / max(seconds, 1)))
            let (faults, edits) = await sequence(seed, on: copy, stoppingWhen: stop)
            // Cut off in the middle by the end of the pass: it says nothing.
            if stop() { break }
            outcome.sequences += 1
            outcome.edits += edits
            outcome.faults += faults
        }
        if outcome.sequences == 0 { outcome.why = SelfCheckKind.Skip.stopped.rawValue }
        // No trip to edit in any of them.
        if outcome.sequences > 0, outcome.edits == 0, outcome.faults.isEmpty { outcome.why = SelfCheckKind.Skip.notWithThisLibrary.rawValue }
        return outcome
    }

    /// One sequence; it ends with the first broken rule. `acts`: the test's own instead of the dice's.
    static func sequence(_ seed: Int, on copy: OwnerCopy, acts: [Act]? = nil, stoppingWhen stop: @escaping @Sendable () -> Bool = { false })
        async -> (faults: [Fault], edits: Int) {
        var story: [String] = [], edits = 0, dice = Dice(seed: seed)
        func faults(_ found: [Fault]) -> [Fault] {
            found.map { Fault(rule: $0.rule, trips: $0.trips, story: "seed \(seed): " + (story + [$0.story]).joined(separator: "; ")) }
        }
        do {
            let part = copy.aPart(&dice)
            if let part { story.append("\(part.count) photos") }
            var editor = try await OwnerEditor(copy, part: part, stoppingWhen: stop)
            let before = try await editor.state()
            let wrong = try await editor.faults(since: before, analysed: true)
            if !wrong.isEmpty || before.trips.isEmpty { return (faults(wrong), 0) }
            for act in acts ?? (0..<length).map({ _ in Act.often.randomElement(using: &dice) ?? .analyse }) {
                var own = Dice(seed: Int(truncatingIfNeeded: dice.next()))
                guard let did = try await editor.play(act, &own) else { continue }
                edits += 1
                story.append(did.what)
                let wrong = try await did.faults + editor.faults(since: before, analysed: did.analysed)
                if !wrong.isEmpty { return (faults(wrong), edits) }
            }
            story.append("all taken back")
            try await editor.takeAllBack()
            let after = try await editor.state()
            if after != before { return (faults([Fault(rule: .takenBack, story: after.difference(from: before))]), edits) }
            return ([], edits)
        } catch {
            return (stop() ? [] : faults([Fault(rule: .ended, story: OwnerEditor.word(for: error))]), edits)
        }
    }
}

extension OwnerEdits.Outcome {
    /// One line for each rule. `numbers`: the suggestions as the report numbers them; a trip an edit made has none.
    func checks(_ numbers: OwnerNumbers, seconds: Double) -> [OwnerReport.CheckResult] {
        let tried = why == nil ? "seeds \(firstSeed) to \(firstSeed + sequences - 1), \(edits) edits" : nil
        return OwnerEdits.Rule.allCases.map { rule in
            let broken = faults.filter { $0.rule == rule }
            let trips = Set(broken.flatMap(\.trips)).compactMap(numbers.number(of:)).sorted()
            return .init(code: rule.rawValue, isFault: true, count: why == nil ? broken.count : nil, why: why,
                         suggestions: Array(trips.prefix(OwnerReport.subjectsKept)), seconds: why == nil ? seconds : nil,
                         how: broken.isEmpty ? nil : Array(broken.map(\.story).prefix(OwnerEdits.storiesKept)), tried: tried)
        }
    }
}
#endif
