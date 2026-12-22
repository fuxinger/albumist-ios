import Foundation
@testable import AlbumistCore
@testable import AlbumistMap

let codes = ["FR","ES","US","AT","NO","HR","PT","IT","DK","IS","IT","JP","GB","DE","IT","GR","CZ","HU","SE","FI","IE","GB","ES","ES","FR","FR","CH","CH","BE","NL","US","US","US","MX","AU","AU","SG","TH","HK","JP"]
func ms(_ d: Duration) -> Double { Double(d.components.seconds) * 1000 + Double(d.components.attoseconds) / 1e15 }
func t<T>(_ name: String, _ work: () -> T) -> T {
    var best = Double.infinity; var v: T!
    for _ in 0..<3 { let s = ContinuousClock.now; v = work(); best = min(best, ms(ContinuousClock.now - s)) }
    print(String(format: "%-34@ %8.1f ms", name as NSString, best)); return v
}
let n = Int(CommandLine.arguments.dropFirst().first ?? "100000")!
    func stressLibrary(_ count: Int) -> [AssetSnapshot] {
        let cities: [(Double, Double)] = [
            (48.8566, 2.3522), (41.3874, 2.1686), (40.7128, -74.0060), (48.2082, 16.3738), (62.1008, 7.2059),
            (43.5081, 16.4402), (38.7223, -9.1393), (43.7696, 11.2558), (55.6761, 12.5683), (64.1466, -21.9426),
            (41.8902, 12.4922), (35.0116, 135.7681), (51.5072, -0.1276), (52.5200, 13.4050), (45.4408, 12.3155),
            (37.9838, 23.7275), (50.0755, 14.4378), (47.4979, 19.0402), (59.3293, 18.0686), (60.1699, 24.9384),
            (53.3498, -6.2603), (55.9533, -3.1883), (40.4168, -3.7038), (37.3891, -5.9845), (43.2965, 5.3698),
            (45.7640, 4.8357), (46.2044, 6.1432), (47.3769, 8.5417), (50.8503, 4.3517), (52.3676, 4.9041),
            (34.0522, -118.2437), (37.7749, -122.4194), (25.7617, -80.1918), (19.4326, -99.1332), (-33.8688, 151.2093),
            (-37.8136, 144.9631), (1.3521, 103.8198), (13.7563, 100.5018), (22.3193, 114.1694), (35.6762, 139.6503),
        ]
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Berlin")!
        return (0..<count).map { index in
            let trip = index / 25
            let spot = trip % 5 == 4 ? (48.1374, 11.5755) : cities[trip % cities.count]
            let start = calendar.date(from: DateComponents(year: 2010 + trip % 15, month: 1 + (trip * 7) % 12, day: 1 + (trip * 3) % 25,
                                                           hour: 9 + index % 10, minute: (index * 13) % 60))!
            let date = calendar.date(byAdding: .day, value: (index % 25) / 5, to: start)!
            let dLat = Double((index * 7_919) % 400) / 10_000 - 0.02, dLon = Double((index * 104_729) % 400) / 10_000 - 0.02
            return AssetSnapshot(id: AssetID(String(format: "large-%06d", index)), kind: .image, creationDate: date,
                                 location: GeoCoordinate(latitude: spot.0 + dLat, longitude: spot.1 + dLon),
                                 pixelWidth: 192, pixelHeight: 144, originalFilename: "IMG_\(20_000 + index).JPG")
        }
    }

let facts: [AssetFacts] = stressLibrary(n).enumerated().map { i, asset in
    var a = asset
    let trip = i / 25
    if i % 10 == 9 { a.subtypes = .screenshot; a.location = nil; return AssetFacts(asset: a) }
    let home = trip % 5 == 4; let c = trip % 40
    let p = home ? PlaceComponents(isoCountryCode: "DE", country: "Deutschland", administrativeArea: "Bayern", locality: "München")
        : PlaceComponents(isoCountryCode: codes[c], country: codes[c], administrativeArea: "R", locality: "Stadt \(c)")
    return AssetFacts(asset: a, place: p, placeSource: .gpsReverseGeocoded, tripID: home ? nil : AlbumistID("trip-\(trip)"))
}
let trips: [Trip] = Dictionary(grouping: facts.filter { $0.tripID != nil }, by: { $0.tripID! }).map { id, m in
    let d = m.compactMap(\.asset.creationDate)
    return Trip(id: id, start: d.min()!, end: d.max()!, geotaggedAssetIDs: m.filter { $0.asset.usableLocation != nil }.map(\.id),
        inferredAssetIDs: [], centroid: GeoCoordinate(latitude: 0, longitude: 0), maxDistanceFromHomeMeters: 0, distinctStops: 1, kind: .vacation)
}
let input = TravelCountInput(facts: facts, trips: trips)
_ = t("make") { TravelCount.make(input) }
let uniq = t(" uniqueFacts") { MapSummary.uniqueFacts(facts) }
let assets = t(" facts.map(asset)") { uniq.map(\.asset) }
let fl = t(" judge") { AirborneFilter.judge(assets, altitudes: [:]) }
_ = t("  FlightTrack") { FlightTrack(assets) }
let homes = t(" Homes") { TravelCount.Homes(input: input, facts: uniq) }
let members = t(" members") { () -> [AlbumistID: [AssetFacts]] in
    var m: [AlbumistID: [AssetFacts]] = [:]
    for f in uniq { guard let x = f.tripID else { continue }; m[x, default: []].append(f) }
    return m }
let lists = trips.map { ($0, members[$0.id]!) }
_ = t(" isFromToday") { lists.reduce(0) { $0 + (homes.isFromToday($1.0.id) ? 1 : 0) } }
let clocks = t("  TripClock") { lists.map { TripClock($0.1, homes: homes, flights: fl, deviceTimeZone: .current) } }
_ = t("  days") { () -> Int in var s = 0; for (k, l) in lists.enumerated() { for (i, f) in l.1.enumerated() { s += clocks[k].day(of: i, f.asset.creationDate!).day } }; return s }
_ = t("  isOnTheGround") { lists.reduce(0) { s, l in s + l.1.reduce(0) { $0 + (GroundPhoto.isOnTheGround($1, homes: homes, fromToday: true, flights: fl) ? 1 : 0) } } }
_ = t("  countryKey") { lists.reduce(0) { s, l in s + l.1.reduce(0) { $0 + ($1.gpsPlace.flatMap(MapCountries.countryKey(of:)) == nil ? 0 : 1) } } }
_ = t("  PreviewRank") { lists.reduce(0) { s, l in s + l.1.reduce(0) { $0 + (PreviewRank($1) == .photo ? 1 : 0) } } }
let readings = t(" TripReading (all)") { lists.map { TripReading($0.1, homes: homes, fromToday: true, flights: fl, deviceTimeZone: .current) } }
let counted = t(" counted (all)") { zip(readings, lists).compactMap { $0.counted($1.0, homes: homes, input: input) } }
_ = t("  isTransfer") { zip(readings, lists).reduce(0) { s, x in s + (x.0.isTransfer(x.0.ground.first?.key ?? "", trip: x.1.0.id, homes: homes, rules: input.rules) ? 1 : 0) } }
_ = t("  MainPlace") { readings.map { r in var k: [String: [Int]] = [:]; for (i, p) in r.ground.enumerated() { k[p.key, default: []].append(i) }; return MainPlace(r.ground, byKey: k) } }
_ = t("  towns") { readings.map { $0.towns(leavingOut: [], minimum: 3) } }
_ = t(" gather+favorite") { () -> TravelCount in var c = TravelCount(); c.trips = counted; c.gatherCountries(); c.pickFavorite(); return c }
