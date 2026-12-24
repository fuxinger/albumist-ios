import SwiftUI
import AlbumistMap

/// The passport's way from the start page's table to its place on the desk and back (A197, „Auf dem Tisch“, E30-145): it is taken from the
/// table, straightened, and its cover turns over to the left (`TileOpening`). The app's own book flies; the drawn one is only seen on the table.
@MainActor @Observable
final class PassportWay {
    let still: TileStill?
    /// The passport lies open on the desk, with everything around it.
    private(set) var isOpen: Bool
    /// 0 on the table, 1 on the desk.
    private(set) var part: Double
    /// Where the book is laid out, and in it the closed cover, on the screen; known while it is on its way.
    private(set) var lying: Lying?
    @ObservationIgnored private var isFlying = false
    @ObservationIgnored private var done: (@MainActor () -> Void)?

    struct Lying: Equatable {
        var view: TileOpening.Rect
        var cover: TileOpening.Rect
    }

    init(_ still: TileStill?) {
        self.still = still?.pass == nil ? nil : still
        isOpen = self.still == nil
        part = isOpen ? 1 : 0
    }

    /// The book has its place on the page: now it can be flown there, or away from it.
    func lies(_ lying: Lying?, turner: PassportTurner) {
        guard !isOpen, let lying else { return }
        self.lying = lying
        guard !isFlying else { return }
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
        guard isOpen, still != nil else { return done() }
        self.done = done
        turner.lid = -180
        isOpen = false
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
        (part, lying, isFlying, turner.lid) = (1, nil, false, nil)
        isOpen = true
    }
}

/// Lays the book onto the way between the table and its place, and says where that is.
struct PassportFlight: ViewModifier {
    var way: PassportWay
    var turner: PassportTurner
    /// The closed cover in the view, by the view's width.
    var cover: (CGFloat) -> CGRect

    func body(content: Content) -> some View {
        let isOpen = way.isOpen
        content
            .modifier(Flown(part: way.part, still: isOpen ? nil : way.still, lying: way.lying))
            // Only on the way: a page that scrolls draws nothing again.
            .onGeometryChange(for: PassportWay.Lying?.self) { space in
                guard !isOpen else { return nil }
                let frame = space.frame(in: .global), cover = cover(frame.width)
                return .init(view: .init(x: frame.minX, y: frame.minY, width: frame.width, height: frame.height),
                             cover: .init(x: frame.minX + cover.minX, y: frame.minY + cover.minY, width: cover.width, height: cover.height))
            } action: { way.lies($0, turner: turner) }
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
            let flight = flight
            content
                .projectionEffect(flight.way)
                .opacity(flight.opacity)
        }

        private var flight: (way: ProjectionTransform, opacity: Double) {
            guard let still, let cover = still.pass else { return (ProjectionTransform(), 1) }
            guard let lying else { return (ProjectionTransform(), 0) }
            let pass = still.opening.pass(part, cover: cover, place: lying.cover), view = lying.view
            let corners = pass.corners(of: view, holding: lying.cover).moved(byX: -view.x, y: -view.y)
            return (ProjectionTransform(corners, from: CGSize(width: view.width, height: view.height)), pass.book)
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
