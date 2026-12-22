import Foundation

/// The airports with scheduled flights (`AirportTable.swift`, made by `tools/gen_airports.py` from OurAirports, public
/// domain): where a photo was taken at an airport. The count of countries needs it (`TravelCount`, A159 point 4, Fuchs
/// 17.12.2026, E30-90: „Heimatland und reines Umsteigen zählen nicht als bereistes Land“): three photos at the gate in
/// Doha make no visited country, a day in Doha's old town does. Part of the app and read offline: no photo, place or
/// question leaves the iPhone for it.
public enum Airports {
    /// A photo this near to an airport's reference point was taken at that airport. The terminals of the largest lie
    /// within it (Frankfurt's Terminal 1 is 2.9 km from its reference point, London Heathrow's Terminal 5 1.8 km), and so
    /// do some old towns (Innsbruck's, 3.8 km): a trip that was nowhere else is judged closer (`AirportStay.aloneMeters`).
    public static let radiusMeters = 4_000.0

    /// The airport a photo at `coordinate` was taken at: the nearest one within `meters` of it, as its number in the
    /// list (two photos with the same number are at the same airport). Nil when there is none or the coordinate is no
    /// place on Earth.
    public static func airport(at coordinate: GeoCoordinate, within meters: Double = radiusMeters) -> Int? {
        guard coordinate.isPlausible else { return nil }
        let cell = Cell(coordinate)
        var best: (index: Int, meters: Double)?
        // A degree of latitude is 111 km and one of longitude still 22 km at the northernmost airports (Svalbard,
        // 78° N): the cell and its eight neighbours hold every airport within a few kilometres.
        for latitude in cell.latitude - 1...cell.latitude + 1 {
            for longitude in cell.longitude - 1...cell.longitude + 1 {
                for index in index[Cell(latitude: latitude, longitude: Cell.wrapped(longitude))] ?? [] {
                    let distance = GeoMath.distance(coordinate, all[index])
                    if distance <= meters, best.map({ (distance, index) < ($0.meters, $0.index) }) ?? true {
                        best = (index, distance)
                    }
                }
            }
        }
        return best?.index
    }

    /// Every airport of the list, in its order.
    public static let all: [GeoCoordinate] = parse(packed)

    /// The airports by whole degrees of latitude and longitude.
    static let index: [Cell: [Int]] = {
        var cells: [Cell: [Int]] = [:]
        for (number, airport) in all.enumerated() { cells[Cell(airport), default: []].append(number) }
        return cells
    }()

    /// `packed`'s places ("lat,lon" in thousandths of a degree, separated by blanks and new lines).
    static func parse(_ text: String) -> [GeoCoordinate] {
        text.split(whereSeparator: { $0 == " " || $0 == "\n" }).compactMap { entry in
            let parts = entry.split(separator: ",")
            guard parts.count == 2, let latitude = Int(parts[0]), let longitude = Int(parts[1]) else { return nil }
            return GeoCoordinate(latitude: Double(latitude) / 1000, longitude: Double(longitude) / 1000)
        }
    }

    /// A whole degree of latitude and longitude, the square south-west of it.
    struct Cell: Hashable {
        var latitude: Int
        var longitude: Int

        init(latitude: Int, longitude: Int) {
            self.latitude = latitude
            self.longitude = longitude
        }

        init(_ coordinate: GeoCoordinate) {
            latitude = Int(coordinate.latitude.rounded(.down))
            longitude = Self.wrapped(Int(coordinate.longitude.rounded(.down)))
        }

        /// The same degree of longitude between -180 and 179: east of 179 comes -180 again.
        static func wrapped(_ longitude: Int) -> Int {
            ((longitude + 180) % 360 + 360) % 360 - 180
        }
    }
}

/// A few hours at one airport between two flights: „reines Umsteigen“ (Fuchs 17.12.2026, E30-90 point 4), and the same for
/// work and back (Fuchs 22.12.2026, E30-106 rule 5: „nicht besucht, kein Stadtalbum“). `TravelCount` judges every stay of
/// a trip by these numbers (rule P4-R5, sortly-review/a159-sollwerte/t1/P4-R5-NEU.md); here is the whole trip.
///
/// A trip that went nowhere else is judged closer (`aloneMeters`, `aloneSeconds`): no other place shows that the airport was
/// only on the way, and old towns lie within `Airports.radiusMeters` of theirs (Salzburg's 3.2 km, Innsbruck's 3.8 km). A
/// day there from Berlin would be no visit to Austria. Better a day at an airport counted than a visit left out.
public enum AirportStay {
    /// Shorter than this it held no night (T1-F8 a, P4-R5 U3).
    public static let seconds: TimeInterval = 24 * 3_600
    /// No two of its photos are farther apart (P4-R5 U2).
    public static let onePlaceMeters = 5_000.0
    /// From this far from home on, a flight is quicker than the fastest way by land (2250/13 km, P4-R5 S3).
    public static let homeFlightMeters = 2_250_000.0 / 13

    /// So near the airport's reference point is every photo of a trip that was only there: most terminals are (Oslo 0.4 km,
    /// Hamburg 1.3 km, Zürich 1.4 km), and hardly a town (Reykjavík's middle and Billund's Legoland are 2 km from theirs).
    public static let aloneMeters = 1_500.0
    /// And so long at most from its first photo to its last: „ein paar Stunden“ (E30-106 rule 5).
    public static let aloneSeconds: TimeInterval = 6 * 3_600

    /// Whether a trip away from home, `homeMeters` from it, was nothing but a few hours at an airport. Never without a known
    /// home (`Trip.maxDistanceFromHomeMeters` is then the largest number).
    static func isAll(of dates: [Date], at coordinates: [GeoCoordinate], homeMeters: Double) -> Bool {
        guard let first = dates.min(), let last = dates.max(), last.timeIntervalSince(first) <= aloneSeconds,
              homeMeters > homeFlightMeters, homeMeters < .greatestFiniteMagnitude,
              coordinates.allSatisfy({ Airports.airport(at: $0, within: aloneMeters) != nil }) else { return false }
        return coordinates.indices.allSatisfy { i in
            coordinates[i...].allSatisfy { GeoMath.distance($0, coordinates[i]) <= onePlaceMeters }
        }
    }
}
