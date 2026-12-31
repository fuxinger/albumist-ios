import Foundation
import Testing
@testable import AlbumistEngine
import AlbumistCore
import AlbumistMap
import AlbumistTestSupport

// MARK: - Bist du hier öfter? (O1 to O10)

extension AnsweredCasesTests {
    /// A year at home in Munich, but for these stays (first and last day), and the stays' photos.
    static func year(_ year: Int = 2023, awayAt town: Town, _ stays: [(String, String)], perDay: Int = 6) -> (life: Life, stays: [Set<AssetID>]) {
        var life = Life()
        life.stay(munich, days("\(year)-01-01", "\(year)-12-31"), perDay: 2, every: 2)
        life.builder = without(life.builder, days: stays)
        let photos = stays.map { Set(life.stay(town, days($0.0, $0.1), perDay: perDay)) }
        return (life, photos)
    }

    /// O1 and O4 (E30-50): three short stays at one place within a year are routine: no trips, one album of the place.
    @Test(arguments: [[("2023-03-04", "2023-03-04"), ("2023-04-15", "2023-04-15"), ("2023-05-20", "2023-05-20")],
                      [("2023-02-03", "2023-02-05"), ("2023-04-21", "2023-04-23"), ("2023-07-28", "2023-07-30")]])
    func threeShortStaysInAYearAreRoutine(stays: [(String, String)]) async throws {
        let year = Self.year(awayAt: Cases.strasbourg, stays)
        let told = try await Self.told(year.life, home: Self.since(Self.munich, "2023-01-01"))
        let all = year.stays.reduce(into: Set()) { $0.formUnion($1) }
        #expect(told.tripAlbums.isEmpty, "\(told.text)")
        #expect(told.placeAlbums.contains { Set($0.assetIDs) == all }, "\(told.text)")
    }

    /// O2 and O3: three weekends fourteen months apart, or only two short trips within 90 days, are trips.
    @Test func fewOrRareShortStaysAreTrips() async throws {
        var life = Life()
        life.stay(Self.munich, Self.days("2021-01-01", "2023-12-31"), perDay: 2, every: 3)
        let weekends = [("2021-03-06", "2021-03-07"), ("2022-05-07", "2022-05-08"), ("2023-07-08", "2023-07-09")]
        life.builder = Self.without(life.builder, days: weekends)
        let rare = weekends.map { Set(life.stay(Cases.strasbourg, Self.days($0.0, $0.1), perDay: 6)) }
        let first = try await Self.told(life, home: Self.since(Self.munich, "2021-01-01"))
        #expect(Set(first.tripAlbums) == Set(rare), "\(first.text)")

        let two = Self.year(awayAt: Cases.strasbourg, [("2023-03-04", "2023-03-05"), ("2023-05-13", "2023-05-14")])
        let second = try await Self.told(two.life, home: Self.since(Self.munich, "2023-01-01"))
        #expect(Set(second.tripAlbums) == Set(two.stays), "\(second.text)")
    }

    /// O5 (E30-69): three short stays at a place nothing names (on the open sea, a boat's fishing ground) are three trips.
    @Test func shortStaysAtANamelessPlaceAreTrips() async throws {
        let nowhere = Town(id: 21, name: "", region: "", country: "", code: "", latitude: 36, longitude: 18, zone: "Europe/Malta")
        let year = Self.year(awayAt: nowhere, [("2023-03-03", "2023-03-05"), ("2023-05-12", "2023-05-14"), ("2023-08-04", "2023-08-06")])
        let told = try await Self.told(year.life, home: Self.since(Self.munich, "2023-01-01"))
        #expect(Set(told.tripAlbums) == Set(year.stays), "\(told.text)")
    }

    /// O6 (R7): commuting every working day: only the place's album, no question and no trip.
    @Test func dailyCommutingAsksNothing() async throws {
        var life = Life()
        var work: Set<AssetID> = []
        for day in Self.days("2023-01-02", "2023-06-30") {
            let evening = Life.moment(day, 20, Self.munich.timeZone)
            _ = life.builder.photo(at: evening, Self.munich.place, jitterMeters: 300)
            guard (day - Self.day("2023-01-02")) % 7 < 5 else { continue }
            for hour in [10.0, 13] { work.insert(life.builder.photo(at: Life.moment(day, hour, Self.munich.timeZone), Self.augsburg.place, jitterMeters: 300)) }
        }
        let told = try await Self.told(life, home: Self.since(Self.munich, "2023-01-01"))
        #expect(told.questions.isEmpty && told.tripAlbums.isEmpty, "\(told.text)")
        #expect(told.placeAlbums.contains { Set($0.assetIDs).isSuperset(of: work) }, "\(told.text)")
    }

    /// R7 without an answer about home: half a year of work in the next town on three or five days a week, still going on, more photos there
    /// than at home. No trip, no question, one album of the place.
    @Test(arguments: [3, 5])
    func aCommuteWithoutAnAnswerAboutHomeAsksNothing(perWeek: Int) async throws {
        var life = Life(), work: Set<AssetID> = []
        for day in Self.days("2022-06-01", "2023-06-30") {
            _ = life.builder.photo(at: Life.moment(day, 20, Self.munich.timeZone), Self.munich.place, jitterMeters: 300)
            guard day >= Self.day("2023-01-02"), (day - Self.day("2023-01-02")) % 7 < perWeek else { continue }
            for hour in [10.0, 13] { work.insert(life.builder.photo(at: Life.moment(day, hour, Self.munich.timeZone), Self.augsburg.place, jitterMeters: 300)) }
        }
        let told = try await Self.told(life)
        #expect(told.questions.isEmpty && told.tripAlbums.isEmpty, "\(told.text)")
        #expect(told.placeAlbums.contains { Set($0.assetIDs).isSuperset(of: work) }, "\(told.text)")
    }

    static let holidays = [("2023-01-20", "2023-01-28"), ("2023-04-01", "2023-04-09"), ("2023-06-24", "2023-07-02"), ("2023-10-14", "2023-10-22")]

    /// O7, O9 and O10: four longer holidays in one place within ten months: „Nein“ keeps the trips, „Ja“ makes them one
    /// album of the place, whichever way the user changes their mind („Zurücknehmen“ in the settings).
    @Test func theAnswerCanBeChangedBothWays() async throws {
        let year = Self.year(awayAt: Self.granada, Self.holidays)
        let analysis = try Cases.analysis(year.life)
        try await analysis.pipeline.setHomeSettings(Self.since(Self.munich, "2023-01-01"))
        let trips = Set(year.stays), all = year.stays.reduce(into: Set()) { $0.formUnion($1) }
        var answers = Cases.answer(false, Self.granada)
        for step in 0..<4 {
            try await analysis.pipeline.setRecurringPlaceAnswers(answers)
            let told = try await Cases.told(analysis)
            if step % 2 == 0 {
                #expect(Set(told.tripAlbums) == trips, "step \(step): \(told.text)")
                answers = answers.answering(true, at: Self.granada.place, name: Self.granada.name, date: LibraryKindTests.now)
            } else {
                #expect(told.tripAlbums.isEmpty, "step \(step): \(told.text)")
                #expect(told.placeAlbums.contains { Set($0.assetIDs) == all }, "step \(step): \(told.text)")
                answers = answers.withdrawing(try #require(answers.places.first).id, date: LibraryKindTests.now)
            }
        }
    }

    /// O8 (E30-73): the fourth longer stay is part of a round trip and counts for the question; after „Ja“ no trip is only to
    /// that place, and the other place of the round trip stays a trip.
    @Test func aStayOnARoundTripCountsForTheQuestion() async throws {
        var year = Self.year(awayAt: Self.granada, Self.holidays)
        let other = Set(year.life.stay(Self.segovia, Self.days("2023-10-23", "2023-10-28"), perDay: 6))
        year.life.builder = Self.withoutHome(year.life.builder, days: ("2023-10-23", "2023-10-29"))
        let ids = Self.ids(year.life, near: Self.segovia), granada = Self.ids(year.life, near: Self.granada)
        #expect(ids.count == other.count)
        let asked = try await Self.told(year.life, home: Self.since(Self.munich, "2023-01-01"))
        #expect(asked.questions.map(\.stayCount) == [4], "\(asked.text)")
        let told = try await Self.told(year.life, home: Self.since(Self.munich, "2023-01-01"), places: Cases.answer(true, Self.granada))
        #expect(told.tripAlbums.allSatisfy { !$0.isSubset(of: granada) }, "\(told.text)")
        #expect(told.tripAlbums.contains { $0.isSuperset(of: ids) }, "\(told.text)")
    }

    static func withoutHome(_ builder: LibraryBuilder, days: (String, String)) -> LibraryBuilder {
        var copy = LibraryBuilder()
        for asset in builder.assets {
            guard let date = asset.creationDate, let place = asset.location else { continue }
            let then = Fixture.date(days.0) <= date && date < Fixture.date(days.1).addingTimeInterval(86_400)
            if !(then && GeoMath.distance(place, munich.place) < 5_000) { _ = copy.photo(at: date, place, jitterMeters: 0) }
        }
        return copy
    }

    static func ids(_ life: Life, near town: Town) -> Set<AssetID> {
        Set(life.builder.assets.filter { $0.location.map { GeoMath.distance($0, town.place) < 5_000 } ?? false }.map(\.id))
    }
}

// MARK: - Reise-Werkstatt (W1 to W3, W6, W9, W10)

extension AnsweredCasesTests {
    struct Workshop {
        let analysis: LibraryPropertyTests.Analysis
        var life: Life
        let trips: [Set<AssetID>]
    }

    /// Munich around trips to Granada (each first and last day), home confirmed.
    static func workshop(_ trips: [(String, String)]) async throws -> Workshop {
        let year = Self.year(awayAt: granada, trips, perDay: 4)
        let analysis = try Cases.analysis(year.life)
        try await analysis.pipeline.setHomeSettings(since(munich, "2023-01-01"))
        return Workshop(analysis: analysis, life: year.life, trips: year.stays)
    }

    static func dates(_ life: Life) -> [AssetID: Date] {
        Dictionary(uniqueKeysWithValues: life.builder.assets.compactMap { asset in asset.creationDate.map { (asset.id, $0) } })
    }

    static func correct(_ analysis: LibraryPropertyTests.Analysis, _ change: (TripCorrections) -> TripCorrections) async throws -> Cases.Told {
        try await analysis.pipeline.setTripCorrections(change(try await analysis.pipeline.tripCorrections()))
        return try await Cases.told(analysis)
    }

    /// W1 and W9: four days without a photo stay one trip (R3); split after them it is two. Photos found later before the
    /// split go to the first part; merged again it is one trip, and stays one in the next analysis.
    @Test func aSplitTakesNewPhotosAndAMergeTakesTheSplitBack() async throws {
        let workshop = try await Self.workshop([("2023-07-01", "2023-07-12")]), analysis = workshop.analysis
        var life = workshop.life
        life.builder = Self.without(life.builder, days: [("2023-07-05", "2023-07-08")])
        await analysis.reader.set(assets: life.builder.assets)
        let one = try await Cases.told(analysis)
        #expect(one.tripAlbums.count == 1, "\(one.text)")
        let whole = try #require(one.tripAlbums.first), dates = Self.dates(life)
        let days = TripWorkshop.days(of: whole, dates: dates, calendar: Fixture.calendar)
        let after = try #require(days.first { $0.start >= Fixture.date("2023-07-08") })
        let split = try await Self.correct(analysis) { $0.splitting(at: TripWorkshop.splitInstant(before: after)) }
        #expect(split.tripAlbums.count == 2 && Set(split.tripAlbums.flatMap { $0 }) == whole, "\(split.text)")

        let found = Set(life.stay(Self.granada, Self.days("2023-07-05", "2023-07-05"), perDay: 3))
        await analysis.reader.set(assets: life.builder.assets)
        let more = try await Cases.told(analysis)
        let first = try #require(more.tripAlbums.first { $0.isSuperset(of: found) })
        #expect(more.tripAlbums.count == 2 && first.isDisjoint(with: Set(days.filter { $0.start >= after.start }.flatMap(\.assetIDs))), "\(more.text)")

        let now = Self.dates(life), all = whole.union(found)
        let spans = more.tripAlbums.map { ids in ids.compactMap { now[$0] } }.map { DateInterval(start: $0.min()!, end: $0.max()!) }
        let merged = try await Self.correct(analysis) { $0.merging(TripWorkshop.mergeInterval(spans[0], spans[1], members: all, dates: now)) }
        #expect(merged.tripAlbums == [all], "\(merged.text)")
        #expect(try await analysis.pipeline.tripCorrections().forcedBreaks.isEmpty)
        #expect(try await Cases.told(analysis).tripAlbums == [all])
    }

    /// W2, W3 and W10: two trips fourteen days apart can be merged, fifteen days apart not; a split inside the merged trip
    /// wins over the merge.
    @Test func tripsUpToFourteenDaysApartMergeAndASplitWins() async throws {
        let workshop = try await Self.workshop([("2023-05-01", "2023-05-07"), ("2023-05-12", "2023-05-18")])
        let analysis = workshop.analysis, trips = workshop.trips
        let two = try await Cases.told(analysis), dates = Self.dates(workshop.life)
        #expect(Set(two.tripAlbums) == Set(trips), "\(two.text)")
        let spans = trips.map { ids in ids.compactMap { dates[$0] } }.map { DateInterval(start: $0.min()!, end: $0.max()!) }
        #expect(TripWorkshop.neighbours(of: spans[0], among: spans).after == 1)
        for (days, offered) in [(14, true), (15, false)] {
            let later = DateInterval(start: spans[0].end.addingTimeInterval(Double(days) * 86_400), duration: 3 * 86_400)
            #expect((TripWorkshop.neighbours(of: spans[0], among: [spans[0], later]).after != nil) == offered)
        }
        let all = trips[0].union(trips[1])
        let merged = try await Self.correct(analysis) { $0.merging(TripWorkshop.mergeInterval(spans[0], spans[1], members: all, dates: dates)) }
        #expect(merged.tripAlbums == [all], "\(merged.text)")
        let split = try await Self.correct(analysis) { $0.splitting(at: Fixture.date("2023-05-15")) }
        #expect(split.tripAlbums.count == 2 && Set(split.tripAlbums.flatMap { $0 }) == all, "\(split.text)")
        #expect(split.tripAlbums.allSatisfy { part in Set(part.compactMap { dates[$0] }.map { $0 < Fixture.date("2023-05-15") }).count == 1 })
    }

    /// W6: a split between two local dates over the date line (back from Apia to Pago Pago, 1 March before 29 February):
    /// two parts one after the other in time, no photo twice.
    @Test func aSplitOverTheDateLineHoldsNoPhotoTwice() async throws {
        var life = Life()
        life.stay(Self.munich, Self.days("2024-01-01", "2024-02-20"), perDay: 2, every: 2)
        life.stay(Self.munich, Self.days("2024-03-10", "2024-05-31"), perDay: 2, every: 2)
        let apia = Set(life.stay(Cases.apia, Self.days("2024-02-27", "2024-03-01")))
        let pagoPago = Set(life.stay(Cases.pagoPago, Self.days("2024-03-02", "2024-03-04")))
        let analysis = try Cases.analysis(life)
        try await analysis.pipeline.setHomeSettings(Self.since(Self.munich, "2024-01-01"))
        let one = try await Cases.told(analysis), dates = Self.dates(life)
        #expect(one.tripAlbums == [apia.union(pagoPago)], "\(one.text)")
        let instant = try #require(pagoPago.compactMap { dates[$0] }.min())
        let split = try await Self.correct(analysis) { $0.splitting(at: instant) }
        #expect(Set(split.tripAlbums) == [apia, pagoPago], "\(split.text)")
    }
}
