import AlbumistSunWidget
import Foundation

extension SunWidgetSky {
    /// How much of each point of the widget's part of the photo stands before the sky: the small picture's cut, drawn to the photo's own
    /// edges, then masts and twigs by how far their color lies from the sky beside them. Without the last step masts kept a blue seam.
    /// `part`: that part of the photo, as large as the picture is to be.
    func matte(_ part: FilmPixels, spot: SunWidgetSpot) -> FilmPlane {
        let columns = part.width, rows = part.height, count = columns * rows
        // Worked out for a photo 900 points long: everything grows with the picture.
        let long = 900 / Double(max(width, height)), grow = Double(columns) / (spot.width * Double(width) * long)
        func reach(_ points: Double) -> Int { max(Int((points * grow).rounded()), 1) }
        func plane(_ values: [Float]) -> FilmPlane { FilmPlane(width: columns, height: rows, values: values) }
        let rough = land.scaled(to: columns, rows, x: spot.x * Double(width), y: spot.y * Double(height), across: spot.width * Double(width),
                                down: spot.height * Double(height))
        let channels = (0..<3).map { channel in plane((0..<count).map { Float(part.bytes[$0 * 4 + channel]) / 255 }) }
        let guide = plane((0..<count).map { channels[2].values[$0] * 0.6 + channels[1].values[$0] * 0.4 })
        var share = rough.guided(by: guide, radius: reach(5), even: 2e-4).values.map { min(max(($0 - 0.5) * 1.5 + 0.5, 0), 1) }

        // The sky beside each point.
        let small = reach(1), open = plane(share.map { $0 < 0.02 ? 1 : 0 }).meanInBox(left: small, right: small, up: small, down: small)
        let full = 1 - 0.5 / Float((2 * small + 1) * (2 * small + 1)), sure = open.values.map { $0 > full ? Float(1) : 0 }
        let weight = plane(sure).softened(9 * grow).values
        var away = [Float](repeating: 0, count: count)
        for channel in channels {
            let near = plane((0..<count).map { channel.values[$0] * sure[$0] }).softened(9 * grow).values
            for index in 0..<count { away[index] = max(away[index], abs(channel.values[index] - near[index] / (weight[index] + 0.001))) }
        }
        let wide = reach(7), inner = reach(6)
        let beside = plane(share.map { $0 > 0.5 ? 1 : 0 }).meanInBox(left: wide, right: wide, up: wide, down: wide).values
        let deep = plane(share.map { $0 > 0.6 ? 1 : 0 }).meanInBox(left: inner, right: inner, up: inner, down: inner).values
        let one = 0.5 / Float((2 * wide + 1) * (2 * wide + 1)), all = 1 - 0.5 / Float((2 * inner + 1) * (2 * inner + 1))
        for index in 0..<count {
            if deep[index] < all, weight[index] > 0.12 { share[index] = min(share[index], min(max((away[index] - 0.035) / 0.075, 0), 1)) }
            if beside[index] > one, weight[index] > 0.05 { share[index] = max(share[index], min(max((away[index] - 0.05) / 0.13, 0), 1)) }
        }
        // A mast's tip that hangs in the sky by itself looks like dirt on the sun: it stays in the sky behind it.
        let pieces = FilmPieces(share.map { $0 > 0.08 }, width: columns, height: rows), least = Int(64 * pow(Double(columns) / spot.size.points.width, 2))
        for index in 0..<count where pieces.sizes[pieces.names[index]] < least { share[index] = 0 }
        return plane(share)
    }
}

extension FilmPlane {
    /// This plane drawn to the edges of `guide` (guided filter, He 2010).
    func guided(by guide: FilmPlane, radius: Int, even: Float) -> FilmPlane {
        func mean(_ values: [Float]) -> [Float] {
            FilmPlane(width: width, height: height, values: values).meanInBox(left: radius, right: radius, up: radius, down: radius).values
        }
        let a = guide.values, b = values, meanA = mean(a), meanB = mean(b)
        let both = mean(zip(a, b).map { $0 * $1 }), square = mean(a.map { $0 * $0 })
        let slope = a.indices.map { (both[$0] - meanA[$0] * meanB[$0]) / (max(square[$0] - meanA[$0] * meanA[$0], 0) + even) }
        let start = a.indices.map { meanB[$0] - slope[$0] * meanA[$0] }, slopes = mean(slope), starts = mean(start)
        return FilmPlane(width: width, height: height, values: a.indices.map { slopes[$0] * a[$0] + starts[$0] })
    }
}
