import Foundation
import Testing
@testable import AlbumistCore
import AlbumistTestSupport

/// A195: how the journey's photos are looked for, and which may be shown.
@Suite("Journey: search and choice of the photos")
struct JourneySearchTests {
    static func plan(_ perYear: [Int: Int]) -> JourneyPlan {
        var plan = JourneyPlan(assets: [], trips: [], home: { _ in .unknown }, asked: [], calendar: Fixture.calendar, now: Fixture.date("2026-12-24"),
                               lookup: { _ in fatalError("no photo, no lookup") })
        plan.years = perYear.sorted { $0.key < $1.key }.map { year, count in
            .init(year: year, places: [.init(german: "Italien", english: "Italy")], candidates: (0..<count).map { n in
                AssetSnapshot(id: AssetID("\(year)-\(n)"), pixelWidth: n % 2 == 0 ? 3024 : 4032, pixelHeight: n % 2 == 0 ? 4032 : 3024)
            }, photoCount: count)
        }
        return plan
    }

    /// Looks at everything it hands out, `lanes` at a time; the photos whose number `shows` says may be shown.
    static func run(_ search: inout JourneySearch, lanes: Int = 4, atMost: Int = .max, shows: (Int, Int) -> Bool) -> (looked: [String], beganAfter: Int?) {
        var looked: [String] = [], open: [AssetSnapshot] = [], began: Int?
        while looked.count < atMost {
            while open.count < lanes, let photo = search.next() { open.append(photo) }
            guard !open.isEmpty else { break }
            let photo = open.removeFirst()
            let parts = photo.id.rawValue.split(separator: "-").map { Int($0)! }
            search.note(photo, rank: shows(parts[0], parts[1]) ? Double(parts[1]) : nil)
            looked.append(photo.id.rawValue)
            if began == nil, search.journey != nil { began = looked.count }
        }
        return (looked, began)
    }

    @Test func aPhotoForEveryYearFirstThenTheOldestYearsAreFilled() throws {
        var search = JourneySearch(Self.plan([2017: 48, 2018: 48, 2019: 48, 2020: 48]))
        let (looked, began) = Self.run(&search) { _, n in n % 7 == 3 }
        // The fourth photo of every year is the first that may be shown.
        #expect(Set(looked.prefix(16).map { $0.prefix(4) }) == ["2017", "2018", "2019", "2020"])
        let journey = try #require(search.journey)
        #expect(journey.stops.map(\.year) == [2017, 2018, 2019, 2020])
        #expect(journey.stops.allSatisfy { $0.photos.count == TimeJourney.photosPerStop })
        #expect(search.isOver)
        // Begun long before all is looked at, but not before there are twelve photos.
        #expect(try #require(began) < looked.count * 3 / 4)
        #expect(Set(looked).count == looked.count)
    }

    /// The best one stands in front.
    @Test func theBestPhotoFirst() throws {
        var search = JourneySearch(Self.plan([2017: 5, 2018: 5, 2019: 5]))
        _ = Self.run(&search) { _, _ in true }
        #expect(try #require(search.journey).stops[0].photos.map(\.id.rawValue) == ["2017-4", "2017-3", "2017-2", "2017-1", "2017-0"])
    }

    @Test func fewerThanThreeYearsOrTwelvePhotosIsNoJourney() {
        var two = JourneySearch(Self.plan([2017: 48, 2018: 48]))
        let nothing = two.next()
        #expect(nothing == nil && two.isOver && two.journey == nil)
        // Four in each of two years and three in the third: eleven.
        var eleven = JourneySearch(Self.plan([2017: 20, 2018: 20, 2019: 20]))
        _ = Self.run(&eleven) { year, n in n < (year == 2019 ? 3 : 4) }
        #expect(eleven.isOver && eleven.journey == nil)
        var twelve = JourneySearch(Self.plan([2017: 20, 2018: 20, 2019: 20]))
        _ = Self.run(&twelve) { _, n in n < 4 }
        #expect(twelve.isOver && twelve.journey?.stops.count == 3)
        var none = JourneySearch(Self.plan([:]))
        let nobody = none.next()
        #expect(nobody == nil && none.isOver && none.journey == nil)
    }

    /// A year without a photo to show is no stop; one that would find its first photo only after the flight began is not looked at
    /// any more.
    @Test func aYearWithoutAPhotoIsLeftOut() throws {
        var search = JourneySearch(Self.plan([2016: 48, 2017: 48, 2018: 48, 2019: 48]))
        let (looked, _) = Self.run(&search) { year, n in year == 2018 ? n == 47 : n % 3 == 0 }
        #expect(try #require(search.journey).stops.map(\.year) == [2016, 2017, 2019])
        #expect(looked.count { $0.hasPrefix("2018") } == JourneySearch.firstRound)
    }

    /// Too little found in the first round: it goes on in the years that had none.
    @Test func itGoesOnWhereTheFirstRoundFoundNothing() throws {
        var search = JourneySearch(Self.plan([2016: 48, 2017: 48, 2018: 48]))
        _ = Self.run(&search) { year, n in year == 2018 ? n >= 40 : n % 3 == 0 }
        #expect(try #require(search.journey).stops.map(\.year) == [2016, 2017, 2018])
    }

    /// The years of a journey that began stay, whatever is found later, and no photo leaves it.
    @Test func whatBeganStays() {
        var search = JourneySearch(Self.plan([2014: 48, 2015: 48, 2016: 30, 2017: 48, 2018: 48]))
        var years: [Int]?
        while let photo = search.next() {
            let n = Int(photo.id.rawValue.split(separator: "-")[1])!
            let before = search.journey
            search.note(photo, rank: n % 4 == 1 ? Double((n * 7) % 11) : nil)
            guard let journey = search.journey else { continue }
            if let years { #expect(journey.stops.map(\.year) == years) } else { years = journey.stops.map(\.year) }
            for (old, new) in zip(before?.stops ?? [], journey.stops) { #expect(Set(old.photos).isSubset(of: new.photos)) }
        }
        #expect(years?.count == 5)
    }

    /// Looked at side by side, the photos answer in any order; the year has the same ones each time (the full Linux run of 24.12.2026
    /// found one photo exchanged where the iPhone was busy).
    @Test(arguments: 1...20)
    func theOrderOfTheAnswersDoesNotMatter(_ seed: UInt64) throws {
        func shows(_ year: Int, _ n: Int) -> Bool { (n * 5 + year) % 6 == 2 }
        var inOrder = JourneySearch(Self.plan([2016: 48, 2018: 48, 2019: 48, 2022: 48]))
        _ = Self.run(&inOrder, lanes: 1, shows: shows)
        var search = JourneySearch(Self.plan([2016: 48, 2018: 48, 2019: 48, 2022: 48])), generator = SeededRandom(seed: seed)
        var open: [AssetSnapshot] = []
        while true {
            while open.count < 6, let photo = search.next() { open.append(photo) }
            guard !open.isEmpty else { break }
            let photo = open.remove(at: Int.random(in: 0..<open.count, using: &generator))
            let parts = photo.id.rawValue.split(separator: "-").map { Int($0)! }
            search.note(photo, rank: shows(parts[0], parts[1]) ? Double((parts[1] * 7) % 11) : nil)
        }
        #expect(search.isOver)
        #expect(try #require(search.journey).stops.map { Set($0.photos) } == #require(inOrder.journey).stops.map { Set($0.photos) })
    }

    /// An answer that comes twice, or for a photo it never asked for, changes nothing.
    @Test func strayAnswersDoNothing() throws {
        var search = JourneySearch(Self.plan([2016: 5, 2017: 5, 2018: 5]))
        let asked = search.next()
        let first = try #require(asked)
        search.note(first, rank: 1)
        search.note(first, rank: 1)
        search.note(AssetSnapshot(id: AssetID("other")), rank: 1)
        _ = Self.run(&search) { _, _ in true }
        #expect(search.journey?.stops[0].photos.count == 5)
        #expect(Set(search.journey?.stops[0].photos ?? []).count == 5)
    }

    // MARK: Which photos

    static let photo = AssetSnapshot(id: AssetID("p"), pixelWidth: 3024, pixelHeight: 4032)
    static func shows(_ labels: [LabelScore], score: Double? = 0.4, asset: AssetSnapshot = photo, change: (inout ContentAnalysis) -> Void = { _ in }) -> Bool {
        var analysis = ContentAnalysis(labels: labels, aestheticsScore: score, isUtility: false)
        change(&analysis)
        return JourneyScenery.shows(analysis, of: asset)
    }

    @Test func onlySureSceneryWithoutPeople() {
        #expect(Self.shows([LabelScore("beach", 0.8)]))
        #expect(Self.shows([LabelScore("castle", 0.6), LabelScore("outdoor", 0.9)]))
        #expect(!Self.shows([LabelScore("beach", 0.59)]))
        #expect(!Self.shows([LabelScore("outdoor", 0.99)]))
        #expect(!Self.shows([]))
        for people in ["people", "adult", "child", "baby", "teen", "crowd"] {
            #expect(!Self.shows([LabelScore("beach", 0.9), LabelScore(people, 0.1)]))
            // Kept for being precise although it is low.
            #expect(!Self.shows([LabelScore("beach", 0.9), LabelScore(people, 0.05, isPrecise: true)]))
        }
        for other in ["swimsuit", "grave", "hospital", "wedding", "bed"] { #expect(!Self.shows([LabelScore("beach", 0.9), LabelScore(other, 0.12)])) }
        // A ticket held up before the tower, a letter on the wall by the sea (Z785).
        for paper in ContentAnalysis.documentLabels.union(ContentAnalysis.cardLabels) {
            #expect(!Self.shows([LabelScore("tower", 0.8), LabelScore(paper, 0.1)]), "\(paper)")
        }
        #expect(!Self.shows([LabelScore("beach", 0.9), LabelScore("food", 0.3)]))
        #expect(Self.shows([LabelScore("beach", 0.9), LabelScore("food", 0.2)]))
    }

    /// In doubt not: a paper, a poor or unrated picture, a check that failed, a photo that could not be read.
    @Test func inDoubtNot() {
        let beach = [LabelScore("beach", 0.9)]
        #expect(!Self.shows(beach, score: nil))
        #expect(!Self.shows(beach, score: -0.1))
        #expect(!Self.shows(beach) { $0.isUtility = true })
        #expect(!Self.shows(beach) { $0.looksLikeDocument = true })
        #expect(!Self.shows(beach) { $0.utilityCheckFailed = true })
        #expect(!Self.shows(beach) { $0.failedAttempts = 1 })
        var screenshot = Self.photo
        screenshot.subtypes = .screenshot
        #expect(!Self.shows(beach, asset: screenshot))
    }

    /// Every name is in one list only.
    @Test func theListsDoNotOverlap() {
        let lists = [JourneyScenery.scenery, JourneyScenery.people, JourneyScenery.privateSubjects, JourneyScenery.otherSubjects]
        #expect(Set(lists.flatMap { $0 }).count == lists.reduce(0) { $0 + $1.count })
    }

    @Test func uprightAndFavouriteStandInFront() {
        var wide = Self.photo, favourite = Self.photo
        (wide.pixelWidth, wide.pixelHeight) = (4032, 3024)
        favourite.isFavorite = true
        let analysis = ContentAnalysis(labels: [], aestheticsScore: 0.4)
        #expect(JourneyScenery.rank(analysis, of: Self.photo) > JourneyScenery.rank(analysis, of: wide))
        #expect(JourneyScenery.rank(analysis, of: favourite) > JourneyScenery.rank(analysis, of: Self.photo))
    }

    @Test func namesAndReplay() {
        let italy = TimeJourney.Place(german: "Italien", english: "Italy"), japan = TimeJourney.Place(german: "Japan", english: "Japan")
        func stop(_ year: Int, _ places: [TimeJourney.Place], _ photos: Int = 4) -> TimeJourney.Stop {
            .init(year: year, places: places, photos: (0..<photos).map { .init(id: AssetID("\(year)-\($0)"), aspect: 0.75) })
        }
        #expect(stop(2020, [italy]).title(.german) == "Italien")
        #expect(stop(2020, [italy, japan]).title(.german) == "Italien und Japan")
        #expect(stop(2020, [italy, japan]).title(.english) == "Italy and Japan")
        let journey = TimeJourney(stops: [stop(2019, [italy]), stop(2020, [japan]), stop(2021, [italy])])
        #expect(journey.isWorthwhile)
        // Photos deleted since: a year without any goes, and too few are no journey any more.
        let left = journey.keeping { !$0.rawValue.hasPrefix("2020") && $0 != AssetID("2019-0") }
        #expect(left.stops.map(\.year) == [2019, 2021] && left.stops[0].photos.count == 3 && !left.isWorthwhile)
        #expect(!TimeJourney.Photo(id: "a", aspect: 0.75).isWide && TimeJourney.Photo(id: "a", aspect: 1.33).isWide)
    }
}
