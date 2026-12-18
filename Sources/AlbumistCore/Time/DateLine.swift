import Foundation

/// Which side of the international date line a place counts its days with, for the sun's clock of a place
/// (`TripDetector.solarDay`, Fable review of Z290 round 2, M4). Going east from Greenwich, a place before the line counts
/// its days with Asia and Australia, a place beyond it with the Americas. East of 180° lie places that count with Asia
/// (Fiji's eastern islands, Samoa, Tonga, Tokelau, Kiribati's Phoenix and Line Islands, the Chatham Islands, Chukotka), west
/// of it places that count with the Americas (the western Aleutians); read from the longitude alone, a photo's day there
/// was a whole day off, and islands of one country 300 km apart seemed a day apart.
///
/// The line: Natural Earth 1:10m „Geographic lines“, feature „International Date Line“ (public domain), file
/// `geojson/ne_10m_geographic_lines.geojson` of github.com/nvkelso/natural-earth-vector, retrieved 17.12.2026 (SHA-256
/// e0d96b65c4f08856096550db5e4507d2822f05fe1cc07aadb16ad5ccb3a948e7). Its five parts joined from the North Pole to the
/// South Pole, longitudes counted eastward from Greenwich (0° to 360°), and reduced to its turns within 0.01° (about a
/// kilometre; 39 places on both sides of it checked against the full line and their legal clocks). Offline and the same in
/// every analysis.
public enum DateLine {
    public enum Side: Sendable, Equatable {
        /// From Greenwich eastward up to the line: Europe, Africa, Asia, Australia, New Zealand, Fiji, Samoa, Tonga.
        case asia
        /// Beyond the line up to Greenwich: the Americas, Hawaii, American Samoa, the Cook Islands, the Aleutians.
        case americas
    }

    /// The side of `place`: going east from Greenwich along its latitude, an odd number of crossings of the line before it
    /// puts it beyond the line. A place on the line itself counts with Asia.
    public static func side(of place: GeoCoordinate) -> Side {
        let eastward = place.longitude < 0 ? place.longitude + 360 : place.longitude
        guard eastward >= westmost else { return .asia }
        var crossings = 0
        for (a, b) in zip(line, line.dropFirst()) where (a.latitude > place.latitude) != (b.latitude > place.latitude) {
            let crossing = a.eastward + (place.latitude - a.latitude) * (b.eastward - a.eastward) / (b.latitude - a.latitude)
            if crossing < eastward { crossings += 1 }
        }
        return crossings.isMultiple(of: 2) ? .asia : .americas
    }

    /// The line from the North Pole to the South Pole: latitude, and longitude eastward from Greenwich.
    static let line: [(latitude: Double, eastward: Double)] = [
        (90.0000, 180.0000), (75.0000, 180.0000), (74.7519, 180.3906), (74.5147, 180.8740), (74.2916, 181.2705),
        (73.1130, 183.3011), (72.0854, 184.9982), (71.2421, 186.3396), (70.3253, 187.7407), (69.5584, 188.8633),
        (68.5162, 190.3015), (68.2481, 190.6101), (68.0000, 191.0000), (65.5000, 191.0000), (65.1173, 190.1656),
        (64.8820, 189.7483), (64.0843, 188.1739), (63.0485, 186.2140), (61.6141, 183.6197), (59.8056, 180.5074),
        (58.2998, 178.0306), (56.5638, 175.2889), (54.8548, 172.6987), (52.9999, 169.9997), (52.0007, 172.0628),
        (50.6183, 174.8597), (49.2688, 177.5347), (48.0000, 180.0000), (-2.5094, 180.0000), (-2.5094, 201.5134),
        (-0.2281, 201.5134), (1.4982, 199.3602), (4.9373, 199.3602), (4.9373, 204.4714), (-9.9092, 209.9998),
        (-11.6454, 209.9998), (-11.6454, 205.4338), (-5.8423, 203.9196), (-5.8423, 190.6039), (-9.4284, 189.0072),
        (-11.0573, 188.7062), (-13.9679, 188.9967), (-14.4310, 188.7633), (-15.0001, 187.5000), (-45.0000, 187.5000),
        (-51.0053, 180.0000), (-90.0000, 180.0000),
    ]

    /// West of this longitude (eastward from Greenwich) no part of the line lies before a place.
    static let westmost = line.map(\.eastward).min() ?? 180
}
