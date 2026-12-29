import Foundation
import Testing
@testable import AlbumistCore
@testable import AlbumistMap
@testable import AlbumistSunWidget

/// Which photo the sun widget shows on which day (A254, E30-203), and a photo made into a day from beginning to end.
@Suite("Sun widget: the choice of the photos")
struct SunWidgetChoiceTests {
    static let rome = GeoCoordinate(latitude: 41.9, longitude: 12.5)

    static func asset(at hour: Double = 12, place: GeoCoordinate? = rome) -> AssetSnapshot {
        // 1 June 2026, UTC.
        AssetSnapshot(id: "p", creationDate: Date(timeIntervalSince1970: 1_780_272_000 + hour * 3600), location: place, pixelWidth: 4032, pixelHeight: 3024)
    }

    static func rank(_ labels: [LabelScore], asset: AssetSnapshot = asset(), change: (inout ContentAnalysis) -> Void = { _ in }) -> Double? {
        var analysis = ContentAnalysis(labels: [LabelScore("castle", 0.8)] + labels, aestheticsScore: 0.4, isUtility: false)
        change(&analysis)
        return SunWidgetChoice.rank(analysis, of: asset)
    }

    @Test("Only a landscape with a sure sky, by day, without people and without a sun of its own")
    func suits() {
        #expect(Self.rank([LabelScore("sky", 0.9)]) != nil && Self.rank([LabelScore("blue_sky", 0.5)]) != nil)
        #expect(Self.rank([]) == nil && Self.rank([LabelScore("sky", 0.49)]) == nil)
        for other in ["people", "adult", "child"] { #expect(Self.rank([LabelScore("sky", 0.9), LabelScore(other, 0.1)]) == nil) }
        for light in ["sunset_sunrise", "night_sky"] { #expect(Self.rank([LabelScore("sky", 0.9), LabelScore(light, 0.3)]) == nil) }
        #expect(Self.rank([LabelScore("sky", 0.9)], asset: Self.asset(at: 23)) == nil, "Taken by night.")
        #expect(Self.rank([LabelScore("sky", 0.9)], asset: Self.asset(at: 23, place: nil)) != nil, "Nobody knows where: the labels decide.")
        #expect(Self.rank([LabelScore("sky", 0.9)]) { $0.isUtility = true } == nil)
    }

    /// `trips` trips with `photos` photos each, one a day.
    static func library(_ trips: Int, _ photos: Int) -> [SunWidgetChoice.Candidate] {
        (0..<trips).flatMap { trip in
            (0..<photos).map { .init(photo: AssetID("\(trip)-\($0)"), trip: AlbumistID("t\(trip)"), day: 6_000 + trip * 40 + $0, rank: Double($0)) }
        }
    }
    /// 29 December 2026.
    static let today = LocalTime.day(Date(timeIntervalSince1970: 1_798_545_600))

    @Test("Every day another trip, and none twice before all had their turn")
    func turns() {
        let choice = SunWidgetChoice(Self.library(5, 3)), firsts = (0..<15).map { choice.order(for: Self.today + $0)[0] }
        for start in stride(from: 0, to: 15, by: 1) where start + 5 <= 15 { #expect(Set(firsts[start..<(start + 5)].map(\.trip)).count == 5) }
        #expect(Set(firsts.map(\.photo)).count == 15, "A photo came again although others had not been shown.")
        #expect(choice.order(for: Self.today) == SunWidgetChoice(Self.library(5, 3).reversed()).order(for: Self.today), "The order of the library decided.")
    }

    @Test("On the day of a trip's photo that photo comes first, but not on the day it was taken")
    func anniversary() {
        let year = 365, old = SunWidgetChoice.Candidate(photo: "old", trip: AlbumistID("t9"), day: Self.today - 2 * year, rank: 0)
        let choice = SunWidgetChoice(Self.library(5, 3) + [old])
        #expect(choice.order(for: Self.today)[0].photo == "old")
        #expect(SunWidgetChoice.yearDay(Self.today) == 1229 && SunWidgetChoice.yearDay(0) == 101)
        let new = SunWidgetChoice([.init(photo: "new", trip: AlbumistID("t1"), day: Self.today, rank: 1), old])
        #expect(new.order(for: Self.today).map(\.photo) == ["old", "new"])
    }

    @Test("From no photo to a great many: never the same twice, never more than asked", arguments: [0, 1, 2, 7, 400])
    func amounts(_ trips: Int) {
        let choice = SunWidgetChoice(Self.library(trips, 30))
        for day in [Self.today, 0, -400] {
            let order = choice.order(for: day)
            #expect(order.count <= 24 && Set(order.map(\.photo)).count == order.count && order.isEmpty == (trips == 0))
        }
        #expect(choice.tripCount == trips && choice.count == trips * min(30, SunWidgetChoice.perTrip))
    }

    @Test("A photo becomes ten pictures, one after the other, with the moon's ink by night")
    func scenery() throws {
        let scene = SunWidgetPictureTests.town, ready = try #require(SunWidgetPictureTests.small)
        let work = try #require(SunWidgetScenery(small: scene.pixels(300), size: .small)), moon = SunWidgetMoonMap(scene.pixels(60))
        var seen: [Int] = [], inked: [Int] = []
        let pictures = try #require(work.pictures(part: ready.photo, moon: moon, night: Date(timeIntervalSince1970: 1_798_600_000)) { number, picture, ink in
            seen.append(number)
            if let ink {
                inked.append(number)
                #expect((ink.x, ink.y, ink.width, ink.height) == (picture.sun.x, picture.sun.y, picture.sun.width, picture.sun.height))
            }
            return true
        })
        #expect(seen == Array(0..<SunWidgetPlan.allPictures) && inked == [0, SunWidgetPlan.sunkByNight])
        #expect(pictures.map(\.isNight) == (0..<10).map { $0 == 0 || $0 == SunWidgetPlan.sunkByNight })
        #expect(pictures[SunWidgetPlan.sunkByDay].y > pictures[7].y && pictures[SunWidgetPlan.sunkByDay].x == pictures[7].x)
        for picture in pictures[..<8] {
            #expect(picture.front.y + picture.front.height > pictures[8].y, "The land does not reach to where the sun sets.")
        }
        // The land of the time of the tap stays below the evening's: at the Mac proof of 29 December 2026 a pale stripe of it looked out.
        for number in 0..<SunWidgetPlan.dayPictures {
            let day = pictures[number].front, evening = pictures[pictures[number].isNight ? SunWidgetPlan.sunkByNight : SunWidgetPlan.sunkByDay].front
            let left = day.x - evening.x, right = evening.x + evening.width - day.x - day.width
            let above = day.y - evening.y, below = evening.y + evening.height - day.y - day.height
            #expect(min(left, right, above, below) > -1e-9, "The land of picture \(number) looks out.")
        }
        let none = work.pictures(part: ready.photo, moon: moon, night: .now) { number, _, _ in number < 1 }
        #expect(none == nil, "Told to stop, it went on.")
    }

    @Test("The day of the plan has as many pictures as the day of the sun")
    func fits() { #expect(SunWidgetDay.pictures.count == SunWidgetPlan.dayPictures) }
}
