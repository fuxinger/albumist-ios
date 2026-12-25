import AlbumistCore
import Foundation

/// The one motion of the tile "Weltkugel" (A197, „Auf dem Tisch“, E30-145): once after a new trip the globe turns from the place it showed
/// before to the new one; then the way runs there from home and the trip's photo comes up out of its place.
extension TileGlobe {
    public static let turnSeconds = 2.2
    /// Until here what stood on the globe before goes, until here the earth has turned, and from here the new trip's way runs.
    static let goes = 0.1, turned = 0.72, runs = 0.52

    /// Where the eye stands, `part` 0…1 of the turn from the globe before.
    public func middle(turning part: Double, from before: TileGlobe) -> GeoCoordinate {
        let way = TileOpening.smooth(part / Self.turned)
        return way <= 0 ? before.middle : way >= 1 ? middle : EarthView.between(before.middle, middle, at: way)
    }

    /// What lies over the earth meanwhile. Up to `goes` it is still the globe before's (`isBefore`), with its photo.
    public func drawing(turning part: Double, from before: TileGlobe, wide: Bool) -> Drawing {
        guard part < 1 else { return drawing(wide: wide) }
        var view = view(wide: wide)
        view.middle = middle(turning: part, from: before)
        if Self.isBefore(part) {
            var old = before.drawing(on: view, wide: wide, leaning: before.lean(wide: wide))
            old.opacity = 1 - max(0, part) / Self.goes
            return old
        }
        let run = (part - Self.runs) / (1 - Self.runs)
        guard run > 0 else { return Drawing() }
        var new = drawing(on: view, wide: wide, leaning: lean(wide: wide))
        new.opacity = min(1, run / 0.15)
        new.way = Array(new.way.prefix(Int((Double(new.way.count) * min(1, run / 0.7)).rounded(.up))))
        if new.way.count < 2 { new.way = [] }
        new.grown = TileOpening.smooth((run - 0.62) / 0.38)
        if let foot = new.foot, let head = new.head {
            new.head = Point(x: foot.x + (head.x - foot.x) * new.grown, y: foot.y + (head.y - foot.y) * new.grown)
        }
        return new
    }

    /// How strong a country has its colour that came with the new trip.
    public static func colour(turning part: Double) -> Double { TileOpening.smooth((part - 0.2) / (turned - 0.2)) }

    /// Whether the globe turns from the trip it shows to this one: only when that one is new, not when a trip before is the newest again.
    public static func turns(from before: AlbumistID?, to trip: AlbumistID?, isKnown: (AlbumistID) -> Bool) -> Bool {
        guard let before, let trip else { return false }
        return before != trip && !isKnown(trip)
    }

    /// The photo on the needle is still the one of the trip before.
    public static func isBefore(_ part: Double) -> Bool { part < goes }

    /// From the trip's place to its photo where the globe rests: the needle keeps its lean while the earth turns.
    private func lean(wide: Bool) -> Point? {
        let rest = drawing(wide: wide)
        return rest.foot.flatMap { foot in rest.head.map { Point(x: $0.x - foot.x, y: $0.y - foot.y) } }
    }
}
