#if ALBUMIST_OWNER
import Metal
import SwiftUI
import UIKit
import AlbumistCore

/// The thread over the photos: where it lies in each, and how it moves while they pass (A299). The page tells it where the photos are and where
/// the finger is; it asks for pictures only while something moves.
@MainActor
final class VoyageStrip {
    /// One photo as the thread knows it.
    struct Page: Equatable {
        /// Always the same number for the same trip.
        var trip: UInt64
        /// Who and what stands in its photo; nil: the photo is not there yet.
        var stand: VoyageStand?
    }

    /// Which photo is in the middle, 3.5 is halfway between two.
    var place = 0.0 { didSet { if place != oldValue { moves() } } }
    /// How far the page is pulled up; nil: the page has no earth below.
    var rise: VoyageRise? { didSet { if rise != oldValue { moves() } } }
    /// The newest trip's place on the earth once the page is up, and how far in front it is; nil: there is no earth yet.
    var spot: VoyageGlobe.Sight? { didSet { if spot != oldValue, rise?.way ?? 0 > 0 { moves() } } }
    /// Where the finger is that moves the photos.
    var touch: CGPoint? { didSet { if touch != oldValue { moves() } } }
    /// Reduce Motion: it goes along with the photos and does nothing of its own.
    var isCalm = false

    private(set) weak var view: SilkView?
    private var machine: SilkMachine?
    private var pages: [Page] = []
    private var room: VoyageRoom?
    private var rests: [Int: VoyageRest] = [:]
    /// What stands in front in the photos near by, in the chip's memory.
    private var fronts: [Int: any MTLTexture] = [:]
    private var bundles: [Yarn: SilkBundle] = [:]
    private var making: Set<Yarn> = []
    private var sway = VoyageSway()
    private var last = (time: 0.0, place: 0.0, speed: 0.0, way: 0.0)

    private struct Yarn: Hashable, Sendable {
        var number: Int
        var isFree: Bool
        /// Its way down to the earth.
        var isFall = false
    }

    /// The kept numbers of the thread's motion, for the report.
    static let paceKey = "voyage.silkPace"

    func stands(on view: SilkView, _ machine: SilkMachine) {
        (self.view, self.machine) = (view, machine)
        rest()
    }

    /// The trips changed, a photo came with its faces, or the screen did.
    func shows(_ pages: [Page], in room: VoyageRoom) {
        guard room.isSound, pages != self.pages || room != self.room else { return }
        let isNew = pages.count != self.pages.count || room != self.room || zip(pages, self.pages).contains { $0.trip != $1.trip }
        if isNew {
            (rests, fronts) = ([:], [:])
            bundles = bundles.filter { $0.key.isFree == ($0.key.number == pages.count - 1) && (!$0.key.isFall || $0.key.isFree) }
        } else {
            for number in pages.indices where pages[number] != self.pages[number] { (rests[number], fronts[number]) = (nil, nil) }
        }
        (self.pages, self.room) = (pages, room)
        rest()
    }

    /// Draws it as it lies now, once, if nothing moves.
    func rest() {
        guard let view, !view.isMoving else { return }
        view.show(picture())
    }

    /// Back in the app: the layer may have lost its picture.
    func returns() { view?.changed() }

    private func moves() {
        guard let view else { return }
        guard !view.isMoving else { return view.changed() }
        last = (0, place, 0, rise?.way ?? 0)
        view.move({ [weak self] in self?.goesOn(until: $0) ?? false }, picture: { [weak self] in self?.picture() ?? [] })
    }

    private func goesOn(until time: Double) -> Bool {
        let seconds = min(max(time - last.time, 0), 0.05), way = place - last.place, up = rise?.way ?? 0, isPulled = up != last.way
        // The finger's own trembling is no speed.
        let speed = seconds > 0 ? last.speed + (way / seconds - last.speed) * 0.4 : last.speed
        last = (time, place, speed, up)
        if isCalm {
            sway.rest()
        } else {
            sway.goesOn(by: seconds, place: place, speed: speed, touch: touch.map { SIMD2(Double($0.x), Double($0.y)) })
        }
        guard way == 0, !isPulled, touch == nil, sway.rests, abs(speed) < 0.01, abs(place - place.rounded()) < 0.002 else { return true }
        sway.rest()
        if let view { UserDefaults.standard.set(view.pace.line, forKey: Self.paceKey) }
        return false
    }

    /// How the thread lies in the newest trip's photo, once that is there: the first opening ends with it.
    var newest: VoyageRest? {
        guard let room, let last = pages.indices.last, pages[last].stand != nil else { return nil }
        return rest(of: last, in: room)
    }

    private func rest(of number: Int, in room: VoyageRoom) -> VoyageRest {
        if let known = rests[number] { return known }
        // The oldest photo's thread comes from before the first trip.
        let older = number > 0 ? pages[number - 1].trip : ~pages[number].trip
        let stand = pages[number].stand
        let people = stand.map { Self.people(in: $0, width: room.width, height: room.height) } ?? []
        let height = stand?.height ?? 1, ground = VoyagePhotoPlan.melts(from: height).map { _ in room.height * height * VoyagePhotoPlan.isSeen(to: height) }
        let made = VoyageRest(from: VoyageRest.seam(after: older, in: room),
                              until: number == pages.count - 1 ? nil : VoyageRest.seam(after: pages[number].trip, in: room),
                              trip: pages[number].trip, people: people, front: stand?.front, ground: ground, in: room)
        rests[number] = made
        return made
    }

    /// Who stands in a photo, in points of a page of this size.
    static func people(in stand: VoyageStand, width: Double, height: Double) -> [(head: VoyageBox, body: VoyageBox)] {
        func onScreen(_ part: CGRect) -> CGRect {
            CGRect(x: part.minX * width, y: part.minY * height, width: part.width * width, height: part.height * height)
        }
        let faces = stand.faces.map(onScreen)
        // Those from behind, whose face nobody knows.
        let others = stand.people.map(onScreen).filter { person in !faces.contains { person.contains(CGPoint(x: $0.midX, y: $0.midY)) } }
        return faces.map { VoyageBox.person(face: $0.minX, $0.minY, width: $0.width, height: $0.height) }
            + others.map { VoyageBox.person(whole: VoyageBox(left: $0.minX, top: $0.minY, right: $0.maxX, foot: $0.maxY)) }
    }

    private func picture() -> [SilkStrand] {
        guard let room, !pages.isEmpty else { return [] }
        let first = max(Int(place.rounded(.down)), 0), end = min(max(Int(place.rounded(.up)), first), pages.count - 1)
        guard first <= end else { return [] }
        // One more on each side: the thread comes from there.
        let near = max(first - 1, 0)...min(end + 1, pages.count - 1)
        for number in near { _ = bundle(number) }
        let made = VoyageThread.pieces(of: near.map { VoyageThread.Page(number: $0, rest: rest(of: $0, in: room)) }, at: place, sway, rise, in: room)
        let share = rise?.share ?? 0
        var strands = made.compactMap { piece -> SilkStrand? in
            guard piece.number >= first, piece.number <= end, let bundle = bundle(piece.number) else { return nil }
            return SilkStrand(way: VoyageFall.lost(piece.way, share, in: room), bundle: bundle, light: light(on: piece),
                              shadows: [SilkShadow(beside: SIMD2(1, 4.5), spread: 1.7, dark: 0.42)], cover: cover(of: piece.number, in: room))
        }
        if let fall = fall(from: made, in: room) { strands.append(fall) }
        return strands
    }

    /// What stands in front in a photo, where the photo is now.
    private func cover(of number: Int, in room: VoyageRoom) -> SilkStrand.Cover? {
        guard let stand = pages[number].stand, let full = stand.full, let texture = fronts[number] ?? machine?.picture(of: full) else { return nil }
        if fronts[number] == nil {
            fronts = fronts.filter { abs($0.key - number) <= 2 }
            fronts[number] = texture
        }
        let left = (Double(number) - place) * room.step, top = -(rise?.photoUp ?? 0)
        return SilkStrand.Cover(texture: texture, place: SilkCoverPlace(place: SIMD4(left, top, room.width, room.height * stand.height)))
    }

    /// The thread on its way from the photo to the earth.
    private func fall(from pieces: [VoyageThread.Piece], in room: VoyageRoom) -> SilkStrand? {
        // Made ready with the page, so nothing comes late when the finger pulls.
        guard let rise, let bundle = bundle(pages.count - 1, isFall: true), let spot, rise.way > 0 else { return nil }
        let isNewest = abs(place - Double(pages.count - 1)) < 0.5, end = isNewest ? pieces.first { $0.number == pages.count - 1 }?.way : nil
        guard let way = VoyageFall.way(from: end, number: pages.count - 1, to: SIMD2(spot.x, rise.onEarth(spot.y)), rise, in: room) else { return nil }
        // The earth is turned and the place goes behind it: the thread goes with it.
        let seen = VoyageGlobe.smooth(spot.front, 0.02, 0.2)
        let light = SilkLight(around: 0.62, lamp: 0.9, place: SIMD2(room.width * 0.6, room.height * (0.5 - 0.3 * rise.share)), reach: 110)
        return SilkStrand(way: VoyageFall.lost(way, rise.share, in: room), bundle: bundle, light: light,
                          shadows: [SilkShadow(beside: SIMD2(1, 3), spread: 1.4, dark: 0.45 * (1 - rise.share * 0.6))], solid: seen)
    }

    /// The lamp stands where the thread is thickest; between the fingers it goes there.
    private func light(on piece: VoyageThread.Piece) -> SilkLight {
        let points = piece.way.points, spot = points[min(points.count - 1, points.count * 7 / 10)]
        let hold = min(max(sway.hold, 0), 1), rested = SIMD2(spot.x, spot.y)
        return SilkLight(around: 0.62 - 0.1 * hold, lamp: 0.9 + 0.2 * hold, place: rested + (sway.finger - rested) * hold, reach: 100)
    }

    /// The fibres of a page, made once and off the main thread; the thread is drawn there as soon as they are.
    private func bundle(_ number: Int, isFall: Bool = false) -> SilkBundle? {
        let key = Yarn(number: number, isFree: number == pages.count - 1, isFall: isFall)
        if let known = bundles[key] { return known }
        guard let machine, making.insert(key).inserted else { return nil }
        Task {
            let made = await Self.spun(key, on: machine)
            making.remove(key)
            bundles[key] = made
            // Only what is near stays.
            let middle = Int(place.rounded())
            bundles = bundles.filter { $0.key.isFall || abs($0.key.number - middle) <= 6 }
            if view?.isMoving == true { view?.changed() } else { rest() }
        }
        return nil
    }

    @concurrent
    nonisolated private static func spun(_ key: Yarn, on machine: SilkMachine) async -> SilkBundle? {
        SilkBundle(key.isFall ? VoyageFall.yarn(after: key.number) : VoyageThread.yarn(for: key.number, isFree: key.isFree), on: machine)
    }
}

/// The thread's layer over the photos, as large as the screen. Without Metal the page goes without it.
struct VoyageThreadView: UIViewRepresentable {
    let strip: VoyageStrip

    func makeUIView(context: Context) -> SilkRoom {
        let room = SilkRoom()
        room.fills { [strip] view, machine in strip.stands(on: view, machine) }
        return room
    }

    func updateUIView(_ room: SilkRoom, context: Context) {}
}

/// A thread that lies still: on the first day.
struct VoyageStillThread: UIViewRepresentable {
    /// Its knots for a size.
    var knots: @Sendable (CGSize) -> [SilkPoint]
    var isFree = false

    func makeUIView(context: Context) -> SilkRoom {
        let room = SilkRoom(), knots = knots, isFree = isFree
        room.fills { view, machine in
            room.laysOut = { size in
                var way = SilkWay(through: knots(size))
                if isFree { way = way.tapered(over: 40) }
                guard let bundle = SilkBundle(SilkYarn(along: way, spin: .init(width: way.widest)), on: machine) else { return }
                view.show([SilkStrand(way: way.shimmering(from: 3), bundle: bundle, light: SilkLight(around: 0.5, lamp: 0.9,
                                      place: SIMD2(size.width * 0.72, size.height * 0.4), reach: 150))])
            }
        }
        return room
    }

    func updateUIView(_ room: SilkRoom, context: Context) {}
}

/// Holds the thread's layer once the graphics chip's programs are there.
@MainActor
final class SilkRoom: UIView {
    private weak var silk: SilkView?
    var laysOut: ((CGSize) -> Void)? { didSet { setNeedsLayout() } }
    private var laidOut = CGSize.zero

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        accessibilityElementsHidden = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    func fills(_ ready: @escaping @MainActor (SilkView, SilkMachine) -> Void) {
        Task { [weak self] in
            guard let machine = await SilkMachine.shared.value, let self else { return }
            let view = SilkView(machine)
            view.frame = bounds
            view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            addSubview(view)
            silk = view
            ready(view, machine)
        }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard let laysOut, bounds.width > 0, bounds.height > 0, bounds.size != laidOut else { return }
        laidOut = bounds.size
        laysOut(bounds.size)
    }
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
