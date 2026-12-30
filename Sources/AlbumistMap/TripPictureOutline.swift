import Foundation
import AlbumistCore

/// Lays out a trip to one town: the outline of its country with the town as a dot, its name beside it.
public enum TripPictureOutline {
    /// `land`: the country's rings from `CountryOutline.flat(of:around:in:)`; without them there is nothing to draw.
    public static func drawing(land: [[TripPictureDrawing.Point]], town: TripPicture.Stop, in box: TripPictureBox,
                               width: (String, Double) -> Double) -> TripPictureDrawing {
        let all = land.joined()
        guard let west = all.map(\.x).min(), let east = all.map(\.x).max(), let north = all.map(\.y).min(), let south = all.map(\.y).max() else {
            return TripPictureDrawing()
        }
        let text = town.town.map { TripPictureWords.shortened($0, to: box.width * 0.46) { width($0, box.nameSize) } } ?? ""
        let wide = text.isEmpty ? 0 : width(text, box.nameSize), room = wide + 12, pad = 4.0
        let place = CountryOutline.flat(town.coordinate, beside: land)
        // The name stands on the dot's outer side, where the country leaves room for it.
        let onTheLeft = place.x < (west + east) / 2
        let left = box.x + (onTheLeft ? room : 0), free = box.width - room
        let size = min((free - 2 * pad) / max(east - west, 1e-9), (box.height - 2 * pad) / max(south - north, 1e-9))
        let x = left + (free - size * (east - west)) / 2, y = box.y + (box.height - size * (south - north)) / 2
        func laid(_ point: TripPictureDrawing.Point) -> TripPictureDrawing.Point {
            TripPictureDrawing.Point(x: x + (point.x - west) * size, y: y + (point.y - north) * size)
        }
        var drawing = TripPictureDrawing()
        drawing.lineWidth = 1.1
        drawing.outline = land.map { thinned($0.map(laid)) }.filter { $0.count >= 3 }
        let flat = laid(place), dot = TripPictureDrawing.Point(x: flat.x.rounded(), y: flat.y.rounded())
        drawing.dots = [TripPictureDrawing.Dot(middle: dot, radius: 5.2, glows: true)]
        if !text.isEmpty {
            let start = TripPictureDrawing.Point(x: onTheLeft ? dot.x - 11 - wide : dot.x + 11, y: dot.y + box.nameSize * 0.35)
            drawing.names = [TripPictureDrawing.Name(text: text, start: start, width: wide, size: box.nameSize)]
        }
        return drawing
    }

    /// Points closer than half a point to the last one left out: more nobody sees.
    private static func thinned(_ ring: [TripPictureDrawing.Point]) -> [TripPictureDrawing.Point] {
        var kept: [TripPictureDrawing.Point] = []
        for point in ring {
            if let last = kept.last, hypot(point.x - last.x, point.y - last.y) < 0.5 { continue }
            kept.append(point)
        }
        return kept
    }
}
