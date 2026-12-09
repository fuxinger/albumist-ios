import Foundation
import Testing
@testable import AlbumistEngine
@testable import AlbumistCore
import AlbumistStore
import AlbumistWorldMap
import AlbumistTestSupport

/// Z122: "Fortsetzen" on 50,000 photos. The run that goes on runs the first steps again before it
/// is back where it stopped; meanwhile the card says "Macht da weiter, wo sie aufgehört hat",
/// holds the count where it stopped (TestFlight run 44461253154: the count of the step it read
/// again beside "Gleich wieder bei Schritt 4" went back to 36 once it was there) and moves the
/// number only by the honest share of the time worked (`ResumedRun.spend`: on 50,000 photos
/// about 0.13 % in 10 s). So nothing on the card moved for the whole catch-up: 13.6–14.7 s on
/// three Sundays (stress runs 44998042049, 46240126144, 47588972937; limit 10 s). The simulated
/// full run (`FullRunDisplayTests`, (h)) never saw it: it simulates at most the owner's 5,683
/// photos, where the catch-up is short and the number moves fast enough.
///
/// Now the card names the step it checks again, with that step's own count, once the catch-up
/// has lasted `AnalysisCardState.recheckShownAfter` ("Vorher kurz: Reisen werden erkannt ·
/// 12.000 von 38.234 Fotos", `AnalysisText.rechecking`).
@Suite("Catching up after Fortsetzen: what moves on the card")
struct CatchUpLineTests {
    typealias Position = AnalysisCardState.Position

    /// The inputs of a run that goes on from 210 of 50,247 photos in the image step (step 4), as
    /// `AppModel.updateCard` makes them: the step it re-reads now and how long the run has run.
    static func catchingUp(at position: Position?, for running: Duration) -> AnalysisCardState.Inputs {
        var i = AnalysisCardState.Inputs()
        i.isRunning = true
        i.runningFor = running
        i.position = position
        i.catchingUp(stage: AnalysisPipeline.Stage.content.number, completed: 210, total: 50_247)
        return i
    }

    static let trips = Position(step: .trips, completed: 12_000, total: 38_234)

    /// Shown once the catch-up has lasted 3 s, with the real count of the step it re-reads; the
    /// count above (the card's position) stays where the run stopped.
    @Test func theStepItChecksAgainIsNamedWithItsOwnCount() throws {
        #expect(AnalysisCardState.rechecking(Self.catchingUp(at: Self.trips, for: .seconds(2.9))) == nil,
                "before 3 s: most libraries are back by then, the line would only flash")
        let i = Self.catchingUp(at: Self.trips, for: .seconds(3))
        #expect(AnalysisCardState.rechecking(i) == Self.trips)
        let held = Position(step: .content, completed: 210, total: 50_247)
        #expect(AnalysisCardState.resolve(i) == .running(held, slower: nil, appleWait: false, catchingUp: 4))
        // A step without a count yet ("Reisen werden erkannt" before its first count) is named.
        let starting = Position(step: .trips, completed: 0, total: 0)
        #expect(AnalysisCardState.rechecking(Self.catchingUp(at: starting, for: .seconds(4))) == starting)
        // Slower because the iPhone is warm: still catching up, still said.
        var warm = i
        warm.slower = .warm
        #expect(AnalysisCardState.rechecking(warm) == Self.trips)
    }

    /// Only while the card says "Macht da weiter": not once the run is at the step it goes back
    /// to, nor in any state that is not that run working.
    @Test func onlyWhileTheCardSaysItGoesOn() {
        let long = Duration.seconds(30)
        let back = Position(step: .content, completed: 210, total: 50_247)
        #expect(AnalysisCardState.rechecking(Self.catchingUp(at: back, for: long)) == nil, "back at the step it stopped in")
        #expect(AnalysisCardState.rechecking(Self.catchingUp(at: nil, for: long)) == nil, "nothing reported yet")
        var notCatchingUp = AnalysisCardState.Inputs()
        notCatchingUp.isRunning = true
        notCatchingUp.runningFor = long
        notCatchingUp.position = Self.trips
        #expect(AnalysisCardState.rechecking(notCatchingUp) == nil, "a run that does not go on from further ahead")
        var cases: [(String, AnalysisCardState.Inputs)] = []
        var stopped = Self.catchingUp(at: Self.trips, for: long)
        stopped.isRunning = false
        cases.append(("not running", stopped))
        var pausing = Self.catchingUp(at: Self.trips, for: long)
        pausing.pausingFor = .seconds(1)
        cases.append(("Pause tapped", pausing))
        var hot = Self.catchingUp(at: Self.trips, for: long)
        hot.waiting = .thermal
        cases.append(("waits for the iPhone to cool", hot))
        var battery = Self.catchingUp(at: Self.trips, for: long)
        battery.waiting = .batteryLow
        cases.append(("waits for charging", battery))
        var photos = Self.catchingUp(at: Self.trips, for: long)
        photos.photosNotResponding = true
        cases.append(("Photos does not answer", photos))
        var check = Self.catchingUp(at: Self.trips, for: long)
        check.isQuickCheck = true
        cases.append(("quick check", check))
        for (name, inputs) in cases {
            #expect(AnalysisCardState.rechecking(inputs) == nil, "\(name)")
        }
    }

    /// Photos as PhotoKit reads them (a report every 250) and no network, as in the stress test
    /// (`test12_StressManyPhotosICloudOnlyOffline`).
    static func pipeline(store: AlbumistStore, reader: InMemoryLibraryReader) throws -> AnalysisPipeline {
        AnalysisPipeline(store: store, reader: reader, analyzer: AnalysisCoverageTests.Analyzer(),
                         geocoder: LoadTests.OfflineGeocoder(), map: AnalysisCoverageTests.map, conditions: FakeConditions(),
                         settings: AnalysisCoverageTests.settings())
    }

    /// The device takes this many times as long as Linux, as for the trips step at 50,000 photos
    /// (`tripsStepGapsAtFiftyThousand`: "10 s on the device, Linux 3x faster as the lower
    /// bound"). Measured for this catch-up: 6.5–7.1 s here, 14.2 s on the simulator of the stress
    /// run 47588972937 (the same library: 50,247 photos, nearly all with a location), about 2.2x.
    static let deviceFactor = 3.0

    /// The stress test with 50,000 photos on Linux: paused in the image step, then "Fortsetzen".
    /// Every report of the run that goes on, until it is back in the image step, as the card
    /// shows it and the stress test reads it (the app's record of title and VoiceOver value,
    /// `ProgressLineLog`): the held count, the step it checks again, the map pass. At the
    /// device's pace (`deviceFactor`), that line changes at least every 10 s, as everywhere else
    /// (limit of 15.11.); the number is left out, its move is too slow to count on here.
    @Test func theLineMovesWhileItCatchesUpOnFiftyThousandPhotos() async throws {
        let store = try AlbumistStore(url: nil)
        let reader = InMemoryLibraryReader(assets: LoadTests.stressLibrary(50_000), progressEvery: 250)
        let pipeline = try Self.pipeline(store: store, reader: reader)
        let stop = try await Self.stopInTheImageStep(pipeline)
        let timeline = try await Self.reportsUntilBack(pipeline)
        let backAt = try #require(timeline.firstIndex { $0.progress.stage.number >= AnalysisPipeline.Stage.content.number },
                                  "the run never got back to the image step")
        let catchUp = timeline[backAt].at.seconds
        let now = Self.longestStill(timeline, backAt: backAt, stop: stop, recheck: true)
        let before = Self.longestStill(timeline, backAt: backAt, stop: stop, recheck: false)
        print("CATCHUP 50,000 photos: back in the image step after \(String(format: "%.2f", catchUp)) s on Linux "
              + "(device about \(String(format: "%.1f", catchUp * Self.deviceFactor)) s), \(backAt) reports; longest still "
              + "\(String(format: "%.1f", now.seconds)) s at '\(now.line)' (before Z122: \(String(format: "%.1f", before.seconds)) s)")
        for report in timeline[...backAt] {
            print("CATCHUP +\(String(format: "%.2f", report.at.seconds)) s: \(Self.line(report, stop: stop, recheck: true))")
        }
        #expect(now.seconds <= 10, "the card stood still \(String(format: "%.1f", now.seconds)) s at '\(now.line)'")
        // The step it re-reads was named, unless the whole catch-up was shorter than the wait for it.
        let named = timeline[..<backAt].contains { Self.line($0, stop: stop, recheck: true).contains("Vorher kurz") }
        #expect(named || catchUp * Self.deviceFactor < AnalysisCardState.recheckShownAfter.seconds,
                "a catch-up of \(String(format: "%.1f", catchUp * Self.deviceFactor)) s never named the step it checks again")
    }

    typealias Report = (at: Duration, progress: AnalysisPipeline.Progress)

    /// The first run, paused by the user in the image step after 200 photos: where it stopped.
    static func stopInTheImageStep(_ pipeline: AnalysisPipeline) async throws -> AnalysisPipeline.Progress {
        let first = AnalysisRunControl()
        let stoppedAt = Locked<AnalysisPipeline.Progress?>(nil)
        let paused = try await pipeline.run(control: first, onProgress: { p in
            guard p.stage == .content else { return }
            stoppedAt.withLock { $0 = p }
            if p.completed >= 200 { first.pause() }
        })
        #expect(paused.pausedBecause == .userPaused)
        return try #require(stoppedAt.withLock { $0 })
    }

    /// The run after "Fortsetzen": every report with its time since the start, until it is back
    /// in the image step (paused there).
    static func reportsUntilBack(_ pipeline: AnalysisPipeline) async throws -> [Report] {
        let again = AnalysisRunControl()
        let start = ContinuousClock.now
        let reports = Locked<[Report]>([])
        _ = try await pipeline.run(control: again, onProgress: { p in
            reports.withLock { $0.append((ContinuousClock.now - start, p)) }
            if p.stage.number >= AnalysisPipeline.Stage.content.number { again.pause() }
        })
        return reports.withLock { $0 }
    }

    /// The line as the app records it, from the start of the run ("Macht da weiter", the held
    /// count, for `nil`) until it is back, at the device's pace; with `recheck` false the same
    /// line before Z122, without the step it checks again.
    static func line(_ report: Report?, stop: AnalysisPipeline.Progress, recheck: Bool) -> String {
        var text = "Macht da weiter \(stop.completed)/\(stop.total)"
        guard let report else { return text }
        let p = report.progress
        let position = Position(step: AnalysisStep(p.stage), completed: p.completed, total: p.total)
        var i = catchingUp(at: position, for: report.at * deviceFactor)
        i.catchingUp(stage: stop.stage.number, completed: stop.completed, total: stop.total)
        if recheck, let now = AnalysisCardState.rechecking(i) {
            text += " | Vorher kurz: \(now.step)" + (now.hasCount ? " \(now.completed)/\(now.total)" : "")
        }
        if p.stage == .places, let pass = p.mapPass, pass.checked < pass.of { text += " | Karte \(pass.checked)/\(pass.of)" }
        return text
    }

    /// The longest time that line stood still before the run was back (`backAt`), at the
    /// device's pace, and the line that stood.
    static func longestStill(_ timeline: [Report], backAt: Int, stop: AnalysisPipeline.Progress,
                             recheck: Bool) -> (seconds: Double, line: String) {
        var shown = line(nil, stop: stop, recheck: recheck)
        var since = Duration.zero
        var longest = (seconds: 0.0, line: shown)
        for report in timeline[..<backAt] {
            let now = line(report, stop: stop, recheck: recheck)
            guard now != shown else { continue }
            let still = (report.at - since).seconds * deviceFactor
            if still > longest.seconds { longest = (still, shown) }
            (shown, since) = (now, report.at)
        }
        let last = (timeline[backAt].at - since).seconds * deviceFactor
        return last > longest.seconds ? (last, shown) : longest
    }
}
