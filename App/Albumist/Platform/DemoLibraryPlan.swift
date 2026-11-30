// The simulator's demo library as a plan (`DemoLibrary`): plain Foundation, so the same file is
// also built on Linux (Package.swift, target AlbumistDemoPlan) and its tests compare the fixed
// analysis results with exactly what `DemoLibrary.seed` writes. Never part of a device build.
#if targetEnvironment(simulator) || !os(iOS)
import Foundation
import AlbumistCore

/// What `DemoLibrary.seed` writes, in order, before anything is drawn: each photo's file name,
/// date, place and kind (rebuild stage S4: the seed writes from this plan, and the fixed analysis
/// results of the UI tests are made from the same plan, `analysisTable`).
enum DemoLibraryPlan {
    struct Spot: Sendable { var lat: Double; var lon: Double }
    struct Trip: Sendable { var spot: Spot; var year: Int; var month: Int; var day: Int; var days: Int; var photos: Int }

    enum Spec: Sendable {
        case photo(Spot, spread: Double, date: Date)
        case screenshot([String], date: Date)
        case document([String], date: Date)

        var date: Date {
            switch self {
            case let .photo(_, _, date), let .screenshot(_, date), let .document(_, date): date
            }
        }
    }

    /// One photo of the plan: the name it gets in Photos and what it is. `file` is set for a photo
    /// of the App Store pictures' library (`storePlan`): the free photo it is drawn from.
    struct Planned: Sendable {
        var name: String
        var spec: Spec
        var file: String?
    }

    static let home = Spot(lat: 48.1374, lon: 11.5755)          // München
    static let grandma = Spot(lat: 48.3520, lon: 11.7930)       // a second frequent place
    static let trips: [Trip] = [
        Trip(spot: Spot(lat: 48.8566, lon: 2.3522), year: 2018, month: 10, day: 5, days: 3, photos: 12),      // Paris
        Trip(spot: Spot(lat: 41.3874, lon: 2.1686), year: 2019, month: 6, day: 20, days: 5, photos: 14),     // Barcelona
        Trip(spot: Spot(lat: 40.7128, lon: -74.0060), year: 2019, month: 11, day: 2, days: 6, photos: 16),   // New York
        Trip(spot: Spot(lat: 48.2082, lon: 16.3738), year: 2020, month: 2, day: 21, days: 2, photos: 10),     // Wien
        Trip(spot: Spot(lat: 62.1008, lon: 7.2059), year: 2021, month: 7, day: 12, days: 5, photos: 14),     // Geiranger
        Trip(spot: Spot(lat: 43.5081, lon: 16.4402), year: 2021, month: 8, day: 20, days: 7, photos: 14),    // Split
        Trip(spot: Spot(lat: 38.7223, lon: -9.1393), year: 2022, month: 4, day: 14, days: 4, photos: 12),    // Lissabon
        Trip(spot: Spot(lat: 43.7696, lon: 11.2558), year: 2022, month: 9, day: 3, days: 3, photos: 11),      // Florenz
        Trip(spot: Spot(lat: 55.6761, lon: 12.5683), year: 2023, month: 5, day: 18, days: 3, photos: 10),     // Kopenhagen
        Trip(spot: Spot(lat: 64.1466, lon: -21.9426), year: 2023, month: 8, day: 1, days: 4, photos: 12),    // Reykjavík
        Trip(spot: Spot(lat: 63.4186, lon: -19.0060), year: 2023, month: 8, day: 5, days: 3, photos: 10),     // Vík
        Trip(spot: Spot(lat: 41.8902, lon: 12.4922), year: 2024, month: 5, day: 10, days: 5, photos: 20),    // Rom
        Trip(spot: Spot(lat: 35.0116, lon: 135.7681), year: 2024, month: 10, day: 8, days: 6, photos: 16),   // Kyoto
    ]

    static let screenshots: [[String]] = [
        ["Bestellung bestätigt", "Bestellnummer 304-1188274", "Wanderschuhe, Größe 43", "Lieferung: Donnerstag", "Gesamtbetrag: 89,90 €"],
        ["Bordkarte", "MUC → FCO", "Flug SX 1234", "Sitz 14A · Gate G22", "Boarding 07:35"],
        ["Rezept: Pasta al limone", "200 g Spaghetti", "1 Bio-Zitrone", "50 g Parmesan", "Butter, Pfeffer, Salz"],
        ["Konzertticket", "Olympiahalle München", "Einlass 19:00 Uhr", "Block C · Reihe 12 · Platz 8"],
        ["Hotelbuchung bestätigt", "Hotel Campo de’ Fiori, Rom", "10.–15. Mai", "Buchungsnummer 77120934"],
        ["Bahnticket", "München Hbf → Salzburg Hbf", "Sparpreis · 2. Klasse", "Zug fährt 08:24 ab Gleis 12"],
        ["WLAN-Zugang", "Netzwerk: Ferienwohnung-Split", "Passwort: sonne2021"],
        ["Bestellung versandt", "Bestellnummer 112-5534", "Kaffeemaschine", "Sendungsnummer 00340434161094"],
    ]

    static let documents: [[String]] = [
        ["Rechnung Nr. 2024-118", "Stadtwerke Musterstadt", "Abrechnungszeitraum 01.01.–31.12.2024", "Strom 2.340 kWh", "Rechnungsbetrag 812,40 €"],
        ["Kassenbon", "Supermarkt am Markt", "Äpfel 2,49", "Brot 3,20", "Milch 1,19", "Summe EUR 6,88"],
        ["Garantiekarte", "Waschmaschine WM 8000", "Kaufdatum 14.03.2023", "Garantie bis 14.03.2025"],
        ["Rechnung Nr. 5531", "Autowerkstatt Huber", "Inspektion und Ölwechsel", "Gesamt 289,00 €"],
    ]

    /// The seed of the generator: the library is the same every time.
    static let seed: UInt64 = 2026

    /// The number before the first photo's (`IMG_1001`): each photo takes the next one.
    static let numberBeforeFirst = 1000

    /// A photo's file name in Photos: its number, PNG for a screenshot.
    static func name(number: Int, of spec: Spec) -> String {
        if case .screenshot = spec { return "IMG_\(number).PNG" }
        return "IMG_\(number).JPG"
    }

    /// The photos in the order `seed` writes them, with their names, and the generator as the
    /// plan left it (the drawing of the photos goes on with it).
    static func plan() -> (photos: [Planned], rng: SeededRandom) {
        var rng = SeededRandom(seed: seed)
        let photos = specs(&rng).enumerated().map { index, spec in
            Planned(name: name(number: numberBeforeFirst + 1 + index, of: spec), spec: spec)
        }
        return (photos, rng)
    }

    #if DEBUG
    /// The fixed analysis results' table of the UI tests (`-AlbumistUITestAnalysedLibrary`,
    /// `DemoAnalysis`), made from the plan `seed` writes. The video is not in it.
    static func analysisTable(_ photos: [Planned] = plan().photos) -> DemoAnalysis.Table {
        let entries = photos.enumerated().map { index, planned in
            switch planned.spec {
            case let .photo(_, _, date):
                return DemoAnalysis.Entry(index: index, name: planned.name, date: date, kind: .photo)
            case let .screenshot(lines, date):
                return DemoAnalysis.Entry(index: index, name: planned.name, date: date, kind: .screenshot(lines))
            case let .document(lines, date):
                return DemoAnalysis.Entry(index: index, name: planned.name, date: date, kind: .document(lines))
            }
        }
        return DemoAnalysis.Table(entries)
    }
    #endif

    // MARK: The App Store pictures' library (A83, Fuchs E30-14 of 1.12.2026)

    /// One free photo of the App Store pictures (`design/store-photos/photos/LICENSES.json`, written
    /// by `tools/store_photos.py`): its file, its trip and, when the file on Wikimedia Commons said
    /// so, where it was taken.
    struct StorePhoto: Sendable, Decodable {
        var file: String
        var trip: String
        var lat: Double?
        var lon: Double?
    }

    /// A trip of the store library: its days, and a place for its photos that have none of their
    /// own (or one further than `radius` kilometres away, which is not this trip).
    struct StoreTrip: Sendable {
        var name: String
        var spot: Spot
        var radius: Double
        var year: Int, month: Int, day: Int, days: Int
    }

    /// The trips of the store library. "zuhause" is everyday life at home (`home`), spread over
    /// the years between the trips.
    static let storeTrips: [StoreTrip] = [
        StoreTrip(name: "kopenhagen", spot: Spot(lat: 55.6761, lon: 12.5683), radius: 60, year: 2022, month: 6, day: 24, days: 3),
        StoreTrip(name: "wien", spot: Spot(lat: 48.2082, lon: 16.3738), radius: 60, year: 2022, month: 12, day: 9, days: 3),
        StoreTrip(name: "paris", spot: Spot(lat: 48.8566, lon: 2.3522), radius: 60, year: 2023, month: 4, day: 14, days: 3),
        StoreTrip(name: "dolomiten", spot: Spot(lat: 46.5405, lon: 12.1357), radius: 120, year: 2023, month: 9, day: 9, days: 7),
        StoreTrip(name: "japan", spot: Spot(lat: 35.0116, lon: 135.7681), radius: 600, year: 2024, month: 4, day: 2, days: 10),
        StoreTrip(name: "lissabon", spot: Spot(lat: 38.7223, lon: -9.1393), radius: 60, year: 2024, month: 10, day: 4, days: 5),
        StoreTrip(name: "newyork", spot: Spot(lat: 40.7128, lon: -74.0060), radius: 60, year: 2024, month: 12, day: 5, days: 6),
        StoreTrip(name: "toskana", spot: Spot(lat: 43.3188, lon: 11.3308), radius: 150, year: 2025, month: 5, day: 17, days: 7),
        StoreTrip(name: "island", spot: Spot(lat: 64.1466, lon: -21.9426), radius: 450, year: 2025, month: 8, day: 2, days: 8),
    ]

    /// The name of everyday life at home in the store library.
    static let storeHome = "zuhause"

    /// What `DemoLibrary.seed` writes for the App Store pictures (`-AlbumistUITestStoreLibrary`):
    /// each free photo with the date of its trip and its own place, then the screenshots and
    /// paper documents of the example library. No video. Photos of unknown trips are left out.
    static func storePlan(_ photos: [StorePhoto]) -> (photos: [Planned], rng: SeededRandom) {
        var rng = SeededRandom(seed: seed)
        var planned: [(spec: Spec, file: String?)] = []
        for trip in storeTrips {
            let files = photos.filter { $0.trip == trip.name }.sorted { $0.file < $1.file }
            for (i, photo) in files.enumerated() {
                let day = date(trip.year, trip.month, trip.day, plusDays: i * trip.days / max(files.count, 1),
                               hour: 9 + Int(rng.next(in: 0...10)), minute: Int(rng.next(in: 0...59)))
                planned.append((.photo(storeSpot(photo, near: trip.spot, radius: trip.radius), spread: 0.002, date: day), photo.file))
            }
        }
        let everyday = photos.filter { $0.trip == storeHome }.sorted { $0.file < $1.file }
        for (i, photo) in everyday.enumerated() {   // between the trips, a few each year
            let day = date(2022 + i % 4, 1 + (i * 5) % 12, 1 + (i * 7) % 27, hour: 10 + i % 9, minute: (i * 13) % 60)
            planned.append((.photo(storeSpot(photo, near: home, radius: 80), spread: 0.002, date: day), photo.file))
        }
        for (i, lines) in screenshots.enumerated() {
            planned.append((.screenshot(lines, date: date(2025, 1 + i, 3 + i, hour: 18, minute: 2 * i)), nil))
        }
        for (i, lines) in documents.enumerated() {
            planned.append((.document(lines, date: date(2025, 2 + 2 * i, 10, hour: 20, minute: 15)), nil))
        }
        let named = planned.enumerated().map { index, item in
            Planned(name: name(number: numberBeforeFirst + 1 + index, of: item.spec), spec: item.spec, file: item.file)
        }
        return (named, rng)
    }

    /// Where a store photo was taken: its own place when the file has one near its trip, else the
    /// trip's place (the seed spreads such photos a little round it).
    static func storeSpot(_ photo: StorePhoto, near spot: Spot, radius: Double) -> Spot {
        guard let lat = photo.lat, let lon = photo.lon else { return spot }
        let own = Spot(lat: lat, lon: lon)
        return kilometres(own, spot) <= radius ? own : spot
    }

    /// Great-circle distance in kilometres.
    static func kilometres(_ a: Spot, _ b: Spot) -> Double {
        let rad = Double.pi / 180
        let dLat = (b.lat - a.lat) * rad, dLon = (b.lon - a.lon) * rad
        let h = sin(dLat / 2) * sin(dLat / 2) + cos(a.lat * rad) * cos(b.lat * rad) * sin(dLon / 2) * sin(dLon / 2)
        return 2 * 6371 * asin(min(1, sqrt(h)))
    }

    /// The photos of the example library, in order: the trips, everyday life at home, the visits
    /// to the same place, the screenshots and the paper documents.
    private static func specs(_ rng: inout SeededRandom) -> [Spec] {
        var specs: [Spec] = []
        for trip in trips {
            for i in 0..<trip.photos {
                specs.append(.photo(trip.spot, spread: 0.02, date: date(trip.year, trip.month, trip.day, plusDays: i % trip.days,
                                                                         hour: 9 + Int(rng.next(in: 0...10)), minute: Int(rng.next(in: 0...59)))))
            }
        }
        for i in 0..<45 {   // everyday life at home, spread over several years
            specs.append(.photo(home, spread: 0.03, date: date(2018 + i % 7, 1 + (i * 5) % 12, 1 + (i * 7) % 27,
                                                                hour: 10 + i % 9, minute: (i * 13) % 60)))
        }
        for i in 0..<12 {   // regular visits to the same place
            specs.append(.photo(grandma, spread: 0.0005, date: date(2020 + i % 5, 1 + (i * 3) % 12, 5 + i, hour: 15, minute: 10 + i)))
        }
        for (i, lines) in screenshots.enumerated() {
            specs.append(.screenshot(lines, date: date(2024, 1 + i, 3 + i, hour: 18, minute: 2 * i)))
        }
        for (i, lines) in documents.enumerated() {
            specs.append(.document(lines, date: date(2024, 2 + 2 * i, 10, hour: 20, minute: 15)))
        }
        return specs
    }

    /// The example library's calendar: its photos were taken in Germany.
    private static let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Berlin")!
        return calendar
    }()

    static func date(_ y: Int, _ m: Int, _ d: Int, plusDays: Int = 0, hour: Int, minute: Int) -> Date {
        let start = calendar.date(from: DateComponents(year: y, month: m, day: d, hour: hour, minute: minute))!
        return calendar.date(byAdding: .day, value: plusDays, to: start)!
    }
}

/// Small deterministic random generator, so the demo library is the same every time.
struct SeededRandom: Sendable {
    private var state: UInt64
    init(seed: UInt64) { state = seed &* 0x9E3779B97F4A7C15 | 1 }
    mutating func nextUnit() -> Double {
        state ^= state << 13; state ^= state >> 7; state ^= state << 17
        return Double(state >> 11) / Double(1 << 53)
    }
    mutating func next(in range: ClosedRange<Double>) -> Double {
        range.lowerBound + nextUnit() * (range.upperBound - range.lowerBound)
    }
}
#endif
