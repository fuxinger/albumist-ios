import Foundation
import Testing
@testable import AlbumistCore
import AlbumistTestSupport

/// A157: what the settings say of the self-check. A tick only where Albumist looked, a number only for what the user sees.
struct SelfCheckSummaryTests {
    typealias Topic = SelfCheckSummary.Topic
    static let start = Date(timeIntervalSinceReferenceDate: 800_000_000)
    static let trips = ["a", "b", "c"].map { AlbumistID($0) }

    static func pass(_ build: String, hours: Double = 0) -> SelfCheckRecord.Pass {
        .init(build: build, photos: 100, seconds: 0.25, date: start.addingTimeInterval(hours * 3_600))
    }

    /// A pass of the day. `compared`: an analysis of the same library came before (S6).
    static func day(_ counts: [SelfCheckKind: Int] = [:], compared: Bool = true) -> SelfCheckFindings {
        var found = SelfCheckRecordTests.findings(counts)
        if !compared { found.skip([.secondRunDiffers], .nothingToCompare) }
        return found
    }

    static func night(_ counts: [SelfCheckKind: Int] = [:]) -> SelfCheckFindings {
        var found = SelfCheckFindings()
        for kind in SelfCheckKind.night { found.note(kind, count: counts[kind] ?? 0) }
        return found
    }

    static func hints(_ kinds: [SelfCheckKind: [AlbumistID]]) -> SelfCheckRecord {
        var found = day()
        for (kind, ids) in kinds { found.note(kind, at: ids) }
        var record = SelfCheckRecord()
        record.add(found, pass: pass("1"))
        return record
    }

    // MARK: The five lines

    /// Every rule has its line, once; a suspicion has none.
    @Test func everyRuleBelongsToOneLine() {
        let all = Topic.allCases.flatMap(\.kinds)
        #expect(all.count == Set(all).count)
        #expect(Set(all) == Set(SelfCheckKind.allCases.filter { !$0.isSuspicion }))
    }

    @Test func beforeTheFirstPassNothingHasATick() {
        let summary = SelfCheckSummary(SelfCheckRecord())
        #expect(summary.state == .notChecked && summary.checked == nil && summary.hints == 0)
        #expect(!summary.marks.values.contains(.fine) && summary.marks.count == 5)
    }

    /// Right after the first analysis there is nothing to compare: the fifth line stays open until the night.
    @Test func theFirstAnalysisIsOnlyFineSoFar() {
        var record = SelfCheckRecord()
        record.add(Self.day(compared: false), pass: Self.pass("1"))
        var summary = SelfCheckSummary(record)
        #expect(summary.state == .fineSoFar && summary.marks[.sameAgain] == .open(atNight: true))
        #expect(Topic.allCases.filter { $0 != .sameAgain }.allSatisfy { summary.marks[$0] == .fine })
        #expect(summary.checked == Self.start)

        record.add(Self.night(), pass: Self.pass("1", hours: 12), atNight: true)
        summary = SelfCheckSummary(record)
        #expect(summary.state == .fine && summary.checked == Self.start.addingTimeInterval(12 * 3_600))

        // New photos the next day: the night's look still stands.
        record.add(Self.day(compared: false), pass: Self.pass("1", hours: 20))
        #expect(SelfCheckSummary(record).state == .fine)

        // A night that was stopped looked at nothing for sure.
        var stopped = SelfCheckFindings()
        stopped.skip(SelfCheckKind.night, .stopped)
        record.add(stopped, pass: Self.pass("1", hours: 30), atNight: true)
        #expect(SelfCheckSummary(record).state == .fineSoFar)
        // Half a night is no tick either.
        var half = Self.night()
        half.skip([.tripsChangeWithTheOrder], .stopped)
        record.add(half, pass: Self.pass("1", hours: 40), atNight: true)
        #expect(SelfCheckSummary(record).marks[.sameAgain] == .open(atNight: true))
    }

    /// A second analysis of the same library is the fifth line itself; it needs no night.
    @Test func aSecondAnalysisIsEnough() {
        var record = SelfCheckRecord()
        record.add(Self.day(), pass: Self.pass("1"))
        #expect(SelfCheckSummary(record).state == .fine)
    }

    /// Every single rule turns its own line and the whole state into a fault, and no other line.
    @Test func everyRuleShowsAsAFaultOfItsLine() throws {
        for topic in Topic.allCases {
            for kind in topic.kinds {
                var record = SelfCheckRecord()
                record.add(Self.day([kind: 1]), pass: Self.pass("1"))
                record.add(Self.night([kind: 1]), pass: Self.pass("1", hours: 1), atNight: true)
                let summary = SelfCheckSummary(record)
                #expect(summary.state == .fault, "\(kind)")
                #expect(Topic.allCases.filter { summary.marks[$0] == .fault } == [topic], "\(kind)")
            }
        }
    }

    /// A fault stays while nothing looked again, and is gone once the rule holds.
    @Test func aFaultStaysUntilItWasLookedAtAgain() {
        var record = SelfCheckRecord()
        record.add(Self.day([.secondRunDiffers: 2]), pass: Self.pass("1"))
        record.add(Self.day(compared: false), pass: Self.pass("1", hours: 1))
        #expect(SelfCheckSummary(record).state == .fault)
        record.add(Self.day(), pass: Self.pass("1", hours: 2))
        #expect(SelfCheckSummary(record).state == .fine)
    }

    /// After an update the old build's numbers count no more, its faults and its ticks.
    @Test func anUpdateStartsAnew() {
        var record = SelfCheckRecord()
        record.add(Self.day([.secondRunDiffers: 2]), pass: Self.pass("1"))
        record.add(Self.night([.tripsChangeWithMidnight: 1]), pass: Self.pass("1", hours: 1), atNight: true)
        #expect(SelfCheckSummary(record).state == .fault)
        record.add(Self.day(compared: false), pass: Self.pass("2", hours: 2))
        #expect(SelfCheckSummary(record).state == .fineSoFar && SelfCheckSummary(record).marks[.sameAgain] == .open(atNight: true))
        // The new build's night, before and after its first analysis.
        record.add(Self.night(), pass: Self.pass("2", hours: 3), atNight: true)
        #expect(SelfCheckSummary(record).state == .fine)
        record.add(Self.night([.tripsChangeWithTheOrder: 1]), pass: Self.pass("3", hours: 4), atNight: true)
        #expect(SelfCheckSummary(record).state == .fault)
    }

    /// Neither do its ticks of the night and its hints, when the new build could not look yet.
    @Test func theHintsOfTheOldBuildCountNoMore() {
        var found = Self.day()
        found.note(.photosAtHomeDuringTrip, at: Self.trips)
        found.note(.datedAfterTheAnalysis, count: 2)
        var record = SelfCheckRecord()
        record.add(found, pass: Self.pass("1"))
        record.add(Self.night(), pass: Self.pass("1", hours: 1), atNight: true)
        #expect(SelfCheckSummary(record, offered: Self.trips, futurePhotos: ["x"]).hints == 4)
        record.add(SelfCheckFindings(), pass: Self.pass("2", hours: 2))
        let summary = SelfCheckSummary(record, offered: Self.trips, futurePhotos: ["x"])
        #expect(summary.hints == 0 && summary.state == .fineSoFar && summary.marks[.sameAgain] == .open(atNight: true))
    }

    /// Trips off, or only a year analysed: the line says why, and the page does not say „Alles in Ordnung“ (Z520, E30-112).
    @Test func whatCannotBeCheckedIsNoTickAndNotOpen() {
        var found = Self.day()
        let ofTrips: [SelfCheckKind] = [.tripWithoutAlbum, .tripWithoutPlaceName, .tripAlbumLacksPhotos, .photosInTwoTrips, .datesDoNotFit]
        found.skip(ofTrips, .tripsOff)
        var record = SelfCheckRecord()
        record.add(found, pass: Self.pass("1"))
        var summary = SelfCheckSummary(record)
        #expect(summary.marks[.noTripIsLost] == .doesNotApply(.tripsOff) && summary.marks[.noPhotoInTwoTrips] == .doesNotApply(.tripsOff))
        #expect(summary.marks[.detailsFit] == .doesNotApply(.tripsOff) && summary.state == .fineSoFar)
        #expect(!summary.everyLineHasItsTick)
        // The night cannot change that.
        record.add(Self.night(), pass: Self.pass("1", hours: 12), atNight: true)
        #expect(SelfCheckSummary(record).state == .fineSoFar)

        found = Self.day()
        found.skip([.tripWithoutAlbum], .partOfTheLibrary)
        record.add(found, pass: Self.pass("1"))
        #expect(SelfCheckSummary(record).marks[.noTripIsLost] == .doesNotApply(.partOfTheLibrary))
        #expect(SelfCheckSummary(record).state == .fineSoFar)

        found = Self.day()
        found.skip([.tripWithoutAlbum], .failed)
        record.add(found, pass: Self.pass("1"))
        summary = SelfCheckSummary(record)
        #expect(summary.marks[.noTripIsLost] == .open(atNight: false) && summary.state == .fineSoFar)
    }

    /// With a home at an airport no night can turn the world (`SelfCheckDetection.NothingToCompare`): the other changes were
    /// looked at, so the line has its tick. A night that was stopped has none.
    @Test(arguments: [(SelfCheckKind.Skip.notWithThisLibrary, SelfCheckSummary.Mark.fine), (.stopped, .open(atNight: true)), (.failed, .open(atNight: true))])
    func aNightThatCannotTurnTheWorldIsEnough(_ why: SelfCheckKind.Skip, _ mark: SelfCheckSummary.Mark) {
        var record = SelfCheckRecord(), night = Self.night()
        night.skip([.tripsChangeInAnotherWorld], why)
        record.add(Self.day(compared: false), pass: Self.pass("1"))
        record.add(night, pass: Self.pass("1", hours: 12), atNight: true)
        #expect(SelfCheckSummary(record).marks[.sameAgain] == mark)
        // A night none of whose changes says anything earns no tick.
        night.skip(SelfCheckKind.night, .notWithThisLibrary)
        record.add(night, pass: Self.pass("1", hours: 24), atNight: true)
        #expect(SelfCheckSummary(record).marks[.sameAgain] == .open(atNight: true))
    }

    /// Trips were off in the last night and are on again: what that night says of them is over, and the line waits for the next.
    @Test func aNightWithoutTripsSaysNothingOnceTheyAreOnAgain() {
        var record = SelfCheckRecord(), night = SelfCheckFindings(), off = Self.day(compared: false)
        off.skip([.tripWithoutAlbum], .tripsOff)
        night.skip(SelfCheckKind.night, .tripsOff)
        record.add(off, pass: Self.pass("1"))
        record.add(night, pass: Self.pass("1", hours: 12), atNight: true)
        #expect(SelfCheckSummary(record).marks[.sameAgain] == .doesNotApply(.tripsOff))
        record.add(Self.day(compared: false), pass: Self.pass("1", hours: 13))
        let summary = SelfCheckSummary(record)
        #expect(summary.marks[.sameAgain] == .open(atNight: true) && summary.state == .fineSoFar)
        record.add(Self.day(), pass: Self.pass("1", hours: 14))
        #expect(SelfCheckSummary(record).state == .fine, "two analyses in a row found the same trips")
    }

    // MARK: The hints

    /// One row for each trip, with its strongest reason, in the order of the page; the photos of the future are one more.
    @Test func theNumberIsTheNumberOfRows() {
        let (a, b, c) = (Self.trips[0], Self.trips[1], Self.trips[2])
        let record = Self.hints([.farDayTripBetweenPhotosAtHome: [a, b], .jumpOnOneDay: [b], .photosAtHomeDuringTrip: [c]])
        let summary = SelfCheckSummary(record, offered: [c, b, a])
        #expect(summary.state == .hints(3) && summary.trips.map(\.id) == [c, b, a])
        #expect(summary.trips.map(\.reason) == [.photosAtHomeDuringTrip, .jumpOnOneDay, .farDayTripBetweenPhotosAtHome])

        var found = Self.day()
        found.note(.datedAfterTheAnalysis, count: 2)
        var future = record
        future.add(found, pass: Self.pass("1"))
        #expect(SelfCheckSummary(future, offered: [a], futurePhotos: ["x", "y"]).state == .hints(1))
    }

    /// „Stimmt“ takes a hint away for good, and a trip the user declined or made an album of is no hint any more.
    @Test func whatTheUserDecidedIsNoHint() {
        let (a, b) = (Self.trips[0], Self.trips[1])
        let record = Self.hints([.photosAtHomeDuringTrip: [a, b]])
        #expect(SelfCheckSummary(record, offered: [a]).state == .hints(1))
        var confirmed = SelfCheckSummary.Confirmed()
        confirmed.trips = [a]
        #expect(SelfCheckSummary(record, confirmed: confirmed, offered: [a, b]).trips.map(\.id) == [b])
        confirmed.trips = [a, b]
        #expect(SelfCheckSummary(record, confirmed: confirmed, offered: [a, b]).state == .fine)

        var found = Self.day()
        found.note(.datedAfterTheAnalysis, count: 2)
        var future = SelfCheckRecord()
        future.add(found, pass: Self.pass("1"))
        confirmed.photos = ["x"]
        #expect(SelfCheckSummary(future, confirmed: confirmed, futurePhotos: ["x", "y"]).futurePhotos == ["y"])
        #expect(SelfCheckSummary(future, confirmed: confirmed, futurePhotos: ["x"]).state == .fine)
        // Not looked at in this build: no hint either.
        #expect(SelfCheckSummary(SelfCheckRecord(), futurePhotos: ["x"]).hints == 0)
    }

    /// „Rückgängig“ takes back what this „Stimmt“ added, trips and photos, and no answer of before.
    @Test func whatOneAnswerAdded() {
        var before = SelfCheckSummary.Confirmed(), after = before
        before.trips = [Self.trips[0]]
        before.photos = ["x"]
        after.trips = [Self.trips[0], Self.trips[1]]
        after.photos = ["x", "y"]
        let added = after.minus(before)
        #expect(added.trips == [Self.trips[1]] && added.photos == ["y"])
        #expect(after.minus(added) == before)
    }

    /// Places without a country, places that cannot be and the second home are for the diagnostic report only.
    @Test func whatTheUserCannotChangeIsNoHint() {
        var record = SelfCheckRecord()
        record.add(Self.day([.placeWithoutCountry: 5, .implausiblePlace: 2]), pass: Self.pass("1"))
        record.add(Self.night([.tripsDependOnTheHome: 3]), pass: Self.pass("1", hours: 1), atNight: true)
        #expect(SelfCheckSummary(record, offered: Self.trips, futurePhotos: ["x"]).state == .fine)
    }

    /// A fault goes before the hints, which stay on the page.
    @Test func aFaultGoesFirst() {
        var found = Self.day([.sameNameTwice: 1])
        found.note(.photosAtHomeDuringTrip, at: [Self.trips[0]])
        var record = SelfCheckRecord()
        record.add(found, pass: Self.pass("1"))
        let summary = SelfCheckSummary(record, offered: Self.trips)
        #expect(summary.state == .fault && summary.hints == 1)
    }

    /// A record of a build that knew no date reads on.
    @Test func aPassWithoutADateStaysReadable() throws {
        let old = Data(#"{"entries":{},"afterRun":{"build":"1","photos":10,"seconds":0.5}}"#.utf8)
        let record = try JSONDecoder().decode(SelfCheckRecord.self, from: old)
        #expect(record.afterRun?.build == "1" && SelfCheckSummary(record).checked == nil)
        #expect(SelfCheckSummary(record).state == .fineSoFar)
    }

    // MARK: The comparison

    /// Each day with photos at home, those of the trip beside them, with their times on the clock where they were taken.
    @Test func theComparisonShowsBothSidesOfEachDay() throws {
        let zone = try #require(TimeZone(identifier: "Asia/Tokyo"))
        var builder = LibraryBuilder()
        func photo(_ time: String, _ place: GeoCoordinate) -> AssetID { builder.photo(at: Fixture.date(time), place) }
        let far = SelfCheckSuspicionTests.far, home = SelfCheckSuspicionTests.home
        let t1 = photo("2025-06-10 01:00", far), t2 = photo("2025-06-10 05:30", far) // 10:00 and 14:30 in Tokyo
        let h1 = photo("2025-06-10 18:05", home), h2 = photo("2025-06-11 08:00", home), h3 = photo("2025-06-11 07:00", home)
        let t3 = photo("2025-06-12 03:00", far)
        let atHome: Set<AssetID> = [h1, h2, h3]
        let facts = builder.assets.map { AssetFacts(asset: $0, atHome: atHome.contains($0.id), timeZone: atHome.contains($0.id) ? Fixture.utc : zone) }
        let trip = Trip(id: AlbumistID("trip"), start: Fixture.date("2025-06-10 01:00"), end: Fixture.date("2025-06-12 03:00"), geotaggedAssetIDs: [t1, t2, t3],
                        inferredAssetIDs: [], centroid: far, maxDistanceFromHomeMeters: 1_112_000, distinctStops: 1, kind: .vacation)
        let suspicions = SelfCheckSuspicions(facts: facts, trips: [trip], zone: Fixture.utc)
        let shown = try #require(SelfCheckComparison(of: trip, in: suspicions, facts: FactsByID(facts), fallback: Fixture.utc))
        #expect(shown.reason == .photosAtHomeDuringTrip && shown.days.map(\.title) == ["Dienstag, 10. Juni", "Mittwoch, 11. Juni"])
        #expect(shown.days[0].trip?.photos == [t1, t2] && shown.days[0].home.photos == [h1] && shown.days[0].home.countText == "1 Foto")
        #expect(shown.days[0].trip?.first == Fixture.date("2025-06-10 10:00") && shown.days[0].trip?.last == Fixture.date("2025-06-10 14:30"))
        #expect(shown.days[1].trip == nil && shown.days[1].home.photos == [h3, h2])
        // Taken out of the trip by the user: not on its side any more (Z654).
        let left = try #require(SelfCheckComparison(of: trip, in: suspicions, facts: FactsByID(facts), fallback: Fixture.utc, takenOut: [t1]))
        #expect(left.days[0].trip?.photos == [t2] && left.days[0].home.photos == [h1])

        // Nothing at home any more: no reason, nothing to show.
        let rest = facts.filter { !$0.atHome }
        #expect(SelfCheckComparison(of: trip, in: SelfCheckSuspicions(facts: rest, trips: [trip], zone: Fixture.utc), facts: FactsByID(rest),
                                    fallback: Fixture.utc) == nil)
    }

    /// The photos shown are those the reason is about, for each target value of A156.
    @Test(arguments: SelfCheckSuspicionTests.cases)
    func thePhotosAtHomeBelongToTheReason(_ test: SelfCheckSuspicionTests.Case) throws {
        let found = SelfCheckSuspicionTests.found(test)
        #expect(found.allSatisfy { $0.kinds.isEmpty == $0.atHome.isEmpty })
        #expect(found.allSatisfy { Set($0.atHome).isDisjoint(with: $0.trip.albumAssetIDs) })
    }
}

extension SelfCheckSummaryTests {
    /// Below the hints one line stands for the five: a tick only where each has its own, „bisher“ while one waits.
    @Test func belowTheHintsATickStandsForAllFive() {
        var first = Self.day(compared: false)
        first.note(.photosAtHomeDuringTrip, at: [Self.trips[0]])
        var record = SelfCheckRecord()
        record.add(first, pass: Self.pass("1"))
        var summary = SelfCheckSummary(record, offered: Self.trips)
        #expect(summary.state == .hints(1) && !summary.everyLineHasItsTick)
        record.add(Self.night(), pass: Self.pass("1", hours: 12), atNight: true)
        summary = SelfCheckSummary(record, offered: Self.trips)
        #expect(summary.state == .hints(1) && summary.everyLineHasItsTick)
        first.skip([.tripWithoutAlbum], .partOfTheLibrary)
        record.add(first, pass: Self.pass("1", hours: 13))
        summary = SelfCheckSummary(record, offered: Self.trips)
        #expect(summary.state == .hints(1) && !summary.everyLineHasItsTick)
    }

    /// Z518: a day's photos on the page of a trip, however few: none of them a card or an identity document. The photos dated in the
    /// future are all shown.
    @Test func aFewPhotosAreNoDocumentsEither() throws {
        let ranks: [AssetID: PreviewRank] = ["identity": .sensitive, "receipt": .document]
        #expect(PreviewPicker.evenly(["a", "identity", "receipt"], count: 4, ranks: ranks) { $0 } == ["a", "receipt"])
        #expect(PreviewPicker.evenly(["identity"], count: 4, ranks: ranks) { $0 }.isEmpty)
        let page = AppSource.code(try AppSource.read("App/Albumist/Views/SelfCheck/SelfCheckTripView.swift"), keepStrings: true)
        #expect(page.contains("limit.map { PreviewPicker.evenly(photos, count: $0, ranks: model.previewRanks) { $0 } } ?? photos"))
        #expect(page.components(separatedBy: "limit: nil").count == 2 && page.contains("photos: side.photos, limit: 4"))
    }
}
