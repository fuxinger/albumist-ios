import Foundation
import Testing
import AlbumistCore
import AlbumistWorldMap
@testable import AlbumistMap

/// „Deine Welt“ as our own globe (E30-111): its camera, how it frames the earth, and when which country gets its colour.
struct EarthViewTests {
    static let rome = GeoCoordinate(latitude: 41.9, longitude: 12.5), kyoto = GeoCoordinate(latitude: 35, longitude: 135.8)
    static let auckland = GeoCoordinate(latitude: -36.8, longitude: 174.8), lima = GeoCoordinate(latitude: -12, longitude: -77)

    @Test(arguments: [rome, kyoto, auckland, lima, GeoCoordinate(latitude: 64, longitude: -20)])
    func theMiddleStandsInTheMiddle(_ place: GeoCoordinate) {
        let view = EarthView(middle: place, radius: 300, centre: .init(x: 201, y: 400)), seen = view.point(of: place)
        #expect(seen.point.distance(to: view.centre) < 1e-6 && abs(seen.front - 1) < 1e-9)
    }

    @Test func northIsUpAndEastIsRight() {
        let view = EarthView(middle: Self.rome, radius: 300)
        let north = view.point(of: GeoCoordinate(latitude: 52, longitude: 12.5)).point
        let east = view.point(of: GeoCoordinate(latitude: 41.9, longitude: 22)).point
        #expect(north.y < -20 && abs(north.x) < 1e-6 && east.x > 20)
    }

    @Test func aPlaceUnderTheFingerIsThePlaceDrawnThere() throws {
        let view = EarthView(middle: Self.kyoto, radius: 420, centre: .init(x: 200, y: 380))
        for place in [GeoCoordinate(latitude: 20, longitude: 110), GeoCoordinate(latitude: 55, longitude: 160), GeoCoordinate(latitude: -8, longitude: -178)] {
            let seen = view.point(of: place)
            #expect(seen.front > 0)
            let back = try #require(view.place(at: seen.point))
            #expect(GeoMath.distance(back, place) < 5)
        }
        #expect(view.place(at: .init(x: 200, y: 380 + 421)) == nil && view.point(of: Self.lima).front < 0)
    }

    @Test func aFlightTakesTheShortWayAndRisesOnlyFarApart() {
        let start = EarthView(middle: Self.auckland, radius: 600), end = EarthView(middle: Self.lima, radius: 600)
        // Over the Pacific, not over Africa.
        let half = start.toward(end, at: 0.5, rise: EarthView.rise)
        #expect(abs(half.middle.longitude) > 120 && half.radius < 300)
        let next = EarthView(middle: GeoCoordinate(latitude: 43.3, longitude: 11.3), radius: 600)
        #expect(EarthView(middle: Self.rome, radius: 600).toward(next, at: 0.5, rise: EarthView.rise).radius > 590)
        #expect(start.toward(end, at: 0) == start && start.toward(end, at: 1) == end)
        #expect((0.62...1.7).contains(start.seconds(to: end)) && start.seconds(to: end) > start.seconds(to: start))
    }

    @Test func placesOppositeEachOtherOrTheSameHaveAWay() {
        let there = GeoCoordinate(latitude: -41.9, longitude: -167.5)
        for t in [0.2, 0.5, 0.9] {
            for (a, b) in [(Self.rome, there), (Self.rome, Self.rome)] {
                let place = EarthView.between(a, b, at: t)
                #expect(place.latitude.isFinite && place.longitude.isFinite)
            }
        }
        #expect(EarthView.middle(of: [Self.rome, there]) == nil && EarthView.middle(of: []) == nil)
    }

    @Test func theFingerTurnsTheEarthButNeverOverAPole() {
        let view = EarthView(middle: GeoCoordinate(latitude: 10, longitude: 179), radius: 300)
        #expect(view.turned(byX: -60, y: 0).middle.longitude < -160)
        let west = EarthView(middle: GeoCoordinate(latitude: 10, longitude: -179), radius: 300)
        #expect((160...180).contains(west.turned(byX: 60, y: 0).middle.longitude))
        #expect(abs(west.turned(byX: 60, y: 0).turned(byX: -60, y: 0).middle.longitude + 179) < 1e-9)
        #expect(view.turned(byX: 0, y: 5_000).middle.latitude == 80 && view.turned(byX: 0, y: -5_000).middle.latitude == -80)
        // The place under the finger goes with it.
        let before = view.place(at: .init(x: 0, y: 0)), after = view.turned(byX: 20, y: 12)
        if let before { #expect(after.point(of: before).point.distance(to: .init(x: 20, y: 12)) < 1.5) }
    }
}

struct EarthFrameTests {
    /// iPhone 18 Pro, iPhone 18 Pro Max, iPhone SE: the title's end and the buttons' top of the draft.
    static let screens = [EarthFrame(width: 402, height: 874, top: 112, bottom: 616), EarthFrame(width: 440, height: 956, top: 112, bottom: 698),
                          EarthFrame(width: 375, height: 667, top: 70, bottom: 475)]
    static let europe = [(48.9, 2.35), (48.2, 16.4), (43.3, 11.3), (46.6, 11.8), (55.7, 12.6)].map { GeoCoordinate(latitude: $0.0, longitude: $0.1) }

    /// As far from the lower edge as from the sides on a screen with round corners, clear of the home indicator (13 pt); a little on an
    /// iPhone SE; above a tab bar that has not gone yet.
    @Test func theCardsEndAsFarBelowAsBeside() {
        #expect(EarthFrame.foot(safe: 34, margin: 28, least: 12) == 28 && EarthFrame.foot(safe: 0, margin: 28, least: 12) == 12)
        #expect(EarthFrame.foot(safe: 83, margin: 28, least: 12) == 83)
    }

    @Test(arguments: screens)
    func theSizesFollowEachOther(_ frame: EarthFrame) {
        let sizes = [frame.smallest, frame.whole, frame.start, frame.photos, frame.near, frame.closest]
        #expect(zip(sizes, sizes.dropFirst()).allSatisfy { $0 < $1 })
        let whole = frame.view(of: Self.europe[0], radius: frame.whole)
        #expect(whole.centre.y - whole.radius >= frame.top && whole.centre.y + whole.radius <= frame.bottom && whole.centre.x + whole.radius <= frame.width)
    }

    @Test(arguments: screens)
    func itOpensOverMostTripsWithTheEdgeUnderTheTitle(_ frame: EarthFrame) {
        let aim = frame.opening(over: Self.europe + [EarthViewTests.kyoto, EarthViewTests.lima])
        #expect((42...52).contains(aim.middle.latitude) && (5...14).contains(aim.middle.longitude) && aim.radius == frame.start)
        let view = frame.view(of: aim.middle, radius: aim.radius)
        #expect(abs(view.centre.y - view.radius - (frame.top + 22)) < 0.5)
        // The place looked at stays in the middle of what is free, though the earth sank.
        let middle = view.point(of: aim.middle).point
        #expect(abs(middle.y - frame.middleY) < 1 && abs(middle.x - frame.width / 2) < 1)
        for place in Self.europe {
            let seen = view.point(of: place)
            #expect(seen.front > 0 && (0...frame.width).contains(seen.point.x) && (frame.top...frame.bottom).contains(seen.point.y), "\(place)")
        }
    }

    @Test func withoutATripOrWithTripsAllAroundItStillShowsTheEarth() {
        let frame = Self.screens[0]
        #expect(frame.opening(over: []).radius == frame.whole)
        let around = [EarthViewTests.rome, GeoCoordinate(latitude: -41.9, longitude: -167.5)]
        #expect(frame.opening(over: around).radius == frame.start)
        #expect(frame.all(over: around).radius == frame.whole && frame.all(over: []).radius == frame.whole)
    }

    @Test(arguments: screens)
    func aTripStandsInTheMiddle(_ frame: EarthFrame) {
        let north = [GeoCoordinate(latitude: 69.6, longitude: 18.9), GeoCoordinate(latitude: 78.2, longitude: 15.6)]
        for place in [EarthViewTests.rome, EarthViewTests.auckland] + north {
            let aim = frame.trip(at: place), seen = frame.view(of: aim.middle, radius: aim.radius).point(of: place)
            #expect(abs(seen.point.x - frame.width / 2) < 1 && seen.point.y > frame.middleY && seen.point.y < frame.bottom && seen.front > 0.9)
            // Over its unfolded card the whole photo stands between the title and the card, on the smallest iPhone too.
            let open = frame.unfolded(), photo = EarthPins.Sizes.large.current, foot = open.view(of: aim.middle, radius: aim.radius).point(of: place).point
            #expect(foot.y < open.bottom - 20 && foot.y - photo - 13 > open.top + 20 && open.bottom <= frame.height / 2, "\(place) at \(foot)")
        }
    }

    @Test func aSmallCountryIsShownNearerThanALargeOne() {
        let frame = Self.screens[0], rome = EarthViewTests.rome
        let small = frame.countries([(rome, EarthStory.halfWidth(squareKilometers: 43_000))])
        let large = frame.countries([(rome, EarthStory.halfWidth(squareKilometers: 9_800_000))])
        #expect(small.radius > large.radius && small.radius <= frame.width * 1.9 && large.radius >= frame.whole)
        #expect(frame.countries([]).radius == frame.whole)
    }
}

struct EarthStoryTests {
    static func visits(_ years: [Int]) -> [EarthStory.Visit] {
        years.enumerated().map { index, year in
            .init(code: "C\(index)", number: index + 1, year: year, place: .init(latitude: 40, longitude: Double(index)))
        }
    }

    @Test func fewCountriesOneByOneManyByYear() {
        let few = EarthStory(visits: Self.visits([2011, 2013, 2013, 2024]).reversed())
        #expect(few.steps.map(\.year) == [2011, 2013, 2013, 2024] && few.steps.last?.words == .country(code: "C3", number: 4))
        let many = EarthStory(visits: Self.visits([2011, 2012, 2012] + Array(repeating: 2015, count: 5) + [2016, 2017, 2018, 2019, 2020]))
        #expect(many.steps.map(\.year) == [2011, 2012, 2015, 2016, 2017, 2018, 2019, 2020])
        #expect(many.steps[1].words == .two("C1", "C2") && many.steps[2].words == .several(5))
        #expect(many.steps.flatMap(\.visits) == many.visits)
    }

    @Test func aStoryNeedsTwoCountries() {
        #expect(!EarthStory(visits: []).isWorthTelling && !EarthStory(visits: Self.visits([2020])).isWorthTelling)
        #expect(EarthStory(visits: Self.visits([2020, 2020])).isWorthTelling && EarthStory(visits: []).steps.isEmpty)
    }

    @Test func openingShowsOnlyWhatIsNew() {
        let story = EarthStory(visits: Self.visits([2011, 2013, 2024]))
        let first = story.bloom(seen: [])
        #expect(first.map(\.visit.code) == ["C0", "C1", "C2"] && first[0].after == 0 && first.allSatisfy { $0.after < 0.5 })
        #expect(story.bloom(seen: ["C0", "C1"]).map(\.visit.code) == ["C2"] && story.bloom(seen: ["C0", "C1", "C2", "XX"]).isEmpty)
    }

    @Test func theColourReachesTheWholeCountryAndOnlyGrows() throws {
        let coast = [GeoCoordinate(latitude: 36.6, longitude: 15), GeoCoordinate(latitude: 47, longitude: 11)]
        let whole = EarthStory.whole(from: .init(latitude: 41.9, longitude: 12.5), rings: [coast])
        #expect((0.09...0.11).contains(whole))
        var last = 0.0
        for step in 0..<17 {
            let reach = try #require(EarthStory.reach(after: Double(step) * 0.05, whole: whole))
            #expect(reach > last)
            last = reach
        }
        #expect(last > whole && EarthStory.reach(after: 0.85, whole: whole) == nil && EarthStory.reach(after: -1, whole: whole) == 0.004)
        #expect(EarthStory.duration(whole: 1.05) > EarthStory.duration(whole: whole))
        #expect(EarthStory.whole(from: .init(latitude: 0, longitude: 0), rings: []) == 0.3)
    }
}

struct EarthMotionTests {
    static let frame = EarthFrameTests.screens[0]
    static let start = frame.opening(over: EarthFrameTests.europe), there = frame.trip(at: EarthViewTests.kyoto)

    /// Pictures until it stands still.
    static func pictures(_ motion: inout EarthMotion, limit: Int = 600) -> Int {
        for picture in 1...limit where !motion.advance(by: 1.0 / 60) { return picture }
        return limit
    }

    @Test func aFlightArrivesAndThenNeedsNoPictures() {
        var motion = EarthMotion(frame: Self.frame, aim: Self.start)
        let idle = motion.advance(by: 1)
        #expect(!idle && !motion.isMoving)
        motion.fly(to: Self.there)
        #expect(motion.isFlying)
        let pictures = Self.pictures(&motion)
        #expect((38...110).contains(pictures) && motion.aim == Self.there && !motion.isMoving && motion.showsPhotos)
        motion.fly(to: Self.there)
        #expect(!motion.isMoving)
    }

    @Test func theCardsPullTheEarthAlong() {
        var motion = EarthMotion(frame: Self.frame, aim: Self.start)
        motion.follow(Self.there)
        let pictures = Self.pictures(&motion)
        #expect(pictures < 200 && motion.aim == Self.there)
        let half = EarthMotion.between(Self.start, Self.there, at: 0.5)
        #expect(half.radius < Self.start.radius)
    }

    @Test func aPushRunsOutAndASlowOneDoesNotStart() {
        var motion = EarthMotion(frame: Self.frame, aim: Self.start)
        motion.coast(x: -900, y: 0)
        let pictures = Self.pictures(&motion)
        #expect(pictures < 200 && motion.aim.middle.longitude > Self.start.middle.longitude + 20)
        motion.coast(x: 10, y: 5)
        #expect(!motion.isMoving)
        motion.coast(x: 900, y: 0)
        motion.turn(byX: 1, y: 0)
        #expect(!motion.isMoving)
    }

    /// A trip's card unfolds and folds up (E30-133): the earth glides along, whatever else it does, and then rests.
    @Test func theEarthGlidesWithTheCard() {
        var motion = EarthMotion(frame: Self.frame, aim: Self.start)
        motion.fit(Self.frame.unfolded(), seconds: 0.45)
        #expect(motion.isMoving && motion.frame == Self.frame, "it stands where it stood in the first picture")
        motion.fly(to: Self.there)
        var last = motion.frame.bottom, steps: [Double] = []
        while motion.frame.bottom > Self.frame.unfolded().bottom, steps.count < 200 {
            motion.advance(by: 1.0 / 60)
            steps.append(last - motion.frame.bottom)
            last = motion.frame.bottom
        }
        #expect((20...30).contains(steps.count) && steps.allSatisfy { $0 > 0 } && steps == steps.sorted(by: >), "\(steps)")
        let pictures = Self.pictures(&motion)
        #expect(pictures < 110 && motion.aim == Self.there && motion.frame == Self.frame.unfolded() && !motion.isMoving)
        // Folded up half way, and unfolded again before it is there: from where it stands, never a jump.
        motion.fit(Self.frame, seconds: 0.45)
        for _ in 0..<10 { motion.advance(by: 1.0 / 60) }
        let half = motion.frame.bottom
        motion.fit(Self.frame.unfolded(), seconds: 0.45)
        #expect(motion.frame.bottom == half && half > Self.frame.unfolded().bottom && half < Self.frame.bottom)
        // A finger that stops the earth does not stop the card; without time (a new text size, Reduce Motion) it is there at once.
        motion.halt()
        #expect(motion.isMoving)
        motion.fit(Self.frame)
        #expect(motion.frame == Self.frame && !motion.isMoving)
    }

    @Test func aLongPauseIsNoJump() {
        var motion = EarthMotion(frame: Self.frame, aim: Self.start)
        motion.fly(to: Self.there)
        let moves = motion.advance(by: 30)
        #expect(moves && motion.isFlying)
    }
}

struct EarthColoursTests {
    static let italy = EarthStory.Visit(code: "IT", number: 1, year: 2011, place: EarthViewTests.rome)

    @Test func aColourWaitsRunsAndStays() throws {
        var colours = EarthColours(full: ["DE"])
        colours.start(Self.italy, whole: 0.13, after: 0.2)
        #expect(colours.codes == ["DE"] && colours.ink("IT") == nil && colours.ink("DE") == .init() && colours.ink("FR") == nil)
        let runs = colours.advance(by: 0.3)
        #expect(runs)
        let ink = try #require(colours.ink("IT"))
        #expect(ink.start == EarthViewTests.rome && (ink.reach ?? 0) > 0.004 && colours.codes == ["DE", "IT"])
        let stillRuns = colours.advance(by: 1)
        #expect(!stillRuns && colours.ink("IT") == .init() && colours.codes == ["DE", "IT"])
    }

    @Test func stoppingShowsEverythingAtOnce() {
        var colours = EarthColours()
        colours.start(Self.italy, whole: 0.13, after: 5)
        colours.finish()
        #expect(!colours.isRunning && colours.codes == ["IT"])
        colours.set([])
        let runs = colours.advance(by: 1)
        #expect(colours.codes.isEmpty && !runs)
    }
}

struct EarthShowTests {
    static func show(_ years: [Int], home: Bool = true, calm: Bool = false) -> EarthShow {
        EarthShow(story: EarthStory(visits: EarthStoryTests.visits(years)), home: home ? GeoCoordinate(latitude: 51, longitude: 10) : nil, since: 2011,
                  frame: EarthMotionTests.frame, calm: calm) { _ in 0.08 }
    }

    /// Every event with the second it came.
    static func all(_ show: EarthShow) -> [(Double, EarthShow.Event)] {
        var show = show, events: [(Double, EarthShow.Event)] = [], clock = 0.0
        while !show.isOver, clock < 120 {
            events += show.advance(by: 1.0 / 60).map { (clock, $0) }
            clock += 1.0 / 60
        }
        return events
    }

    @Test(arguments: [false, true])
    func itTellsEveryCountryInOrderAndEndsWithTheNumber(calm: Bool) {
        let events = Self.all(Self.show([2011, 2013, 2024], calm: calm)).map(\.1)
        #expect(events.first == .home(year: 2011) && events.suffix(2) == [.total(countries: 3, since: 2011), .end])
        let told = events.compactMap { event -> [String]? in if case .step(let step) = event { step.visits.map(\.code) } else { nil } }
        #expect(told == [["C0"], ["C1"], ["C2"]])
        // With Reduce Motion no flight: the pictures fade.
        let flights = events.compactMap { event -> Double? in if case .fly(_, let seconds) = event { seconds } else { nil } }
        #expect(flights.count == 5 && flights.allSatisfy { calm ? $0 == 0 : $0 > 0.5 })
    }

    @Test func manyYearsStayShort() {
        // 34 countries in 14 years: under half a minute.
        let years = (0..<34).map { 2011 + $0 * 14 / 34 }
        #expect(Self.show(years).seconds < 30 && Self.show([2011, 2012]).seconds < 8)
    }

    @Test func withoutAHomeOrACountryItStillEnds() {
        #expect(Self.all(Self.show([2015], home: false)).map(\.1).contains(.total(countries: 1, since: 2011)))
        var empty = EarthShow(story: EarthStory(visits: []), home: nil, since: nil, frame: EarthMotionTests.frame, calm: false) { _ in 0.1 }
        let events = empty.advance(by: 0)
        #expect(events == [.end] && empty.isOver)
    }

    /// The last picture says the number of the title, also when one country has no place the story could fly to.
    @Test func itEndsWithTheNumberOfTheTitle() {
        let show = EarthShow(story: EarthStory(visits: EarthStoryTests.visits([2011, 2013])), home: nil, since: 2011, countries: 3,
                             frame: EarthMotionTests.frame, calm: true) { _ in 0.08 }
        #expect(Self.all(show).map(\.1).contains(.total(countries: 3, since: 2011)))
    }
}

struct EarthCountriesTests {
    /// The mask is painted from the same shapes: each code of theirs has its number, and none is the one nobody colours.
    @Test func theMaskKnowsEveryCountryOfTheMap() throws {
        let codes = Set(AtlasShapes.make(from: try WorldMapResource.load()).map(\.code)).subtracting([""])
        #expect(Set(EarthCountries.codes) == codes && EarthCountries.codes.count < EarthCountries.nobody)
        #expect(EarthCountries.numbers["AD"] == 1 && EarthCountries.numbers.count == EarthCountries.codes.count)
        // The script numbers them in the order of the alphabet: two swapped here would colour each other's land.
        #expect(EarthCountries.codes == EarthCountries.codes.sorted() && EarthCountries.withoutPixel.isSubset(of: codes))
    }
}
