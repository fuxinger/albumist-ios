import Foundation
import AlbumistCore
import AlbumistStore

/// Reads and stores for the self-check (A157). It only reads what the analysis stored and writes three values of its own
/// (`SelfCheckKey`); photos, albums, suggestions and decisions stay as they are.
extension AnalysisPipeline {
    /// Results of the analysis like the trips: „Analyse neu aufbauen“ drops them, and the safety copy leaves them out. Under
    /// another prefix they would count as the user's own (`AlbumistStore.hasSafetyData`), and a new database with nothing but
    /// a self-check in it would never get the user's decisions back from the copy.
    enum SelfCheckKey {
        static let record = "analysis.selfCheck"
        static let lastRun = "analysis.selfCheckRun"
        /// What the user answered with „Stimmt“: a decision, so it stays when the analysis is rebuilt, and the safety copy has it.
        static let confirmed = "user.selfCheckConfirmed"
    }

    /// What the self-check found so far; empty before the first pass and when this build cannot read it.
    public nonisolated func selfCheckRecord() async -> SelfCheckRecord {
        (try? await store.value(SelfCheckRecord.self, forKey: SelfCheckKey.record)) ?? SelfCheckRecord()
    }

    /// The hints the user answered with „Stimmt“.
    public nonisolated func selfCheckConfirmed() async throws -> SelfCheckSummary.Confirmed {
        try await store.value(SelfCheckSummary.Confirmed.self, forKey: SelfCheckKey.confirmed) ?? .init()
    }

    /// Stores the answers; it changes no trip, no album and no photo, and the next check still counts the case.
    public nonisolated func setSelfCheckConfirmed(_ confirmed: SelfCheckSummary.Confirmed) async throws {
        try await store.setValue(confirmed, forKey: SelfCheckKey.confirmed)
    }

    /// A digest of all the user set and decided; not the clock of a home the analysis found itself (`SelfCheckRun.library`).
    /// Asked for as a run begins and again after it: only what stayed the same all along is what its suggestions were made
    /// from (S6). nil when something cannot be read: nothing is compared then.
    public func selfCheckUserState() async -> UInt64? {
        do {
            var parts: [Any] = [settings, try await store.managedAlbums()]
            parts.append(OverrideSet(try await store.overrides()))
            parts.append(try await tripCorrections())
            parts.append(try await recurringPlaceAnswers())
            parts.append(try await homeSettings())
            parts.append(try await heldSuggestions())
            parts.append(try await store.value([AlbumistID: ProposalDecision].self, forKey: Key.decisions) ?? [:])
            parts.append(try await store.value([AlbumistID: String].self, forKey: Key.titles) ?? [:])
            parts.append(try await pendingHomeChange() != nil)
            return SelfCheckDigest.of(parts)
        } catch {
            return nil
        }
    }

    /// The suggestions that stay as the user chose them, whatever the trips are now: chosen before the trips changed
    /// (`HeldSuggestions`; one may have the id of a trip of today and other photos), or of the early set, so no trip of today.
    public func suggestionsKept(in snapshot: ProposalSnapshot, trips: [Trip]) async -> Set<AlbumistID> {
        let today = Set(trips.map(\.id)), held = (try? await heldSuggestions()) ?? []
        return Set(held.map(\.id)).union(snapshot.proposals.lazy.filter { $0.kind == .trip && !today.contains($0.id) }.map(\.id))
    }

    /// The pass after a complete run, on what the overview shows now. `userState`: `selfCheckUserState` as the run began.
    /// `offeredEarly`: the run showed trips and places before its end (`Report.earlyProposals`); what the user chose of those
    /// stays for this run only, so the next one may differ.
    ///
    /// `startedWith`: the settings as the run began; with others now (trips switched on since) the suggestions are not theirs.
    ///
    /// Away from the main thread and from this actor. nil, and nothing stored, when its task was cancelled (a new run), the
    /// settings changed, there is no photo to check (Z522: five ticks for an empty library, or for one that could not be read)
    /// or nothing could be stored: the numbers before stay, with their build.
    public nonisolated func selfCheck(afterRunOn input: SelfCheckInput, startedWith settings: OrganizationSettings, userState: UInt64?,
                                      offeredEarly: Bool, build: String) async -> SelfCheckRecord? {
        guard settings == input.settings, !input.facts.isEmpty else { return nil }
        var input = input
        input.kept.formUnion(await suggestionsKept(in: input.snapshot, trips: input.trips))
        if let zone = try? await homeTimeZone() { input.calendar.timeZone = zone }
        let looked = input, started = ContinuousClock.now
        let user = userState == nil || offeredEarly ? nil : await selfCheckUserState()
        let before = (try? await store.value(SelfCheckRun.self, forKey: SelfCheckKey.lastRun)) ?? nil
        let pass = Task.detached(priority: .utility) { () -> (findings: SelfCheckFindings, run: SelfCheckRun?)? in
            guard var found = SelfCheck.findings(in: looked, stoppingWhen: { Task.isCancelled }) else { return nil }
            guard let user, user == userState else {
                found.skip([.secondRunDiffers], .nothingToCompare)
                return (found, nil)
            }
            let run = SelfCheckRun(looked, user: user, build: build)
            if let differences = before.flatMap(run.differences) {
                found.note(.secondRunDiffers, at: differences.now, count: differences.count)
            } else {
                found.skip([.secondRunDiffers], .nothingToCompare)
            }
            return (found, run)
        }
        let result = await withTaskCancellationHandler { await pass.value } onCancel: { pass.cancel() }
        guard let result, !Task.isCancelled else { return nil }
        return await add(result.findings, .init(build: build, photos: input.facts.count, seconds: started.duration(to: .now).inSeconds, date: Date()),
                         atNight: false, lastRun: .some(result.run))
    }

    /// The pass of the night (N1, N2), on power after everything else: the trips of the library as it is stored, detected again
    /// on copies changed in ways that must not matter. `night`: any number that is another one each night. `stop` is asked
    /// all the time; what was checked until then counts, the rest reads as stopped. nil without a photo, as after a run.
    public nonisolated func selfCheck(atNight night: Int, build: String, stoppingWhen stop: @escaping @Sendable () -> Bool) async -> SelfCheckRecord? {
        let started = ContinuousClock.now
        var found = SelfCheckFindings(), photos = 0
        do {
            let input = try await nightInput()
            photos = input?.detection.assets.count ?? 0
            if input != nil, photos == 0 { return nil }
            let pass = Task.detached(priority: .utility) { () -> SelfCheckFindings in
                guard let input else {
                    var off = SelfCheckFindings()
                    off.skip(SelfCheckKind.night, .tripsOff)
                    return off
                }
                return Self.findings(of: input.detection, stored: input.stored, night: night) { Task.isCancelled || stop() }
            }
            found = await withTaskCancellationHandler { await pass.value } onCancel: { pass.cancel() }
        } catch {
            found.skip(SelfCheckKind.night, .failed)
        }
        return await add(found, .init(build: build, photos: photos, seconds: started.duration(to: .now).inSeconds, date: Date()), atNight: true, lastRun: nil)
    }

    /// The library and all the trips were found with, and the trips stored; nil when trips are off.
    private func nightInput() async throws -> (detection: SelfCheckDetection, stored: SelfCheckDetection.Trips)? {
        guard settings.enabledAreas.contains(.trips) else { return nil }
        var calendar = Calendar.albumistDefault
        calendar.timeZone = try await homeTimeZone()
        let detection = SelfCheckDetection(assets: try await store.allAssets(), configuration: settings.trips.advanced, calendar: calendar,
                                           corrections: try await tripCorrections(), answers: try await answersAndRegularPlaces(),
                                           home: try await homeSettings())
        let trips = try await store.value([Trip].self, forKey: Key.trips) ?? []
        return (detection, Set(trips.map { Set($0.geotaggedAssetIDs) }))
    }

    static func findings(of detection: SelfCheckDetection, stored: SelfCheckDetection.Trips, night: Int, stoppingWhen stop: () -> Bool) -> SelfCheckFindings {
        var found = SelfCheckFindings()
        found.skip(SelfCheckKind.night, .stopped)
        guard let baseline = try? detection.baseline(stoppingWhen: stop) else { return found }
        // Something changed since the analysis (a photo, an answer), and no run looked at it yet.
        guard baseline.trips == stored else {
            found.skip(SelfCheckKind.night, .changedMeanwhile)
            return found
        }
        var counts: [SelfCheckKind: Int] = [:]
        let changes = SelfCheckDetection.changes(ofNight: night)
        for (index, change) in changes.enumerated() {
            do {
                let difference = try detection.difference(after: change, from: baseline, homeMayChange: true, stoppingWhen: stop)
                // Of several changes of one kind the one that moves most, not their sum: they find the same trips.
                counts[change.kind] = max(counts[change.kind] ?? 0, difference.count)
                counts[.tripsDependOnTheHome] = max(counts[.tripsDependOnTheHome] ?? 0, difference.byHome)
            } catch is SelfCheckDetection.NothingToCompare {
                // Another change of its kind may still be compared.
            } catch {
                return found
            }
            guard !changes[(index + 1)...].contains(where: { $0.kind == change.kind }) else { continue }
            if let count = counts[change.kind] { found.note(change.kind, count: count) } else { found.skip([change.kind], .notWithThisLibrary) }
        }
        found.note(.tripsDependOnTheHome, count: counts[.tripsDependOnTheHome] ?? 0)
        return found
    }

    /// Adds a pass to the record. `lastRun`: what the next run is compared with (`.some(nil)`: nothing), nil to keep it.
    private func add(_ findings: SelfCheckFindings, _ pass: SelfCheckRecord.Pass, atNight: Bool, lastRun: SelfCheckRun??) async -> SelfCheckRecord? {
        var record = await selfCheckRecord()
        record.add(findings, pass: pass, atNight: atNight)
        var values: [String: any Encodable & Sendable] = [SelfCheckKey.record: record], removing = Set<String>()
        if let lastRun {
            if let run = lastRun { values[SelfCheckKey.lastRun] = run } else { removing = [SelfCheckKey.lastRun] }
        }
        guard (try? await store.setValues(values, removing: removing)) != nil else { return nil }
        return record
    }
}

extension Duration {
    var inSeconds: Double { Double(components.seconds) + Double(components.attoseconds) / 1e18 }
}
