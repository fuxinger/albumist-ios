import Foundation
import Testing
@testable import AlbumistEngine
import AlbumistCore
import AlbumistTestSupport

/// The days of a trip where the clock is unusual (review P1-15): one minute before and after midnight at the change of the
/// month in zones of half and quarter hours, at both ends of the date line, and at the hour the clocks change (Lord Howe by
/// half an hour, Santiago at midnight).
///
/// The cases 7 to 23 of the research repo's `kampagnen/linux/reisetage-v1.json`, with the days written down there from the
/// time zone database, not from the app; 1 to 6 are `DecidedCasesTests.flights`, 24 and 25 have no expected day. Some of
/// them also name the camera's offset, which the app does not read: it goes by the moment and the place.
@Suite("Days of a trip around midnight at the place (P1-15)")
struct LocalMidnightTests {
    typealias Cases = DecidedCasesTests
    typealias Town = TripTown

    /// The number is left out: only homes are told apart by it.
    private static func town(_ name: String, _ code: String, _ latitude: Double, _ longitude: Double, _ zone: String) -> Town {
        Town(id: 0, name: name, region: name, country: code, code: code, latitude: latitude, longitude: longitude, zone: zone)
    }

    static let kathmandu = town("Kathmandu", "NP", 27.70169, 85.3206, "Asia/Kathmandu")
    static let kolkata = town("Kolkata", "IN", 22.56263, 88.36304, "Asia/Kolkata")
    static let eucla = town("Eucla", "AU", -31.677, 128.889, "Australia/Eucla")
    static let chatham = town("Waitangi", "NZ", -43.9536, -176.5597, "Pacific/Chatham")
    static let stJohns = town("St. John’s", "CA", 47.56494, -52.70931, "America/St_Johns")
    static let tehran = town("Teheran", "IR", 35.69439, 51.42151, "Asia/Tehran")
    static let darwin = town("Darwin", "AU", -12.46113, 130.84185, "Australia/Darwin")
    static let yangon = town("Yangon", "MM", 16.80528, 96.15611, "Asia/Yangon")
    static let kiritimati = town("Tabwakea", "KI", 2.0161, -157.4853, "Pacific/Kiritimati")
    static let marquesas = town("Taiohae", "PF", -8.91092, -140.10173, "Pacific/Marquesas")
    static let lordHowe = town("Lord Howe Island", "AU", -31.5553, 159.082, "Australia/Lord_Howe")
    static let santiago = town("Santiago", "CL", -33.45694, -70.64827, "America/Santiago")
    static let towns = [kathmandu, kolkata, eucla, chatham, stJohns, tehran, darwin, yangon, kiritimati, marquesas, lordHowe, santiago]

    /// Names a photo after the town it was taken in, everything else after `DecidedCasesTests.Geocoder`.
    struct Geocoder: ReverseGeocoding {
        func reverseGeocode(_ coordinate: GeoCoordinate, in language: TitleLanguage) async throws -> PlaceComponents? {
            if let town = towns.first(where: { GeoMath.distance($0.place, coordinate) < 40_000 }) { return town.components }
            return try await Cases.Geocoder().reverseGeocode(coordinate, in: language)
        }
    }

    /// Two moments at one place and the local dates they belong to.
    struct Case: CustomTestStringConvertible, Sendable {
        let id: Int
        let town: Town
        let moments: [String]
        let days: [String]
        var testDescription: String { "\(id) \(town.zone) \(moments[0])" }
    }

    static let cases: [Case] = [
        // One minute before and after the first of the month.
        Case(id: 7, town: kathmandu, moments: ["2024-06-30T18:14:00Z", "2024-06-30T18:15:00Z"], days: ["2024-06-30", "2024-07-01"]),
        Case(id: 8, town: kolkata, moments: ["2024-06-30T18:29:00Z", "2024-06-30T18:30:00Z"], days: ["2024-06-30", "2024-07-01"]),
        Case(id: 9, town: eucla, moments: ["2024-06-30T15:14:00Z", "2024-06-30T15:15:00Z"], days: ["2024-06-30", "2024-07-01"]),
        Case(id: 10, town: chatham, moments: ["2024-01-31T10:14:00Z", "2024-01-31T10:15:00Z"], days: ["2024-01-31", "2024-02-01"]),
        Case(id: 11, town: stJohns, moments: ["2024-07-01T02:29:00Z", "2024-07-01T02:30:00Z"], days: ["2024-06-30", "2024-07-01"]),
        Case(id: 12, town: tehran, moments: ["2024-06-30T20:29:00Z", "2024-06-30T20:30:00Z"], days: ["2024-06-30", "2024-07-01"]),
        Case(id: 13, town: darwin, moments: ["2024-06-30T14:29:00Z", "2024-06-30T14:30:00Z"], days: ["2024-06-30", "2024-07-01"]),
        Case(id: 14, town: yangon, moments: ["2024-06-30T17:29:00Z", "2024-06-30T17:30:00Z"], days: ["2024-06-30", "2024-07-01"]),
        Case(id: 15, town: kiritimati, moments: ["2024-02-29T09:59:00Z", "2024-02-29T10:00:00Z"], days: ["2024-02-29", "2024-03-01"]),
        Case(id: 16, town: marquesas, moments: ["2024-03-01T09:29:00Z", "2024-03-01T09:30:00Z"], days: ["2024-02-29", "2024-03-01"]),
        // The minute before and after the clocks change.
        Case(id: 17, town: lordHowe, moments: ["2024-04-06T14:59:00Z", "2024-04-06T15:00:00Z"], days: ["2024-04-07", "2024-04-07"]),
        Case(id: 18, town: lordHowe, moments: ["2024-10-05T15:29:00Z", "2024-10-05T15:30:00Z"], days: ["2024-10-06", "2024-10-06"]),
        Case(id: 19, town: chatham, moments: ["2024-04-06T13:59:00Z", "2024-04-06T14:00:00Z"], days: ["2024-04-07", "2024-04-07"]),
        Case(id: 20, town: chatham, moments: ["2024-09-28T13:59:00Z", "2024-09-28T14:00:00Z"], days: ["2024-09-29", "2024-09-29"]),
        Case(id: 21, town: santiago, moments: ["2024-09-08T03:59:00Z", "2024-09-08T04:00:00Z"], days: ["2024-09-07", "2024-09-08"]),
        // Only the moment and the zone are known.
        Case(id: 22, town: kathmandu, moments: ["2024-03-01T01:45:00Z", "2024-03-01T19:00:00Z"], days: ["2024-03-01", "2024-03-02"]),
        Case(id: 23, town: stJohns, moments: ["2024-03-01T01:45:00Z", "2024-03-01T19:00:00Z"], days: ["2024-02-29", "2024-03-01"]),
    ]

    @Test(arguments: cases)
    func theTripHasTheDaysOfThePlace(_ example: Case) async throws {
        var life = Cases.Life()
        life.stay(Cases.munich, -40...(-10), perDay: 2)
        life.stay(Cases.munich, 300...330, perDay: 2)
        var ids: [AssetID] = []
        for moment in example.moments {
            let start = try #require(ISO8601DateFormatter().date(from: moment))
            // Four photos within the minute.
            ids += (0..<4).map { life.builder.photo(at: start.addingTimeInterval(Double($0) * 15), example.town.place, jitterMeters: 100) }
        }
        let analysis = try Cases.analysis(life, geocoder: Geocoder())
        try await analysis.pipeline.setHomeSettings(Cases.home(Cases.munich, from: -40))
        let told = try await Cases.told(analysis)
        #expect(told.tripAlbums == [Set(ids)], "\(told.text)")
        let trip = try #require(told.count.trips.first)
        let shown = [trip.firstDay, trip.lastDay].map { String(format: "%04d-%02d-%02d", $0.year, $0.month, $0.day) }
        #expect(told.count.trips.count == 1 && shown == example.days, "\(shown)")
        #expect(trip.days == Set(example.days).count, "\(trip.days) days")
    }
}
