import Foundation
@testable import AlbumistEngine
import AlbumistCore
@testable import AlbumistStore
import AlbumistTestSupport

/// A148 B12: one run of a sequence of events (`LibraryPropertyTests+Sequences`), with or without its disturbances.
extension LibraryPropertyTests {
    /// One run of a sequence: the iPhone's photos and Photos' albums (`InMemoryPhotoLibrary`) as the events leave them, the
    /// analysis on them, and the changes Albumist made that can still be undone. Some photos may be still to come at the
    /// start (a share drawn by the seed), as with a library that iCloud is still loading.
    final class SequenceRun {
        private(set) var analysis: Analysis
        let photos: InMemoryPhotoLibrary
        /// The database file the app starts again on; nil for the run without disturbances (in memory).
        let file: DatabaseFolder?
        let seed: Int
        private let library: Library
        private(set) var present: Set<AssetID>
        private var toCome: [AssetID]
        private var applied: [ChangePlan] = []
        /// The checks of the first whole run: the scale of the shares of a pause, an end and a full disk.
        private(set) var checksOfAWholeRun: Int?
        /// The disturbances after which other trips were remembered (`TripIdentity`), by their place in the sequence.
        private(set) var remembered: Set<Int> = []
        private let lifecycle = DecisionLifecycleTests()

        init(_ library: Library, seed: Int, file: DatabaseFolder?) throws {
            self.library = library
            self.seed = seed
            self.file = file
            var random = LibraryPropertyTests.random(seed, 0xA148_000D)
            let held = Int.random(in: 0..<3, using: &random) == 0 ? 0 : Double.random(in: 0.1...0.4, using: &random)
            let ids = library.assets.map(\.id)
            toCome = Array(ids.shuffled(using: &random).prefix(Int(held * Double(ids.count))))
            let present = Set(ids).subtracting(toCome)
            self.present = present
            photos = InMemoryPhotoLibrary(assets: Set(ids), collections: library.albums)
            analysis = try Analysis(library.assets.filter { present.contains($0.id) },
                                    albums: library.albums.map { Self.seen($0, of: present) }, storeURL: file?.url)
        }

        /// An album as the iPhone shows it: with those of its photos that are there.
        static func seen(_ album: CollectionSnapshot, of ids: Set<AssetID>) -> CollectionSnapshot {
            var album = album
            album.assetIDs.formIntersection(ids)
            return album
        }

        /// Does one event; `base`: the checks of one whole run.
        func perform(_ step: SequenceStep, base: Int) async throws {
            var random = LibraryPropertyTests.random(seed &* 1_000 &+ step.number, 0xA148_000E)
            if step.event.disturbs {
                let trips = try await rememberedTrips()
                try await disturb(step.event, base: base, using: &random)
                if try await rememberedTrips() != trips { remembered.insert(step.number) }
            } else {
                try await change(step.event, using: &random)
            }
        }

        private func rememberedTrips() async throws -> [TripIdentity]? {
            try await analysis.store.value([TripIdentity].self, forKey: AnalysisPipeline.Key.tripIdentities)
        }

        /// One undisturbed run over the photos there now.
        func analyse() async throws {
            guard try await run() else { throw SequenceFailure(text: "a run without a disturbance did not finish") }
        }

        private func disturb(_ event: SequenceEvent, base: Int, using random: inout RandomLibraryTests.Seeded) async throws {
            switch event {
            case .pause(let share):
                try await stop(after: share, of: base)
            case .restart(let share):
                try await stop(after: share, of: base)
                if let file { analysis = try analysis.restarted(at: file.url, pauseAfterChecks: nil) }
            case .fullDisk(let share):
                try await fillTheDisk(after: share, of: base)
            case .somePhotos(let share):
                let ids = present.sorted()
                let picked = ids.filter { _ in Double.random(in: 0..<1, using: &random) < share }
                await analysis.reader.set(selection: Set(picked.isEmpty ? Array(ids.prefix(1)) : picked))
                await analysis.reader.set(access: .limited)
            case .allPhotos:
                await analysis.reader.set(access: .full)
                await analysis.reader.set(selection: nil)
            case .photosCome, .photosGo, .apply, .undo:
                return
            }
        }

        private func change(_ event: SequenceEvent, using random: inout RandomLibraryTests.Seeded) async throws {
            switch event {
            case .photosCome(let share):
                let count = min(toCome.count, Int((share * Double(toCome.count)).rounded(.up)))
                present.formUnion(toCome.prefix(count))
                toCome.removeFirst(count)
                try await publish()
            case .photosGo(let share):
                let count = min(present.count - 1, max(1, Int((share * Double(present.count)).rounded())))
                guard count > 0 else { return }
                let gone = Set(present.sorted().shuffled(using: &random).prefix(count))
                present.subtract(gone)
                await photos.userEdit { inventory in
                    for var album in inventory.albums where !album.assetIDs.isDisjoint(with: gone) {
                        album.assetIDs.subtract(gone)
                        inventory.upsert(album)
                    }
                }
                try await publish()
            case .apply:
                try await applySafeSuggestions()
            case .undo:
                guard let executed = applied.popLast() else { return }
                let undo = lifecycle.confirmed(UndoPlanner().undoPlan(for: executed, current: try await photos.currentInventory()))
                _ = try await execute(undo, what: "the undo")
            case .pause, .restart, .fullDisk, .somePhotos, .allPhotos:
                return
            }
        }

        /// The reader sees the photos there now, and the albums with those of their photos.
        private func publish() async throws {
            let ids = present
            await analysis.reader.set(assets: library.assets.filter { ids.contains($0.id) })
            let albums = try await photos.currentInventory()
            await analysis.reader.set(inventory: CollectionInventory(albums.collections.values.map { Self.seen($0, of: ids) }))
        }

        private func run() async throws -> Bool {
            do {
                return try await analysis.pipeline.run().isComplete
            } catch {
                throw SequenceFailure(text: "a run failed with \(error)")
            }
        }

        /// A run that stops at a pause after this share of the checks of a whole run.
        private func stop(after share: Double, of base: Int) async throws {
            analysis.conditions.set(pauseAfterChecks: Int(share * Double(base)))
            _ = try await run()
            analysis.conditions.set(pauseAfterChecks: nil)
        }

        /// As in `fullDiskMatters`: the run on the full disk stops on SQLite's "full" error (or ends, if it had nothing
        /// left to write), and the database stays intact.
        private func fillTheDisk(after share: Double, of base: Int) async throws {
            try await stop(after: share, of: base)
            try await analysis.store.fillDiskForTest()
            do {
                _ = try await analysis.pipeline.run()
            } catch let error as SQLiteError where error.code == 13 {
                // SQLITE_FULL: the run stopped on the full disk, as on the iPhone.
            } catch {
                throw SequenceFailure(text: "the run on the full disk failed with \(error) instead of the full disk")
            }
            let report = try await analysis.store.integrityReportForTest()
            guard report == "ok" else { throw SequenceFailure(text: "the database after the full disk: \(report)") }
            try await analysis.store.freeDiskForTest()
        }

        /// The analysis finishes with all photos, the hour passes (a run soon after a stop does not ask Apple for the towns
        /// it cut off, `pauseMatters`), and one more run gives the suggestions. None may hold a photo that is not there, and
        /// yet another run over the same photos and albums changes nothing, neither the suggestions with their albums nor
        /// the trips remembered (Z326: two trips handed one album back and forth with every run).
        func settle() async throws -> Outcome {
            await analysis.reader.set(access: .full)
            await analysis.reader.set(selection: nil)
            analysis.conditions.set(pauseAfterChecks: nil)
            var runs = 1
            while !(try await run()) {
                guard runs < LibraryPropertyTests.maximumRuns else { throw SequenceFailure(text: "not complete after \(runs) runs") }
                runs += 1
            }
            if checksOfAWholeRun == nil { checksOfAWholeRun = analysis.checks }
            analysis.later(by: AnalysisPipeline.foregroundOnlineCooldown + 60)
            guard try await run(), let outcome = try await analysis.outcome() else {
                throw SequenceFailure(text: "the run after the hour did not finish")
            }
            let trips = try await rememberedTrips()
            guard try await run(), let again = try await analysis.outcome() else {
                throw SequenceFailure(text: "one more run over the same photos did not finish")
            }
            let changes = outcome.differences(from: again) + (try await rememberedTrips() == trips ? [] : ["the remembered trips differ"])
            guard changes.isEmpty else {
                throw SequenceFailure(text: "one more run over the same photos and albums changes the result: \(changes.joined(separator: "; "))")
            }
            let stray = outcome.proposals.values.filter { !$0.assetIDs.isSubset(of: present) }.map(\.title).sorted()
            if let title = stray.first { throw SequenceFailure(text: "„\(title)“ holds photos that are no longer there") }
            // The counts the app shows come from the store: after a whole run with all photos it holds exactly those there.
            let stored = try await analysis.store.assetCount()
            guard stored == present.count else {
                throw SequenceFailure(text: "the analysis keeps \(stored) photos, the library has \(present.count)")
            }
            return outcome
        }

        /// "Alle sicheren übernehmen" and "Umsetzen" as `DecisionLifecycleTests.apply` does it, the suggestions in a fixed
        /// order (by title and photos). The planner still makes the albums in the order of the suggestions' ids, which can
        /// differ between the two runs (B12 seed 90), so they are compared by their content (`madeNames`).
        private func applySafeSuggestions() async throws {
            guard let snapshot = try await analysis.pipeline.latestProposals() else {
                throw SequenceFailure(text: "no suggestions to apply")
            }
            let items = lifecycle.acceptSafe(snapshot).sorted { Self.order($0.proposal) < Self.order($1.proposal) }
            guard !items.isEmpty else { return }
            let overrides = OverrideSet(try await analysis.store.overrides())
            let plan = lifecycle.planner.makePlan(from: items, inventory: try await photos.currentInventory(), overrides: overrides)
            applied.append(try await execute(lifecycle.confirmed(plan), what: "applying"))
        }

        static func order(_ proposal: AlbumProposal) -> String {
            "\(proposal.title)|\(proposal.kind)|\(proposal.assetIDs.count)|\(proposal.assetIDs.min()?.rawValue ?? "")"
        }

        /// Runs a plan in Photos and records the albums like the app does (`AppModel.finalize`).
        private func execute(_ plan: ChangePlan, what: String) async throws -> ChangePlan {
            let executed = try await ChangeExecutor(library: photos, store: InMemoryPlanStore()).execute(plan)
            guard executed.status == .completed else { throw SequenceFailure(text: "\(what) ended \(executed.status)") }
            let after = try await photos.currentInventory()
            let states = ManagedAlbumTracker().record(executed, into: try await analysis.store.managedAlbums(), inventory: after)
            try await analysis.store.saveManagedAlbums(states)
            try await publish()
            return executed
        }
    }
}
