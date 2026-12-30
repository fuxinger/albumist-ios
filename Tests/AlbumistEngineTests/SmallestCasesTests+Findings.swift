import Foundation
import Testing
@testable import AlbumistCore
@testable import AlbumistEngine
import AlbumistMap
import AlbumistStore
import AlbumistTestSupport

/// The smallest case of each open finding of the random libraries (`sortly-review/BEFUNDE-STATUS.md`). The fix turns the
/// case red ("known issue was not recorded") until its `withKnownIssue` is taken out.
extension SmallestCasesTests {
    /// Z373 (P1-10, Fuchs 26.11.2026: no album for the user's own home): Munich in the week, Granada on the weekend. The app
    /// counts the evenings in both homes together, so Munich holds fewer than half of them and becomes a place „often visited“.
    /// Granada is one after more than a year (E30-83); until then the weekends there are visits, in the album of the town, and
    /// Albumist asks „Bist du hier öfter?“ (Fuchs 22.12.2026, E30-106 (6)).
    @Test(arguments: [(weeks: 40, isHome: false), (weeks: 60, isHome: true)])
    func ofTwoHomesFarApartNoneGetsAnAlbum(weeks: Int, isHome: Bool) async throws {
        var life = Life()
        for week in 0..<weeks {
            for day in 0..<4 { Self.photos(&life, Cases.munich, day: week * 7 + day, hours: day < 2 ? [12, 20] : [12]) }
            for day in 4..<7 { Self.photos(&life, Cases.granada, day: week * 7 + day, hours: [11, 20]) }
        }
        let told = try await Self.told(life, home: HomeSettings())
        #expect(told.placeAlbums.map(\.title) == (isHome ? [] : ["Granada"]), "\(told.text)")
        #expect(told.questions.count == (isHome ? 0 : 1))
    }

    /// Z374 (E30-69 (2): two far places are one trip only while „nichts zeigt, dass man zu Hause war“): Granada until Monday
    /// noon, home on Wednesday morning, Crete on Wednesday evening. The first photo at home is less than ten hours before
    /// Crete, so the app joins the two trips.
    @Test func aMorningAtHomePartsTwoFarTrips() async throws {
        var life = Self.year(away: 95...110)
        let granada = Set(Self.photos(&life, Cases.granada, day: 100))
        Self.photos(&life, Cases.munich, day: 102, hours: [9, 11])
        let crete = Set(Self.photos(&life, Cases.heraklion, day: 102, hours: [18, 19, 20, 21, 22]))
        let told = try await Self.told(life)
        #expect(Set(told.tripAlbums) == [granada, crete], "\(told.text)")
    }

    static let salzburg = TripTown(id: 36, name: "Salzburg", region: "Salzburg", country: "Österreich", code: "AT", latitude: 47.79941,
                                   longitude: 13.04399, zone: "Europe/Vienna")

    /// Z416 (E30-91 R11: „ein Foto zu Hause“ less than ten hours before leaving parts two trips, one at the airport next to home
    /// does not): Salzburg's old town lies 3.2 km from its airport, so the app takes every photo at home there for one at the
    /// airport. Segovia until Monday noon, home on Friday from the morning on, Lyon on Friday evening: one trip, not two.
    @Test func aHomeNextToItsAirportIsStillHome() async throws {
        var life = Life()
        for d in stride(from: Self.day("2024-01-01"), through: Self.day("2024-07-31"), by: 3) where !(94...111).contains(d) {
            life.stay(Self.salzburg, d...d, perDay: 2)
        }
        let segovia = Set(Self.photos(&life, Cases.segovia, day: 100))
        Self.photos(&life, Self.salzburg, day: 104, hours: [9, 11])
        let lyon = Set(Self.photos(&life, Cases.lyon, day: 104, hours: [18, 19, 20, 21, 22]))
        let told = try await Self.told(life, home: Cases.home(Self.salzburg, from: Self.day("2020-01-01")))
        withKnownIssue("Z416: a photo at home next to the airport does not part two trips") {
            #expect(Set(told.tripAlbums) == [segovia, lyon], "\(told.text)")
        }
    }

    static let singapore = TripTown(id: 34, name: "Singapur", region: "Singapur", country: "Singapur", code: "SG", latitude: 1.28967,
                                    longitude: 103.85007, zone: "Asia/Singapore")
    static let johor = TripTown(id: 35, name: "Johor Bahru", region: "Johor", country: "Malaysia", code: "MY", latitude: 1.4655,
                                longitude: 103.7578, zone: "Asia/Kuala_Lumpur")

    /// Z375: the key of a town holds the name of its region. Where the app's map is certain of the region it takes the map's
    /// name („Central Singapore“), elsewhere the place search's („Singapur“), so one town was two until 23.12.2026.
    @Test func aTownWithTwoNamesForItsRegionIsOneTown() async throws {
        let around = (-8...8).flatMap { y in (-8...8).map { x in
            GeoCoordinate(latitude: Self.singapore.latitude + Double(y) * 0.005, longitude: Self.singapore.longitude + Double(x) * 0.005)
        } }.filter { DecisionLifecycleTests.map.lookup($0).country?.isoCode == "SG" }
        let certain = around.filter { DecisionLifecycleTests.map.lookup($0).regionIsCertain }
        let uncertain = around.filter { !DecisionLifecycleTests.map.lookup($0).regionIsCertain }
        try #require(certain.count >= 6 && uncertain.count >= 6)
        var life = Self.year(away: 95...110)
        for (index, place) in (certain.prefix(6) + uncertain.suffix(6)).enumerated() {
            _ = life.builder.photo(at: Life.moment(100 + index / 6, 9 + Double(index % 6) * 2, Self.singapore.timeZone), place, jitterMeters: 0)
        }
        Self.photos(&life, Self.johor, day: 102)
        let told = try await Self.told(life)
        let trip = try #require(told.snapshot.proposals.first { $0.kind == .trip })
        #expect(LibraryKindTests.namedTwice(trip.title) == nil, "\(trip.title)")
    }

    /// Z466: a second week in Granada within four months, and the app is opened before the first photo at home. A stay counted as
    /// time away only between two days at the same home, and there was no day after it yet: Granada was home and the week no trip until
    /// the first photo at home, until the one rule about home (A249).
    @Test(arguments: [("on the way home", false, false), ("after a photo at home", true, false), ("with a confirmed home", false, true)])
    func aSecondWeekInOneTownIsATripAtOnce(_ when: String, backHome: Bool, confirmed: Bool) async throws {
        var life = Life()
        for d in stride(from: 0, to: 252, by: 3) where !(200...206).contains(d) { life.stay(Cases.munich, d...d, perDay: 2) }
        let july = Set((200...206).flatMap { Self.photos(&life, Cases.granada, day: $0) })
        let september = Set((252...258).flatMap { Self.photos(&life, Cases.granada, day: $0) })
        if backHome { life.stay(Cases.munich, 259...259, perDay: 2) }
        let told = try await Self.told(life, home: confirmed ? Self.home : HomeSettings())
        #expect(Set(told.tripAlbums) == [july, september], "\(when): \(told.text)")
    }
}
