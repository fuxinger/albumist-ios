import Foundation
import Testing
@testable import AlbumistEngine
import AlbumistCore
@testable import AlbumistStore
import AlbumistTestSupport

/// A148 B12 (Fable's test plan of 16.12.2026, `sortly-review/fable-testplan-2026-12-16/BERICHT.md`, B12): the
/// disturbances of G9 in a row instead of one at a time, as an iPhone brings them, between photos that come and go and
/// changes Albumist makes and takes back: a pause, the app ending and starting again on its database, a full disk,
/// access to only some of the photos, photos arriving (iCloud, new ones) and deleted, the safe suggestions applied, the
/// last change undone; 3 to 10 events in a random order. Expected, like the state machine tests of the best test labs:
/// the same events without the disturbances (the same photos, albums and changes; the analysis runs only before each
/// change and at the end) give the same suggestions before each change and at the end, and the same albums in Photos.
/// No suggestion holds a photo that is not there, and the analysis keeps exactly the photos there (its counts are the
/// ones the app shows). Without a change by Albumist, one run over the photos left at the end gives the same
/// suggestions too. A red sequence first loses events while it stays red (`shortest`), then its library gets smaller
/// (`expect`).
extension LibraryPropertyTests {
    /// One event. Shares are of the photos there (or still to come) and of the checks of one whole run, so that the event
    /// still means something in a smaller library or a shorter sequence.
    enum SequenceEvent: Equatable, CustomStringConvertible {
        /// The run stops at a pause after this share of the checks (it ends if it has less to do).
        case pause(Double)
        /// The app ends after this share of the checks and starts again on its database file.
        case restart(Double)
        /// The disk is full after this share of the checks; the next run stops on it, then there is space again.
        case fullDisk(Double)
        /// Access to only this share of the photos ("Ausgewählte Fotos") until all photos again.
        case somePhotos(Double)
        /// Access to all photos again.
        case allPhotos
        /// This share of the photos still to come arrives (iCloud, new photos).
        case photosCome(Double)
        /// The user deletes this share of the photos.
        case photosGo(Double)
        /// "Alle sicheren übernehmen" and "Umsetzen", once the analysis is done and the hour has passed.
        case apply
        /// The last change Albumist made is undone.
        case undo

        /// The kind of event, without its share.
        var kind: String {
            switch self {
            case .pause: "pause"
            case .restart: "restart"
            case .fullDisk: "fullDisk"
            case .somePhotos: "somePhotos"
            case .allPhotos: "allPhotos"
            case .photosCome: "photosCome"
            case .photosGo: "photosGo"
            case .apply: "apply"
            case .undo: "undo"
            }
        }

        /// Only the run with the disturbances has this event.
        var disturbs: Bool {
            switch self {
            case .pause, .restart, .fullDisk, .somePhotos, .allPhotos: true
            case .photosCome, .photosGo, .apply, .undo: false
            }
        }

        var description: String {
            func percent(_ share: Double) -> String { "\(Int((share * 100).rounded())) %" }
            switch self {
            case .pause(let share): return "pause after \(percent(share)) of the checks"
            case .restart(let share): return "the app ends after \(percent(share)) of the checks and starts again"
            case .fullDisk(let share): return "disk full after \(percent(share)) of the checks, then space"
            case .somePhotos(let share): return "access to \(percent(share)) of the photos"
            case .allPhotos: return "access to all photos"
            case .photosCome(let share): return "\(percent(share)) of the photos still to come arrive"
            case .photosGo(let share): return "\(percent(share)) of the photos deleted"
            case .apply: return "the safe suggestions applied"
            case .undo: return "the last change undone"
            }
        }
    }

    /// An event and its place in the whole sequence. The place draws its photos, so that they stay the same when other
    /// events are left out.
    struct SequenceStep: Equatable, CustomStringConvertible {
        let number: Int
        let event: SequenceEvent

        var description: String { "\(number + 1). \(event)" }
    }

    /// What went wrong in one run of a sequence.
    struct SequenceFailure: Error {
        let text: String
    }

    /// The events of a seed: 3 to 10, disturbances a bit more often than the rest.
    static func sequence(seed: Int) -> [SequenceStep] {
        var random = random(seed, 0xA148_000C)
        return (0..<Int.random(in: 3...10, using: &random)).map { number in
            let share = Double.random(in: 0.05...0.95, using: &random)
            let events: [SequenceEvent] = [
                .pause(share), .pause(share), .restart(share), .restart(share), .fullDisk(share), .somePhotos(0.2 + share * 0.6),
                .allPhotos, .photosCome(share), .photosCome(share), .photosGo(share * 0.15), .photosGo(share * 0.15), .apply, .undo,
            ]
            return SequenceStep(number: number, event: events[Int.random(in: 0..<events.count, using: &random)])
        }
    }

    static func text(_ steps: [SequenceStep]) -> String {
        steps.isEmpty ? "no events" : steps.map(\.description).joined(separator: ", ")
    }

    // MARK: the check

    /// The sequence with and without its disturbances; nil when both give the same, else what differs, after which events.
    static func sequenceMatters(_ library: Library, steps: [SequenceStep], seed: Int) async throws -> String? {
        let model = try SequenceRun(library, seed: seed, file: nil)
        var expected: [Outcome] = []
        do {
            for step in steps where !step.event.disturbs {
                if step.event == .apply { expected.append(try await comparable(model, library)) }
                try await model.perform(step, base: 0)
            }
            expected.append(try await comparable(model, library))
        } catch let failure as SequenceFailure {
            return "without the disturbances: \(failure.text) (events: \(text(steps)))"
        }
        if let violation = try await disturbedMatters(library, steps: steps, seed: seed, model: model, expected: expected) {
            return violation
        }
        let kinds = Set(steps.map(\.event.kind))
        guard let last = expected.last, !kinds.contains("apply"), !kinds.isDisjoint(with: ["photosCome", "photosGo"]) else { return nil }
        return try await leftMatters(library, model: model, expected: last, steps: steps)
    }

    /// The run with the disturbances against the suggestions of the run without them (`expected`: before each change and
    /// at the end) and its albums in Photos at the end.
    static func disturbedMatters(_ library: Library, steps: [SequenceStep], seed: Int, model: SequenceRun,
                                 expected: [Outcome]) async throws -> String? {
        let file = try DatabaseFolder()
        let disturbed = try SequenceRun(library, seed: seed, file: file)
        let base = max(1, model.checksOfAWholeRun ?? 1)
        var done: [SequenceStep] = []
        var settled = 0
        func compare(_ when: String) async throws {
            let differences = expected[settled].differences(from: try await comparable(disturbed, library))
            settled += 1
            guard differences.isEmpty else { throw SequenceFailure(text: "\(when): " + differences.joined(separator: "; ")) }
        }
        do {
            for step in steps {
                if step.event == .apply { try await compare("before \(step)") }
                try await disturbed.perform(step, base: base)
                done.append(step)
            }
            try await compare("at the end")
            let albums = try await disturbed.photos.currentInventory()
            let wanted = try await model.photos.currentInventory()
            guard contentLines(albums, library) == contentLines(wanted, library) else {
                throw SequenceFailure(text: "at the end the albums in Photos differ (\(albums.albums.count) albums, without the "
                                      + "disturbances \(wanted.albums.count))")
            }
        } catch let failure as SequenceFailure {
            return "\(failure.text); after \(text(done)) (events: \(text(steps)))"
        }
        return nil
    }

    /// A run's suggestions to compare with the other run's: the albums and folders Albumist made named by their content
    /// (`madeNames`), the user's own by their ids, which both runs share.
    static func comparable(_ run: SequenceRun, _ library: Library) async throws -> Outcome {
        let outcome = try await run.settle()
        return outcome.namingAlbums(madeNames(try await run.photos.currentInventory(), library))
    }

    /// The albums and folders Albumist made, by what they are: kind, the titles from the top down and the photos. Not by
    /// the id Photos gave them: the planner makes them in the order of the suggestions' ids
    /// (`OrganizationPlanner.makePlan`), and after a disturbance a trip may keep an earlier id (`TripIdentity`, as in
    /// `Outcome`), so the two runs can make the same albums in another order and with other ids (B12 seed 90: Lissabon,
    /// Katalonien and New York with the same photos in the same folders, made in another order).
    static func madeNames(_ inventory: CollectionInventory, _ library: Library) -> [CollectionID: String] {
        let users = Set(library.albums.map(\.id))
        func path(_ id: CollectionID?, depth: Int) -> String {
            guard let id, depth < 16, let collection = inventory.collections[id] else { return "" }
            return path(collection.parentID, depth: depth + 1) + "/" + collection.title
        }
        return inventory.collections.filter { !users.contains($0.key) }.mapValues { collection in
            "made \(collection.kind) \(path(collection.id, depth: 0)) [\(collection.assetIDs.map(\.rawValue).sorted().joined(separator: ","))]"
        }
    }

    /// The albums and folders in Photos as lines to compare: the user's by id, the ones Albumist made by `madeNames`.
    static func contentLines(_ inventory: CollectionInventory, _ library: Library) -> [String] {
        let made = madeNames(inventory, library)
        func name(_ id: CollectionID?) -> String { id.map { made[$0] ?? $0.rawValue } ?? "top" }
        return inventory.collections.values.map { collection in
            "\(name(collection.id)) „\(collection.title)“ \(collection.kind) \(collection.capabilities.rawValue) in \(name(collection.parentID)): "
                + collection.assetIDs.map(\.rawValue).sorted().joined(separator: ",")
        }.sorted()
    }

    /// Without a change by Albumist: one run over the photos left at the end gives what the photos that came and went gave
    /// (without the disturbances).
    static func leftMatters(_ library: Library, model: SequenceRun, expected: Outcome, steps: [SequenceStep]) async throws -> String? {
        let ids = model.present
        let left = Library(assets: library.assets.filter { ids.contains($0.id) }, trips: library.trips,
                           albums: library.albums.map { SequenceRun.seen($0, of: ids) }, description: library.description)
        guard let fresh = try await once(left)?.outcome else { return "one run over the photos left did not finish" }
        let differences = expected.differences(from: fresh)
        guard !differences.isEmpty else { return nil }
        return "the photos that came and went (without disturbances; first) give another result than one run over the "
            + "\(ids.count) photos left (second): " + differences.joined(separator: "; ") + " (events: \(text(steps)))"
    }

    /// Leaves out events one at a time while the sequence stays red; at most 40 checks or 2 minutes.
    static func shortest(_ steps: [SequenceStep], library: Library, seed: Int) async throws -> [SequenceStep] {
        var steps = steps
        var checks = 0
        let started = Date()
        var shorter = true
        while shorter, checks < 40, Date().timeIntervalSince(started) < 120 {
            shorter = false
            for index in steps.indices.reversed() where !shorter && checks < 40 {
                var candidate = steps
                candidate.remove(at: index)
                checks += 1
                if try await sequenceMatters(library, steps: candidate, seed: seed) != nil {
                    steps = candidate
                    shorter = true
                }
            }
        }
        return steps
    }

    /// Libraries where a row of disturbances once differed only by the ids of Albumist's own albums (Z301: the planner makes
    /// them in the order of the proposal ids, and after a disturbance a trip keeps its earlier id), in every run besides the
    /// seeds: Bau's seed 90 and the two quickest of the ten in the A137 Linux run 27 (1 010 144, 1 020 104, 1 020 292,
    /// 1 030 208, 1 030 304, 1 050 016, 1 050 018, 1 050 028, 1 050 046, 1 050 052; all ten green with the comparison by
    /// what the albums are, all ten together would add about 24 s to every Linux run).
    static let sequenceSeeds = seeds + [90, 1_050_016, 1_050_046].filter { !seeds.contains($0) }

    @Test(arguments: sequenceSeeds)
    func disturbancesInARowGiveTheResultWithoutThem(seed: Int) async throws {
        let library = RandomLibraryTests.library(seed: seed)
        let steps = Self.sequence(seed: seed)
        guard let violation = try await Self.sequenceMatters(library, steps: steps, seed: seed) else { return }
        let shortest = try await Self.shortest(steps, library: library, seed: seed)
        try await Self.expect(seed: seed, "Disturbances in a row give the result without them (B12; \(steps.count) events, still red "
                              + "with \(shortest.count); first: \(violation))") {
            try await Self.sequenceMatters($0, steps: shortest, seed: seed)
        }
    }

    /// B12 seed 90: the albums Albumist made compare by what they are, so the same albums made in another order (with
    /// other ids) compare alike, in Photos and in the matches; other photos, another folder, one album more or the
    /// user's album changed do not.
    @Test func albumsMadeInAnotherOrderCompareByWhatTheyAre() throws {
        let library = Library(assets: [], trips: [], albums: [CollectionSnapshot(id: "user-0", title: "Sommer", assetIDs: ["u1"])],
                              description: "")
        struct Made {
            let folder: String
            let album: String
            let photo: AssetID

            init(_ folder: String, _ album: String, _ photo: AssetID) {
                self.folder = folder
                self.album = album
                self.photo = photo
            }
        }
        func photos(_ made: [Made], user: Set<AssetID> = ["u1"]) -> CollectionInventory {
            var collections = [CollectionSnapshot(id: "user-0", title: "Sommer", assetIDs: user)]
            for (index, made) in made.enumerated() {
                let folder = CollectionID("folder-mem-\(2 * index)"), album = CollectionID("album-mem-\(2 * index + 1)")
                collections.append(CollectionSnapshot(id: folder, title: made.folder, kind: .folder, childIDs: [album]))
                collections.append(CollectionSnapshot(id: album, title: made.album, parentID: folder, assetIDs: [made.photo]))
            }
            return CollectionInventory(collections)
        }
        let first = photos([Made("Portugal", "Lissabon", "p1"), Made("Spanien", "Katalonien", "s1")])
        let second = photos([Made("Spanien", "Katalonien", "s1"), Made("Portugal", "Lissabon", "p1")])
        #expect(first != second)
        #expect(Self.contentLines(first, library) == Self.contentLines(second, library))
        for other in [photos([Made("Portugal", "Lissabon", "p2"), Made("Spanien", "Katalonien", "s1")]),
                      photos([Made("Spanien", "Lissabon", "p1"), Made("Portugal", "Katalonien", "s1")]),
                      photos([Made("Portugal", "Lissabon", "p1")]),
                      photos([Made("Portugal", "Lissabon", "p1"), Made("Spanien", "Katalonien", "s1")], user: ["u1", "p1"])] {
            #expect(Self.contentLines(first, library) != Self.contentLines(other, library))
        }
        let proposal = AlbumProposal(id: AlbumistID("trip-lissabon"), kind: .trip, title: "Lissabon", assetIDs: ["p1"])
        func outcome(_ inventory: CollectionInventory, named: Bool) -> Outcome {
            let matches = AlbumMatcher().match([proposal], against: inventory)
            let outcome = Outcome(ProposalSnapshot(generatedAt: Date(), scope: .all, proposals: [proposal], matches: matches))
            return named ? outcome.namingAlbums(Self.madeNames(inventory, library)) : outcome
        }
        #expect(outcome(first, named: false).matches != outcome(second, named: false).matches)
        #expect(outcome(first, named: true).matches == outcome(second, named: true).matches)
        let elsewhere = photos([Made("Portugal", "Lissabon", "p1"), Made("Spanien", "Lissabon", "p1")])
        #expect(outcome(first, named: true).matches != outcome(elsewhere, named: true).matches)
    }

    /// The sequences are what they say: 3 to 10 events, and over 64 seeds every kind of event.
    @Test func theSequencesHaveEveryEvent() {
        let all = (1...64).map { Self.sequence(seed: $0) }
        #expect(all.allSatisfy { (3...10).contains($0.count) })
        let kinds = Set(all.joined().map(\.event.kind))
        #expect(kinds.count == 9, "\(kinds.sorted())")
    }
}
