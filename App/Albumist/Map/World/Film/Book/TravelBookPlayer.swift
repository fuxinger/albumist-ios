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
        let ground, prints: (any MTLTexture)?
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
    @ObservationIgnored private let pages: TravelBookPages
    @ObservationIgnored private var clock: TravelBookClock
    @ObservationIgnored private var opening: TravelBookOpening
    @ObservationIgnored private(set) var renderer: TravelBookRenderer?
    @ObservationIgnored private var link: CADisplayLink?
    @ObservationIgnored private var tasks: [Task<Void, Never>] = []
    private struct Lively {
        let picture: TravelBookPicture
        let print: TravelBookPrint
        let life: ClosedRange<Double>
        var clip: TravelBookClip?
        var isDone = false
    }

    @ObservationIgnored private var lively: [Lively] = []
    @ObservationIgnored private var landIsReady = false
    /// Goes on after the album's opening is over: its end needs the country too.
    @ObservationIgnored private var landTask: Task<Void, Never>?
    @ObservationIgnored private(set) var land: Land?
    @ObservationIgnored private var film: Film?
    @ObservationIgnored private var isLoadingLand = false
    /// For the diagnostics report: why there was no album, and how long its first picture and the country took.
    @ObservationIgnored private(set) var problem: String?
    @ObservationIgnored private(set) var firstPicture: Double?
    @ObservationIgnored private(set) var countryAfter: Double?
    @ObservationIgnored private let began = CACurrentMediaTime()
    @ObservationIgnored private var lastTick: Double?
    @ObservationIgnored private var hitches = 0
    @ObservationIgnored private var seen: Double?
    /// The renderer's counts, kept when it goes.
    @ObservationIgnored private var pictures = (all: 0, slow: 0, longest: 0)
    #if DEBUG
    @ObservationIgnored var log: (@MainActor (String) -> Void)?
    @ObservationIgnored var onFrame: (@MainActor (Double) -> Void)?
    #endif

    /// The first page's photos may take this long before the album begins without them.
    static let longestStart = Duration.milliseconds(1_600)

    init(_ request: TravelBookRequest, version: TravelBookScore.Version, calendar: Calendar = .current) {
        self.request = request
        pages = TravelBookPages(trip: request.trip, others: request.others, version: version, calendar: calendar)
        let score = TravelBookScore(version: version, leaves: pages.leaves)
        clock = TravelBookClock(score: score)
        opening = TravelBookOpening(score: score)
        opening.pages = pages
    }

    // MARK: Playing

    func start() {
        guard tasks.isEmpty, !isOver else { return }
        tasks.append(Task { [weak self] in await self?.begin() })
    }

    private func begin() async {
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
            let first = Task { [weak self] in
                guard let self else { return }
                await print(page: 0, back: false, printer)
            }
            tasks.append(first)
            _ = await Self.finished(first, within: Self.longestStart)
            guard !Task.isCancelled, !isOver else { return }
            run()
            tasks.append(Task { [weak self] in
                await first.value
                guard let self else { return }
                for index in pages.right.indices {
                    if pages.left.indices.contains(index) { await print(page: index, back: true, printer) }
                    if index + 1 < pages.right.count { await print(page: index + 1, back: false, printer) }
                    guard !Task.isCancelled else { return }
                }
            })
            loadLand()
        }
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
        made.moving = opening.moving.count
        made.photos = Set((pages.right + pages.left).flatMap { $0.prints.map(\.photo) }).count
        return made
    }

    /// The film closes.
    func close() {
        end()
        landTask?.cancel()
        landTask = nil
        land = nil
    }

    /// The album is over: nothing of it stays in memory but its country.
    func end() {
        link?.invalidate()
        link = nil
        for task in tasks { task.cancel() }
        tasks = []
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

    // MARK: Loading

    private func print(page index: Int, back: Bool, _ printer: TravelBookPrinter) async {
        let plan = back ? pages.left[index] : pages.right[index]
        let photos = await request.photos(plan.prints.map(\.photo), side: TravelBookPage.width * TravelBookPrinter.share)
        guard !Task.isCancelled else { return }
        let trip = ([request.trip] + request.others).first { $0.id == plan.trip }
        let when = plan.trip == request.trip.id ? request.when : trip?.start.formatted(.dateTime.month(.wide).year()) ?? ""
        let page = await printer.page(TravelBookPrinter.Page(plan: plan, title: trip?.title ?? "", when: when, photos: photos))
        renderer?.pictures[back ? .back(index) : .front(index)] = page
        for (number, print) in plan.prints.enumerated() where print.lives {
            guard let photo = photos[print.photo] else { continue }
            let size = Self.size(of: print), picture = TravelBookPicture.living(leaf: index, back: back, print: number)
            let texture = await printer.photo(photo, width: size.width, height: size.height)
            guard !Task.isCancelled, let texture, let renderer else { return }
            renderer.pictures[picture] = texture
            opening.living.insert(picture)
            if print.moves { lively.append(Lively(picture: picture, print: print, life: opening.life(leaf: index, back: back, print: number))) }
        }
    }

    private static func size(of print: TravelBookPrint) -> TravelBookClip.Size {
        TravelBookClip.Size(width: Int(print.width * TravelBookPrinter.share), height: Int(print.height * TravelBookPrinter.share))
    }

    /// The photos that move by themselves: each is read from a moment before it lives on, and has to be there as it begins; else it stays the
    /// still photo that comes nearer.
    private func move(at time: Double, _ renderer: TravelBookRenderer) {
        for index in lively.indices {
            let life = lively[index].life, picture = lively[index].picture
            if time > life.upperBound || clock.skipped != nil {
                lively[index].clip?.stop()
                lively[index].clip = nil
                lively[index].isDone = true
            }
            guard !lively[index].isDone, time > life.lowerBound - Self.early else { continue }
            if let clip = lively[index].clip {
                guard time >= life.lowerBound else { continue }
                if !opening.moving.contains(picture) {
                    guard clip.isReady else {
                        clip.stop()
                        (lively[index].clip, lively[index].isDone) = (nil, true)
                        continue
                    }
                    opening.moving.insert(picture)
                }
                if let texture = clip.picture(at: time - life.lowerBound) { renderer.pictures[picture] = texture }
            } else if time < life.lowerBound {
                let photo = lively[index].print.photo
                lively[index].clip = TravelBookClip(seconds: life.upperBound - life.lowerBound, size: Self.size(of: lively[index].print),
                                                    press: renderer.machine.press) { [request] in await request.motion(photo) }
            }
        }
    }

    /// A photo's motion is fetched so many seconds before it is seen.
    private static let early = 2.6

    /// The film is worked out: the country can be made.
    func film(_ film: Film) {
        self.film = film
        if let given = request.given { self.film?.photos = given.stops }
        loadLand()
    }

    private func loadLand() {
        guard let film, let renderer, !isLoadingLand, let sheet = TravelBookSheet(places: film.stops + film.line) else { return }
        isLoadingLand = true
        let height = canvas.bounds.height
        let landing = sheet.landing(film.camera, below: film.below, height: height > 0 ? height : 874)
        opening.landing = landing
        let machine = renderer.machine, press = machine.press, printer = TravelBookPrinter(press: press), when = request.when
        landTask = Task { [weak self] in
            async let shape = TravelBookLand.shape(sheet, stops: film.stops, line: film.line)
            async let letters = printer.letters(film.title, when: when.localizedUppercase)
            let image = await TravelBookLand.picture(sheet, x: 0, z: 0, width: TravelBookSheet.width, height: TravelBookSheet.height,
                                                     pixels: CGSize(width: 2_480, height: 1_800))
            var colours: TravelBookLand.Colours?
            if let image { colours = await TravelBookLand.colours(image, press: press) }
            let photos = await self?.prints(film, printer)
            let words = await letters, made = await TravelBookLand.withLakes(shape, colours?.ground), field = await TravelBookLand.field(made, press: press)
            let country = await Self.country(made, ground: colours?.ground, words: words, photos: photos?.photos ?? [])
            let nameless = await Self.country(made, ground: colours?.ground, words: nil, photos: photos?.photos ?? [])
            guard let self, !Task.isCancelled, let field else { return }
            land = Land(machine: machine, sheet: sheet, country: nameless, relief: field.relief, way: field.way, ground: colours?.texture,
                        prints: photos?.sheet?.texture)
            show(country, field: field, colours: colours, words: words, photos: photos?.sheet)
        }
        tasks.append(Task { [weak self] in
            var images: [CGImage] = []
            let sides = TravelBookSheet.sides(for: landing), side = TravelBookLand.finerSide
            for wide in sides {
                guard !Task.isCancelled, let image = await TravelBookLand.picture(sheet, x: landing.x, z: landing.z, width: wide, height: wide,
                                                                                  pixels: CGSize(width: side, height: side)) else { break }
                images.append(image)
            }
            let finer = await TravelBookLand.finer(images, sides: sides, press: press)
            // Not while they are already seen: they would jump.
            guard let self, let finer, !Task.isCancelled, clock.time < clock.score.rises + 5.5 else { return }
            self.renderer?.near = finer.texture
            opening.sides = finer.sides
        })
    }

    @concurrent
    nonisolated private static func country(_ shape: TravelBookLand.Shape, ground: TravelBookGround?, words: TravelBookPrinter.Letters?,
                                            photos: [TravelBookCountry.Photo]) async -> TravelBookCountry {
        TravelBookCountry(stops: shape.stops.map { (x: $0.x, z: $0.z) }, way: shape.way.points, relief: shape.relief, ground: ground, latitude: shape.latitude,
                          photos: photos, name: words?.name ?? [], date: words?.date, seed: 31)
    }

    /// The photos that fold up at their places: the best of up to five stops, spread over the trip.
    private func prints(_ film: Film, _ printer: TravelBookPrinter) async -> (sheet: TravelBookPrinter.Sheet, photos: [TravelBookCountry.Photo])? {
        let shown = film.photos.indices.filter { film.photos[$0] != nil }, most = 5
        let chosen = shown.count <= most ? shown : (0..<most).map { shown[$0 * (shown.count - 1) / (most - 1)] }
        var images: [(stop: Int, image: UIImage)] = []
        for stop in chosen {
            if let id = film.photos[stop], let image = await request.photo(id, side: 340) { images.append((stop, image)) }
        }
        let aspects = images.map { min(max(Double($0.image.size.width / max($0.image.size.height, 1)), 0.75), 1.6) }
        guard let sheet = await printer.sheet(images.map(\.image), aspects: aspects, columns: 5, rows: 1, side: 320) else { return nil }
        return (sheet, zip(images, zip(aspects, sheet.parts)).map { TravelBookCountry.Photo(stop: $0.stop, aspect: $1.0, part: $1.1) })
    }

    private func show(_ country: TravelBookCountry, field: TravelBookLand.Field, colours: TravelBookLand.Colours?, words: TravelBookPrinter.Letters?,
                      photos: TravelBookPrinter.Sheet?) {
        defer { landIsReady = true }
        // Too late: the page is already open and flat, the album goes on without mountains.
        guard clock.time <= clock.score.holds + 0.1, let renderer else { return }
        (renderer.relief, renderer.way, renderer.ground) = (field.relief, field.way, colours?.texture)
        renderer.pictures[.letters] = words?.texture
        renderer.pictures[.prints] = photos?.texture
        opening.country = country
        opening.hasPicture = colours != nil
        countryAfter = CACurrentMediaTime() - began
        #if DEBUG
        log?(String(format: "FILM_BOOK country=%.2f first=%.2f picture=%d trees=%d mem=%ld", countryAfter ?? 0, firstPicture ?? 0, colours == nil ? 0 : 1,
                    country.count, FilmMemory.megabytes() ?? 0))
        #endif
    }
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

/// What the album is drawn on, over Apple's map: clear where the clouds have opened.
@MainActor
final class TravelBookCanvas: UIView {
    override class var layerClass: AnyClass { CAMetalLayer.self }

    /// The simulator has no other layer either.
    var metal: CAMetalLayer { layer as? CAMetalLayer ?? CAMetalLayer() }
    /// Points of the picture for a point of the screen: as sharp as the screen, less where the iPhone cannot keep up.
    private var sharpness = 3.0
    static let least = 1.5

    init() {
        super.init(frame: .zero)
        backgroundColor = .clear
        isOpaque = false
        isUserInteractionEnabled = false
        let layer = metal
        layer.device = MTLCreateSystemDefaultDevice()
        layer.pixelFormat = .bgra8Unorm
        layer.colorspace = CGColorSpace(name: CGColorSpace.sRGB)
        layer.framebufferOnly = true
        layer.isOpaque = false
        layer.maximumDrawableCount = 3
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    override func layoutSubviews() {
        super.layoutSubviews()
        resize()
    }

    private func resize() {
        let scale = min(traitCollection.displayScale, sharpness)
        metal.contentsScale = scale
        let size = CGSize(width: (bounds.width * scale).rounded(), height: (bounds.height * scale).rounded())
        if size.width > 0, size.height > 0, metal.drawableSize != size { metal.drawableSize = size }
    }

    /// The last pictures took too long: fewer points.
    func coarser(_ pace: TravelBookPace) {
        pace.startAgain()
        let now = min(traitCollection.displayScale, sharpness)
        guard now > Self.least else { return }
        sharpness = max(now * 0.75, Self.least)
        resize()
    }

    func empty() { metal.contents = nil }
}
