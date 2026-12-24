import Observation
import os
import Metal
import QuartzCore
import UIKit
import AlbumistCore
import AlbumistMap

/// Plays the album that opens a trip film (A185): it runs on its own clock from the first tap on, while the film behind it is still worked
/// out (`TripFlightView.prepare`), waits in the clouds until Apple's map is there, and lets them go over the running film.
/// Its pictures come one by one while it plays; what has not come is blank paper, never a wait.
///
/// From the start page (A204) it begins with the large photo there, which becomes the picture on its cover: `prepare` makes all its first
/// picture needs before anyone taps, `start` lets it run at once.
@MainActor @Observable
final class TravelBookPlayer {
    /// What the country needs from the film (`film`), once that is worked out.
    struct Film: Sendable {
        var stops: [GeoCoordinate]
        var line: [GeoCoordinate]
        /// The film's first camera, and Apple's own middle of the screen (`FilmLens.below`).
        var camera: FilmCamera
        var below: Double
        /// Each stop's best photo.
        var photos: [AssetID?]
        var title: String
    }

    /// What the album's end needs of its beginning (`TravelBookFarewellPlayer`): the machine, the country without its name, and its pictures.
    struct Land {
        let machine: TravelBookMachine
        let sheet: TravelBookSheet
        let country: TravelBookCountry
        let relief, way: any MTLTexture
        let ground, prints, cover: (any MTLTexture)?
    }

    /// Nothing of it is seen any more, or it cannot be shown at all.
    private(set) var isOver = false
    /// Its first picture is there.
    private(set) var isShown = false
    /// Apple's map lies under thick clouds: the film may begin.
    private(set) var isAtCut = false
    /// The film can begin.
    @ObservationIgnored var filmIsReady = false

    @ObservationIgnored let canvas = TravelBookCanvas()
    @ObservationIgnored let request: TravelBookRequest
    @ObservationIgnored let pages: TravelBookPages
    @ObservationIgnored var clock: TravelBookClock
    @ObservationIgnored var opening: TravelBookOpening
    @ObservationIgnored private(set) var renderer: TravelBookRenderer?
    @ObservationIgnored private var link: CADisplayLink?
    @ObservationIgnored var tasks: [Task<Void, Never>] = []
    @ObservationIgnored var lively: [Lively] = []
    @ObservationIgnored var landIsReady = false
    /// Goes on after the album's opening is over: its end needs the country too.
    @ObservationIgnored var landTask: Task<Void, Never>?
    @ObservationIgnored var land: Land?
    @ObservationIgnored var film: Film?
    @ObservationIgnored var isLoadingLand = false
    /// For the diagnostics report: why there was no album, and how long its first picture and the country took.
    @ObservationIgnored private(set) var problem: String?
    @ObservationIgnored private(set) var firstPicture: Double?
    @ObservationIgnored var countryAfter: Double?
    /// When it was asked for: the tap.
    @ObservationIgnored private(set) var began = CACurrentMediaTime()
    /// Everything its first picture needs is there (`prepare`), and how long that took.
    @ObservationIgnored private(set) var preparedIn: Double?
    @ObservationIgnored private var making: Task<Void, Never>?
    @ObservationIgnored private var isAsked = false
    /// The first page's print, which may still be on its way when the album begins.
    @ObservationIgnored private var first: Task<Void, Never>?
    /// The photo on the cover, once it is made: the album's end needs it too.
    @ObservationIgnored private(set) var cover: (any MTLTexture)?
    @ObservationIgnored private var lastTick: Double?
    @ObservationIgnored private var hitches = 0
    @ObservationIgnored private var seen: Double?
    /// The renderer's counts, kept when it goes.
    @ObservationIgnored private var pictures = TravelBookPace.Counts()
    #if DEBUG
    @ObservationIgnored var log: (@MainActor (String) -> Void)?
    @ObservationIgnored var onFrame: (@MainActor (Double) -> Void)?
    #endif

    /// The first page's photos may take this long before the album begins without them.
    static let longestStart = Duration.milliseconds(1_600)

    /// `stage`: the start page's, whose photo (`TravelBookRequest.cover`) the album begins with; without a photo it begins as everywhere.
    init(_ request: TravelBookRequest, version: TravelBookScore.Version, stage: TravelBookCover.Stage? = nil, calendar: Calendar = .current) {
        self.request = request
        pages = TravelBookPages(trip: request.trip, others: request.others, version: version, calendar: calendar)
        let score = TravelBookScore(version: version, leaves: pages.leaves, fromStage: stage != nil && request.cover != nil)
        clock = TravelBookClock(score: score)
        opening = TravelBookOpening(score: score, stage: stage)
        opening.pages = pages
    }

    // MARK: Playing

    /// The tap: it plays as soon as its first picture is there, at once when it was prepared.
    func start() {
        guard !isAsked, !isOver else { return }
        (isAsked, began) = (true, CACurrentMediaTime())
        guard preparedIn == nil else { return play() }
        tasks.append(Task { [weak self] in
            await self?.make()
            self?.play()
        })
    }

    /// Everything the first picture needs, before anyone taps; nothing of it is seen, and the country waits for the tap.
    func prepare() async {
        guard !isAsked, preparedIn == nil, !isOver else { return }
        await make()
    }

    /// Once, whoever asks first.
    private func make() async {
        let task = making ?? Task { [weak self] in await self?.makeFirst() ?? () }
        making = task
        await task.value
    }

    private func makeFirst() async {
        let since = CACurrentMediaTime()
        switch await TravelBookMachine.made() {
        case .failure(let error):
            guard !Task.isCancelled else { return }
            problem = error.message
            end()
        case .success(let machine):
            guard !Task.isCancelled, !isOver else { return }
            let renderer = TravelBookRenderer(machine: machine), printer = TravelBookPrinter(press: machine.press)
            self.renderer = renderer
            renderer.title = await printer.title(String(localized: "Meine Reisen"), years: years)
            if let photo = request.cover {
                cover = await printer.cover(photo)
                (renderer.cover, opening.photo) = (cover, cover.map(TravelBookCover.Photo.init(of:)))
                // From the stage a cover without the photo would be a jump; elsewhere it is the cover as it was.
                if cover == nil, opening.stage != nil {
                    problem = "cover"
                    return end()
                }
            }
            let first = Task { [weak self] in
                guard let self else { return }
                await print(page: 0, back: false, printer)
            }
            tasks.append(first)
            // From the start page the way up to the open cover is time enough for the first page.
            if opening.stage == nil {
                _ = await Self.finished(first, within: Self.longestStart)
            } else {
                await warm(renderer)
            }
            guard !Task.isCancelled, !isOver else { return }
            (self.first, preparedIn) = (first, CACurrentMediaTime() - since)
        }
    }

    /// The first picture once for nobody, as large as it will be.
    private func warm(_ renderer: TravelBookRenderer) async {
        guard let stage = opening.stage else { return }
        let scale = canvas.sharpest, frame = opening.frame(at: 0, clock: clock, aspect: stage.width / stage.height)
        _ = await renderer.warm(frame, width: Int((stage.width * scale).rounded()), height: Int((stage.height * scale).rounded()))
    }

    private func play() {
        guard let renderer, let first, link == nil, !Task.isCancelled, !isOver else { return }
        run()
        let printer = TravelBookPrinter(press: renderer.machine.press)
        tasks.append(Task { [weak self] in
            await first.value
            await self?.printRest(printer)
        })
        loadLand()
    }

    /// Whether `task` ended in time; it goes on either way.
    private static func finished(_ task: Task<Void, Never>, within limit: Duration) async -> Bool {
        // No task group: it would wait for both.
        let answer = FilmFirstAnswer<Bool>()
        return await withCheckedContinuation { continuation in
            answer.wait(continuation)
            Task { await task.value; answer.give(true) }
            Task { try? await Task.sleep(for: limit); answer.give(false) }
        }
    }

    /// The years on the cover.
    var years: String {
        let years = pages.years
        return years.count == 1 ? "\(years.lowerBound)" : "\(years.lowerBound) – \(years.upperBound)"
    }

    private func run() {
        let link = CADisplayLink(target: TravelBookTick(player: self), selector: #selector(TravelBookTick.tick(_:)))
        link.preferredFrameRateRange = CAFrameRateRange(minimum: 30, maximum: 60, preferred: 60)
        link.add(to: .main, forMode: .common)
        link.isPaused = !clock.isRunning
        self.link = link
    }

    func pause() {
        clock.pause()
        lastTick = nil
        link?.isPaused = true
    }

    func resume() {
        clock.resume()
        link?.isPaused = false
    }

    /// A tap at any moment: clouds come up, and the film begins as soon as it can.
    func skip() { clock.skip() }

    /// Whether an album can play now: today's beginning and end (`FilmOpening.signature`, `FilmEnding.lightRun`) stay for an iPhone that is
    /// hot, saves its battery or has little memory left; this names what is in the way, for the diagnostics report.
    static var obstacle: String? {
        let process = ProcessInfo.processInfo
        if process.isLowPowerModeEnabled { return "low power" }
        guard process.thermalState == .nominal || process.thermalState == .fair else { return "warm" }
        // 0: the system does not say (the simulator).
        let left = os_proc_available_memory()
        return left == 0 || left > leastMemory ? nil : "memory"
    }

    private static let leastMemory = 700 * 1_048_576

    /// Waits until no page moves: what takes the main thread for a moment (Apple's map comes to life) is not seen then.
    func calm() async {
        while !isOver, !isAtCut, !Task.isCancelled {
            let wait = clock.isRunning ? clock.score.calm(after: clock.time) : 0.2
            guard wait > 0 else { return }
            try? await Task.sleep(for: .seconds(min(wait, 0.5)))
        }
    }

    /// Waits for its first picture; false when there will be no album.
    func hasBegun() async -> Bool {
        while !isShown, !isOver, !Task.isCancelled { try? await Task.sleep(for: .milliseconds(30)) }
        return isShown && problem == nil
    }

    /// For the diagnostics report, once the film is over.
    var measurement: TravelBookMeasurement {
        var made = TravelBookMeasurement()
        let counts = renderer?.pace.counts ?? pictures
        (made.version, made.problem) = (clock.score.version == .long ? "long" : "short", problem)
        (made.firstPicture, made.country, made.seconds, made.skipped) = (firstPicture, countryAfter, seen, clock.skipped != nil)
        (made.pictures, made.slow, made.longest, made.hitches) = (counts.all, counts.slow, counts.longest, hitches)
        if countryAfter != nil { (made.isPaper, made.finer) = (!opening.hasPicture, opening.sides.count) }
        made.moving = opening.moving.count
        made.photos = Set((pages.right + pages.left).flatMap { $0.prints.map(\.photo) }).count
        return made
    }

    /// The film closes.
    func close() {
        end()
        landTask?.cancel()
        landTask = nil
        (land, cover) = (nil, nil)
    }

    /// The album is over: nothing of it stays in memory but its country.
    func end() {
        link?.invalidate()
        link = nil
        for task in tasks + [making].compactMap(\.self) { task.cancel() }
        (tasks, first, making) = ([], nil, nil)
        for index in lively.indices { lively[index].clip?.stop() }
        lively = []
        if let renderer { pictures = renderer.pace.counts }
        renderer = nil
        canvas.empty()
        if !isAtCut { isAtCut = true }
        if !isOver { isOver = true }
    }

    fileprivate func tick(_ now: Double) {
        guard let renderer else { return }
        #if DEBUG
        let speed = FilmPlayer.proofSpeed
        #else
        let speed = 1.0
        #endif
        if let lastTick, now - lastTick > FilmMeasurement.hitch, clock.isRunning { hitches += 1 }
        lastTick = now
        clock.advance(to: now * speed, ready: filmIsReady, landReady: landIsReady)
        if clock.isAtCut, !isAtCut {
            isAtCut = true
            seen = clock.drift
        }
        guard !clock.isOver else { return end() }
        if renderer.pace.isShort { canvas.coarser(renderer.pace) }
        let size = canvas.bounds.size
        guard size.width > 0, size.height > 0 else { return }
        move(at: clock.time, renderer)
        renderer.show(opening.frame(at: clock.time, clock: clock, aspect: size.width / size.height), on: canvas.metal)
        if firstPicture == nil { firstPicture = CACurrentMediaTime() - began }
        if !isShown { isShown = true }
        #if DEBUG
        onFrame?(clock.drift)
        #endif
    }

    #if DEBUG
    /// Every page is printed and the country is there (the Mac proof).
    var isLoadedForTesting: Bool {
        guard let renderer else { return false }
        return landIsReady && !opening.sides.isEmpty && pages.right.indices.allSatisfy { renderer.pictures[.front($0)] != nil }
            && pages.left.indices.allSatisfy { renderer.pictures[.back($0)] != nil }
    }

    var countryForTesting: TravelBookCountry? { opening.country }

    func pictureForTesting(at time: Double, width: Int, height: Int) -> CGImage? {
        var clock = TravelBookClock(score: clock.score), now = 0.0
        while now < time {
            now = min(now + 1.0 / 60, time)
            clock.advance(to: now, ready: true)
        }
        return renderer?.pictureForTesting(opening.frame(at: clock.time, clock: clock, aspect: Double(width) / Double(height)), width: width, height: height)
    }
    #endif
}

// MARK: - Back onto the start page's stage

extension TravelBookPlayer {
    /// The photo can go back onto the start page's stage the way it came (A204).
    var canTurnBack: Bool { isShown && !isOver && clock.canTurnBack }
    /// ... and lies there again.
    var isBack: Bool { clock.isBack }

    func turnBack() {
        clock.turnBack()
        lastTick = nil
        link?.isPaused = false
    }

    /// Without motion: the closed album as it lies there before it opens, one picture, and nothing of it moves. False: not yet.
    func stand() -> Bool {
        let size = canvas.bounds.size, score = clock.score
        guard preparedIn != nil, !isOver, let renderer, canvas.window != nil, size.width > 0, size.height > 0 else { return false }
        renderer.show(opening.frame(at: score.opens.lowerBound, clock: clock, aspect: size.width / size.height), on: canvas.metal)
        return true
    }

    /// The photo on the cover is seen just now.
    var showsCover: Bool { cover != nil && !isOver && clock.skipped == nil && clock.score.showsCover(at: clock.time) }
}

/// The frame clock must not keep the player.
@MainActor private final class TravelBookTick: NSObject {
    weak var player: TravelBookPlayer?

    init(player: TravelBookPlayer) {
        self.player = player
        super.init()
    }

    @objc func tick(_ link: CADisplayLink) {
        guard let player else {
            link.invalidate()
            return
        }
        player.tick(link.targetTimestamp)
    }
}
