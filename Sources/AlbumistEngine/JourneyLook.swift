import Foundation
import AlbumistCore
import AlbumistStore

/// What the app asks of a first run that shows „Deine Zeitreise“ (A195, E30-143).
public struct JourneyRequest: Sendable {
    /// Whether the iPhone has the photo sharp enough to show it large; nothing is loaded from iCloud („Kein Laden aus iCloud; liegt
    /// ein Foto nicht scharf vor, ein anderes“). Asked only of photos that may be shown.
    public var isSharp: @Sendable (AssetSnapshot) async -> Bool
    /// How long Photos may take to say so. Without an answer the search ends, and the analysis goes on.
    public var answersWithin: Duration = .seconds(5)
    /// Told what is found, from any thread, in order.
    public var onNews: @Sendable (JourneyNews) -> Void

    public init(isSharp: @escaping @Sendable (AssetSnapshot) async -> Bool, onNews: @escaping @Sendable (JourneyNews) -> Void) {
        self.isSharp = isSharp
        self.onNews = onNews
    }
}

/// How far the search for the journey's photos is.
public struct JourneyNews: Sendable, Hashable {
    /// The years and photos so far, once there is enough to begin; the years stay, later news only add photos.
    public var journey: TimeJourney?
    /// Nothing more comes. Without a journey there is none: too few years with a sure trip, too few photos that may be shown.
    public var isOver: Bool
    /// The search ended early (a Pause, a hot iPhone, Photos not answering): a later run may still find one.
    public var wasStopped = false
    /// How many photos of the library each year has, for the line of lights.
    public var photosPerYear: [Int: Int]
    /// Photos of the library whose pictures are looked at by now („n von N Fotos“).
    public var looked: Int

    public init(journey: TimeJourney?, isOver: Bool, wasStopped: Bool = false, photosPerYear: [Int: Int], looked: Int) {
        (self.journey, self.isOver, self.wasStopped, self.photosPerYear, self.looked) = (journey, isOver, wasStopped, photosPerYear, looked)
    }

    /// There is no journey, and none comes.
    public static let none = JourneyNews(journey: nil, isOver: true, photosPerYear: [:], looked: 0)
}

/// What the search did, for the diagnostic report: only numbers.
public struct JourneyReport: Sendable, Hashable, Codable {
    /// Years with a sure trip, and their photos to look at at most.
    public var years = 0
    public var candidates = 0
    /// Photos looked at, those that may be shown, and of those the ones that are not sharp on the iPhone.
    public var looked = 0
    public var shown = 0
    public var onlyInCloud = 0
    /// Photos that could not be read; the image step tries them as always.
    public var failed = 0
    /// Of `looked`: photos whose utility check failed (`AnalysisPipeline.Report.utilityCheckFailed`).
    public var utilityCheckFailed = 0
    /// Stops and photos of the journey; 0: none.
    public var stops = 0
    public var photos = 0
    /// Choosing the photos to look at, until the journey could begin, and the whole search.
    public var planSeconds: Double = 0
    public var beganAfterSeconds: Double?
    public var seconds: Double = 0
}

/// The search while it runs (`AnalysisPipeline.lookAhead`).
struct LookAhead: Sendable {
    /// One look at a photo.
    enum Look: Sendable {
        /// `isSharp` nil: Photos did not say, or a Pause came first.
        case read(ContentAnalysis, isNew: Bool, shows: Bool, isSharp: Bool?)
        case failed(isAnalyzer: Bool, stops: Bool)
    }

    /// Photos of the library looked at before, and when the search began.
    let before: Int
    let start: Duration
    let wanted: JourneyRequest
    var report = JourneyReport()
    var news: JourneyNews
    var search: JourneySearch?
    /// Read, not stored yet.
    var unsaved: [(AssetID, ContentAnalysis)] = []
    /// No further photo is begun.
    var ended = false
    /// Errors of the analyzer in a row.
    private var failures = 0

    init(before: Int, start: Duration, wanted: JourneyRequest) {
        (self.before, self.start, self.wanted) = (before, start, wanted)
        news = JourneyNews(journey: nil, isOver: false, photosPerYear: [:], looked: before)
    }

    /// Counts a look; its rank when the journey may show the photo.
    mutating func note(_ look: Look, of photo: AssetSnapshot) -> Double? {
        switch look {
        case .read(let result, let isNew, let shows, let isSharp):
            failures = 0
            if isNew { unsaved.append((photo.id, result)) }
            guard shows else { return nil }
            report.shown += 1
            // What was read stays read; no further photo is begun.
            guard let isSharp else { ended = true; return nil }
            if !isSharp { report.onlyInCloud += 1 }
            return isSharp ? JourneyScenery.rank(result, of: photo) : nil
        case .failed(let isAnalyzer, let stops):
            // Stopped, or Photos does not answer: no further photo, and the image step says so. Vision failing for several photos
            // in a row would fail for every further one.
            if stops { ended = true } else { report.failed += 1 }
            failures = isAnalyzer ? failures + 1 : 0
            if failures >= AnalysisPipeline.analyzerFailureLimit { ended = true }
            return nil
        }
    }

    /// Says what is new: a further photo, how many are looked at, or that nothing more comes.
    mutating func tell(looked: Int, at time: Duration, isOver: Bool = false) {
        let journey = search?.journey
        guard isOver || looked != news.looked || (journey != nil && journey != news.journey) else { return }
        if journey != nil, report.beganAfterSeconds == nil { report.beganAfterSeconds = (time - start).inSeconds }
        (news.journey, news.looked, news.isOver) = (journey, looked, isOver)
        wanted.onNews(news)
    }
}

extension AnalysisPipeline {
    /// The journey for „Noch einmal ansehen“: made anew from what the analysis has stored, so a photo deleted since, another home
    /// or a new year counts, and no picture is analysed for it. News as in the first analysis.
    public func journeyFromStoredResults(_ wanted: JourneyRequest) async {
        guard map != nil else { return wanted.onNews(.none) }
        var ahead = LookAhead(before: 0, start: time.elapsed(), wanted: wanted)
        if let all = try? await store.allAssets(), let trips = try? await Self.storedTrips(in: store) {
            await search(&ahead, all: all, trips: trips, labels: Self.labelsVersion, control: nil)
        }
        ahead.tell(looked: 0, at: time.elapsed(), isOver: true)
    }

    /// Looks at the photos the journey may show before all others (A195), beside the places step: the flight does not wait for the
    /// names of towns.
    ///
    /// It takes nothing away from the image step and decides nothing for it. A photo that was read is stored and marked exactly as
    /// there (the same request, version and marks), so the image step does not look at it again. Anything else (a photo only in
    /// iCloud, an error, a Pause, Photos not answering, a hot iPhone) leaves the photo as it was: the image step comes to it in its
    /// own order and treats and counts it as always.
    func lookAhead(_ wanted: JourneyRequest?, all: [AssetSnapshot], trips: [Trip], labels: Int?, before: Int) async -> JourneyReport? {
        guard let wanted else { return nil }
        guard map != nil, let control = activeControl else { wanted.onNews(.none); return nil }
        var ahead = LookAhead(before: before, start: time.elapsed(), wanted: wanted)
        await search(&ahead, all: all, trips: trips, labels: labels, control: control)
        ahead.report.seconds = (time.elapsed() - ahead.start).inSeconds
        if let journey = ahead.search?.journey {
            (ahead.report.stops, ahead.report.photos) = (journey.stops.count, journey.stops.reduce(0) { $0 + $1.photos.count })
        }
        ahead.news.wasStopped = ahead.ended || control.isPaused || Task.isCancelled
        ahead.tell(looked: before + readAhead, at: time.elapsed(), isOver: true)
        return ahead.report
    }

    /// Where a search begins: the candidates in their turns, and what the store knows of them.
    private struct Beginning {
        var search: JourneySearch
        /// Looked at by an earlier run that ended before the journey was shown.
        var known: [AssetID: ContentAnalysis]
        /// Read but not marked, or not readable a while ago: those are the image step's.
        var pending: Set<AssetID>
    }

    /// Nil: there is nothing to look for, or (`LookAhead.ended`) the store did not answer.
    private func beginning(_ ahead: inout LookAhead, all: [AssetSnapshot], trips: [Trip], labels: Int?) async -> Beginning? {
        // Without labels nothing says what a photo shows.
        guard labels != nil, let map else { return nil }
        do {
            let chosen = try await journeyPlan(all: all, trips: trips, map: map), search = JourneySearch(chosen.plan)
            let candidates = search.candidates.map(\.id)
            (ahead.news.photosPerYear, ahead.search) = (chosen.photosPerYear, search)
            (ahead.report.years, ahead.report.candidates) = (chosen.plan.years.count, candidates.count)
            ahead.report.planSeconds = (time.elapsed() - ahead.start).inSeconds
            guard !candidates.isEmpty else { return nil }
            let known = try await store.analyzedResults(ContentAnalysis.self, kind: "content", version: Self.contentVersion, of: candidates)
            let pending = try await store.pendingResults(ContentAnalysis.self, kind: "content", version: Self.contentVersion)
            return Beginning(search: search, known: known, pending: Set(pending.keys))
        } catch {
            ahead.ended = true
            return nil
        }
    }

    /// `control`: the run's; nil: only photos whose result is stored are asked, none is looked at.
    private func search(_ ahead: inout LookAhead, all: [AssetSnapshot], trips: [Trip], labels: Int?, control: AnalysisRunControl?) async {
        guard let begin = await beginning(&ahead, all: all, trips: trips, labels: labels) else { return }
        var search = begin.search
        let request = Self.contentRequest(settings, labels: labels)
        await withTaskGroup(of: (AssetSnapshot, LookAhead.Look).self) { group in
            var inFlight = 0
            while true {
                while !ahead.ended {
                    let width = await lanesAhead(control)
                    guard width > 0 else { ahead.ended = true; break }
                    guard inFlight < width, let photo = search.next() else { break }
                    let earlier = begin.known[photo.id]
                    if begin.pending.contains(photo.id) || (earlier == nil && control == nil) {
                        search.note(photo, rank: nil)
                        continue
                    }
                    inFlight += 1
                    group.addTask { [analyzer, wanted = ahead.wanted] in
                        (photo, await Self.look(at: photo, known: earlier, isSharp: { photo in
                            await Self.isSharp(photo, wanted, control: control)
                        }) {
                            guard let control else { throw CancellationError() }
                            return try await control.cancellingOnPause { try await analyzer.analyzeContent(photo, request: request) }
                        })
                    }
                }
                guard let (photo, look) = await group.next() else { break }
                inFlight -= 1
                search.note(photo, rank: ahead.note(look, of: photo))
                if ahead.unsaved.count >= Self.savedAhead { await save(&ahead, request: request, labels: labels) }
                ahead.search = search
                ahead.tell(looked: ahead.before + readAhead, at: time.elapsed())
            }
        }
        await save(&ahead, request: request, labels: labels)
        ahead.search = search
    }

    /// One photo: what is known of it, or what `read` finds.
    private static func look(at photo: AssetSnapshot, known: ContentAnalysis?, isSharp: @Sendable (AssetSnapshot) async -> Bool?,
                             read: @Sendable () async throws -> ContentAnalysis) async -> LookAhead.Look {
        do {
            let result = if let known { known } else { try await read() }
            let shows = JourneyScenery.shows(result, of: photo)
            let sharp = shows ? await isSharp(photo) : nil
            return .read(result, isNew: known == nil, shows: shows, isSharp: sharp)
        } catch {
            return .failed(isAnalyzer: !(error is AnalysisError), stops: error is PhotosNotResponding || error is CancellationError)
        }
    }

    /// Asks Photos, which may never answer: the run waits for the search, so a Pause ends the question like a look, and so does its limit.
    private static func isSharp(_ photo: AssetSnapshot, _ wanted: JourneyRequest, control: AnalysisRunControl?) async -> Bool? {
        guard let control else { return await answer(within: wanted.answersWithin) { await wanted.isSharp(photo) } }
        return try? await control.cancellingOnPause { await answer(within: wanted.answersWithin) { await wanted.isSharp(photo) } }
    }

    /// Stores what is read as the image step does (`saveResults`): the results and their marks in one write.
    private func save(_ ahead: inout LookAhead, request: ContentAnalysisRequest, labels: Int?) async {
        let results = ahead.unsaved
        guard !results.isEmpty else { return }
        ahead.unsaved = []
        // Faces or animals switched on or off meanwhile: the image step asks for what is wanted when it begins, and looks again.
        guard Self.contentRequest(settings, labels: labels) == request else { ahead.ended = true; return }
        do {
            try await store.saveResults(results, kind: "content", version: Self.contentVersion, markingAnalyzed: results.map(\.0), labelsVersion: labels)
            readAhead += results.count
            ahead.report.looked += results.count
            ahead.report.utilityCheckFailed += results.count { $0.1.utilityCheckFailed == true }
            onReadAhead?(readAhead)
        } catch {
            // Not stored: nothing counts as done, and the image step says what is wrong with the store.
            ahead.ended = true
        }
    }

    /// Photos read ahead are stored in groups of so many, about one a second.
    static let savedAhead = 8

    /// How many photos are looked at side by side, as in the image step (`admission`); 0: not now. A warm iPhone gets its break after
    /// every photo; one that is hot or nearly empty shows no journey, and the image step says that it waits. Without a run (`control`)
    /// nothing is analysed, so nothing holds it back.
    private func lanesAhead(_ control: AnalysisRunControl?) async -> Int {
        guard !Task.isCancelled else { return 0 }
        guard let control else { return contentLanes }
        guard !control.isPaused else { return 0 }
        let lanes = await lanesNow()
        return control.isPaused || Task.isCancelled ? 0 : lanes
    }

    private func lanesNow() async -> Int {
        switch await conditions.pace() {
        case .normal: return contentLanes
        case .gentle:
            do { try await time.sleep(Self.gentleBreak) } catch { return 0 }
            return max(1, contentLanes / 2)
        case .wait, .stop: return 0
        }
    }

    /// Off this actor: over a large library the choice takes a moment, and the places step works beside it.
    private func journeyPlan(all: [AssetSnapshot], trips: [Trip], map: OfflineWorldMap) async throws -> (plan: JourneyPlan, photosPerYear: [Int: Int]) {
        let settings = try await homeSettings(), detected = try await detectedHome()
        let asked = try await recurringPlaceReport()?.candidates.map(\.center) ?? []
        let calendar = try await homeCalendar(), date = now()
        // Where the user lived then: what is another country today was home before a move. Before Albumist knows of a home there is none.
        let home: @Sendable (Date) -> JourneyPlan.Home = { date in
            switch settings.home(at: date) {
            case .chosen(let place): return .place(place.center)
            case .none: return .none
            case .detected:
                guard let detected, detected.since.map({ $0 <= date }) ?? true else { return .unknown }
                return .place(detected.center)
            }
        }
        return await offActor {
            let plan = JourneyPlan(assets: all, trips: trips, home: home, asked: asked, calendar: calendar, now: date, lookup: { map.lookup($0) })
            var years: [Int: Int] = [:]
            for asset in all where asset.creationDate != nil { years[calendar.component(.year, from: asset.creationDate!), default: 0] += 1 }
            return (plan, years)
        }
    }
}
