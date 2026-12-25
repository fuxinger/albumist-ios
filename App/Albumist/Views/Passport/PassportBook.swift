import SwiftUI
import UIKit
import AlbumistMap

/// Where the book lies open, and its leaves in motion: turned by a tap, a button, a jump or the finger (`PassportTurn` holds the
/// rules). Position 0 is the cover, then come the pages by number.
@MainActor
@Observable
final class PassportTurner {
    private(set) var position: Int
    /// The page whose things stand under the book: it changes once a leaf has landed, not while it turns.
    private(set) var settled: Int
    /// The leaf in motion lies over all others.
    private(set) var lifted: Int?
    /// A page that fades into another instead of turning (`PassportTurn.longestFlip`, "Reduce Motion").
    private(set) var fades = 0
    /// The cover over the open page while the passport comes from the start page's table or goes back (`PassportWay`): 0 closed, −180 turned over.
    var lid: Double?
    /// The last page.
    var last: Int
    private var held: Held?
    @ObservationIgnored private var goal: Int
    @ObservationIgnored private var isTurning = false

    private struct Held {
        var leaf: Int
        var direction: PassportTurn.Direction
        var angle: Double
    }

    init(position: Int, last: Int) {
        (self.position, settled, goal, self.last) = (position, position, position, last)
    }

    /// 0: open on the right; −180: turned over, left of the spine.
    func angle(of leaf: Int) -> Double {
        if let held, held.leaf == leaf { return held.angle }
        return leaf < position ? -180 : 0
    }

    func turn(by pages: Int) { turn(to: (isTurning ? goal : position) + pages) }

    /// Turns there leaf by leaf; asked again meanwhile, it goes on to the newest page. The cover stays open behind.
    func turn(to page: Int) {
        goal = min(max(page, 1), max(1, last))
        guard !isTurning, held == nil, goal != position else { return }
        isTurning = true
        next(isAlone: abs(goal - position) == 1)
    }

    /// The book as it is after its pages changed (a country counted by a tap): no motion.
    func place(at page: Int, last: Int) {
        self.last = last
        (position, settled, goal) = (min(page, last), min(page, last), min(page, last))
        (lifted, held, isTurning) = (nil, nil, false)
    }

    private func next(isAlone: Bool) {
        let left = abs(goal - position)
        guard left > 0 else {
            (lifted, isTurning) = (nil, false)
            settle()
            return
        }
        if UIAccessibility.isReduceMotionEnabled || left > PassportTurn.longestFlip {
            withAnimation(.easeInOut(duration: 0.3)) {
                fades += 1
                position = goal
            } completion: { [weak self] in self?.next(isAlone: false) }
            return
        }
        let forward = goal > position
        lifted = forward ? position : position - 1
        withAnimation(.timingCurve(0.65, 0, 0.35, 1, duration: PassportTurn.seconds(left: left, isAlone: isAlone))) {
            position += forward ? 1 : -1
        } completion: { [weak self] in self?.next(isAlone: false) }
    }

    private func settle() {
        guard settled != position else { return }
        settled = position
    }

    // MARK: The finger

    /// Whether a leaf can follow the finger that way. Under "Reduce Motion" the swipe turns the page when it ends.
    func canTurn(_ direction: PassportTurn.Direction) -> Bool {
        !isTurning && held == nil && (direction == .forward ? position < last : position > 1)
    }

    func drag(_ direction: PassportTurn.Direction, by dx: Double) {
        guard !UIAccessibility.isReduceMotionEnabled else { return }
        if held == nil {
            guard canTurn(direction) else { return }
            isTurning = true
            let leaf = direction == .forward ? position : position - 1
            lifted = leaf
            held = Held(leaf: leaf, direction: direction, angle: PassportTurn.angle(direction, dragged: 0))
        }
        held?.angle = PassportTurn.angle(direction, dragged: dx)
    }

    /// Let go: the leaf turns over or falls back.
    func drop(_ direction: PassportTurn.Direction, velocity: Double) {
        guard let held else {
            if UIAccessibility.isReduceMotionEnabled { turn(by: direction == .forward ? 1 : -1) }
            return
        }
        land(held, goesOver: PassportTurn.goesOver(held.direction, angle: held.angle, velocity: velocity))
    }

    /// The finger was taken from it (a call, an alert): the leaf lies down where it was.
    func fallBack() {
        if let held { land(held, goesOver: false) }
    }

    private func land(_ held: Held, goesOver: Bool) {
        let end: Double = (held.direction == .forward) == goesOver ? -180 : 0
        goal = goesOver ? position + (held.direction == .forward ? 1 : -1) : position
        withAnimation(.timingCurve(0.33, 1, 0.68, 1, duration: PassportTurn.settling(from: held.angle, to: end))) {
            self.held = nil
            position = goal
        } completion: { [weak self] in self?.next(isAlone: false) }
    }
}

/// The open book on the desk: the block of its pages, the leaves around the open one, and the finger that turns them.
struct PassportBook<Page: View>: View {
    var turner: PassportTurner
    /// A tap on the outer fifths turns the page; not on the map, where a tap means a country.
    var tapTurns: Bool
    /// Turning by hand: the way back begins anew.
    var onTurn: () -> Void
    /// What VoiceOver says of a page before its words.
    var label: (Int) -> Text
    @ViewBuilder var page: (Int) -> Page
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let size = PassportStyle.page
        ZStack(alignment: .topLeading) {
            block
            leaves.id(turner.fades).transition(.opacity)
        }
        .frame(width: size.width, height: size.height, alignment: .topLeading)
        .contentShape(Rectangle())
        .onTapGesture(coordinateSpace: .local) { place in
            guard tapTurns, let direction = PassportTurn.tap(at: place.x, width: size.width) else { return }
            onTurn()
            turner.turn(by: direction == .forward ? 1 : -1)
        }
        .gesture(PageTurnRecognizer(turner: turner, onTurn: onTurn))
        // VoiceOver's swipe with three fingers.
        .accessibilityScrollAction { edge in
            guard edge == .leading || edge == .trailing else { return }
            onTurn()
            turner.turn(by: edge == .trailing ? 1 : -1)
        }
        .environment(\.layoutDirection, .leftToRight)
    }

    private var leaves: some View {
        let shown = turner.position, isClosed = turner.lid != nil
        return ZStack(alignment: .topLeading) {
            // Nothing lies beside the book while its cover is on its way.
            ForEach(PassportTurn.leaves(at: shown, last: turner.last).filter { !isClosed || $0 >= shown }, id: \.self) { index in
                face(index)
                    .modifier(LeafTurn(angle: turner.angle(of: index), size: PassportStyle.page, isDark: scheme == .dark,
                                       back: PassportPaper(pattern: .plain, mirrored: true)))
                    .zIndex(turner.lifted == index ? 1 : Double(-index))
                    .allowsHitTesting(index == shown && turner.lifted == nil)
                    .accessibilityElement(children: .contain)
                    .accessibilityLabel(index == 0 ? Text("Reisepass, geschlossen") : label(index))
                    .accessibilityIdentifier("passport.page")
                    .accessibilityHidden(index != shown)
                    .transition(.identity)
            }
            if let lid = turner.lid {
                face(0)
                    .modifier(LeafTurn(angle: lid, size: PassportStyle.page, isDark: scheme == .dark, back: PassportPaper(pattern: .plain, mirrored: true)))
                    .zIndex(2)
                    .accessibilityHidden(true)
                    .transition(.identity)
            }
        }
    }

    @ViewBuilder
    private func face(_ index: Int) -> some View {
        if index == 0 {
            // A little larger than its pages, as on a real one.
            let place = PassportBookShape.cover
            PassportCover().frame(width: place.width, height: place.height)
                .clipShape(UnevenRoundedRectangle(cornerRadii: .init(topLeading: 4, bottomLeading: 4, bottomTrailing: 13, topTrailing: 13)))
                .offset(y: place.minY)
                .frame(width: PassportStyle.page.width, height: PassportStyle.page.height, alignment: .topLeading)
        } else {
            page(index).clipShape(PassportBookShape.page)
        }
    }

    /// The pages under the open one, seen at their edges, and the shadow the book throws on the desk.
    private var block: some View {
        ZStack {
            ForEach(0..<4, id: \.self) { sheet in
                let away = Double(3 - sheet) * 2
                PassportBookShape.page.fill(PassportStyle.edge)
                    .overlay { PassportBookShape.page.stroke(.black.opacity(scheme == .dark ? 0.5 : 0.14), lineWidth: 0.5) }
                    .offset(x: away, y: away)
                    .shadow(color: .black.opacity(sheet == 0 ? (scheme == .dark ? 0.7 : 0.34) : 0), radius: 20, y: 18)
            }
        }
        .accessibilityHidden(true)
    }
}

enum PassportBookShape {
    /// The closed cover, from the page's upper left corner.
    static let cover = CGRect(x: 0, y: -3, width: PassportStyle.page.width + 5, height: PassportStyle.page.height + 6)
    static let page = UnevenRoundedRectangle(cornerRadii: .init(topLeading: 3, bottomLeading: 3, bottomTrailing: 10, topTrailing: 10))
}

/// A leaf turned around the spine at its left edge, with its shade and the shadow it throws; past the middle its back shows.
struct LeafTurn<Back: View>: ViewModifier, Animatable {
    var angle: Double
    var size: CGSize
    var isDark: Bool
    var back: Back

    nonisolated var animatableData: Double {
        get { angle }
        set { angle = newValue }
    }

    func body(content: Content) -> some View {
        let isOver = angle < -90
        ZStack(alignment: .topLeading) {
            LinearGradient(stops: [.init(color: dark(0.42), location: 0), .init(color: dark(0.12), location: 0.3), .init(color: dark(0), location: 0.62)],
                           startPoint: .leading, endPoint: .trailing)
                .clipShape(PassportBookShape.page)
                .opacity(PassportTurn.cast(at: angle))
                .allowsHitTesting(false)
            ZStack {
                content.opacity(isOver ? 0 : 1)
                // Mirrored, because the leaf shows it turned over.
                if isOver { back.scaleEffect(x: -1).clipShape(PassportBookShape.page) }
                LinearGradient(colors: [dark(0.05), dark(0.42)], startPoint: .leading, endPoint: .trailing)
                    .clipShape(PassportBookShape.page)
                    .opacity(PassportTurn.shade(at: angle))
                    .allowsHitTesting(false)
            }
            .projectionEffect(ProjectionTransform(turned))
        }
        .frame(width: size.width, height: size.height, alignment: .topLeading)
    }

    private func dark(_ strength: Double) -> Color { isDark ? .black.opacity(strength) : Color(red: 0.12, green: 0.08, blue: 0.04).opacity(strength) }

    /// Around the spine, seen from 1,900 points above the middle of the book.
    private var turned: CATransform3D {
        guard angle != 0 else { return CATransform3DIdentity }
        var eye = CATransform3DIdentity
        eye.m34 = -1 / 1900
        var transform = CATransform3DMakeTranslation(0, -size.height / 2, 0)
        transform = CATransform3DConcat(transform, CATransform3DMakeRotation(angle * .pi / 180, 0, 1, 0))
        transform = CATransform3DConcat(transform, CATransform3DMakeTranslation(-size.width / 2, 0, 0))
        transform = CATransform3DConcat(transform, eye)
        return CATransform3DConcat(transform, CATransform3DMakeTranslation(size.width / 2, size.height / 2, 0))
    }
}

/// UIKit's pan, which begins only sideways: a finger going up still scrolls the page under the book.
private struct PageTurnRecognizer: UIGestureRecognizerRepresentable {
    var turner: PassportTurner
    var onTurn: () -> Void

    func makeCoordinator(converter: CoordinateSpaceConverter) -> Coordinator { Coordinator(turner: turner) }

    func makeUIGestureRecognizer(context: Context) -> UIPanGestureRecognizer {
        let recognizer = UIPanGestureRecognizer()
        recognizer.maximumNumberOfTouches = 1
        recognizer.delegate = context.coordinator
        return recognizer
    }

    func handleUIGestureRecognizerAction(_ recognizer: UIPanGestureRecognizer, context: Context) {
        let coordinator = context.coordinator
        guard let direction = coordinator.direction else { return }
        switch recognizer.state {
        case .began:
            onTurn()
            turner.drag(direction, by: Double(context.converter.localTranslation?.x ?? 0))
        case .changed:
            turner.drag(direction, by: Double(context.converter.localTranslation?.x ?? 0))
        case .ended:
            turner.drop(direction, velocity: Double(context.converter.localVelocity?.x ?? 0))
        case .cancelled, .failed:
            turner.fallBack()
        default:
            break
        }
    }

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        private let turner: PassportTurner
        private(set) var direction: PassportTurn.Direction?

        init(turner: PassportTurner) { self.turner = turner }

        func gestureRecognizerShouldBegin(_ recognizer: UIGestureRecognizer) -> Bool {
            guard let pan = recognizer as? UIPanGestureRecognizer else { return false }
            let speed = pan.velocity(in: pan.view)
            guard abs(speed.x) > abs(speed.y) * 1.2 else { return false }
            let wanted: PassportTurn.Direction = speed.x < 0 ? .forward : .backward
            guard turner.canTurn(wanted) else { return false }
            direction = wanted
            return true
        }
    }
}
