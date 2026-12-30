#if ALBUMIST_OWNER
import Foundation
import Observation
import UIKit
import AlbumistCore
import AlbumistMap

/// Plays the film of every trip once, one after the other, and keeps what each measured (`OwnerFilm`): on Fuchs' own iPhone, as he would see
/// it. It goes on by itself; the film's own X, or leaving the page, stops it, and the next time it goes on with the films that are left.
///
/// A film played here is none the user watched: no free film is used, the start page's offer and the reminders stay as they are, the trip's
/// album begins as before, and the diagnostic report still names the film he saw last (`FilmRequest.isCheck`).
@MainActor @Observable
final class OwnerFilms {
    static let shared = OwnerFilms()

    enum Stage {
        case closed
        /// Between two films; nil: the next one comes.
        case between(OwnerWait?)
        case plays(FilmRequest)
    }

    private(set) var stage = Stage.closed
    /// The trips with a film, the newest first; nil until looked for.
    private(set) var trips: [AlbumistID]?
    private(set) var kept: OwnerKept<OwnerFilm>
    /// Which film of how many plays, of this time.
    private(set) var place = (number: 0, count: 0)
    /// The page is on the screen (`OwnerFilmsStage`).
    @ObservationIgnored var isActive = true { didSet { if !isActive { timesLeft += 1 } } }
    /// How often the app was left: nothing runs meanwhile, and the film stands still when it is back.
    @ObservationIgnored private var timesLeft = 0

    @ObservationIgnored private var run: Task<Void, Never>?
    @ObservationIgnored private let defaults: UserDefaults
    /// Whether there is too little room for the next film.
    @ObservationIgnored private let isShort: @MainActor () -> Bool
    private static let key = "ownerCheck.films"

    var isOpen: Bool { if case .closed = stage { false } else { true } }
    var left: [AlbumistID] { kept.left(of: (trips ?? []).map(\.rawValue)).map { AlbumistID($0) } }
    /// A film with its album, before one was measured, and the pause after each, seconds.
    static let usual = 110.0, between = 8.0
    /// What is left, or all of it again when nothing is: how long it takes, seconds.
    var secondsLeft: Double { kept.seconds(for: left.isEmpty ? trips?.count ?? 0 : left.count, usual: Self.usual, between: Self.between) }

    init(defaults: UserDefaults = .standard, build: String = AppInfo.version, isShort: @escaping @MainActor () -> Bool = { OwnerMemory.needsNewStart() }) {
        (self.defaults, self.isShort) = (defaults, isShort)
        kept = OwnerKept(defaults.data(forKey: Self.key), build: build)
    }

    /// Which trips play as a film now.
    func look(_ model: AppModel) async {
        await model.travel.load(model, for: model.startTravelKey)
        trips = model.proposals.filter { $0.kind == .trip && model.travel.plays($0.id) }
            .sorted { ($0.dateRange?.start ?? .distantPast) > ($1.dateRange?.start ?? .distantPast) }.map(\.id)
    }

    /// Plays the films that are left, or all of them again. `done`: true when the last one has played, false when it was stopped before.
    func play(_ model: AppModel, again: Bool = false, done: @escaping @MainActor (_ isWhole: Bool) -> Void = { _ in }) {
        if again { change { $0 = .init(build: $0.build) } }
        if left.isEmpty { return done(true) }
        play(left, request: { await Self.request($0, model) }, done: done)
    }

    func play(_ trips: [AlbumistID], request: @escaping @MainActor (AlbumistID) async -> FilmRequest?, done: @escaping @MainActor (Bool) -> Void = { _ in }) {
        guard run == nil, !trips.isEmpty else { return done(false) }
        place = (0, trips.count)
        stage = .between(nil)
        run = Task {
            let watched = WorldMapDiagnostics.keptFilm
            defer { OwnerMemoryWatch.shared.ends() }
            for trip in trips where !Task.isCancelled {
                place.number += 1
                OwnerMemoryWatch.shared.enters("film \(place.number)")
                await plays(trip, request: request)
            }
            if !Task.isCancelled, let last = trips.last { await warns(after: last) }
            WorldMapDiagnostics.keptFilm = watched
            let isDone = !Task.isCancelled
            (stage, run) = (.closed, nil)
            done(isDone)
        }
    }

    func stop() { run?.cancel() }

    // MARK: One film

    /// Until it played, or this was stopped: a film the app was left in, or that a call lay over, plays again from its beginning.
    private func plays(_ trip: AlbumistID, request: (AlbumistID) async -> FilmRequest?) async {
        while !Task.isCancelled {
            stage = .between(nil)
            await isReady()
            guard !Task.isCancelled else { return }
            let played = Date(), begun = ContinuousClock.now, watch = OwnerFilmWatch()
            var end = OwnerFilm.End.unmade
            if var film = await request(trip), !Task.isCancelled {
                film.check = watch
                stage = .plays(film)
                guard let isWhole = await isOver(watch, since: begun) else { continue }
                end = isWhole ? .whole : .stuck
            }
            guard !Task.isCancelled else { return }
            let seconds = (begun.duration(to: .now) / .milliseconds(100)).rounded() / 10
            // The album that closes the film still lies there.
            if end == .whole { try? await Task.sleep(for: .seconds(4)) }
            stage = .between(nil)
            // Off the screen it says its last word, also one that was not over; then nothing of it stays in memory, as after its X.
            try? await Task.sleep(for: .seconds(2))
            FilmWarmMapPool.shared.purge()
            FilmSnapshotGround.shared.rest()
            // Apple's map gives back what it has a moment later.
            try? await Task.sleep(for: .seconds(2))
            let left = watch.left()
            change {
                $0.keep(OwnerFilm(trip: trip.rawValue, played: played, build: $0.build, end: end, seconds: seconds, measured: watch.measured, left: left))
            }
            return
        }
    }

    /// Tells the app, and Apple's map in it, once that memory runs short, as iOS would: graphics memory that goes then was only kept in store, what stays
    /// is held by somebody (BEFUNDE Z802). The diagnostic report goes on naming iOS' own last warning.
    private func warns(after trip: AlbumistID) async {
        let real = BackgroundRunLog.entry.lastMemoryWarning
        OwnerMemoryWatch.shared.enters("memory warning of its own")
        NotificationCenter.default.post(name: UIApplication.didReceiveMemoryWarningNotification, object: UIApplication.shared)
        try? await Task.sleep(for: .seconds(3))
        BackgroundRunLog.update { $0.lastMemoryWarning = real }
        let graphics = FilmMemory.reading()?.graphics
        change { kept in
            guard var film = kept.items.first(where: { $0.trip == trip.rawValue }) else { return }
            film.left?.warned = graphics
            kept.keep(film)
        }
    }

    /// true: it played to its end, false: it did not in time, nil: the app was left, or this was stopped.
    private func isOver(_ watch: OwnerFilmWatch, since begun: ContinuousClock.Instant) async -> Bool? {
        let before = timesLeft
        while watch.measured == nil {
            guard begun.duration(to: .now) < .seconds(OwnerFilm.longest) else { return false }
            try? await Task.sleep(for: .milliseconds(500))
            _ = OwnerMemoryWatch.shared.isShort()
            watch.look()
            guard !Task.isCancelled, isActive, timesLeft == before else { return nil }
        }
        return true
    }

    private func isReady() async {
        while !Task.isCancelled, let wait = OwnerWait(Self.iphone(isActive: isActive, isShort: isShort())) {
            if case .between(let shown) = stage, shown != wait { stage = .between(wait) }
            try? await Task.sleep(for: .seconds(2))
        }
    }

    static func iphone(isActive: Bool, isShort: Bool? = nil) -> OwnerWait.Iphone {
        UIDevice.current.isBatteryMonitoringEnabled = true
        let battery = UIDevice.current.batteryState, info = ProcessInfo.processInfo
        return .init(isActive: isActive, isOnPower: battery == .unknown ? nil : battery != .unplugged, savesPower: info.isLowPowerModeEnabled,
                     isHot: [.serious, .critical].contains(info.thermalState), isShort: isShort ?? OwnerMemory.needsNewStart())
    }

    /// The film as the start page plays it (`StartTravel.film`), without counting for the free films.
    private static func request(_ id: AlbumistID, _ model: AppModel) async -> FilmRequest? {
        await model.travel.load(model, for: model.startTravelKey)
        guard let map = model.travel.map, let trip = map.trip(id), map.film(trip).kind == .film else { return nil }
        await map.leaveOutAlike(trip)
        return FilmRequest(journey: trip, photos: map.lookedPhotos(trip), map: .satellite, free: nil, homes: map.summary?.homes(of: trip),
                           book: map.book(trip))
    }

    private func change(_ step: (inout OwnerKept<OwnerFilm>) -> Void) {
        step(&kept)
        defaults.set(try? JSONEncoder().encode(kept), forKey: Self.key)
    }
}
#endif
