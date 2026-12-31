#if ALBUMIST_OWNER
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
        /// Faces in shares of the page; nil: its photo is not there yet.
        var faces: [CGRect]?
    }

    /// Which photo is in the middle, 3.5 is halfway between two.
    var place = 0.0 { didSet { if place != oldValue { moves() } } }
    /// Where the finger is that moves the photos.
    var touch: CGPoint? { didSet { if touch != oldValue { moves() } } }
    /// Reduce Motion: it goes along with the photos and does nothing of its own.
    var isCalm = false

    private(set) weak var view: SilkView?
    private var machine: SilkMachine?
    private var pages: [Page] = []
    private var room: VoyageRoom?
    private var rests: [Int: VoyageRest] = [:]
    private var bundles: [Yarn: SilkBundle] = [:]
    private var making: Set<Yarn> = []
    private var sway = VoyageSway()
    private var last = (time: 0.0, place: 0.0, speed: 0.0)

    private struct Yarn: Hashable {
        var number: Int
        var isFree: Bool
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
            rests = [:]
            bundles = bundles.filter { $0.key.isFree == ($0.key.number == pages.count - 1) }
        } else {
            for number in pages.indices where pages[number] != self.pages[number] { rests[number] = nil }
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
        last = (0, place, 0)
        view.move({ [weak self] in self?.goesOn(until: $0) ?? false }, picture: { [weak self] in self?.picture() ?? [] })
    }

    private func goesOn(until time: Double) -> Bool {
        let seconds = min(max(time - last.time, 0), 0.05), way = place - last.place
        // The finger's own trembling is no speed.
        let speed = seconds > 0 ? last.speed + (way / seconds - last.speed) * 0.4 : last.speed
        last = (time, place, speed)
        if isCalm {
            sway.rest()
        } else {
            sway.goesOn(by: seconds, place: place, speed: speed, touch: touch.map { SIMD2(Double($0.x), Double($0.y)) })
        }
        guard way == 0, touch == nil, sway.rests, abs(speed) < 0.01, abs(place - place.rounded()) < 0.002 else { return true }
        sway.rest()
        if let view { UserDefaults.standard.set(view.pace.line, forKey: Self.paceKey) }
        return false
    }

    private func rest(of number: Int, in room: VoyageRoom) -> VoyageRest {
        if let known = rests[number] { return known }
        // The oldest photo's thread comes from before the first trip.
        let older = number > 0 ? pages[number - 1].trip : ~pages[number].trip
        let people = (pages[number].faces ?? []).map { face in
            VoyageBox.person(face: face.minX * room.width, face.minY * room.height, width: face.width * room.width, height: face.height * room.height)
        }
        let made = VoyageRest(from: VoyageRest.seam(after: older, in: room),
                              until: number == pages.count - 1 ? nil : VoyageRest.seam(after: pages[number].trip, in: room),
                              trip: pages[number].trip, people: people, in: room)
        rests[number] = made
        return made
    }

    private func picture() -> [SilkStrand] {
        guard let room, !pages.isEmpty else { return [] }
        let first = max(Int(place.rounded(.down)), 0), end = min(max(Int(place.rounded(.up)), first), pages.count - 1)
        guard first <= end else { return [] }
        // One more on each side: the thread comes from there.
        let near = max(first - 1, 0)...min(end + 1, pages.count - 1)
        for number in near { _ = bundle(number) }
        let made = VoyageThread.pieces(of: near.map { VoyageThread.Page(number: $0, rest: rest(of: $0, in: room)) }, at: place, sway, in: room)
        return made.compactMap { piece in
            guard piece.number >= first, piece.number <= end, let bundle = bundle(piece.number) else { return nil }
            return SilkStrand(way: piece.way, bundle: bundle, light: light(on: piece),
                              shadows: [SilkShadow(beside: SIMD2(1, 4.5), spread: 1.7, dark: 0.42)])
        }
    }

    /// The lamp stands where the thread is thickest; between the fingers it goes there.
    private func light(on piece: VoyageThread.Piece) -> SilkLight {
        let points = piece.way.points, spot = points[min(points.count - 1, points.count * 7 / 10)]
        let hold = min(max(sway.hold, 0), 1), rested = SIMD2(spot.x, spot.y)
        return SilkLight(around: 0.62 - 0.1 * hold, lamp: 0.9 + 0.2 * hold, place: rested + (sway.finger - rested) * hold, reach: 100)
    }

    /// The fibres of a page, made once and off the main thread; the thread is drawn there as soon as they are.
    private func bundle(_ number: Int) -> SilkBundle? {
        let key = Yarn(number: number, isFree: number == pages.count - 1)
        if let known = bundles[key] { return known }
        guard let machine, making.insert(key).inserted else { return nil }
        Task {
            let made = await Self.spun(key.number, isFree: key.isFree, on: machine)
            making.remove(key)
            bundles[key] = made
            // Only what is near stays.
            let middle = Int(place.rounded())
            bundles = bundles.filter { abs($0.key.number - middle) <= 6 }
            if view?.isMoving == true { view?.changed() } else { rest() }
        }
        return nil
    }

    @concurrent
    nonisolated private static func spun(_ number: Int, isFree: Bool, on machine: SilkMachine) async -> SilkBundle? {
        SilkBundle(VoyageThread.yarn(for: number, isFree: isFree), on: machine)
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

/// A thread that lies still: over the page behind the magnifier and on the first day.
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
