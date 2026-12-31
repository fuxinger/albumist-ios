import Foundation
import Testing
@testable import AlbumistCore
import AlbumistTestSupport

/// Places found by themselves (`RegularPlace`, A274) with more than one home, more than one person and other clocks: what the review of the rule
/// found (30.12.2026). Invented places and lives.
@Suite("Places the user is regularly at: homes, other people's photos, clocks")
struct RegularPlacesHomesTests {
    private static let home = VisitLife.home, partner = VisitLife.partner
    /// 20 km from the flat, and 45 km: a day trip.
    private static let friend = GeoCoordinate(latitude: 48.1, longitude: 11.87), lake = GeoCoordinate(latitude: 48.1, longitude: 12.2)

    private struct Compared { var before: [Int], now: [Int], inAlbums: Int, found: [RegularPlace] }
    /// Photos at hours of days, on the clock of one zone.
    private struct Life {
        var calendar = Fixture.calendar, photos: [AssetSnapshot] = [], random = SeededRandom(seed: 11)
        init(_ zone: String = "Europe/Berlin") { calendar.timeZone = TimeZone(identifier: zone)! }

        var start: Date { calendar.date(from: DateComponents(year: 2024, month: 1, day: 1))! }
        var detector: TripDetector { TripDetector(calendar: calendar) }
        func day(_ day: Int) -> Date { calendar.date(byAdding: .day, value: day, to: start)! }

        mutating func add(_ days: some Sequence<Int>, _ hours: [Double], _ place: GeoCoordinate) {
            for day in days { for hour in hours {
                let at = GeoCoordinate(latitude: place.latitude + random.double(-0.0001, 0.0001), longitude: place.longitude + random.double(-0.0001, 0.0001))
                photos.append(AssetSnapshot(id: AssetID(String(format: "p%06d", photos.count)), kind: .image, creationDate: self.day(day) + hour * 3_600,
                                            location: at))
            } }
            photos.sort { ($0.creationDate!, $0.id) < ($1.creationDate!, $1.id) }
        }
        /// Friday evening to Sunday.
        mutating func weekends(_ fridays: some Sequence<Int>, at place: GeoCoordinate = partner) {
            for friday in fridays {
                add([friday], [20, 20.2, 20.4, 20.6], place)
                add([friday + 1], [8, 14, 19, 22], place)
                add([friday + 2], [8, 15], place)
            }
        }
        /// Two photos on every day without any.
        mutating func atHome(_ days: Range<Int>, _ place: GeoCoordinate = home) {
            let taken = Set(photos.map { HabitualArea.dayNumber($0.creationDate!, in: calendar) })
            add(days.filter { !taken.contains(HabitualArea.dayNumber(day($0) + 43_200, in: calendar)) }, [8.5, 19.5], place)
        }
        func ids(at place: GeoCoordinate) -> Set<AssetID> { Set(photos.filter { GeoMath.distance($0.location!, place) < 1_000 }.map(\.id)) }
        /// Without the rule and with it: the trips with photos at `place`, and how many of its photos the albums of the visits have.
        func compared(at place: GeoCoordinate, _ settings: HomeSettings = .init()) throws -> Compared {
            let there = ids(at: place), found = try detector.regularPlaces(in: photos, home: settings)
            func count(_ trips: [Trip]) -> [Int] { trips.map { there.intersection($0.allAssetIDs).count }.filter { $0 > 0 } }
            let now = detector.trips(in: photos, beside: found, home: settings)
            return Compared(before: count(detector.analyse(in: photos, home: settings).trips), now: count(now.trips),
                            inAlbums: there.intersection(now.album).count, found: found)
        }
    }

    // MARK: Photos of someone else

    /// In a library shared with the partner their photos at their flat, on every third evening and the morning after it, look like arrivals, while
    /// the user is there on every fifth weekend only: those are trips. The same when it is the partner who stays at home and takes photos there.
    @Test func thePhotosOfASharedLibraryMakeNoPlace() throws {
        var own = Life()
        own.weekends(stride(from: 100, to: 520, by: 35))
        own.atHome(0..<560)
        #expect(try own.compared(at: Self.partner).before.count == 12)
        var theirs = own, atHome = own
        theirs.add(stride(from: 60, to: 560, by: 3), [21], Self.partner)
        theirs.add(stride(from: 61, to: 560, by: 3), [8], Self.partner)
        atHome.add(stride(from: 0, to: 560, by: 1), [9, 13, 18.5, 21], Self.home)
        for life in [own, theirs, atHome] {
            let trips = try life.compared(at: Self.partner)
            #expect(trips.found.isEmpty)
            #expect(trips.now == trips.before && trips.now.count == 12)
        }
    }

    /// A photo now and then that cannot be the user's, or a camera with a wrong clock, does not hide a place.
    @Test func aFewSuchPhotosDoNoHarm() throws {
        var life = Life()
        life.weekends(stride(from: 100, to: 400, by: 14))
        life.atHome(0..<420)
        life.add([115, 199, 311], [12], Self.home)
        #expect(try life.compared(at: Self.partner).found.count == 1)
    }

    // MARK: Homes

    /// A year in A with a friend 20 km away, one night every second week, and every second weekend with the partner in B; then moved to B. Seen from
    /// B the friend's flat is a place one came to, but then one lived next to it: the day trips from A beyond it stay trips.
    @Test func dayTripsFromAFormerHomeStay() throws {
        var life = Life()
        life.weekends((0..<26).map { 30 + $0 * 14 })
        life.add([48, 104, 160, 216, 272], [9, 11, 13, 15, 17, 20], Self.lake)
        life.add((0..<26).map { 37 + $0 * 14 }, [20.5], Self.friend)
        life.add((0..<26).map { 38 + $0 * 14 }, [7.5], Self.friend)
        life.atHome(0..<400)
        life.atHome(400..<800, Self.partner)
        let trips = try life.compared(at: Self.lake)
        #expect(trips.before.count == 5 && trips.now == trips.before && trips.inAlbums == 0)
    }

    /// The same with two homes at once: Monday to Thursday in B, the rest of the week in A.
    @Test func dayTripsWithTwoHomesStay() throws {
        var life = Life()
        for week in 0..<80 {
            let monday = week * 7
            life.add(monday..<monday + 4, [8, 19], Self.partner)
            life.add([monday + 4], [21], Self.home)
            if [9, 19, 29, 39, 49].contains(week) {
                life.add([monday + 5], [10, 11, 12, 14, 15, 16], Self.lake)
            } else {
                life.add([monday + 5], [11], Self.home)
                life.add([monday + 5], [20], week.isMultiple(of: 2) ? Self.friend : Self.home)
                if week.isMultiple(of: 2) { life.add([monday + 6], [8], Self.friend) }
            }
            life.add([monday + 6], [13], Self.home)
        }
        let trips = try life.compared(at: Self.lake)
        #expect(trips.before.count == 5 && trips.now == trips.before && trips.inAlbums == 0)
    }

    /// Moved from A to B, and every second weekend back in A since: those are no trips, and „Dein Zuhause“ lists A, or nobody could take it back.
    @Test func visitsToAFormerHomeCanBeTakenBack() throws {
        var life = Life()
        life.weekends((0..<20).map { 485 + $0 * 14 }, at: Self.home)
        life.atHome(0..<365)
        life.atHome(365..<785, Self.partner)
        let settings = HomeSettings(mode: .confirmed, confirmed: HomePlace(center: Self.partner, components: nil), confirmedFrom: life.day(365))
            .addingFormer(FormerHome(place: HomePlace(center: Self.home, components: nil), until: life.day(365)), date: .now)
        let found = try life.detector.regularPlaces(in: life.photos, home: settings), now = life.detector.trips(in: life.photos, beside: found, home: settings)
        #expect(life.detector.analyse(in: life.photos, home: settings).trips.count == 20)
        #expect(now.trips.isEmpty)
        // The album has the visits, not the year one lived there.
        #expect(Set(life.photos.filter { now.album.contains($0.id) }.map { HabitualArea.dayNumber($0.creationDate!, in: life.calendar) }).count == 20 * 3)
        let shown = try #require(found.toShow(beside: Self.partner, .init()).first)
        let no = RecurringPlaceAnswers().answering(false, at: shown.center, name: nil, date: .now)
        #expect(life.detector.trips(in: life.photos, beside: found, answers: no, home: settings).trips.count == 20)
    }

    /// Moved from A to B, where one was every second weekend before, and never back: the flat in A, seen from B a place with an arrival every second
    /// week, is no place of its own.
    @Test func theFormerFlatIsNoPlace() throws {
        var life = Life()
        life.weekends((0..<26).map { 30 + $0 * 14 })
        life.atHome(0..<400)
        life.atHome(400..<900, Self.partner)
        #expect(try life.detector.regularPlaces(in: life.photos).allSatisfy { GeoMath.distance($0.center, Self.home) > 30_000 })
    }

    /// Two such places 20 km apart: no visit is a trip, and each photo is in the album of one of them.
    @Test func placesNextToEachOther() throws {
        let second = GeoCoordinate(latitude: Self.partner.latitude + 0.18, longitude: Self.partner.longitude)
        var life = Life()
        life.weekends(stride(from: 100, to: 500, by: 28))
        life.weekends(stride(from: 114, to: 500, by: 28), at: second)
        life.weekends(stride(from: 107, to: 300, by: 14))
        life.weekends(stride(from: 303, to: 500, by: 14), at: second)
        life.atHome(0..<520)
        let settings = HomeSettings(mode: .confirmed, confirmed: HomePlace(center: Self.home, components: nil))
        let found = try life.detector.regularPlaces(in: life.photos, home: settings), there = life.ids(at: Self.partner).union(life.ids(at: second))
        let now = life.detector.trips(in: life.photos, beside: found, home: settings)
        #expect(found.count == 2)
        #expect(now.trips.isEmpty && now.album == there)
    }

    /// Two flats 14 km apart, one after the other: the second time they are found as the first, each with its own times.
    @Test func twoFlatsOneAfterTheOther() throws {
        let second = GeoCoordinate(latitude: Self.partner.latitude + 14 / 111.2, longitude: Self.partner.longitude)
        var life = Life()
        // The first photo near the second one is a little farther on.
        life.add([40], [9, 11, 13, 15, 17], .init(latitude: second.latitude + 2.4 / 111.2, longitude: second.longitude))
        life.weekends(stride(from: 60, to: 250, by: 14))
        life.weekends(stride(from: 400, to: 560, by: 14), at: second)
        life.atHome(0..<640)
        let first = try life.detector.regularPlaces(in: life.photos), again = try life.detector.regularPlaces(in: life.photos, known: first)
        #expect(first.count == 2 && first.allSatisfy { $0.times.count == 1 })
        #expect(again == first)
        #expect(try life.detector.regularPlaces(in: life.photos, known: again) == first)
    }

    /// A week by the sea in the time of a place, two of its days without a photo: one trip, as before.
    @Test(arguments: [40.0, 90, 200]) func aHolidayNearThePlaceStaysOneTrip(kilometres: Double) throws {
        let coast = GeoCoordinate(latitude: Self.partner.latitude + kilometres / 111.2, longitude: Self.partner.longitude)
        var life = Life()
        life.weekends(stride(from: 100, to: 330, by: 14))
        life.add([188, 189, 190, 191, 194, 195, 196], [9, 11, 13, 15, 17, 20], coast)
        life.atHome(0..<360)
        let silent = [192, 193].map { life.day($0) }
        life.photos.removeAll { photo in silent.contains { life.calendar.isDate(photo.creationDate!, inSameDayAs: $0) } }
        let trips = try life.compared(at: coast)
        #expect(trips.found.count == 1 && trips.before == [42] && trips.now == [42])
    }

    // MARK: The album

    /// Months with a visit every week are no trips on their own, so the album of the visits has a few photos less than „Häufiger Ort“, which gives way
    /// to it: it gets them. Without such a visit both stay as they are.
    @Test(arguments: [true, false]) func theAlbumTakesTheRestOfTheFrequentPlace(isRegular: Bool) throws {
        let photos = (0..<100).map { AssetSnapshot(id: AssetID("p\($0)"), kind: .image, creationDate: Date(timeIntervalSince1970: Double($0) * 86_400)) }
        func album(_ id: String, _ kind: ProposalKind, _ count: Int) -> AlbumProposal {
            AlbumProposal(id: AlbumistID(id), kind: kind, title: id, assetIDs: Set(photos.prefix(count).map(\.id)))
        }
        let town = album("town", .placeCollection(.locality), 93), frequent = album("frequent", .frequentPlace, 100), visit = AlbumistID("visit")
        var analysis = AnalysisSnapshot(facts: photos.map { AssetFacts(asset: $0) }, trips: [], frequentPlaces: [
            FrequentPlace(id: frequent.id, centroid: Self.partner, radiusMeters: 100, assetIDs: photos.map(\.id), distinctDays: 100,
                          firstDate: photos[0].creationDate!, lastDate: photos[99].creationDate!)])
        if isRegular { analysis.regularVisits[visit] = [] }
        let suggestions = Suggestions(open: [town], standIns: [
            StandIn(area: .trips, suggestion: town.id, dropped: visit, assetIDs: town.assetIDs, reason: .routineVisit),
            StandIn(area: .frequentPlaces, suggestion: town.id, dropped: frequent.id, assetIDs: town.assetIDs, reason: .samePhotos)])
        let result = ProposalEngine(settings: OrganizationSettings()).wholeRegularPlaces(suggestions, of: analysis, overrides: OverrideSet())
        let count = isRegular ? 100 : 93
        #expect(result.open.map(\.assetIDs.count) == [count] && result.standIns[1].assetIDs.count == count)
    }

    /// Whatever became of the album of the visits: where it is not open and wanted they are trips again, also where the years have all their photos,
    /// and so is one with a photo in no place's album. Not for a photo no trip would have either (sent on, ignored) or that was taken out of that album.
    @Test(arguments: ["open", "put aside", "gone", "held as it was chosen", "elsewhere", "sent on", "ignored", "taken out", "at the airport at home",
                      "taken out, then gone", "years only", "still open from the early set"])
    func aVisitNothingOffersIsATrip(what: String) {
        let ids = (0..<20).map { AssetID("p\($0)") }, last = ids[19], start = Date(timeIntervalSince1970: 0)
        func trip(_ id: String, _ photos: ArraySlice<AssetID>) -> Trip {
            Trip(id: AlbumistID(id), start: start, end: start, geotaggedAssetIDs: Array(photos), inferredAssetIDs: [], centroid: Self.partner,
                 maxDistanceFromHomeMeters: 0, distinctStops: 1, kind: .weekendTrip)
        }
        var trips = [trip("first", ids[0..<10]), trip("second", ids[10..<20])]
        if what == "at the airport at home" { trips[1].homeAirport = .init(out: [AssetID("gate")], back: []) }
        var analysis = AnalysisSnapshot(facts: ids.map { AssetFacts(asset: AssetSnapshot(id: $0, kind: .image, creationDate: start)) }, trips: trips)
        analysis.regularVisits = [trips[0].id: [], trips[1].id: []]
        if what == "sent on" { analysis.forwardedInLibrary = [last] }
        func album(_ id: String, _ photos: some Sequence<AssetID>) -> AlbumProposal {
            AlbumProposal(id: AlbumistID(id), kind: .placeCollection(.locality), title: id, assetIDs: Set(photos))
        }
        let town = album("town", ids), short = album("town", ids.dropLast()), overrides = OverrideSet([
            what == "ignored" ? UserOverride(scope: .asset(last), decision: .ignoreAsset) : nil,
            what.hasPrefix("taken out") ? UserOverride(scope: .assetInSource(last, town.id), decision: .neverAdd) : nil,
            what == "still open from the early set" ? .notNow(town) : nil
        ].compactMap { $0 })
        let open = switch what {
        case "open", "at the airport at home", "still open from the early set": [town]
        case "put aside", "gone", "taken out, then gone": [AlbumProposal]()
        case "elsewhere": [short, album("other", [last])]
        case "years only": [AlbumProposal(id: AlbumistID("year"), kind: .chronology(.year), title: "1970", assetIDs: Set(ids))]
        default: [short]
        }
        let suggestions = Suggestions(open: open, dismissed: what == "put aside" ? [town] : [], standIns: trips.map {
            StandIn(area: .trips, suggestion: town.id, dropped: $0.id, assetIDs: Set($0.geotaggedAssetIDs), reason: .routineVisit)
        })
        let expected: [AlbumistID] = switch what {
        case "open", "elsewhere", "sent on", "ignored", "taken out": []
        case "held as it was chosen", "at the airport at home": [trips[1].id]
        default: trips.map(\.id)
        }
        let found = suggestions.regularVisitsNotOffered(of: analysis, overrides: overrides)
        #expect(found == expected)
        let isAny = analysis.keepAsTrips(found)
        #expect(isAny == !expected.isEmpty && Set(analysis.regularVisits.keys) == Set(trips.map(\.id)).subtracting(expected))
    }

    // MARK: Clocks

    /// Its time starts with the first day of its first visit, and every visit is in it whole, on every clock: noon in Greenwich is the next day in
    /// Auckland, and some midnights are missing.
    @Test(arguments: ["Europe/Berlin", "America/New_York", "Pacific/Honolulu", "Australia/Sydney", "Pacific/Auckland", "Pacific/Kiritimati",
                      "America/Santiago", "Africa/Cairo"])
    func everyVisitIsWholeOnEveryClock(zone: String) throws {
        var life = Life(zone)
        life.weekends(stride(from: 60, to: 330, by: 14))
        // Single visits between two regular times, each in days of its own.
        life.weekends([420, 500])
        life.weekends(stride(from: 560, to: 760, by: 14))
        life.atHome(0..<780)
        let trips = try life.compared(at: Self.partner), there = life.ids(at: Self.partner)
        #expect(trips.found.first?.times.first?.start == life.calendar.startOfDay(for: life.day(60)))
        #expect(trips.before.count > 30 && trips.now.isEmpty && trips.inAlbums == there.count)
    }
}
