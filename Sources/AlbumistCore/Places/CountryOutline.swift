import Foundation

/// A country's own land from the offline map, for the passport (E30-109): its outline on stamps and pages, and what a visit fills
/// on its map.
public enum CountryOutline {
    /// A ring's box and size in degrees, a degree of longitude as long as it is there.
    private struct Extent {
        var ring: [GeoCoordinate]
        var area: Double
        var south = 90.0, north = -90.0, west = 180.0, east = -180.0

        init(_ ring: [GeoCoordinate]) {
            self.ring = ring
            var twice = 0.0
            for (a, b) in zip(ring, ring.dropFirst() + ring.prefix(1)) {
                twice += a.longitude * b.latitude - b.longitude * a.latitude
                south = min(south, a.latitude)
                north = max(north, a.latitude)
                west = min(west, a.longitude)
                east = max(east, a.longitude)
            }
            area = abs(twice) / 2 * cos((south + north) / 2 * .pi / 180)
        }

        /// How far apart two boxes lie, in degrees of latitude, over the date line too.
        func gap(to other: Extent) -> Double {
            let up = max(0, other.south - north, south - other.north)
            let across = [-360.0, 0, 360].map { max(0, other.west + $0 - east, west - other.east - $0) }.min() ?? 0
            return hypot(up, across * cos((south + north + other.south + other.north) / 4 * .pi / 180))
        }
    }

    /// The rings a visit fills: the main land and what lies within 35 degrees of it. A trip to Paris does not fill French Guiana,
    /// one to Honolulu fills the United States.
    public static func filled(_ rings: [[GeoCoordinate]]) -> [[GeoCoordinate]] {
        let parts = rings.map(Extent.init)
        guard let main = parts.max(by: { $0.area < $1.area }) else { return rings }
        return parts.filter { main.gap(to: $0) <= 35 }.map(\.ring)
    }

    /// The land a country is known by: the main land and the islands near it, one after the other, no specks. Alaska, the Azores and
    /// Svalbard are not in it; Sicily, Hokkaido and the half of Malaysia across the sea are.
    public static func mainLand(_ rings: [[GeoCoordinate]]) -> [[GeoCoordinate]] {
        let parts = rings.map(Extent.init)
        let whole = parts.reduce(0) { $0 + $1.area }
        guard let main = parts.max(by: { $0.area < $1.area }) else { return [] }
        var kept = [main]
        var open = parts.filter { $0.area >= whole * 0.005 && $0.ring != main.ring }
        // Farther than 3 degrees only what is a good part of the country itself.
        func belongs(_ part: Extent) -> Bool { kept.contains { $0.gap(to: part) <= (part.area * 3 >= main.area ? 6 : 3) } }
        while let next = open.firstIndex(where: belongs) { kept.append(open.remove(at: next)) }
        return kept.map(\.ring)
    }

    /// The outline for a square with the side 1, north up, in the middle of it; nil for a code the map does not know. Disputed areas
    /// over the country are still in it (`disputed(over:in:)`).
    public static func silhouette(of code: String, in map: OfflineWorldMap) -> [[NaturalEarthProjection.Point]]? {
        squared(flat(of: code, in: map))
    }

    /// The main land in the Mercator projection, which keeps the shape people know, in radians, north at the smaller y.
    public static func flat(of code: String, in map: OfflineWorldMap) -> [[NaturalEarthProjection.Point]] {
        let code = code.uppercased()
        // Some countries are two on the map (France and an atoll in the Pacific): all of them, the largest land is the country.
        let countries = map.regions.filter { $0.level == .country && $0.isoCode.prefix(2).uppercased() == code
            && DisputedAreas.area(mapCountry: $0.nameEN, mapRegion: nil) == nil }
        return flat(mainLand(countries.isEmpty ? territories(in: map, only: code)[code] ?? [] : countries.flatMap { map.outline(of: $0) }))
    }

    /// Lands with a code of their own that the offline map has as a part of another country, by that country and their English names
    /// there. Apple's lookup can name a place by this code ("RE" in Réunion, the offline map says France).
    private static let partOfAnother: [String: (country: String, names: Set<String>)] = [
        "BQ": ("NL", ["Bonaire", "Saba", "Sint Eustatius"]), "CC": ("AU", ["Cocos"]), "CX": ("AU", ["Christmas Island"]),
        "GF": ("FR", ["French Guiana"]), "GP": ("FR", ["Guadeloupe"]), "MQ": ("FR", ["Martinique"]), "RE": ("FR", ["Réunion"]),
        "SJ": ("NO", ["Svalbard"]), "YT": ("FR", ["Mayotte"]),
    ]

    /// The rings of these lands (`partOfAnother`) by their own code; `only`: of this one.
    public static func territories(in map: OfflineWorldMap, only code: String? = nil) -> [String: [[GeoCoordinate]]] {
        let wanted = partOfAnother.filter { code == nil || $0.key == code }
        guard !wanted.isEmpty else { return [:] }
        var found: [String: [[GeoCoordinate]]] = [:]
        for region in map.regions where region.level == .region {
            guard let own = wanted.first(where: { $0.value.names.contains(region.nameEN) }), let parent = region.parent,
                  map.regions[parent].isoCode.prefix(2) == own.value.country else { continue }
            found[own.key, default: []] += map.outline(of: region)
        }
        return found
    }

    /// The disputed areas over a country, each for itself, laid out as `flat(of:in:)`: they are nobody's country (Fuchs 18.11.2026).
    public static func disputed(over code: String, in shapes: [AtlasShape]) -> [[[NaturalEarthProjection.Point]]] {
        shapes.filter { $0.neutralOver.contains(code.uppercased()) }.map { flat($0.rings) }
    }

    /// The longitudes of one side of the date line.
    private static func flat(_ rings: [[GeoCoordinate]]) -> [[NaturalEarthProjection.Point]] {
        guard let first = rings.first, !first.isEmpty else { return [] }
        let middle = first.reduce(0) { $0 + $1.longitude } / Double(first.count)
        func turned(_ longitude: Double) -> Double { longitude - middle > 180 ? longitude - 360 : middle - longitude > 180 ? longitude + 360 : longitude }
        return rings.map { ring in
            ring.map { place -> NaturalEarthProjection.Point in
                let latitude = min(84, max(-84, place.latitude)) * .pi / 180
                return NaturalEarthProjection.Point(x: turned(place.longitude) * .pi / 180, y: -log(tan(.pi / 4 + latitude / 2)))
            }
        }
    }

    /// Laid out in the middle of a square with the side 1, without what nobody sees there; nil without land.
    public static func squared(_ flat: [[NaturalEarthProjection.Point]]) -> [[NaturalEarthProjection.Point]]? {
        let all = flat.joined()
        guard let west = all.map(\.x).min(), let east = all.map(\.x).max(), let top = all.map(\.y).min(), let bottom = all.map(\.y).max() else { return nil }
        let side = max(east - west, bottom - top, 1e-9)
        return flat.map { ring in
            thinned(ring.map { NaturalEarthProjection.Point(x: 0.5 + ($0.x - (west + east) / 2) / side, y: 0.5 + ($0.y - (top + bottom) / 2) / side) })
        }
        .filter { $0.count >= 3 }
    }

    /// Points closer than 1/250 of the square to the last one left out: more nobody sees on a page.
    private static func thinned(_ ring: [NaturalEarthProjection.Point]) -> [NaturalEarthProjection.Point] {
        var kept: [NaturalEarthProjection.Point] = []
        for point in ring {
            if let last = kept.last, hypot(point.x - last.x, point.y - last.y) < 0.004 { continue }
            kept.append(point)
        }
        return kept
    }
}
