import Foundation
import Testing
@testable import AlbumistEngine
import AlbumistCore
import AlbumistMap
import AlbumistTestSupport

/// Rule C: which countries count as visited (E30-92, T1-F1 to T1-F3), for every kind of library.
///
/// Until 22.12.2026 no random test looked at them: with the home country counted, the five photos of an album asked for, or
/// a country passed by train left out, all of them stayed green (`SmallestCasesTests`, faults 22 to 24 and 27).
extension LibraryKindTests {
    /// Every trip suggestion counts, with each country that clearly holds three of its photos and none that holds fewer,
    /// and never the home country: not today's, nor the one the trip was made from. „Clearly“: the place search and the
    /// app's own map name the same country; near a border, where the map draws coarser, either is right. The first analysis
    /// leaves places near a border for the night: until then a country with a photo there need not count, and with a home there
    /// the rule waits; and one with a photo or two may count, as a field of a few kilometres has the name of one of its photos
    /// until then (Z467, route 4887). The country of a second home is home too: the weeks before a trip may have been spent there
    /// (T1-F2 b, twoHomes 4534). A photo too fast after or before the next one may be taken in flight (`FlightJudgement`), and a stay
    /// next to an airport may be a change of planes (T1-F8; Rio's centre lies next to one, BEFUNDE Z311).
    static func countriesFit(_ count: TravelCount, _ result: Result, in scene: Scene, night: Bool) -> String? {
        let today = scene.moved?.home.code ?? scene.home.code
        if count.homeCountry == nil, !night, !Spot((scene.moved?.home ?? scene.home).place).mapIsCertain { return nil }
        if count.homeCountry != today { return "today's home country is \(count.homeCountry ?? "none"), not \(today)" }
        let counted = Dictionary(count.trips.map { ($0.id, $0) }) { first, _ in first }, hurried = hurried(result)
        // At the airport near home, or on the way to a day somewhere, out of the window too.
        let onTheWay = scene.airportDays.reduce(into: Set(scene.atTheAirport.map(\.id))) { $0.formUnion($1.way) }
        // The app counts shots: a picture loaded again is none of its own (Z778).
        let copies = Set(SameShot.copies(in: result.library.assets).keys)
        for trip in result.tripSuggestions {
            let text = "„\(trip.title)“ with \(trip.assetIDs.count) photos"
            guard let read = counted[trip.id] else { return text + " is not counted" }
            let photos = PhotosPerCountry(of: trip.assetIDs.subtracting(onTheWay).subtracting(copies), result, night: night, hurried: hurried)
            let homes = Set([today, scene.home.code, scene.second?.code].compactMap { $0 })
            if let fault = photos.missing(in: read, homes: homes) ?? photos.tooMany(in: read, today: today) { return text + fault }
        }
        return nil
    }

    /// The photos of one trip suggestion per country.
    private struct PhotosPerCountry {
        /// Clearly there; `possible`: by the place search or by the app's map.
        var clear: [String: Int] = [:], possible: [String: Int] = [:]
        var notAtAnAirport = Set<String>(), nearABorder = Set<String>()
        /// Photos near a border before the night, on either side.
        var unsure = 0
        /// Farther than 1.5 km from any airport, and when the first and the last photo there was taken.
        var notAtTheBuilding = Set<String>(), times: [String: ClosedRange<Date>] = [:]

        init(of ids: Set<AssetID>, _ result: Result, night: Bool, hurried: Set<AssetID>) {
            for id in ids {
                guard let spot = result.places[id].map(Spot.init) else { continue }
                let codes = Set([spot.name?.isoCountryCode, spot.map?.isoCountryCode].compactMap { $0 })
                for code in codes { possible[code, default: 0] += 1 }
                // One that may be taken in flight is at no airport, and says nothing of the stay (route 6185, Z578).
                if !hurried.contains(id) {
                    if Airports.airport(at: spot.place) == nil { notAtAnAirport.formUnion(codes) }
                    if Airports.airport(at: spot.place, within: 1_500) == nil { notAtTheBuilding.formUnion(codes) }
                }
                for code in codes {
                    guard let date = result.dates[id] else { continue }
                    times[code] = times[code].map { min($0.lowerBound, date)...max($0.upperBound, date) } ?? date...date
                }
                if !night, !spot.mapIsCertain {
                    nearABorder.formUnion(codes)
                    unsure += 1
                }
                if codes.count == 1, let code = codes.first, !hurried.contains(id) { clear[code, default: 0] += 1 }
            }
        }

        /// A country with three clear photos that does not count, and is no change of planes.
        func missing(in read: TravelCount.CountedTrip, homes: Set<String>) -> String? {
            for (code, photos) in clear.sorted(by: { $0.key < $1.key })
            where photos >= 3 && !homes.contains(code) && !nearABorder.contains(code) && read.countries[code] == nil {
                let changedPlanes = read.transfers.contains(code)
                if changedPlanes, isAChangeOfPlanes(code, homes: homes) { continue }
                return ": \(photos) of them are in \(code), which does not count" + (changedPlanes ? " (a change of planes)" : "")
            }
            return nil
        }

        /// Whether the photos in a country can be a change of planes: all at an airport, on a trip that was in a third country
        /// too; else (E30-106 rule 5) no more than six hours at the building (BEFUNDE Z388).
        private func isAChangeOfPlanes(_ code: String, homes: Set<String>) -> Bool {
            guard !notAtAnAirport.contains(code) else { return false }
            if !Set(possible.keys).subtracting(homes).subtracting([code]).isEmpty { return true }
            return !notAtTheBuilding.contains(code) && times[code].map { $0.upperBound.timeIntervalSince($0.lowerBound) <= 6 * 3_600 } ?? false
        }

        /// The home country, or one with fewer than three photos, those near a border before the night with them, that counts.
        func tooMany(in read: TravelCount.CountedTrip, today: String) -> String? {
            for code in read.countries.keys.sorted() {
                if code == today { return ": the home country \(code) counts" }
                let photos = possible[code, default: 0]
                if photos == 0 || photos + unsure < 3 { return ": \(code) counts with \(possible[code, default: 0]) photos" }
            }
            return nil
        }
    }

    /// The photos with a way of more than 100 km/h to the photo before or after them, at home too: the first one after the
    /// flight, and the libraries take the photos of a day at any moment, now and then in two places minutes apart.
    private static func hurried(_ result: Result) -> Set<AssetID> {
        tooFast(result.places.compactMap { id, place in result.dates[id].map { TimedPhoto(id: id, date: $0, place: place) } })
    }

    struct TimedPhoto {
        let id: AssetID, date: Date, place: GeoCoordinate
    }

    /// The shots of a burst (a second apart at most, on one spot) are one photo, all of them too fast or none: the app may take
    /// them in flight together, twelve in Mülhausen on the day before Kyoto (first campaign, 22.12.2026: bursts 1144, 1192).
    static func tooFast(_ photos: [TimedPhoto]) -> Set<AssetID> {
        var shots: [[TimedPhoto]] = []
        for photo in photos.sorted(by: { ($0.date, $0.id.rawValue) < ($1.date, $1.id.rawValue) }) {
            if let before = shots.last?.last, photo.date.timeIntervalSince(before.date) <= 1, GeoMath.distance(before.place, photo.place) < 100 {
                shots[shots.count - 1].append(photo)
            } else {
                shots.append([photo])
            }
        }
        return zip(shots, shots.dropFirst()).reduce(into: []) { hurried, way in
            guard let from = way.0.last, let to = way.1.first else { return }
            let kilometers = GeoMath.distance(from.place, to.place) / 1_000
            let hours = max(to.date.timeIntervalSince(from.date), 1) / 3_600
            if kilometers > 1, kilometers / hours > 100 { hurried.formUnion((way.0 + way.1).map(\.id)) }
        }
    }

    /// Kyoto fifteen hours after Mülhausen: all shots of a burst there are too fast, of three photos a minute apart only the
    /// last, and none when Kyoto comes five days later.
    @Test func aBurstIsOnePhoto() {
        let muelhausen = GeoCoordinate(latitude: 47.746, longitude: 7.324), kyoto = GeoCoordinate(latitude: 35.02, longitude: 135.75)
        func tooFast(secondsApart: Double, thenAfter hours: Double) -> Int {
            let start = Fixture.date("2025-08-08 15:49")
            let photos = (0..<3).map { TimedPhoto(id: AssetID("m\($0)"), date: start + Double($0) * secondsApart, place: muelhausen) }
            return Self.tooFast(photos + [TimedPhoto(id: AssetID("k"), date: start + hours * 3_600, place: kyoto)]).count
        }
        #expect(tooFast(secondsApart: 0.5, thenAfter: 15) == 4)
        #expect(tooFast(secondsApart: 60, thenAfter: 15) == 2)
        #expect(tooFast(secondsApart: 0.5, thenAfter: 120) == 0)
    }
}
