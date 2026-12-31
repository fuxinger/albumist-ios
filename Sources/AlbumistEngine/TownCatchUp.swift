import Foundation
import AlbumistCore
import AlbumistStore

/// Who asks Apple for the towns of the photos (Z508).
enum TownAsking: Hashable, Sendable {
    /// A run in the app: only while a lookup is free, never waiting for one (device test 18.11.), and once an hour.
    case run
    /// The refinement while the iPhone charges: all of them, waiting as long as it takes.
    case night
    /// Beside the app after a run (`TownCatchUp`), as many as are free now.
    case quiet
    /// One lookup at each of these places, for the screen that shows their names now ("Dein Zuhause").
    case near([GeoCoordinate])

    var places: [GeoCoordinate]? { if case .near(let places) = self { places } else { nil } }
}

/// How often the towns were asked for, by which way, and since when none is open: for the diagnostic report (Z508).
public struct TownLookups: Hashable, Sendable, Codable {
    public struct Way: Hashable, Sendable, Codable {
        public var asked = 0
        /// Times Apple refused (its rate limit).
        public var refused = 0
    }

    public var run = Way()
    public var quiet = Way()
    public var night = Way()
    public var page = Way()
    /// Photos that waited for their town at the last look; not those whose answer does not fit them (Z491).
    public var open = 0
    /// When the last open one came.
    public var noneOpenSince: Date?
    /// Small cells at a border that still wait for an answer of their own, and how many have had theirs (Z713): photos in the first keep a
    /// country that can be the neighbour's (Z630). Nil: not looked for yet.
    public var bordersOpen: Int?
    public var bordersAsked: Int?

    public init() {}

    mutating func note(_ outcome: PlaceResolutionService.Outcome, by way: TownAsking, at now: Date) {
        let path: WritableKeyPath<Self, Way> = switch way {
        case .run: \.run
        case .quiet: \.quiet
        case .night: \.night
        case .near: \.page
        }
        self[keyPath: path].asked += outcome.onlineRequests
        if outcome.stoppedBecauseThrottled { self[keyPath: path].refused += 1 }
        // One screen's places say nothing about the rest of the library.
        guard way.places == nil else { return }
        let left = outcome.waitingForATown
        if left > 0 { noneOpenSince = nil } else if open > 0 || noneOpenSince == nil { noneOpenSince = now }
        open = left
    }

    public var reportLine: String {
        func say(_ name: String, _ way: Way) -> String { "\(name) \(way.asked)" + (way.refused > 0 ? " (refused \(way.refused))" : "") }
        let end = noneOpenSince.map { "none open since \($0.formatted(.iso8601))" } ?? "photos waiting \(open)"
        let borders = "border cells open \(bordersOpen.map(String.init) ?? "not looked for"), asked \(bordersAsked ?? 0)"
        return "town lookups: "
            + [say("run", run), say("quiet", quiet), say("night", night), say("page", page), end, borders].joined(separator: ", ")
    }
}

/// What one look at the towns still open brought.
public struct TownsAsked: Hashable, Sendable {
    public enum End: Hashable, Sendable {
        /// Every photo that could get a town has been asked for.
        case all
        /// The lookups of this minute are used up (`RequestThrottle.apple`).
        case minuteUsed
        /// Apple refused, or did not answer.
        case refused
        case offline
        /// Pause, the app off screen, heat, Low Power Mode or a low battery.
        case held
        /// A run or a change waits for it.
        case madeWay
        /// "Orte online genauer bestimmen" is off.
        case switchedOff
    }

    /// Lookups sent just now.
    public var sent = 0
    /// Raster cells Apple answered for just now: names may read better than before.
    public var answered = 0
    /// Photos that still wait for their town.
    public var open = 0
    /// With those Apple answered for in vain, as a run counts them (`Report.placesPendingOnline`, `placesAskedInVain`); nil when
    /// it did not come to a look.
    public var pending: Int?
    public var inVain = 0
    public var end = End.held
}

extension PlaceResolutionService.Outcome {
    /// Photos another lookup can give a town: not those Apple answered for with a place across a border (`askedInVain`).
    var waitingForATown: Int { pendingOnline.subtracting(askedInVain).count }
}

extension AnalysisPipeline {
    /// Asks for the towns no photo has yet, beside the app and as many as are free now: home first, then the trips, as a run does
    /// (`resolvePlaces`), but without its limit for one run and its hour of rest. Nobody waits for it: it waits for a run in
    /// progress like `resuggest()`, and ends before the next lookup when one waits for it or `control` is paused. Names and
    /// suggestions follow with `resuggest(always: true, onlyTowns: true)`.
    public func askForOpenTowns(control: AnalysisRunControl = AnalysisRunControl()) async throws -> TownsAsked {
        try await ask(.quiet, control: control)
    }

    /// Asks for the towns of `places` at once, one lookup each at most: where the user lives, for "Dein Zuhause".
    public func askForTowns(near places: [GeoCoordinate], control: AnalysisRunControl = AnalysisRunControl()) async throws -> TownsAsked {
        try await ask(.near(places), control: control)
    }

    private func ask(_ asking: TownAsking, control: AnalysisRunControl) async throws -> TownsAsked {
        await beginRun()
        defer { endRun() }
        (activeControl, askingBeside) = (control, asking)
        defer { (activeControl, askingBeside) = (nil, nil) }
        var asked = TownsAsked()
        guard settings.privacy.allowOnlineGeocoding else { asked.end = .switchedOff; return asked }
        runAccess = await reader.access()
        guard runAccess.canRead, await !stopRequested() else {
            if someoneWaits { asked.end = .madeWay }
            return asked
        }
        // Nothing was open at the last look over the library: not all of it is read again each time the app is opened.
        if asking == .quiet, try await townLookups().noneOpenSince != nil { asked.end = .all; return asked }
        try await keepTownsTheUserKnows()
        let all = try await store.allAssets()
        let trips = try await store.value([Trip].self, forKey: Key.trips) ?? []
        let frequent = (try? await store.value([FrequentPlace].self, forKey: Key.frequentPlaces)) ?? nil
        let outcome = try await resolvePlaces(Self.photos(of: try await storedScope(), all: all, trips: trips, calendar: calendar),
                                              trips: trips, frequent: frequent ?? [], refining: false, asking: asking) { _ in }
        (asked.sent, asked.answered) = (outcome.onlineRequests, outcome.asked.count)
        (asked.open, asked.pending, asked.inVain) = (outcome.waitingForATown, outcome.pendingOnline.count, outcome.askedInVain.count)
        asked.end = if !settings.privacy.allowOnlineGeocoding {
            .switchedOff
        } else if outcome.stoppedAsking || !outcome.reachedAll {
            someoneWaits ? .madeWay : .held
        } else if outcome.stoppedBecauseOffline {
            .offline
        } else if asked.open == 0 {
            .all
        } else if outcome.stoppedAtRequestLimit {
            .minuteUsed
        } else {
            .refused
        }
        return asked
    }

    /// Until this minute has lookups again for more than a few towns.
    nonisolated func untilTownsMayBeAsked() -> Duration {
        geocoderRequests.wait(for: RequestThrottle.apple.maxRequests / 2, at: time.elapsed(), .apple)
    }

    /// The photos a run over `scope` works on: all of them, or one year with the trips that touch it. A photo may be in the year on
    /// any clock (review P1-15).
    static func photos(of scope: OrganizationScope, all: [AssetSnapshot], trips: [Trip], calendar: Calendar) -> [AssetSnapshot] {
        guard let reach = dateRange(of: scope, calendar: calendar, zones: everyClock) else { return all }
        let inYear = Set(all.filter { $0.creationDate.map(reach.contains) ?? false }.map(\.id))
        let tripMembers = Set(trips.filter { !inYear.isDisjoint(with: $0.geotaggedAssetIDs) }.flatMap(\.albumAssetIDs))
        return all.filter { inYear.contains($0.id) || tripMembers.contains($0.id) }
    }

    /// The raster cells asked for before all others: around each of `places`, the one with the most of `photos`, which are those
    /// without a town. Without `places`,
    /// at the user's home of today, then at each former one: one lookup there names most photos of a library, and "Dein Zuhause"
    /// with them. In the order of the trips a new user with many of them read only the region there for days.
    func homeCells(of photos: [AssetSnapshot], near places: [GeoCoordinate]?, raster: inout PlaceRaster) async throws -> [GeoCell] {
        let centers = if let places { places } else { try await homes() }
        return centers.compactMap { center in
            var counts: [GeoCell: Int] = [:]
            for case let spot? in photos.lazy.map(\.usableLocation) where GeoMath.distance(spot, center) <= RecurringPlaceAnswers.matchRadiusMeters {
                counts[raster.cell(spot), default: 0] += 1
            }
            return counts.max { ($0.value, $1.key.description) < ($1.value, $0.key.description) }?.key
        }
    }

    /// Where the user lives today (chosen, or found from the photos, or else the place „Dein Zuhause?“ asks about), then the former homes, the latest first.
    private func homes() async throws -> [GeoCoordinate] {
        let settings = try await homeSettings()
        let today: GeoCoordinate? = switch settings.home(at: nil) {
        case .chosen(let place): place.center
        case .detected: if let home = try await detectedHome() { home.center } else { try await recurringPlaceReport()?.likelyHome?.center }
        case .none: nil
        }
        return (today.map { [$0] } ?? []) + settings.former.sorted { $0.until > $1.until }.map(\.place.center)
    }

    /// A home chosen while only its region was known is called by its town once the photos there have one (Z508); before, it
    /// kept the region for ever. Nothing else of what the user chose changes.
    func nameTheHomes(from photos: [AssetSnapshot]) async throws {
        let settings = try await homeSettings()
        guard !settings.placesWithoutTown.isEmpty else { return }
        let places = try await store.places()
        let named = settings.namingHomes { home in
            HomeName.components(near: home.center, photos: photos.lazy.map { ($0.usableLocation, places[$0.id]?.components) })
        }
        if named != settings { try await store.replaceValue(settings, with: named, forKey: Key.homeSettings, defaults: HomeSettings()) }
    }

    /// - Parameter answered: how many cells at a border had their answer.
    func noteLookups(_ outcome: PlaceResolutionService.Outcome, by way: TownAsking, borders answered: Int) async throws {
        let before = try await townLookups()
        var lookups = before
        lookups.note(outcome, by: way, at: now())
        lookups.bordersOpen = try await store.value(Set<GeoCell>.self, forKey: Key.borderCells)?.count
        if answered > 0 { lookups.bordersAsked = (lookups.bordersAsked ?? 0) + answered }
        if lookups != before { try await store.setValue(lookups, forKey: Key.townLookups) }
    }

    public func townLookups() async throws -> TownLookups {
        ((try? await store.value(TownLookups.self, forKey: Key.townLookups)) ?? nil) ?? TownLookups()
    }
}

/// Asks for the towns still open while the app is on screen, after a run (Z508): a run asks for few and then rests an hour, so a
/// library with hundreds of places read only regions for days. No card says so and no run waits for it. At Apple's pace
/// (`RequestThrottle.apple`), slower after a refusal or offline.
public struct TownCatchUp: Sendable {
    /// The wait after a refusal, offline or while the iPhone is hot or low on battery; doubled each time nothing came.
    static let firstWait: Duration = .seconds(30)
    static let longestWait: Duration = .seconds(600)
    /// The suggestions are made again at most this often on the way, and once at the end: not after each answer.
    static let tellEvery: Duration = .seconds(180)
    private static let slice: Duration = .seconds(1)

    private let pipeline: AnalysisPipeline

    public init(_ pipeline: AnalysisPipeline) { self.pipeline = pipeline }

    /// Until no town is open any more, or `control` is paused (a run starts, the app leaves the screen).
    /// - Parameter untold: towns came before that no suggestion was made with yet.
    /// - Parameter counted: how many photos are still without a town, after each look.
    /// - Parameter tell: makes the suggestions again with the new towns; false when that has to wait (the user is looking at one, an
    ///   album is being made).
    /// - Returns: whether towns came that `tell` has not taken yet.
    public func run(control: AnalysisRunControl, untold: Bool = false, counted: @Sendable (TownsAsked) async -> Void = { _ in },
                    tell: @Sendable () async -> Bool) async -> Bool {
        var untold = untold, wait = Self.firstWait, told = pipeline.time.elapsed()
        while !control.isPaused, !Task.isCancelled {
            guard let asked = try? await pipeline.askForOpenTowns(control: control) else { break }
            if asked.pending != nil { await counted(asked) }
            if control.isPaused || Task.isCancelled { return untold || asked.answered > 0 }
            if asked.answered > 0 { (untold, wait) = (true, Self.firstWait) }
            let ends = asked.end == .all || asked.end == .switchedOff
            if untold, ends || pipeline.time.elapsed() - told >= Self.tellEvery {
                untold = !(await tell())
                told = pipeline.time.elapsed()
            }
            if ends { break }
            // Lookups without one answer: Apple is not asked at full pace for nothing.
            if asked.end == .minuteUsed, asked.answered > 0 || asked.sent == 0 {
                await sleep(max(Self.slice, pipeline.untilTownsMayBeAsked()), control)
            } else if asked.end == .madeWay {
                // Nobody refused: it goes on as soon as the other is through (`beginRun`).
                await sleep(Self.slice, control)
            } else {
                await sleep(wait, control)
                wait = min(wait * 2, Self.longestWait)
            }
        }
        return untold
    }

    /// In short slices: a run that starts does not wait for it, and neither does the end of the app's time on screen.
    private func sleep(_ duration: Duration, _ control: AnalysisRunControl) async {
        var left = duration
        while left > .zero, !control.isPaused, !Task.isCancelled {
            let part = min(left, Self.slice)
            guard (try? await pipeline.time.sleep(part)) != nil else { return }
            left -= part
        }
    }
}
