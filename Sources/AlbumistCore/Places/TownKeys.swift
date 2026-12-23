import Foundation

/// One key for each town of a library (BEFUNDE Z375). The key of a town holds its region and its district, so that two towns
/// of one name stay apart; but a town that lies in several of them was several towns: Singapur has five regions on the map,
/// New York five counties, and near a border Apple names a region otherwise than the map ("BS", "Kanton Basel-Stadt"). They got an
/// album each ("Singapur", "Singapur 2"), and a trip named the town twice. Places of the same name in the same country with photos
/// near each other are one town here and carry one key (`PlaceComponents.localityKey`).
///
/// Found anew from all places at each run, the same for the same photos and decisions, whatever came before. The ids of suggestions
/// are made from the key, and the user's decisions hang on them: so of the keys its places have by their names, the town gets one
/// the user decided something on; of several, and where there is none, the one of most photos.
public enum TownKeys {
    /// Farther apart, two places of one name are two towns. As far as from a city to its airport (Heathrow 22 km, Changi 17 km).
    static let reachMeters = 25_000.0

    /// `places` with the key of their town; returns only the places that changed.
    /// - Parameters:
    ///   - locations: where the photos were taken. A place without a location keeps its key.
    ///   - isDecided: whether the user decided something on the town with this key ("sg/central-singapore/singapur").
    public static func fixed(_ places: [AssetID: ResolvedPlace], at locations: (AssetID) -> GeoCoordinate?,
                             isDecided: (String) -> Bool) -> [AssetID: ResolvedPlace] {
        // Once per distinct town, not per photo: a key normalizes its names (as in `RegionKeys.fix`, Z122).
        var names: [Query: Name?] = [:]
        var parts: [String: [String: Part]] = [:]
        var members: [(id: AssetID, name: Name)] = []
        for (id, place) in places {
            guard let location = locations(id) else { continue }
            let query = Query(place.components)
            let name = names[query] ?? Name(place.components)
            names[query] = .some(name)
            guard let name else { continue }
            parts[name.town, default: [:]][name.key, default: Part()].add(location, name)
            members.append((id, name))
        }
        // By town and own key; only where they differ.
        var fixed: [String: [String: String]] = [:]
        for (town, parts) in parts {
            for joined in joined(Array(parts.values)) {
                let key = joined.bestKey(isDecided)
                for own in joined.photos.keys where own != key { fixed[town, default: [:]][own] = key }
            }
        }
        var changed: [AssetID: ResolvedPlace] = [:]
        for (id, name) in members {
            let key = fixed[name.town]?[name.key]
            guard key != name.given, var place = places[id] else { continue }
            place.components.localityKey = key
            changed[id] = place
        }
        return changed
    }

    /// Those near each other made one, from part to part, in any order the same.
    private static func joined(_ parts: [Part]) -> [Part] {
        var result: [Part] = []
        for part in parts {
            var part = part
            // Each part taken in can bring the next one near.
            while let index = result.firstIndex(where: { $0.isNear(part) }) { part.take(result.remove(at: index)) }
            result.append(part)
        }
        return result
    }

    /// The parts of a place its town's key is made of.
    private struct Query: Hashable {
        var parts: [String?]

        init(_ place: PlaceComponents) {
            parts = [place.localityKey, place.locality, place.subAdministrativeArea, place.administrativeAreaKey, place.administrativeArea,
                     place.isoCountryCode, place.disputedArea, place.country]
        }
    }

    private struct Name {
        /// Country and name: "sg|singapur".
        var town: String
        /// The key its names make.
        var key: String
        /// The key an earlier run gave it.
        var given: String?

        init?(_ place: PlaceComponents) {
            var own = place
            own.localityKey = nil
            guard let key = own.key(at: .locality)?.path, let country = own.key(at: .country)?.path, let name = own.locality else { return nil }
            (self.town, self.key, given) = ("\(country)|\(PlaceKey.normalize(name))", key, place.localityKey)
        }
    }

    /// The photos of a town, or of the part of one that has a key of its own.
    private struct Part {
        /// How many there are of each key their names make.
        private(set) var photos: [String: Int] = [:]
        /// The keys an earlier run gave them: the user may have decided on one whose own photos are gone since.
        private var given: Set<String> = []
        private var cells: Set<Cell> = []

        mutating func add(_ location: GeoCoordinate, _ name: Name) {
            photos[name.key, default: 0] += 1
            if let key = name.given { given.insert(key) }
            cells.insert(Cell(location))
        }

        mutating func take(_ other: Part) {
            photos.merge(other.photos, uniquingKeysWith: +)
            given.formUnion(other.given)
            cells.formUnion(other.cells)
        }

        func isNear(_ other: Part) -> Bool {
            cells.contains { cell in other.cells.contains { cell.distance(to: $0) <= TownKeys.reachMeters } }
        }

        func bestKey(_ isDecided: (String) -> Bool) -> String {
            let keys = given.union(photos.keys)
            let decided: Set<String> = keys.count > 1 ? keys.filter(isDecided) : []
            return (decided.isEmpty ? Set(photos.keys) : decided).max { (photos[$0] ?? 0, $1) < (photos[$1] ?? 0, $0) } ?? ""
        }
    }

    /// A field of about two kilometres where photos were taken.
    private struct Cell: Hashable {
        static let degrees = 0.02
        var latitude: Int, longitude: Int

        init(_ c: GeoCoordinate) {
            (latitude, longitude) = (Int((c.latitude / Self.degrees).rounded(.down)), Int((c.longitude / Self.degrees).rounded(.down)))
        }

        func distance(to other: Cell) -> Double {
            // Most pairs are far apart: no angle functions for those (one degree of latitude is 111 km).
            guard abs(Double(latitude - other.latitude)) * Self.degrees * 111_000 <= TownKeys.reachMeters else { return .infinity }
            return GeoMath.distance(middle, other.middle)
        }

        private var middle: GeoCoordinate {
            GeoCoordinate(latitude: (Double(latitude) + 0.5) * Self.degrees, longitude: (Double(longitude) + 0.5) * Self.degrees)
        }
    }
}
