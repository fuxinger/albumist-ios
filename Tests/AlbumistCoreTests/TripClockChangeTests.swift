import Foundation
import Testing
@testable import AlbumistCore
import AlbumistTestSupport

/// Z190 (A124-R, Teil A 2c): a trip's days are local calendar days on the nights the clocks
/// change. Photos before 4 a.m. on the last day belong to the evening before, also when the clocks
/// went back that night and 03:30 is four and a half hours after midnight; a day that begins at
/// 01:00 (clocks forward at midnight) is a whole day. Every time is written with its offset, so a
/// time that happens twice names one instant. All of it on Linux; `ClockChangeSignatureTests` (K1)
/// goes through every kind of change.
@Suite("Trips on the nights the clocks change (Z190)")
struct TripClockChangeTests {
    /// "2026-10-25 03:30 +01:00": a local time with its offset.
    static func instant(_ string: String) -> Date {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(secondsFromGMT: 0)
        f.dateFormat = "yyyy-MM-dd HH:mm xxx"
        guard let date = f.date(from: string) else { fatalError("no instant \(string)") }
        return date
    }

    /// A German calendar in `zone` (weekend Saturday and Sunday).
    static func calendar(_ zone: String) -> Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: zone)!
        c.locale = Locale(identifier: "de_DE")
        c.firstWeekday = 2
        c.minimumDaysInFirstWeek = 4
        return c
    }

    /// The kind of an outing with a photo at `start` and one at `end`, counted in `zone`.
    static func kind(in zone: String, _ start: String, _ end: String) -> TripKind {
        let place = GeoCoordinate(latitude: 41.8986, longitude: 12.4769)
        return TripDetector.classify(dates: [instant(start), instant(end)], coordinates: [place, place], calendar: calendar(zone)).kind
    }

    /// Clocks go back in the night to Sunday 25 October 2026 (03:00 → 02:00). A Saturday evening
    /// out that ends before 4 a.m. is a day trip: in both 02:30s, at 03:00, 03:30 and 03:59 winter
    /// time (four elapsed hours before 03:00 to 03:59 are 00:00 to 00:59 summer time of the same
    /// Sunday, so these three were a weekend trip). From 04:00 on, Sunday is a second day.
    @Test(arguments: ["Europe/Rome", "Europe/Berlin"])
    func nightOutEndsBeforeFourAfterTheAutumnChange(zone: String) {
        let saturday = "2026-10-24 20:00 +02:00"
        for end in ["2026-10-25 02:30 +02:00", "2026-10-25 02:30 +01:00", "2026-10-25 03:00 +01:00", "2026-10-25 03:30 +01:00",
                    "2026-10-25 03:59 +01:00"] {
            #expect(Self.kind(in: zone, saturday, end) == .dayTrip, "\(zone), end \(end)")
        }
        #expect(Self.kind(in: zone, saturday, "2026-10-25 04:00 +01:00") == .weekendTrip)
    }

    /// Lord Howe Island turns its clocks back by half an hour (02:00 → 01:30) on Sunday 5 April
    /// 2026: an end at 03:45 is still the Saturday's (four elapsed hours before it are 00:15).
    @Test func halfHourChangeOnLordHowe() {
        let zone = "Australia/Lord_Howe", saturday = "2026-04-04 20:00 +11:00"
        for end in ["2026-04-05 01:45 +11:00", "2026-04-05 01:45 +10:30", "2026-04-05 03:29 +10:30", "2026-04-05 03:45 +10:30"] {
            #expect(Self.kind(in: zone, saturday, end) == .dayTrip, "end \(end)")
        }
        #expect(Self.kind(in: zone, saturday, "2026-04-05 04:00 +10:30") == .weekendTrip)
    }

    /// Where clocks go forward at midnight the day begins at 01:00: in Santiago on Sunday 6
    /// September 2026, on the Azores on Sunday 29 March 2026, in Cairo on Friday 24 April 2026.
    /// A trip from that day is as long as anywhere else (its 23 hours counted no day: one day too
    /// short, a day trip instead of a weekend, a weekend instead of a holiday).
    @Test func daysThatBeginAtOne() {
        let santiago = "America/Santiago"
        #expect(Self.kind(in: santiago, "2026-09-06 10:00 -03:00", "2026-09-07 12:00 -03:00") == .weekendTrip)   // Sunday, Monday
        #expect(Self.kind(in: santiago, "2026-09-06 10:00 -03:00", "2026-09-09 12:00 -03:00") == .vacation)      // Sunday to Wednesday
        #expect(Self.kind(in: "Atlantic/Azores", "2026-03-29 10:00 +00:00", "2026-03-30 12:00 +00:00") == .weekendTrip)
        #expect(Self.kind(in: "Africa/Cairo", "2026-04-24 10:00 +03:00", "2026-04-25 12:00 +03:00") == .weekendTrip)   // Friday, Saturday
        // The nights around it, right before and after the fix: from Saturday evening to Sunday
        // 03:30 one day, to Monday 03:30 two; from Sunday morning to Monday 03:30 one.
        #expect(Self.kind(in: santiago, "2026-09-05 20:00 -04:00", "2026-09-06 03:30 -03:00") == .dayTrip)
        #expect(Self.kind(in: santiago, "2026-09-05 20:00 -04:00", "2026-09-07 03:30 -03:00") == .weekendTrip)
        #expect(Self.kind(in: santiago, "2026-09-06 10:00 -03:00", "2026-09-07 03:30 -03:00") == .dayTrip)
    }

    /// The controls: an October night without a change, and the spring change in Berlin (02:00 →
    /// 03:00 on Sunday 29 March 2026), where four elapsed hours always reached Saturday.
    @Test func ordinaryNightsAndTheSpringChange() {
        let berlin = "Europe/Berlin"
        #expect(Self.kind(in: berlin, "2026-10-17 20:00 +02:00", "2026-10-18 03:30 +02:00") == .dayTrip)
        #expect(Self.kind(in: berlin, "2026-10-17 20:00 +02:00", "2026-10-18 04:00 +02:00") == .weekendTrip)
        #expect(Self.kind(in: berlin, "2026-03-28 20:00 +01:00", "2026-03-29 01:30 +01:00") == .dayTrip)
        #expect(Self.kind(in: berlin, "2026-03-28 20:00 +01:00", "2026-03-29 03:30 +02:00") == .dayTrip)
        #expect(Self.kind(in: berlin, "2026-03-28 20:00 +01:00", "2026-03-29 04:00 +02:00") == .weekendTrip)
        // Monday to Wednesday, and to Thursday.
        #expect(Self.kind(in: berlin, "2026-05-04 10:00 +02:00", "2026-05-06 12:00 +02:00") == .shortTrip)
        #expect(Self.kind(in: berlin, "2026-05-04 10:00 +02:00", "2026-05-07 12:00 +02:00") == .vacation)
    }

    /// ChatGPT's own expected values (A126-C/r1, Research repo `research/datasets/z190_targets_v1.csv`
    /// at b124423, version Z190-ORACLE-v1): instants in UTC, kind and stops worked out from local
    /// dates in Python with tzdata 2025b. Byte for byte as delivered, the digest checks it; a row
    /// that disagrees is reported back, never changed to fit the app.
    static let chatGPTTargets = """
        id,zone,start_utc,end_utc,expected_days,expected_kind,expected_stops
        BER01,Europe/Berlin,2026-10-24T18:00:00+00:00,2026-10-25T00:30:00+00:00,1,dayTrip,1
        BER02,Europe/Berlin,2026-10-24T18:00:00+00:00,2026-10-25T01:30:00+00:00,1,dayTrip,1
        BER03,Europe/Berlin,2026-10-24T18:00:00+00:00,2026-10-25T02:00:00+00:00,1,dayTrip,1
        BER04,Europe/Berlin,2026-10-24T18:00:00+00:00,2026-10-25T02:30:00+00:00,1,dayTrip,1
        BER05,Europe/Berlin,2026-10-24T18:00:00+00:00,2026-10-25T02:59:00+00:00,1,dayTrip,1
        BER06,Europe/Berlin,2026-10-24T18:00:00+00:00,2026-10-25T03:00:00+00:00,2,weekendTrip,1
        ROM01,Europe/Rome,2026-10-24T18:00:00+00:00,2026-10-25T00:30:00+00:00,1,dayTrip,1
        ROM02,Europe/Rome,2026-10-24T18:00:00+00:00,2026-10-25T01:30:00+00:00,1,dayTrip,1
        ROM03,Europe/Rome,2026-10-24T18:00:00+00:00,2026-10-25T02:00:00+00:00,1,dayTrip,1
        ROM04,Europe/Rome,2026-10-24T18:00:00+00:00,2026-10-25T02:30:00+00:00,1,dayTrip,1
        ROM05,Europe/Rome,2026-10-24T18:00:00+00:00,2026-10-25T02:59:00+00:00,1,dayTrip,1
        ROM06,Europe/Rome,2026-10-24T18:00:00+00:00,2026-10-25T03:00:00+00:00,2,weekendTrip,1
        LH01,Australia/Lord_Howe,2026-04-04T09:00:00+00:00,2026-04-04T16:59:00+00:00,1,dayTrip,1
        LH02,Australia/Lord_Howe,2026-04-04T09:00:00+00:00,2026-04-04T17:15:00+00:00,1,dayTrip,1
        LH03,Australia/Lord_Howe,2026-04-04T09:00:00+00:00,2026-04-04T17:30:00+00:00,2,weekendTrip,1
        SCL01,America/Santiago,2026-09-06T13:00:00+00:00,2026-09-07T15:00:00+00:00,2,weekendTrip,1
        SCL02,America/Santiago,2026-09-06T13:00:00+00:00,2026-09-09T15:00:00+00:00,4,vacation,1
        SCL03,America/Santiago,2026-09-06T00:00:00+00:00,2026-09-06T06:30:00+00:00,1,dayTrip,1
        SCL04,America/Santiago,2026-09-06T00:00:00+00:00,2026-09-07T06:30:00+00:00,2,weekendTrip,1
        SCL05,America/Santiago,2026-09-06T13:00:00+00:00,2026-09-07T06:30:00+00:00,1,dayTrip,1
        AZ01,Atlantic/Azores,2026-03-29T10:00:00+00:00,2026-03-30T12:00:00+00:00,2,weekendTrip,1
        CTL01,Europe/Berlin,2026-10-17T18:00:00+00:00,2026-10-18T01:30:00+00:00,1,dayTrip,1
        CTL02,Europe/Berlin,2026-10-17T18:00:00+00:00,2026-10-18T02:00:00+00:00,2,weekendTrip,1
        CTL03,Europe/Berlin,2026-03-28T19:00:00+00:00,2026-03-29T01:30:00+00:00,1,dayTrip,1
        CTL04,Europe/Berlin,2026-03-28T19:00:00+00:00,2026-03-29T02:00:00+00:00,2,weekendTrip,1
        CTL05,Europe/Berlin,2026-05-04T08:00:00+00:00,2026-05-06T10:00:00+00:00,3,shortTrip,1
        CTL06,Europe/Berlin,2026-05-04T08:00:00+00:00,2026-05-07T10:00:00+00:00,4,vacation,1
        CTL07,Europe/Berlin,2026-10-24T23:00:00+00:00,2026-10-25T02:30:00+00:00,1,dayTrip,1
        """

    @Test func chatGPTsExpectedValues() throws {
        #expect(TestSHA256.hex(Array((Self.chatGPTTargets + "\n").utf8)) == "8e1de66aebc8edbcafef6d27309c9a808cb1bfad182ae7ef1752e41c98581b30")
        let parse = ISO8601DateFormatter()
        let place = GeoCoordinate(latitude: 41.8986, longitude: 12.4769)
        var wrong: [String] = []
        let rows = Self.chatGPTTargets.split(separator: "\n").dropFirst().map { $0.split(separator: ",").map(String.init) }
        for row in rows {
            let start = try #require(parse.date(from: row[2])), end = try #require(parse.date(from: row[3]))
            let got = TripDetector.classify(dates: [start, end], coordinates: [place, place], calendar: Self.calendar(row[1]))
            if got.kind.rawValue != row[5] || String(got.stops) != row[6] { wrong.append("\(row[0]): expected \(row[5]), got \(got.kind)") }
        }
        #expect(rows.count == 28)
        #expect(wrong.isEmpty, "\(wrong)")
    }
}

/// The detector's whole way through such a night, and through the date line on iPhones in four
/// zones (F1-K2 and F1-K3 of ChatGPT's FF1 specification, Research repo
/// `research/datasets/FF1_DST_TRIP_CLASSIFICATION_DEVELOPMENT_20261213.md`, corrected by A124-R).
@Suite("Trip detection across a clock change and the date line (Z190, F1-K2, F1-K3)")
struct TripClockChangeDetectionTests {
    typealias Times = TripClockChangeTests

    /// A Saturday evening in Rome from 18:00 to 23:00 and one more photo at 03:30 winter time on
    /// Sunday 25 October 2026, everyday life in Munich around it. One trip in any order of the
    /// library: the twelve photos with a place, the three without one from its time (22:30, both
    /// 02:30s), never the screenshot and the messenger picture of that night, the photo at 06:00
    /// or the one without a date. A day trip (red before Z190: a weekend trip); the trip's
    /// workshop still shows both calendar days, and it lasted 10 h 30 min.
    @Test func saturdayInRomeUntilHalfPastThreeIsOneDayTrip() throws {
        var lib = LibraryBuilder()
        lib.daily(from: "2026-09-01", to: "2026-11-30", at: Fixture.Places.munichHome, perDay: 1, skipping: [("2026-10-24", "2026-10-25")])
        let rome = Fixture.Places.rome
        let evening = (0...10).map { String(format: "2026-10-24 %02d:%02d +02:00", 18 + $0 / 2, $0 % 2 * 30) }
        let geotagged = (evening + ["2026-10-25 03:30 +01:00"]).map { lib.photo(at: Times.instant($0), rome) }
        let inferred = ["2026-10-24 22:30 +02:00", "2026-10-25 02:30 +02:00", "2026-10-25 02:30 +01:00"].map { lib.photo(at: Times.instant($0), nil) }
        let screenshot = lib.photo(at: Times.instant("2026-10-25 02:45 +01:00"), nil, subtypes: .screenshot)
        let messenger = lib.photo(at: Times.instant("2026-10-25 02:50 +01:00"), nil)
        let morning = lib.photo(at: Times.instant("2026-10-25 06:00 +01:00"), nil)
        let undated = AssetSnapshot(id: AssetID("undated-rome"), creationDate: nil, location: rome)
        let assets = lib.assets + [undated]
        let shuffled = assets.enumerated().sorted { ($0.offset % 3, $0.offset) < ($1.offset % 3, $1.offset) }.map(\.element)
        let detector = TripDetector(calendar: Times.calendar("Europe/Berlin"))
        let runs = [assets, assets.reversed(), shuffled].map { detector.detect(in: $0, excludeFromInference: { [screenshot, messenger].contains($0.id) }) }
        #expect(runs[1] == runs[0] && runs[2] == runs[0])
        let trip = try #require(runs[0].first)
        #expect(runs[0].count == 1)
        #expect(trip.geotaggedAssetIDs == geotagged)
        #expect(trip.inferredAssetIDs == inferred)
        #expect(Set(trip.allAssetIDs).isDisjoint(with: [screenshot, messenger, morning, undated.id]))
        #expect(trip.kind == .dayTrip)
        #expect(trip.end.timeIntervalSince(trip.start) == 10.5 * 3_600)
        let dates = Dictionary(uniqueKeysWithValues: assets.compactMap { a in a.creationDate.map { (a.id, $0) } })
        #expect(TripWorkshop.days(of: trip.geotaggedAssetIDs, dates: dates, calendar: Times.calendar("Europe/Rome")).map(\.count) == [11, 1])
    }

    /// Tokyo on the evening of Monday 4 May 2026, then Honolulu, which is still at the morning of
    /// that Monday, until Wednesday (F1-K3 with a fifth photo, the detector's minimum). Counted in
    /// its destination, Honolulu (four of five photos), the trip is Monday to Wednesday, a short
    /// trip, on an iPhone in Berlin, Tokyo, Honolulu or New York; with the last photo moved to
    /// Thursday (same photo) a holiday. Without the zones of its places each iPhone counts in its
    /// own zone: in Tokyo the last photo is Thursday 04:00, four days.
    @Test func aTripOverTheDateLineCountsInItsDestinationOnEveryIPhone() throws {
        let tokyo = GeoCoordinate(latitude: 35.6762, longitude: 139.6503), honolulu = GeoCoordinate(latitude: 21.3069, longitude: -157.8583)
        func library(last: String) -> (LibraryBuilder, [AssetID]) {
            var lib = LibraryBuilder()
            lib.daily(from: "2026-04-01", to: "2026-06-30", at: Fixture.Places.munichHome, perDay: 2, skipping: [("2026-05-04", "2026-05-08")])
            let ids = [lib.photo(at: Times.instant("2026-05-04 20:00 +09:00"), tokyo)]
                + ["2026-05-04 08:00", "2026-05-04 10:00", "2026-05-05 09:00", last].map { lib.photo(at: Times.instant($0 + " -10:00"), honolulu) }
            return (lib, ids)
        }
        for (last, kind) in [("2026-05-06 09:00", TripKind.shortTrip), ("2026-05-07 09:00", .vacation)] {
            let (lib, ids) = library(last: last)
            let assets = Dictionary(uniqueKeysWithValues: lib.assets.map { ($0.id, $0) })
            let zones = Dictionary(uniqueKeysWithValues: ids.map { ($0, $0 == ids[0] ? "Asia/Tokyo" : "Pacific/Honolulu") })
            let dates = assets.compactMapValues(\.creationDate)
            let days = TripWorkshop.days(of: ids, dates: dates, calendar: Times.calendar("Pacific/Honolulu")).map(\.count)
            #expect(days == [3, 1, 1])
            for device in ["Europe/Berlin", "Asia/Tokyo", "Pacific/Honolulu", "America/New_York"] {
                let calendar = Times.calendar(device)
                let trips = TripDetector(calendar: calendar).detect(in: lib.assets)
                #expect(trips.map(\.geotaggedAssetIDs) == [ids], "\(device)")
                let local = TripDetector.inDestinationTime(trips, assets: assets, timeZones: zones, calendar: calendar)
                #expect(local.map(\.kind) == [kind], "\(device), last photo \(last)")
                #expect(TripDetector.inDestinationTime(trips, assets: assets, timeZones: [:], calendar: calendar) == trips)
                #expect(trips.map(\.kind) == [device == "Asia/Tokyo" || kind == .vacation ? .vacation : .shortTrip], "\(device) without zones")
            }
        }
    }
}
