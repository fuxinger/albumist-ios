import Foundation

/// One key for each town of a library (BEFUNDE Z375). The key of a town holds its region and its district, so that two towns
/// of one name stay apart; but a town that lies in several of them was several towns: Singapur has five regions on the map,
/// Houston three counties. They got an album each ("Singapur", "Singapur 2"), and a trip named the town twice. A town of the
/// same name in the same country whose photos lie near those of one already known is that town and takes its key. A key
/// that a town shares stays for good, so the suggestions made from it keep their ids, and with them the user's decisions.
public struct TownKeys: Codable, Sendable {
    /// Keys that belong to a town with another key: "sg/south-east/singapur" to "sg/central/singapur". Kept with the user's
    /// decisions, as the regions' keys are; names only, not where the photos lie.
    public private(set) var aliases: [String: String]
    /// Where the photos of each town lie, by country and name ("sg|singapur"), then by key: from the stored places, made
    /// anew in each run.
    private var areas: [String: [String: Area]] = [:]

    private enum CodingKeys: String, CodingKey { case aliases }

    public init(aliases: [String: String] = [:]) { self.aliases = aliases }

    /// Farther apart, two towns of one name are two towns. As far as from a city to its airport (Heathrow 22 km, Changi 17 km).
    static let reachMeters = 25_000.0

    /// `places` with the key of their town fixed; returns only the places that changed.
    /// - Parameter locations: where the photos were taken. A place without a location keeps its key.
    public mutating func fix(_ places: [AssetID: ResolvedPlace], at locations: (AssetID) -> GeoCoordinate?) -> [AssetID: ResolvedPlace] {
        // Once per distinct town, not per photo: a key normalizes its names (as in `RegionKeys.fix`, Z122).
        var names: [Query: Name?] = [:]
        var found: [String: [String: Photos]] = [:]
        var members: [(id: AssetID, key: String)] = []
        // Places that carry a key their names no longer make: new photos there have only the names.
        var kept: [String: Name] = [:]
        for (id, place) in places {
            guard let location = locations(id) else { continue }
            let query = Query(place.components), known = names[query]
            let name = known ?? Name(place.components)
            if known == nil { names[query] = .some(name) }
            guard let name else { continue }
            members.append((id, name.key))
            if name.key != name.names { kept[name.names] = name }
            let key = aliases[name.key] ?? name.key, here = Area(location)
            var photos = found[name.town]?[key] ?? Photos(area: here)
            photos.area.include(here)
            photos.count += 1
            found[name.town, default: [:]][key] = photos
        }
        for (town, groups) in found { join(groups, of: town) }
        for (names, place) in kept where aliases[names] == nil && areas[place.town]?[names] == nil {
            let key = aliases[place.key] ?? place.key
            if key != names { aliases[names] = key }
        }
        var changed: [AssetID: ResolvedPlace] = [:]
        for member in members {
            guard let key = aliases[member.key], var place = places[member.id] else { continue }
            place.components.localityKey = key
            changed[member.id] = place
        }
        return changed
    }

    /// Finds for each key of a town the one it belongs to: a known one, one near it, or itself.
    private mutating func join(_ groups: [String: Photos], of town: String) {
        var known = areas[town] ?? [:]
        for (key, photos) in groups { known[key]?.include(photos.area) }
        // A key that others share already goes before any number of photos; among the others the one with the most gives a new town its key.
        let shared = Set(aliases.values)
        var open = groups.keys.filter { known[$0] == nil }.sorted { a, b in
            if shared.contains(a) != shared.contains(b) { return shared.contains(a) }
            let (ofA, ofB) = (groups[a]?.count ?? 0, groups[b]?.count ?? 0)
            return ofA != ofB ? ofA > ofB : a < b
        }
        while let first = open.first {
            // First whichever is nearest to a town already known; where none is near, the first of them is a town of its own.
            var (key, near, nearest) = (first, String?.none, Self.reachMeters)
            for candidate in open {
                guard let area = groups[candidate]?.area else { continue }
                for (other, itsArea) in known.sorted(by: { $0.key < $1.key }) {
                    let distance = area.distance(to: itsArea)
                    if distance < nearest || (near == nil && distance <= nearest) { (key, near, nearest) = (candidate, other, distance) }
                }
            }
            open.removeAll { $0 == key }
            guard let area = groups[key]?.area else { continue }
            guard let near else { known[key] = area; continue }
            known[near]?.include(area)
            for (alias, its) in aliases where its == key { aliases[alias] = near }
            aliases[key] = near
        }
        areas[town] = known
    }

    /// Whether two towns of this run have grown towards each other: photos between them came later. Within a run each keeps
    /// its key; `fix` over all places with a new `TownKeys` makes them one.
    public var hasTownsToJoin: Bool {
        areas.values.contains { known in
            let parts = Array(known.values)
            return parts.indices.contains { index in parts[..<index].contains { $0.distance(to: parts[index]) <= Self.reachMeters } }
        }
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
        var key: String
        /// The key its names alone make.
        var names: String

        init?(_ place: PlaceComponents) {
            guard let key = place.key(at: .locality)?.path, let country = place.key(at: .country)?.path, let name = place.locality else { return nil }
            self.town = "\(country)|\(PlaceKey.normalize(name))"
            self.key = key
            var plain = place
            plain.localityKey = nil
            names = plain.key(at: .locality)?.path ?? key
        }
    }

    /// The photos of a town under one key.
    private struct Photos {
        var area: Area
        var count = 0
    }

    /// The box around photos.
    private struct Area: Sendable {
        var south: Double, north: Double, west: Double, east: Double

        init(_ c: GeoCoordinate) { (south, north, west, east) = (c.latitude, c.latitude, c.longitude, c.longitude) }

        mutating func include(_ other: Area) {
            (south, north) = (min(south, other.south), max(north, other.north))
            (west, east) = (min(west, other.west), max(east, other.east))
        }

        /// Metres between two boxes, 0 where they touch. (No town lies across the date line.)
        func distance(to other: Area) -> Double {
            /// The two nearest points of two stretches, the same point where they overlap.
            func nearest(_ a: (Double, Double), _ b: (Double, Double)) -> (Double, Double) {
                if b.0 > a.1 { return (a.1, b.0) }
                if a.0 > b.1 { return (a.0, b.1) }
                return (max(a.0, b.0), max(a.0, b.0))
            }
            let latitude = nearest((south, north), (other.south, other.north)), longitude = nearest((west, east), (other.west, other.east))
            return GeoMath.distance(GeoCoordinate(latitude: latitude.0, longitude: longitude.0),
                                    GeoCoordinate(latitude: latitude.1, longitude: longitude.1))
        }
    }
}
