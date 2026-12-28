import Observation
import QuartzCore
import UIKit
import AlbumistCore
import AlbumistMap

/// The start page's stage as a film knows it that begins there (A204, E30-142): its photo is the album's cover, and one and the same album goes
/// from the page into the film's screen and back. The rules are `TravelStageWay`; this moves the canvas, the film's screen and what the page reads.
///
/// The film's screen lies over the page from the tap on, unseen: making it takes the main thread for a moment, and that is over before anything
/// moves. What is seen of it is its view's `alpha`, so it changes in the very picture in which the canvas goes over.
@MainActor @Observable
final class TravelBookStage {
    /// The photo on its way from the closing row back into the stage.
    struct Growing {
        let picture: CGImage
        let place: TravelStageWay.Place
        let opacity: Double
    }

    // Each for itself, and set only when it changes: the page's bars are not worked out anew with every picture.
    private(set) var words = 1.0
    private(set) var sheet = 0.0
    private(set) var hidesBars = false
    /// On the way back the clock comes again with the page's own bars, not only once the film's screen is gone.
    private(set) var showsStatusBar = false
    /// The film's own buttons, and its closing titles as they go.
    private(set) var buttons = 0.0
    private(set) var titles = 1.0
    private(set) var growing: Growing?
    /// Of the film's screen only the closing titles are left; the row lies on the page already, or will in a moment.
    private(set) var isLeaving = false
    /// The page lies there again as before the tap.
    private(set) var isClosed = false
    /// Without motion: how much is seen of the closed album that lies there for a moment before the film begins (`still`).
    private(set) var standing = 0.0

    @ObservationIgnored let photo: AssetID
    @ObservationIgnored let cover: CGImage
    @ObservationIgnored let size: TravelBookCover.Stage
    /// The film's screen has the album here (`TravelBookCanvasView`).
    @ObservationIgnored weak var host: TravelBookCanvasHost?
    /// The page's place for it.
    @ObservationIgnored private let slot: TravelBookCanvasHost
    @ObservationIgnored private let book: TravelBookPlayer?
    /// The album that only lies there (Reduce Motion).
    @ObservationIgnored private(set) var still: TravelBookPlayer?
    @ObservationIgnored private var stoodFor = 0.0
    /// The page still has this photo on its stage: a new analysis meanwhile may have chosen another trip.
    @ObservationIgnored var stillStands: @MainActor () -> Bool = { true }
    @ObservationIgnored private(set) var measurement: TravelStageMeasurement

    #if DEBUG
    /// The film box presses ✕ and „Fertig“ (`FilmBoxStage`).
    @ObservationIgnored var closeForTesting: (@MainActor () -> Void)?
    #endif

    @ObservationIgnored private var way: TravelStageWay
    @ObservationIgnored private weak var screen: UIView?
    @ObservationIgnored private var table: UIView?
    @ObservationIgnored private var link: CADisplayLink?
    @ObservationIgnored private var last: Double?
    @ObservationIgnored private var isTaken = false
    @ObservationIgnored private var hasOpened = false
    @ObservationIgnored private var hasBegun = false
    @ObservationIgnored private var hasGoneOver = false
    /// Pictures spent waiting: for the film's place for the canvas, for its screen without the map, for the album's last step back.
    @ObservationIgnored private var waits = 0
    @ObservationIgnored private var farewell: TravelBookFarewellPlayer?
    @ObservationIgnored private var from: TravelBookFarewell.Landing?
    @ObservationIgnored private var finished: (@MainActor () -> Void)?
    @ObservationIgnored private let tapped: Double
    @ObservationIgnored private var backSince: Double?

    /// `book`: the album, ready behind the photo; nil: the film's screen only fades in over the page (`measurement.problem` says why), with
    /// `still`, if there is one, lying there first.
    init(photo: AssetID, cover: CGImage, size: TravelBookCover.Stage, slot: TravelBookCanvasHost, book: TravelBookPlayer?,
         still: TravelBookPlayer? = nil, tapped: Double, measurement: TravelStageMeasurement) {
        (self.photo, self.cover, self.size, self.slot, self.book, self.tapped) = (photo, cover, size, slot, book, tapped)
        self.measurement = measurement
        self.still = still
        standing = still == nil ? 0 : 1
        way = TravelStageWay(isCalm: book == nil)
        self.measurement.version = book.map { $0.clock.score.version == .long ? "long" : "short" }
    }

    /// The album that begins on the page, for the film that opens with it; „Nochmal“ makes its own, and so does a film whose album was
    /// closed meanwhile, as memory ran low (Z614).
    func begun() -> TravelBookPlayer? {
        defer { isTaken = true }
        return isTaken || book?.isOver == true ? nil : book
    }

    /// The page still has the canvas, or will get it.
    func keeps(_ canvas: TravelBookCanvas) -> Bool { book?.canvas === canvas && !hasGoneOver }

    // MARK: The film's screen

    /// The film's screen is there (nil: it cannot be found, then it is simply seen): the album begins under it.
    func appeared(on view: UIView?) {
        guard !hasOpened else { return }
        hasOpened = true
        guard let view else { return fail("screen") }
        screen = view
        view.alpha = 0
        book?.start()
        run()
    }

    /// Whether the film's screen came at all.
    var isOpen: Bool { hasOpened }

    /// The film without the way: its screen as it is, over the untouched page.
    private func fail(_ problem: String) {
        measurement.problem = problem
        (hasBegun, hasGoneOver) = (true, true)
        way = TravelStageWay(isCalm: true)
        way.begin()
        way.settle()
        book?.start()
        if let book, let host { host.take(book.canvas) }
        step()
    }

    private func run() {
        guard link == nil else { return }
        last = nil
        let link = CADisplayLink(target: TravelBookStageTick(stage: self), selector: #selector(TravelBookStageTick.tick(_:)))
        link.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: 120, preferred: 120)
        link.add(to: .main, forMode: .common)
        self.link = link
    }

    private func rest() {
        link?.invalidate()
        link = nil
    }

    fileprivate func tick(_ link: CADisplayLink) {
        let now = link.targetTimestamp, gap = last.map { now - $0 } ?? 0
        last = now
        if hasBegun {
            let isBack = finished != nil
            if gap > 0, !way.isStill || isBack { measurement.picture(after: gap, period: link.duration, isBack: isBack) }
            way.advance(by: gap)
            stand(gap)
        } else {
            guard begins() else { return }
        }
        step()
    }

    /// The way begins with the album's first picture, which is the photo as it stands on the stage.
    private func begins() -> Bool {
        if let book {
            waits += 1
            switch TravelStageWay.beforeIt(isOver: book.isOver || book.problem != nil, isShown: book.isShown, isHeld: !book.clock.isRunning,
                                           waits: waits) {
            case .waits: return false
            case .begins: break
            case .fades:
                // There is no album after all: the film fades in with its title card.
                measurement.problem = book.problem ?? "over"
                way = TravelStageWay(isCalm: true)
            case .isSkipped:
                // The report says so (finding Z624).
                measurement.problem = book.problem ?? "held"
                settle()
                return false
            }
        } else if let still {
            waits += 1
            // Its picture is there with the first one of the film's screen; if not, the film begins without it.
            guard still.stand() || waits > 60 else { return false }
        }
        return start()
    }

    private func start() -> Bool {
        (hasBegun, waits) = (true, 0)
        measurement.firstPicture = CACurrentMediaTime() - tapped
        way.begin()
        return true
    }

    /// Everything as the way has it now.
    private func step() {
        if way.phase == .film, !hasGoneOver { goOver() }
        if isLeaving, way.phase == .film { growBack() }
        let parts = way.parts
        set(\.words, parts.words)
        set(\.sheet, parts.sheet)
        set(\.hidesBars, parts.hidesBars)
        set(\.showsStatusBar, finished != nil && !parts.hidesBars)
        set(\.buttons, parts.buttons)
        set(\.titles, parts.titles)
        let seen: Double = switch way.phase {
        case .grow: 1
        case .film where !way.isCalm: hasGoneOver ? 1 : 0
        default: parts.film
        }
        inOnePicture { screen?.alpha = seen }
        colour(parts.table)
        if let growth = parts.growth, let from {
            let photo = TravelBookCover.Photo(columns: cover.width)
            growing = Growing(picture: cover, place: TravelStageWay.place(growth.share, from: from, photo: photo, width: size.width), opacity: growth.opacity)
        }
        if way.phase == .rest, finished != nil { return arrive() }
        if way.isStill, hasGoneOver, !isLeaving, still == nil { rest() }
    }

    private func set<Value: Equatable>(_ path: ReferenceWritableKeyPath<TravelBookStage, Value>, _ value: Value) {
        if self[keyPath: path] != value { self[keyPath: path] = value }
    }

    private func inOnePicture(_ change: () -> Void) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        change()
        CATransaction.commit()
    }

    /// The sheet is gone: the canvas goes over into the film's screen, and the screen is seen, in one and the same picture.
    private func goOver() {
        guard !way.isCalm, let book, !book.isOver else {
            hasGoneOver = way.parts.film >= 1
            return
        }
        waits += 1
        // It has its place there long before. If not, the album goes on on the page, which is empty by now.
        guard let host, host.isReady else {
            if waits > 240 { hasGoneOver = true }
            return
        }
        inOnePicture {
            host.take(book.canvas)
            screen?.alpha = 1
        }
        hasGoneOver = true
        measurement.seconds = CACurrentMediaTime() - tapped - (measurement.firstPicture ?? 0)
    }

    // MARK: Back to the page

    /// ✕ or „Fertig“. `then`: the page lies there again, and the film's screen can go without anyone seeing it.
    func close(_ player: FilmPlayer?, book playing: TravelBookPlayer?, then: @escaping @MainActor () -> Void) {
        guard finished == nil, !isClosed else { return }
        (finished, waits) = (then, 0)
        player?.pause()
        guard hasBegun, screen != nil else { return arrive() }
        let ending = player?.isInAlbum == true ? player?.farewell : nil
        if !way.isCalm, let playing, playing === book, playing.canTurnBack, ending == nil, stillStands() {
            measurement.back = "turned"
            inOnePicture {
                slot.take(playing.canvas)
                screen?.alpha = 0
            }
            hasGoneOver = true
            way.turnBack(way: playing.clock.score.way(playing.clock.time) ?? 0)
            playing.turnBack()
        } else if !way.isCalm, let ending, ending.titlePlace != nil, slot.fillsScreen, stillStands() {
            measurement.back = "grew"
            (farewell, isLeaving) = (ending, true)
        } else {
            measurement.back = "faded"
            playing?.pause()
            way.leave(overTable: playing?.showsCover == true || ending?.showsCover == true)
        }
        backSince = CACurrentMediaTime()
        rest()
        run()
        step()
    }

    /// A few pictures later the film's screen has drawn itself without its map: then the row lies on the page, and the photo grows out of it.
    private func growBack() {
        waits += 1
        guard waits > 3 else { return }
        guard let farewell, let place = farewell.titlePlace else {
            isLeaving = false
            return way.leave(overTable: false)
        }
        from = place
        slot.take(farewell.canvas)
        way.growBack()
    }

    /// The closed album goes into the colour of its table before the page is seen: never the same photo twice.
    private func colour(_ share: Double) {
        guard share > 0, let screen else { return }
        let over = table ?? UIView(frame: screen.bounds)
        if table == nil {
            over.backgroundColor = UIColor(red: 0.329, green: 0.2, blue: 0.153, alpha: 1)
            over.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            over.isUserInteractionEnabled = false
            screen.addSubview(over)
            table = over
        }
        inOnePicture { over.alpha = share }
    }

    /// The page is as before the tap. The album has to lie on the stage again, too.
    private func arrive(atOnce: Bool = false) {
        waits += 1
        if !atOnce, measurement.back == "turned", let book, !book.isBack, !book.isOver, waits < 30 { return }
        leaveNothing()
        let then = finished
        finished = nil
        then?()
    }

    private func leaveNothing() {
        rest()
        way.reset()
        slot.empty()
        still?.close()
        still = nil
        (words, sheet, hidesBars, growing) = (1, 0, false, nil)
        if !isClosed { isClosed = true }
        if let backSince { measurement.backSeconds = CACurrentMediaTime() - backSince }
        farewell = nil
        WorldMapDiagnostics.store(stage: measurement)
    }
}

// MARK: - Whatever comes in between

extension TravelBookStage {
    /// The app leaves the screen: nothing stays halfway. On the way in the film has the screen at once, on the way back the page.
    func settle() {
        guard hasOpened, !isClosed else { return }
        if !hasBegun { _ = start() }
        if !isLeaving { way.settle() }
        if finished != nil { return arrive(atOnce: true) }
        step()
    }

    /// The film's screen went away without a word: its trip is gone, or „Orte online genauer bestimmen“ was turned off.
    func gone() {
        guard !isClosed else { return }
        finished = nil
        if measurement.back == nil { measurement.back = "gone" }
        leaveNothing()
    }
}

// MARK: - Without motion

extension TravelBookStage {
    /// The still album lies there for the draft's 1.9 s, then it fades out over the film's beginning.
    private func stand(_ gap: Double) {
        guard let still, way.phase == .film else { return }
        // After a hitch it goes on where it was, as the way does.
        stoodFor += min(gap, 1.0 / 15)
        set(\.standing, max(1 - max(stoodFor - Self.stands, 0) / 0.35, 0))
        guard standing == 0 else { return }
        still.close()
        self.still = nil
    }

    private static let stands = 1.9

    /// Returns once the still album goes: the film's own beginning waits for it.
    func stood() async {
        while standing == 1, !isClosed, !Task.isCancelled { try? await Task.sleep(for: .milliseconds(30)) }
    }
}

/// The frame clock must not keep the stage.
@MainActor private final class TravelBookStageTick: NSObject {
    weak var stage: TravelBookStage?

    init(stage: TravelBookStage) {
        self.stage = stage
        super.init()
    }

    @objc func tick(_ link: CADisplayLink) {
        guard let stage else {
            link.invalidate()
            return
        }
        stage.tick(link)
    }
}
