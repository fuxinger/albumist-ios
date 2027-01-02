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
    /// The trip's place on the earth once the page is up, and how far in front it is; nil: there is no earth yet.
    var spot: VoyageGlobe.Sight? { didSet { if spot != oldValue, rise?.way ?? 0 > 0 { moves() } } }
    /// Where the finger is that moves the photos.
    var touch: CGPoint? { didSet { if touch != oldValue { moves() } } }
    /// How the iPhone is tilted (`VoyagePicture.leaning`).
    var eye = SIMD2<Double>(0, 0) { didSet { if eye != oldValue { leans() } } }
    /// Reduce Motion: it goes along with the photos and does nothing of its own.
    var isCalm = false { didSet { if isCalm != oldValue { (row, sway) = (nil, VoyageSway()); rest() } } }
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

    private struct Arrival {
        var page: Int
        var time = 0.0
        /// The thread lay there already without a photo: it only lets go and falls into its new bow.
        var isLate: Bool
        /// A finger took the photos meanwhile.
        var isTaken = false
    }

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
        if room != self.room || pages.map(\.trip) != old.map(\.trip) { (bare, turns) = ([:], [:]) }
        (self.pages, self.room, row) = (pages, room, nil)
        prints = Dictionary(pages.compactMap { page in page.photo?.print.map { (page.photo?.name ?? "", $0) } }, uniquingKeysWith: { first, _ in first })
        if fetch != nil { return fetchesIfItCan() }
        // The photo one looks at is there now: the thread brings it.
        if pages.indices.contains(middle), pages[middle].photo != nil || pages[middle].isBare {
            let before = old.indices.contains(middle) && old[middle].trip == pages[middle].trip ? old[middle] : nil
            if before?.photo == nil, before?.isBare != true, abs(place - Double(middle)) < 0.02 { return arrives(at: middle) }
            if before?.photo == nil, pages[middle].photo != nil { arrival = Arrival(page: middle, isLate: true) }
        }
        moves()
    }

    /// Now, or once its photo is there: the photo comes out of the dark and the thread runs into it.
    func arrives() { arrives(at: middle) }

    private func arrives(at number: Int) {
        guard pages.indices.contains(number), pages[number].photo != nil || pages[number].isBare else { return }
        // The thread runs in once the launch screen's light is nearly out.
        arrival = Arrival(page: number, time: -0.6 * VoyageDusk.left, isLate: false)
        moves()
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
        if arriving { arrives() } else { rest() }
    }

    /// Back in the app, or from another page: the layers may have lost their picture.
    func returns() {
        view?.floor?.isNew()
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
        let seconds = min(max(time - last.time, 0), 0.05), way = place - last.place, up = rise?.way ?? 0, isPulled = up != last.way
        // The finger's own trembling is no speed.
        let speed = seconds > 0 ? last.speed + (way / seconds - last.speed) * 0.4 : last.speed
        last = (time, place, speed, up)
        if let now = arrival {
            // Whoever touches it does not wait for it: the rest of it comes while the photos follow the finger.
            let isTaken = now.isTaken || abs(place - Double(now.page)) > 0.01 || up != 0
            arrival?.isTaken = isTaken
            arrival?.time += seconds * (isTaken ? 3 : 1)
            if isAsked, isTaken || now.time > VoyageArrival.caught {
                isAsked = false
                if !isTaken { UIImpactFeedbackGenerator(style: .soft).impactOccurred(intensity: 0.5) }
            }
            if now.time > VoyageArrival.takes { arrival = nil }
        }
        if isCalm {
            sway.rest()
        } else {
            let finger = touch.map { SIMD2(Double($0.x), Double($0.y)) }
            sway.goesOn(by: seconds, place: place, speed: speed, way: -way * (room?.step ?? 0), touch: finger)
            // The photo hangs on it. From then on that a finger has taken it, the same silk swings on by itself.
            if let arrival, !arrival.isLate, !arrival.isTaken { sway.isPulled(by: VoyageArrival(time: arrival.time)) }
        }
        guard way == 0, !isPulled, touch == nil, arrival == nil, sway.rests, abs(speed) < 0.01, abs(place - place.rounded()) < 0.002 else { return true }
        sway.rest()
        if let view { UserDefaults.standard.set(view.pace.line, forKey: Self.paceKey) }
        return false
    }

    /// The newest trip's photo with its thread: the first opening ends with it.
    var newest: VoyagePhoto? { pages.last?.photo }

    // MARK: The picture

    private func scene() -> SilkScene {
        guard let room, !pages.isEmpty, fetch == nil else { return SilkScene() }
        // Until the photo one looks at is there, the page is dark.
        guard pages[middle].photo != nil || pages[middle].isBare || abs(place - Double(middle)) > 0.02 || turns[middle] != nil else { return SilkScene() }
        var row = near(room), now: VoyageArrival?
        if let arrival {
            if arrival.isLate { row.isLate(arrival.page, at: arrival.time) } else { now = VoyageArrival(time: arrival.time, isCalm: isCalm) }
            if let now { row.goesOnArriving(arrival.page, now) }
        }
        let picture = row.picture(at: place, sway, rise, spot: spot)
        return SilkScene(picture: (now.map { row.coming(picture, $0) } ?? picture).leaning(eye), prints: prints)
    }

    /// The pages round the one in the middle, each with its thread.
    private func near(_ room: VoyageRoom) -> VoyageRow {
        let middle = middle
        let least = max(middle - 2, 0), most = min(middle + 2, pages.count - 1)
        if let row, let first = row.pages.first, let last = row.pages.last, first.number <= least, last.number >= most { return row }
        let numbers = Array(max(middle - 3, 0)...min(middle + 3, pages.count - 1)), rests = numbers.map { rest(of: $0, in: room) }
        // The fibres go on from page to page without a break. Whatever changes beside it, the page one looks at keeps its own.
        var made = Dictionary(uniqueKeysWithValues: zip(numbers, rests.map { _ in 0.0 }))
        made[middle] = turns[middle] ?? (middle == pages.count - 1 ? -rests[middle - numbers[0]].turns : 0)
        for number in numbers where number > middle { made[number] = (made[number - 1] ?? 0) + rests[number - 1 - numbers[0]].turns }
        for number in numbers.reversed() where number < middle { made[number] = (made[number + 1] ?? 0) - rests[number - numbers[0]].turns }
        turns = made
        let row = VoyageRow(pages: zip(numbers, rests).map { number, rest in
            VoyageRow.Page(number: number, rest: rest, photo: pages[number].photo?.shown, turn: made[number] ?? 0)
        }, room: room, isCalm: isCalm)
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
