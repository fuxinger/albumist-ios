import SwiftUI
import AlbumistMap

/// The globe's way out of the start page's tile and back into it (A197, E30-145), moved on with every picture of the earth, so the table, the
/// earth and the page's ground always show the same moment (`TileOpening`).
extension EarthModel {
    struct Way {
        var opening: TileOpening
        /// The earth on the tile, on the screen.
        var from: EarthView
        var part = 0.0
        var goesBack = false
        /// How long the tile already waits until the earth can be drawn and the page knows where it will stand, and where that was at the last
        /// picture. Begun before, the tile's picture would grow without the earth and not lie over it any more when it comes.
        var waited = 0.0
        var room: EarthFrame?
        var done: @MainActor () -> Void
        /// No tap waits longer.
        static let patience = 0.9
    }

    /// What is seen of it now.
    struct Opening: Equatable {
        var step: TileOpening.Globe
        /// The globe as drawn on the tile, over the earth: until that is drawn, and until it has left the table's light.
        var cover: Double

        init(_ way: Way, to place: EarthView, appear: Double) {
            step = way.opening.globe(way.part, from: way.from, to: place)
            // Gone before the earth has turned much under it.
            cover = 1 - min(appear, max(0, min(1, (TileOpening.smooth(way.part) - 0.02) / 0.18)))
        }
    }

    /// On its way out of the start page's tile from the beginning.
    convenience init(outOf still: TileStill?) {
        self.init()
        if let still, let earth = still.earth { opens(still.opening, from: earth) }
    }

    private func opens(_ opening: TileOpening, from: EarthView) {
        way = Way(opening: opening, from: from, done: {})
        change(\.opening, to: way.map { Opening($0, to: view, appear: 0) })
        needsPicture()
    }

    /// Back into the tile; `done` when the globe lies there.
    func goBack(_ opening: TileOpening, to from: EarthView, done: @escaping @MainActor () -> Void) {
        guard way == nil, problem == nil else { return done() }
        motion.halt()
        way = Way(opening: opening, from: from, part: 1, goesBack: true, done: done)
        needsPicture()
    }

    /// Another page came over this one on its way back: it lies open again. Whether it was on its way.
    func stay() -> Bool {
        guard way?.goesBack == true else { return false }
        way = nil
        change(\.opening, to: nil)
        needsPicture()
        return true
    }

    /// Whether it is still on its way.
    func goOn(by seconds: Double) -> Bool {
        guard var now = way else { return false }
        if now.goesBack {
            now.part -= seconds / (TileOpening.globeSeconds * TileOpening.back)
        } else if now.part > 0 || now.waited >= Way.patience || isOpen && appear > 0 && now.room == motion.frame {
            now.part += seconds / TileOpening.globeSeconds
        } else {
            now.waited += seconds
            now.room = isOpen ? motion.frame : nil
        }
        way = now
        // Arrived, the picture of the tile's globe stays until the earth is drawn whole.
        guard now.goesBack ? now.part <= 0 : now.part >= 1 && appear >= 1 else { return true }
        // Back on the tile it stays there until the page is gone.
        way?.part = now.goesBack ? 0 : 1
        guard now.goesBack else {
            arrive()
            return false
        }
        way?.done = {}
        now.done()
        return true
    }

    /// A picture that never comes keeps no one waiting. A globe that is already going back goes on: closed about three seconds after the tap,
    /// the page stood open again for a moment (Mac run 51508660933).
    func stopWaiting() {
        if way?.goesBack == false { arrive() }
    }

    /// The page lies open: at the end of the way, or at once when the earth cannot be drawn.
    func arrive() {
        guard let now = way else { return }
        way = nil
        change(\.opening, to: nil)
        if now.goesBack { return now.done() }
        bloom()
        needsPicture()
    }
}
