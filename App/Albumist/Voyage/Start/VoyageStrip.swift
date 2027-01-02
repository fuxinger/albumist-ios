#if ALBUMIST_OWNER
import SwiftUI
import UIKit
import AlbumistCore

/// The photos side by side and the one thread through them, as they move (A299). The page tells it where the photos are and where the finger is; it asks
/// for pictures only while something moves (`VoyageRow` says how each one looks).
@MainActor
final class VoyageStrip {
    /// One trip as the thread knows it.
    struct Page: Equatable {
        /// Always the same number for the same trip.
        var trip: UInt64
        /// nil: it is not there yet, or there is none.
        var photo: VoyagePhoto?
        /// None will come: the thread lies there alone.
        var isBare = false
    }

    /// Which photo is in the middle, 3.5 is halfway between two.
    var place = 0.0 { didSet { if place != oldValue { moves() } } }
    /// How far the page is pulled up; nil: the page has no earth below.
    var rise: VoyageRise? { didSet { if rise != oldValue { moves() } } }
    /// The earth under the page and the thread on it, as it stands now; nil: there is none yet.
    var ground: VoyageGround? {
        didSet {
            guard ground != oldValue, rise?.way ?? 0 > 0 else { return }
            isTurning = true
            moves()
        }
    }
    /// The earth stood otherwise a moment ago.
    private var isTurning = false
    /// Where the finger is that moves the photos.
    var touch: CGPoint? { didSet { if touch != oldValue { moves() } } }
    /// How the iPhone is tilted (`VoyagePicture.leaning`).
    var eye = SIMD2<Double>(0, 0) { didSet { if eye != oldValue { leans() } } }
    /// Reduce Motion: it goes along with the photos and does nothing of its own.
    var isCalm = false { didSet { if isCalm != oldValue { (row, sway, breath) = (nil, VoyageSway(), nil); rest() } } }
    /// The first opening has the canvas for itself.
    var waits = false
    /// The photos move under a finger, or still run on. Whoever swipes does not wait for what the search asked for.
    var isSwiped = false { didSet { if isSwiped { fetch = nil } } }
    /// The search was asked for the trip in the middle: the page is dark until the thread brings its photo.
    private var fetch: Fetch?
    /// Once the thread has that photo, one feels it, as after a swipe.
    private var isAsked = false

    private enum Fetch {
        /// The search still lies over the page.
        case isCovered
        /// As soon as the photo is there.
        case isDue
    }

    private(set) weak var view: SilkView?
    #if DEBUG
    /// The one on the screen: the picture tests tell it where a finger is.
    private(set) static weak var latest: VoyageStrip?
    #endif
    private var pages: [Page] = []
    private var room: VoyageRoom?
    /// The pages near the one in the middle; nil: to be made anew.
    private var row: VoyageRow?
    private var prints: [String: SilkPrint] = [:]
    /// How the thread lies where there is no photo, and how far its fibres have turned at the beginning of each page.
    private var bare: [Int: VoyageRest] = [:]
    private var turns: [Int: Double] = [:]
    private var sway = VoyageSway()
    private var last = (time: 0.0, place: 0.0, speed: 0.0, way: 0.0)
    /// The app was just opened, or its photo just came: seconds since then.
    private var arrival: Arrival?
    /// Photos that came while the pages move, and the thread lay there already without them: seconds since then. It only goes over into its new bow.
    private var late: [Int: Double] = [:]

    /// The light that runs through the silk now and then while nobody touches the page; how many there were since somebody did; and what waits for the next.
    private var breath: VoyageBreath?
    private var breaths = 0
    private var pause: Task<Void, Never>?
    #if DEBUG
    /// The tests' pictures are of a page at rest: they ask for a light when they want one (`breathes`).
    static var breathesByItself = true
    #endif
    /// A light may run through the silk while nobody touches the page: not while the iPhone saves power or is hot.
    static var mayBreathe: Bool {
        #if DEBUG
        guard breathesByItself else { return false }
        #endif
        let iPhone = ProcessInfo.processInfo
        return !iPhone.isLowPowerModeEnabled && iPhone.thermalState.rawValue < ProcessInfo.ThermalState.serious.rawValue
    }

    private struct Arrival {
        var page: Int
        var time = 0.0
        var kind = VoyageArrival.Kind.runsIn
        /// So tight the silk was as it began.
        var held = 0.0
        /// A finger took the photos meanwhile.
        var isTaken = false

        func now(isCalm: Bool) -> VoyageArrival { VoyageArrival(time: time, isCalm: isCalm, kind: kind, held: held) }
    }

    /// So long it is dark before the thread runs ahead of a photo.
    private static let patience = 0.35
    /// The kept numbers of the thread's motion, for the report.
    static let paceKey = "voyage.silkPace"

    func stands(on view: SilkView) {
        self.view = view
        #if DEBUG
        Self.latest = self
        #endif
        rest()
    }

    /// The trips changed, a photo came, or the screen did.
    func shows(_ pages: [Page], in room: VoyageRoom) {
        guard room.isSound, pages != self.pages || room != self.room else { return }
        let old = self.pages, middle = self.middle
        if room != self.room || pages.map(\.trip) != old.map(\.trip) { (bare, turns, late) = ([:], [:], [:]) }
        (self.pages, self.room, row) = (pages, room, nil)
        prints = Dictionary(pages.compactMap { page in page.photo?.print.map { (page.photo?.name ?? "", $0) } }, uniquingKeysWith: { first, _ in first })
        if fetch != nil { return fetchesIfItCan() }
        guard pages.indices.contains(middle) else { return moves() }
        let before = old.indices.contains(middle) && old[middle].trip == pages[middle].trip ? old[middle] : nil
        if turns[middle] == nil, before?.photo == nil, before?.isBare != true, abs(place - Double(middle)) < 0.02 { return arrives(at: middle) }
        for number in pages.indices where turns[number] != nil && pages[number].photo != nil && old[number].photo == nil { comes(number) }
        moves()
    }

    /// Now, or once its photo is there: the photo comes out of the dark and the thread runs into it.
    func arrives() { arrives(at: middle) }

    private func arrives(at number: Int) {
        guard pages.indices.contains(number) else { return }
        let isThere = pages[number].photo != nil || pages[number].isBare
        // Not twice, and not where the thread waits already.
        guard isThere || arrival == nil && turns[number] == nil else { return moves() }
        // The thread runs in once the launch screen's light is nearly out. Where a photo still has to be found it does not keep one waiting in the dark.
        arrival = Arrival(page: number, time: -0.6 * VoyageDusk.left - (isThere ? 0 : Self.patience), kind: isThere ? .runsIn : .runsAhead)
        moves()
    }

    /// The thread lies there in the dark, and now the photo is there.
    private func comes(_ number: Int) {
        let away = abs(place - Double(number))
        // It still runs in: then first that.
        guard away < 1, arrival?.page != number || arrival?.kind != .runsAhead else { return }
        if away < 0.02 { arrival = Arrival(page: number, kind: .waited, held: sway.pull) } else { late[number] = 0 }
    }

    /// „Zeig mir Rom“: under the search the page goes over to that trip, in the dark.
    func holds() {
        (fetch, arrival) = (.isCovered, nil)
        moves()
    }

    /// The search is gone: the thread fetches the photo.
    func fetches() {
        guard fetch != nil else { return }
        fetch = .isDue
        fetchesIfItCan()
    }

    private func fetchesIfItCan() {
        guard fetch == .isDue, pages.indices.contains(middle), pages[middle].photo != nil || pages[middle].isBare else { return moves() }
        // The way over here was no swipe: nothing swings.
        (fetch, sway, last, isAsked) = (nil, VoyageSway(), (last.time, place, 0, rise?.way ?? 0), true)
        arrives(at: middle)
    }

    private var middle: Int { min(max(Int(place.rounded()), 0), max(pages.count - 1, 0)) }

    /// Draws it as it lies now, once, if nothing moves.
    func rest() {
        guard let view, !waits, !view.isMoving else { return }
        view.show(scene())
    }

    /// While it moves, the next beat takes the tilt with it.
    private func leans() {
        guard let view, !waits, !view.isMoving else { return }
        view.show(scene(), isTilted: true)
    }

    /// The first opening is over. It ended with the page's own picture, or the person left it early: then the photo arrives.
    func takesOver(arriving: Bool) {
        (waits, arrival) = (false, nil)
        guard !arriving else { return arrives() }
        // The opening's last light has just arrived at the silk's end.
        if isCalm { rest() } else { breathes(VoyageBreath(page: middle, time: VoyageBreath.told)) }
    }

    /// Back in the app, or from another page: the layers may have lost their picture.
    func returns() {
        view?.floor?.isNew()
        moves()
    }

    // MARK: The light at rest

    /// After a while, over the photo and over the earth. Never against Low Power Mode or a hot iPhone, and not for ever: whoever leaves the page lying
    /// there keeps the battery.
    private func waitsForTheNextLight() {
        pause?.cancel()
        let up = rise?.share ?? 0
        guard !isCalm, breaths < VoyageBreath.most, up == 0 || up > 0.995, fetch == nil else { return }
        pause = Task { [weak self, wait = breaths == 0 ? VoyageBreath.waits : VoyageBreath.pause] in
            try? await Task.sleep(for: .seconds(wait))
            guard !Task.isCancelled, let self, let view, view.window != nil, !view.isMoving, pages.indices.contains(middle) else { return }
            if Self.mayBreathe { breathes(VoyageBreath(page: middle)) }
        }
    }

    /// A light runs through the silk.
    func breathes(_ breath: VoyageBreath? = nil) {
        guard !waits, !isCalm, pages.indices.contains(middle) else { return }
        (self.breath, breaths) = (breath ?? VoyageBreath(page: middle), breaths + 1)
        moves()
    }

    private func moves() {
        guard let view, !waits else { return }
        guard !view.isMoving else { return view.changed() }
        last = (0, place, 0, rise?.way ?? 0)
        view.move({ [weak self] in self?.goesOn(until: $0) ?? false }, scene: { [weak self] in self?.scene() ?? SilkScene() })
    }

    private func goesOn(until time: Double) -> Bool {
        guard !waits else { return false }
        let seconds = min(max(time - last.time, 0), 0.05), way = place - last.place, up = rise?.way ?? 0, isPulled = up != last.way || isTurning
        // The finger's own trembling is no speed.
        let speed = seconds > 0 ? last.speed + (way / seconds - last.speed) * 0.4 : last.speed
        (last, isTurning) = ((time, place, speed, up), false)
        arrives(seconds, isPulled: up != 0)
        late = late.mapValues { $0 + seconds }.filter { $0.value < VoyageArrival.takes }
        let isAlone = way == 0 && !isPulled && touch == nil && abs(place - place.rounded()) < 0.002
        shines(seconds, isAlone: isAlone && arrival == nil)
        if isCalm {
            sway.rest()
        } else {
            let finger = touch.map { SIMD2(Double($0.x), Double($0.y)) }
            sway.goesOn(by: seconds, place: place, speed: speed, way: -way * (room?.step ?? 0), touch: finger)
            // The photo hangs on it. From then on that a finger has taken it, the same silk swings on by itself.
            if let arrival, !arrival.isTaken { sway.isPulled(by: arrival.now(isCalm: false)) }
        }
        let isQuiet = arrival == nil && breath == nil && late.isEmpty && sway.rests && abs(speed) < 0.01
        guard isAlone, isQuiet else { return true }
        sway.rest()
        if let view { UserDefaults.standard.set(view.pace.line, forKey: Self.paceKey) }
        waitsForTheNextLight()
        return false
    }

    /// The silk on its way to a photo, or ahead of one.
    private func arrives(_ seconds: Double, isPulled: Bool) {
        guard let now = arrival else { return }
        // Whoever touches it does not wait for it: the rest of it comes while the photos follow the finger.
        let isTaken = now.isTaken || abs(place - Double(now.page)) > 0.01 || isPulled
        arrival?.isTaken = isTaken
        arrival?.time += seconds * (isTaken ? 3 : 1)
        if isAsked, isTaken || now.time > VoyageArrival.caught {
            isAsked = false
            if !isTaken { UIImpactFeedbackGenerator(style: .soft).impactOccurred(intensity: 0.5) }
        }
        guard now.now(isCalm: isCalm).isOver else { return }
        arrival = nil
        if now.kind == .runsAhead, pages.indices.contains(now.page), pages[now.page].photo != nil { comes(now.page) }
    }

    /// The light in it. Something else moves: it goes out, and they are counted anew.
    private func shines(_ seconds: Double, isAlone: Bool) {
        if !isAlone { breaths = 0 }
        guard var now = breath else { return }
        now.time += seconds
        if !isAlone { now.much -= seconds / VoyageBreath.goesOut }
        breath = now.isOver ? nil : now
    }

    /// The newest trip's photo with its thread: the first opening ends with it.
    var newest: VoyagePhoto? { pages.last?.photo }

    // MARK: The picture

    private func scene() -> SilkScene {
        guard let room, !pages.isEmpty, fetch == nil else { return SilkScene() }
        // Until the photo one looks at is there, or the thread runs ahead of it, the page is dark.
        let isAhead = arrival.map { $0.kind == .runsAhead && $0.time >= 0 } ?? false, isResting = abs(place - Double(middle)) <= 0.02
        guard pages[middle].photo != nil || pages[middle].isBare || !isResting || turns[middle] != nil || isAhead else { return SilkScene() }
        var row = near(room)
        row.breath = breath
        for (number, time) in late { row.isLate(number, at: time, from: bare[number]) }
        let now = arrival?.now(isCalm: isCalm)
        if let arrival, let now { row.goesOnArriving(arrival.page, now, from: bare[arrival.page]) }
        row.winds(round: middle)
        let picture = row.picture(at: place, sway, rise, on: ground)
        return SilkScene(picture: (now.map { row.coming(picture, $0) } ?? picture).leaning(eye), prints: prints)
    }

    /// The pages round the one in the middle, each with its thread.
    private func near(_ room: VoyageRoom) -> VoyageRow {
        let middle = middle
        let least = max(middle - 2, 0), most = min(middle + 2, pages.count - 1)
        if let row, let first = row.pages.first, let last = row.pages.last, first.number <= least, last.number >= most { return row }
        var row = VoyageRow(pages: (max(middle - 3, 0)...min(middle + 3, pages.count - 1)).map { number in
            let rest = rest(of: number, in: room)
            let turn = turns[number] ?? (number == pages.count - 1 ? -rest.turns : 0)
            return VoyageRow.Page(number: number, rest: rest, photo: pages[number].photo?.shown, turn: turn)
        }, room: room, isCalm: isCalm)
        row.winds(round: middle)
        turns = Dictionary(uniqueKeysWithValues: row.pages.map { ($0.number, $0.turn) })
        self.row = row
        return row
    }

    private func rest(of number: Int, in room: VoyageRoom) -> VoyageRest {
        if let photo = pages[number].photo { return photo.rest }
        if let known = bare[number] { return known }
        let lies = VoyageLies(number, of: pages.map(\.trip), in: room), view = VoyagePath.View(width: room.width, height: room.height)
        let made = VoyageRest(view, from: lies.from, until: lies.until, trip: lies.trip, in: room)
        bare[number] = made
        return made
    }
}

/// A trip's number for the thread: always the same one for the same trip (FNV-1a).
enum VoyageHash {
    static func of(_ text: String) -> UInt64 { text.utf8.reduce(14_695_981_039_346_656_037) { ($0 ^ UInt64($1)) &* 1_099_511_628_211 } }
}

/// Tells the thread where the finger is, while the photos follow it as always.
struct VoyageFinger: UIGestureRecognizerRepresentable {
    let strip: VoyageStrip

    func makeCoordinator(converter: CoordinateSpaceConverter) -> Both { Both() }

    func makeUIGestureRecognizer(context: Context) -> UIPanGestureRecognizer {
        let pan = UIPanGestureRecognizer()
        pan.delegate = context.coordinator
        pan.maximumNumberOfTouches = 1
        pan.cancelsTouchesInView = false
        return pan
    }

    func handleUIGestureRecognizerAction(_ recognizer: UIPanGestureRecognizer, context: Context) {
        switch recognizer.state {
        case .began, .changed: strip.touch = context.converter.localLocation
        default: strip.touch = nil
        }
    }

    final class Both: NSObject, UIGestureRecognizerDelegate {
        func gestureRecognizer(_ one: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool { true }
    }
}
#endif
