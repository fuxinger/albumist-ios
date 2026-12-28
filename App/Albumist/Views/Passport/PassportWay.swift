import SwiftUI
import AlbumistMap

/// The passport's way from the start page's table to its place on the desk and back (A197, „Auf dem Tisch“, E30-145): it is taken from the
/// table, straightened, and its cover turns over to the left (`TileOpening`). The app's own book flies; the drawn one is only seen on the table.
@MainActor @Observable
final class PassportWay {
    let still: TileStill?
    /// The passport lies open on the desk, with everything around it.
    private(set) var isOpen: Bool
    /// X was tapped: from here on the page takes no tap, also while it still scrolls up (finding Z612).
    var isClosing = false
    /// 0 on the table, 1 on the desk.
    private(set) var part: Double
    /// Where the book is laid out, and in it the closed cover, on the screen; only while it is on its way.
    private(set) var lying: Lying?
    /// The same at any time: a page that scrolls draws nothing again.
    @ObservationIgnored private var place: Lying?
    @ObservationIgnored private var isFlying = false
    @ObservationIgnored private var done: (@MainActor () -> Void)?

    struct Lying: Equatable, Sendable {
        var view: TileOpening.Rect
        var cover: TileOpening.Rect
    }

    init(_ still: TileStill?) {
        let isOpen = still?.pass == nil
        self.still = isOpen ? nil : still
        self.isOpen = isOpen
        part = isOpen ? 1 : 0
    }

    /// The book has its place on the page: now it can be flown there.
    func lies(at place: Lying, turner: PassportTurner) {
        self.place = place
        guard !isOpen else { return }
        lying = place
        guard !isFlying, done == nil else { return }
        isFlying = true
        Task {
            await drawn()
            if !isOpen, done == nil { fly(turner) }
        }
    }

    /// The book is drawn on the table, or on its place with its cover on: the first picture of all its pages takes a while, and a motion
    /// begun before would be half over when it is seen (Mac runs 51497090570, 51505465372: 427 and 389 ms).
    private func drawn() async { try? await Task.sleep(for: .milliseconds(50)) }

    private func fly(_ turner: PassportTurner) {
        isFlying = true
        let goesBack = done != nil, seconds = TileOpening.passSeconds * (goesBack ? TileOpening.back : 1)
        let wait = goesBack ? 1 - TileOpening.lidStart - TileOpening.lidLength : TileOpening.lidStart
        withAnimation(.timingCurve(0.65, 0, 0.35, 1, duration: TileOpening.lidLength * seconds).delay(wait * seconds)) { turner.lid = goesBack ? 0 : -180 }
        withAnimation(.linear(duration: seconds)) { part = goesBack ? 0 : 1 } completion: { [weak self] in self?.arrive(turner) }
    }

    /// A way that never ends keeps no one waiting.
    func watch(_ turner: PassportTurner) async {
        guard !isOpen else { return }
        try? await Task.sleep(for: .seconds(3))
        if !Task.isCancelled, done == nil { arrive(turner) }
    }

    /// Back onto the table; `done` when it lies there.
    func goBack(_ turner: PassportTurner, done: @escaping @MainActor () -> Void) async {
        guard isOpen, still != nil, let place else {
            isClosing = false
            return done()
        }
        self.done = done
        lying = place
        turner.lid = -180
        isOpen = false
        await drawn()
        fly(turner)
        try? await Task.sleep(for: .seconds(2.5))
        arrive(turner)
    }

    private func arrive(_ turner: PassportTurner) {
        guard !isOpen else { return }
        if let done {
            // It stays on the table until the page is gone.
            self.done = {}
            return done()
        }
        open(turner)
    }

    /// The page lies open: at the end of the way, or again when another page came over it on the way back (`Navigator.leave`).
    func open(_ turner: PassportTurner) {
        (done, part, lying, isFlying, turner.lid) = (nil, 1, nil, false, nil)
        (isOpen, isClosing) = (true, false)
    }
}

/// Lays the book onto the way between the table and its place, and says where that is.
struct PassportFlight: ViewModifier {
    var way: PassportWay
    var turner: PassportTurner
    /// The closed cover in the view, its `x` from the view's middle.
    var cover: CGRect

    func body(content: Content) -> some View {
        let cover = cover
        content
            .modifier(Flown(part: way.part, still: way.isOpen ? nil : way.still, lying: way.lying))
            .onGeometryChange(for: PassportWay.Lying.self) { space in
                let frame = space.frame(in: .global)
                return PassportWay.Lying(
                    view: TileOpening.Rect(x: frame.minX, y: frame.minY, width: frame.width, height: frame.height),
                    cover: TileOpening.Rect(x: frame.midX + cover.minX, y: frame.minY + cover.minY, width: cover.width, height: cover.height))
            } action: { way.lies(at: $0, turner: turner) }
    }

    private struct Flown: ViewModifier, Animatable {
        var part: Double
        /// nil: it lies on the desk.
        var still: TileStill?
        var lying: PassportWay.Lying?

        nonisolated var animatableData: Double {
            get { part }
            set { part = newValue }
        }

        func body(content: Content) -> some View {
            let now = flight
            content
                .projectionEffect(now.way)
                .opacity(now.opacity)
        }

        private var flight: (way: ProjectionTransform, opacity: Double) {
            guard let still, let cover = still.pass else { return (ProjectionTransform(), 1) }
            guard let lying else { return (ProjectionTransform(), 0) }
            let pass = still.opening.pass(part, cover: cover, place: lying.cover), view = lying.view
            let corners = pass.corners(of: view, holding: lying.cover).moved(byX: -view.x, y: -view.y)
            // Never nothing: SwiftUI would draw the book only on its way, and the first picture of all its pages took the first half of it.
            return (ProjectionTransform(corners, from: CGSize(width: view.width, height: view.height)), max(0.01, pass.book))
        }
    }
}

/// The desk under the passport; on its way first the start page and its table.
struct PassportDesk: View {
    var way: PassportWay

    var body: some View {
        if !way.isOpen, let still = way.still, let cover = still.pass {
            Along(part: way.part) { part in
                let step = still.opening.pass(part, cover: cover, place: way.lying?.cover ?? still.opening.tile)
                TileOpeningGround(still: still, picture: step.picture, window: step.window, opacity: step.ground) {
                    StartTable(drawing: .passGone, isWide: still.isWide, photos: still.photos) { _ in }
                        .opacity(step.gone)
                } ground: {
                    desk
                }
            }
            .ignoresSafeArea()
        } else {
            desk.ignoresSafeArea()
        }
    }

    private var desk: some View {
        EllipticalGradient(colors: [PassportStyle.deskCentre, PassportStyle.deskEdge], center: UnitPoint(x: 0.5, y: 0.38), endRadiusFraction: 0.9)
    }
}
