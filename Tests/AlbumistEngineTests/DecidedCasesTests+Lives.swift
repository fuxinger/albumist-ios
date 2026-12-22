import Foundation
import Testing
@testable import AlbumistEngine
import AlbumistCore
import AlbumistMap
import AlbumistTestSupport

/// Rules 1 to 3 and 6: where somebody lives decides what is a trip.
extension DecidedCasesTests {
    /// Rule 1: life in a camper without a fixed home is one trip, which the user can split. Two lives on the road: five
    /// stages of eight days with the first place again at the end, and half a year with two weeks per stage.
    /// Z360: with „Kein Zuhause“ the detection still takes the place of the most days for the usual one
    /// (`HomeReference.referenceCenters`), and its photos are on no trip.
    @Test(arguments: [(stages: 5, days: 8), (stages: 12, days: 14)])
    func lifeInACamperIsOneTripToSplit(stages: Int, days: Int) async throws {
        var life = Life()
        let route = [Self.granada, Self.segovia, Self.bordeaux, Self.lyon]
        let all = Set((0..<stages).flatMap { life.stay(route[$0 % route.count], ($0 * days)...($0 * days + days - 1)) })
        let analysis = try Self.analysis(life)
        try await analysis.pipeline.setHomeSettings(HomeSettings().withoutHome(date: LibraryKindTests.now))
        let told = try await Self.told(analysis)

        // Split before the first day of the third stage: two trips, no photo lost.
        let dates = Dictionary(uniqueKeysWithValues: life.builder.assets.compactMap { asset in asset.creationDate.map { (asset.id, $0) } })
        let photoDays = TripWorkshop.days(of: all, dates: dates, calendar: Fixture.calendar)
        try await analysis.pipeline.setTripCorrections(TripCorrections(forcedBreaks: [TripWorkshop.splitInstant(before: photoDays[2 * days])]))
        let split = try await Self.told(analysis)
        withKnownIssue("Z360: the place of the most days is on no trip, though the user has no home") {
            #expect(told.tripAlbums == [all], "\(told.text)")
            #expect(split.tripAlbums.count == 2 && Set(split.tripAlbums.flatMap { $0 }) == all, "\(split.text)")
        }
    }

    /// Rule 2: months elsewhere in a flat the user confirmed are everyday life; only an outing from there is a trip.
    /// `asHome`: confirmed as the home of these months, else as a second home.
    @Test(arguments: [true, false])
    func monthsInAConfirmedFlatAreEverydayLife(asHome: Bool) async throws {
        var life = Life()
        life.stay(Self.munich, 0...60, perDay: 2)
        let flat = life.stay(Self.granada, 70...129, perDay: 2) + life.stay(Self.granada, 136...190, perDay: 2)
        let outing = life.stay(Self.segovia, 131...134)
        life.stay(Self.munich, 200...260, perDay: 2)
        let analysis = try Self.analysis(life)
        var home = Self.home(Self.munich)
        if asHome {
            home.former = [FormerHome(id: AlbumistID("former"), place: Self.place(Self.munich), until: Life.moment(65, 0, Self.munich.timeZone)),
                           FormerHome(id: AlbumistID("months"), place: Self.place(Self.granada), from: Life.moment(65, 0, Self.munich.timeZone),
                                      until: Life.moment(195, 0, Self.munich.timeZone))]
        }
        try await analysis.pipeline.setHomeChange(home: home, places: asHome ? nil : Self.secondHome(Self.granada))
        let told = try await Self.told(analysis)
        #expect(told.tripAlbums.allSatisfy { $0.isDisjoint(with: flat) }, "\(told.text)")
        #expect(told.tripAlbums == [Set(outing)], "\(told.text)")
    }

    /// Rule 3: two winters at the same place: one answer for the place counts for both.
    @Test(arguments: [true, false])
    func oneAnswerCountsForBothWinters(oftenHere: Bool) async throws {
        var life = Life()
        life.stay(Self.munich, 0...300, perDay: 2, every: 3)
        let first = life.stay(Self.granada, 310...394, every: 3)
        life.stay(Self.munich, 410...660, perDay: 2, every: 3)
        let second = life.stay(Self.granada, 670...754, every: 3)
        life.stay(Self.munich, 770...830, perDay: 2, every: 3)
        let analysis = try Self.analysis(life)
        try await analysis.pipeline.setHomeSettings(Self.home(Self.munich))
        try await analysis.pipeline.setRecurringPlaceAnswers(Self.answer(oftenHere, Self.granada))
        let told = try await Self.told(analysis)
        if oftenHere {
            #expect(told.tripAlbums.isEmpty, "\(told.text)")
            #expect(told.placeAlbums.contains { Set($0.assetIDs).isSuperset(of: first + second) }, "\(told.text)")
        } else {
            #expect(Set(told.tripAlbums) == [Set(first), Set(second)], "\(told.text)")
        }
        // Answered: nobody asks about the place again.
        #expect(told.questions.allSatisfy { GeoMath.distance($0.center, Self.granada.place) > RecurringPlaceAnswers.matchRadiusMeters })
    }

    /// Rule 6: many weekends in the same flat: only the question there is already, „Bist du hier öfter?“, once and about
    /// this place; no trip per weekend (E30-50) and no photo lost.
    @Test(arguments: [7, 20])
    func manyWeekendsAskOneQuestion(weekends: Int) async throws {
        var life = Life()
        var away: [AssetID] = []
        for week in 0..<weekends {
            life.stay(Self.munich, (week * 7)...(week * 7 + 3))
            away += life.stay(Self.strasbourg, (week * 7 + 5)...(week * 7 + 6))
        }
        life.stay(Self.munich, (weekends * 7)...(weekends * 7 + 20))
        let analysis = try Self.analysis(life)
        try await analysis.pipeline.setHomeSettings(Self.home(Self.munich))
        let told = try await Self.told(analysis)
        #expect(told.questions.count == 1, "\(told.questions.map(\.center))")
        #expect(told.questions.allSatisfy { GeoMath.distance($0.center, Self.strasbourg.place) < RecurringPlaceAnswers.matchRadiusMeters })
        #expect(told.tripAlbums.isEmpty, "\(told.text)")
        #expect(told.placeAlbums.contains { Set($0.assetIDs) == Set(away) }, "\(told.text)")
    }
}
