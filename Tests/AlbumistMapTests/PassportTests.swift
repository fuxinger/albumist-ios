import Foundation
import Testing
@testable import AlbumistCore
@testable import AlbumistMap
import AlbumistTestSupport

/// The passport (draft 3, „So bauen“, E30-109): its pages, numbers and stamps from the one count (`TravelCount`), so
/// they are those of the start page, the map and a film's end.
@Suite("The passport's pages, numbers and stamps")
struct PassportTests {
    typealias Fixture = TravelCountTests
    typealias Places = MapFixture.Places

    static func passport(_ trips: [(Trip, [AssetFacts])]) -> Passport { Passport(count: TravelCount.make(Fixture.input(trips))) }

    static let words = ProposalWords(language: .german)

    @Test func thePagesFollowTheFirstVisits() {
        let passport = Self.passport([Fixture.rome, Fixture.porto, Fixture.lisbon])
        #expect(passport.pages == [.overview, .map, .stamps(0), .country("PT"), .country("IT"), .next])
        #expect(passport.countries.map(\.number) == [1, 2] && passport.homeCountry == "DE")
        let portugal = passport.country("PT")
        #expect(portugal?.firstDay == LocalDay(year: 2023, month: 6, day: 10))
        #expect(portugal?.tripIDs == [AlbumistID("porto"), AlbumistID("lisbon")], "newest first")
        #expect(portugal?.days == 4 && portugal?.isStopover == false)
        #expect(portugal?.towns.sorted() == ["Lissabon", "Porto"])
    }

    /// The same numbers as the atlas and the map's count, of all years and of each (limit: „Dieselbe Zahl ist in allen
    /// Ansichten gleich“).
    @Test func theNumbersAreThoseOfTheOneCount() {
        let count = TravelCount.make(Fixture.input([Fixture.lisbon, Fixture.porto, Fixture.rome]))
        let passport = Passport(count: count)
        for year in [nil] + count.years.map(Optional.init) + [1999] {
            let atlas = TravelAtlas(count: count, year: year), shown = passport.overview(year: year)
            #expect(Set(shown.countryCodes) == atlas.countryCodes && shown.stateCount == atlas.stateCount)
            #expect(shown.tripCount == atlas.tripCount && shown.townCount == atlas.cityCount)
            #expect(shown.continents == atlas.continents && shown.sinceYear == atlas.sinceYear)
            #expect(Set(shown.newCountryCodes) == atlas.newCountryCodes)
            #expect(passport.countries(year: year).map(\.code) == shown.countryCodes)
        }
        let all = passport.overview()
        #expect(all.days == 6 && all.photoCount == 48 && all.sinceYear == 2023)
        #expect(all.longestTrip?.place == "Rom", "of trips as long the most recent one, as on the atlas")
        #expect(passport.overview(year: 2024).newCountryCodes == ["IT"])
        // A country keeps its number in a year.
        #expect(passport.countries(year: 2024).map(\.number) == [1, 2] && passport.countries(year: 2023).map(\.number) == [1])
    }

    @Test func withoutATripThereIsNoPassportAndWithoutACountryItWaits() {
        #expect(Self.passport([]).isEmpty)
        let munich = Fixture.trip("munich", ["2024-05-03", "2024-05-04"], at: Places.munich, "DE", "München")
        let home = Self.passport([munich])
        #expect(!home.isEmpty && home.countries.isEmpty && home.pages == [.overview, .stamps(0)])
        #expect(home.overview().tripCount == 1 && home.overview().countryCodes.isEmpty && !home.opensOnEurope())
        #expect(home.machineLines(words: Self.words)[0].hasPrefix("P<<ALBUMIST<<SEIT<2024<<1<REISE<<"))
    }

    /// „Dein Reisepass ist da“ once, from three countries on; then „Neues Land!“ for the country one has just come back from, and
    /// for nothing else: not on every start, not for old photos read late, not for a change of planes, not for many at once.
    @Test func theMomentsComeOnce() {
        let today = LocalDay(year: 2024, month: 10, day: 1), two = [Fixture.rome, Fixture.porto, Fixture.lisbon]
        let luxembourg = Fixture.trip("luxembourg", ["2024-02-03", "2024-02-04"], at: Places.luxembourg, "LU", "Luxemburg")
        func next(_ trips: [(Trip, [AssetFacts])], _ stamped: Set<String>?, _ day: LocalDay = today,
                  celebrated: Bool = true) -> (moment: PassportMoment?, stamped: Set<String>?) {
            PassportMoment.next(Self.passport(trips), stamped: stamped, celebrated: celebrated && stamped != nil, today: day)
        }
        #expect(next([], nil).stamped == nil && next([], nil).moment == nil, "nothing counted yet decides nothing")
        #expect(next([], ["IT"]).stamped == ["IT"])
        let first = next(two + [luxembourg], nil)
        #expect(first.moment == .firstStamps && first.stamped == ["IT", "PT", "LU"])
        #expect(next(two + [luxembourg], first.stamped).moment == nil, "only once")
        let few = next(two, nil)
        #expect(few.moment == nil && few.stamped == ["IT", "PT"])
        // Rome is the newest country, visited in September 2024.
        let new = next(two, ["PT"])
        #expect(new.moment == .newCountry("IT") && new.stamped == ["IT", "PT"])
        #expect(next(two, ["PT"], LocalDay(year: 2025, month: 6, day: 1)).moment == nil, "read long after the trip")
        #expect(next(two + [luxembourg], ["IT", "PT"]).moment == nil, "an older trip found late: no homecoming")
        let atHome = Fixture.trip("munich", ["2024-05-03", "2024-05-04"], at: Places.munich, "DE", "München")
        #expect(next([atHome], nil).stamped == [] && next([atHome, Fixture.rome], []).moment == .newCountry("IT"), "the first country abroad")
        #expect(Self.passport(two + [luxembourg]).stampedAtFirst.map(\.code) == ["PT", "LU", "IT"])
        // Seen before with fewer: a few photos allowed only, or trips at home alone. The first moment still comes, once (second check, M4).
        for before in [["IT"], [], ["IT", "PT"]] as [Set<String>] {
            let late = next(two + [luxembourg], before, celebrated: false)
            #expect(late.moment == .firstStamps && late.stamped == ["IT", "PT", "LU"], "\(before)")
            #expect(next(two + [luxembourg], late.stamped).moment == nil)
        }
        #expect(next(two, ["PT"], celebrated: false).moment == .newCountry("IT"), "too few for the first, new all the same")
        // Two new countries of one trip: the newest celebrates for both, and neither comes again.
        let both = next(two + [luxembourg], ["PT"])
        #expect(both.moment == .newCountry("IT") && both.stamped == ["IT", "PT", "LU"])
    }

    /// Behind each number stands exactly what it counted.
    @Test func theListsHoldWhatTheNumbersCount() {
        let munich = Fixture.trip("munich", ["2024-05-03", "2024-05-04"], at: Places.munich, "DE", "München")
        let passport = Self.passport([Fixture.rome, Fixture.porto, Fixture.lisbon, munich])
        for year in [nil] + passport.years.map(Optional.init) {
            let shown = passport.overview(year: year)
            #expect(passport.trips(year: year).count == shown.tripCount)
            #expect(passport.trips(year: year).reduce(0) { $0 + $1.photoCount } == shown.photoCount)
            #expect(passport.places(year: year, photos: [:]).reduce(0) { $0 + $1.places.count } == shown.townCount)
            #expect(Set(passport.continents(year: year).map(\.continent)) == shown.continents)
            #expect(passport.continents(year: year).count + passport.openContinents(year: year).count == 7)
        }
        #expect(passport.places(photos: [:]).map(\.country) == ["IT", "PT", "DE"], "the newest country first, home last")
        #expect(passport.places(photos: [:]).map(\.isHome) == [false, false, true])
        #expect(passport.homeTrips.map(\.id) == [AlbumistID("munich")])
        #expect(passport.trips().map(\.start) == passport.trips().map(\.start).sorted(by: >))
        #expect(passport.trip(AlbumistID("rome"))?.mainPlace == "Rom" && passport.trip(AlbumistID("none")) == nil)
        #expect(passport.countriesFarFromEurope() == 0 && passport.trips(transferringIn: "PT").isEmpty)
    }

    /// 30 countries: eight stamps a page, every country on exactly one, and every page is found again.
    @Test func manyCountriesFillTheirPages() {
        let codes = ["FR", "AT", "PT", "US", "DK", "JP", "IT", "IS", "ES", "GR", "NL", "BE", "CH", "NO", "SE", "FI", "PL", "CZ", "HU", "HR", "IE",
                     "GB", "TR", "MA", "TH", "VN", "AU", "NZ", "CA", "MX"]
        var count = TravelCount()
        for (index, code) in codes.enumerated() {
            let day = LocalDay(year: 1990 + index, month: 7, day: 1 + index % 28)
            let visit = TravelCount.Visit(date: Date(timeIntervalSince1970: Double(index) * 31_000_000 + 640_000_000), year: day.year, photos: 9)
            count.trips.append(TravelCount.CountedTrip(
                id: AlbumistID("trip-\(code)"), start: visit.date, countries: [code: visit], transfers: [], countryDays: [code: day...day],
                towns: [TravelCount.Town(country: code, name: "Ort \(code)"): 9], firstDay: day, lastDay: day, firstPhoto: visit, mainCountry: code,
                mainPlace: "Ort \(code)", areaName: nil, photoCount: 9))
        }
        count.gatherCountries()
        let passport = Passport(count: count)
        let pages = (0..<4).map { passport.stamps(on: $0).map(\.code) }
        #expect(pages.map(\.count) == [8, 8, 8, 6] && pages.flatMap { $0 } == codes)
        #expect(passport.pages.count == 2 + 4 + 30 + 1 && Set(passport.pages).count == passport.pages.count)
        #expect(passport.nearest(to: .country("MX")) == .country("MX"))
        #expect(passport.nearest(to: .country("DE")) == .overview && passport.nearest(to: .stamps(4)) == .overview)
        #expect(passport.opensOnEurope(), "20 of 30 lie in Europe")
        #expect(!passport.opensOnEurope(year: 1993), "only the USA that year")
        #expect(passport.machineLines(words: Self.words) == [
            "P<<ALBUMIST<<SEIT<1990<<30<LAENDER<<<<<<<<<<",
            "FRA<AUT<PRT<USA<DNK<JPN<ITA<ISL<ESP<GRC<NLD<",
        ])
    }

    /// Each line of the foot has 44 characters, letters, digits and „<“ alone, whatever the year and the language say.
    @Test(arguments: [ProposalWords(language: .german), ProposalWords(language: .english)])
    func theMachineLinesFit(words: ProposalWords) {
        let passport = Self.passport([Fixture.lisbon, Fixture.porto, Fixture.rome])
        for year in [nil, 2023, 2024, 1999] {
            let lines = passport.machineLines(year: year, words: words)
            #expect(lines.count == 2)
            for line in lines {
                #expect(line.count == 44 && line.allSatisfy { $0 == "<" || $0.isASCII && ($0.isNumber || $0.isUppercase) }, "\(line)")
                #expect(!line.contains("DEU"), "a shared picture has these lines too and never tells the home")
            }
        }
        #expect(passport.machineLines(words: words)[1].hasPrefix("PRT<ITA<<"))
    }
}

/// A stamp hangs on its country alone.
@Suite("The passport's stamps")
struct PassportStampTests {
    @Test func theSameCountryAlwaysGetsTheSameStamp() {
        // Values read once: another build or device must give them again.
        let stamp = PassportStamp(country: "ES")
        #expect(stamp == PassportStamp(country: "es") && stamp == PassportStamp(country: "ES"))
        #expect(PassportStamp(country: "FR") == PassportStamp(form: .circle, ink: .plum, tilt: -8))
    }

    /// Over all countries every form and ink comes up, none much more often than the others, and no stamp sits straight.
    @Test func theStampsAreMixed() {
        let codes = Set(Continent.allCountryCodes)
        #expect(codes.count > 240)
        let stamps = codes.map { PassportStamp(country: $0) }
        for form in PassportStamp.Form.allCases { #expect((25...80).contains(stamps.filter { $0.form == form }.count), "\(form)") }
        for ink in PassportStamp.Ink.allCases { #expect((12...50).contains(stamps.filter { $0.ink == ink }.count), "\(ink)") }
        #expect(stamps.allSatisfy { (4...10).contains(abs($0.tilt)) })
        #expect(stamps.contains { $0.tilt < 0 } && stamps.contains { $0.tilt > 0 })
    }

    /// The page of the stamps with every form at every tilt in every place (A229): none reaches over the edge, into the line at the top or
    /// onto the page's number, and none lies on another. No place asks for the others, so no stamp moves when a new one lands.
    @Test func noStampLiesOnAnotherOrOnThePagesNumber() {
        let tilts = [-10, -9, -7, -4, 4, 6, 9, 10].map(Double.init)
        let stamps = PassportStamp.Form.allCases.flatMap { form in tilts.map { PassportStamp(form: form, ink: .plum, tilt: $0) } }
        struct Box { var left = 999.0, right = -999.0, top = 999.0, bottom = -999.0 }
        var boxes = [Box](repeating: Box(), count: Passport.stampsPerPage)
        for place in boxes.indices {
            for stamp in stamps {
                let spot = stamp.spot(place), size = stamp.turned(), width = size.width * spot.scale, height = size.height * spot.scale
                #expect(spot.scale > 0.75 && spot.scale <= 1, "\(stamp) \(spot): too small to read")
                boxes[place].left = min(boxes[place].left, spot.x - width / 2)
                boxes[place].right = max(boxes[place].right, spot.x + width / 2)
                boxes[place].top = min(boxes[place].top, spot.y - height / 2)
                boxes[place].bottom = max(boxes[place].bottom, spot.y + height / 2)
            }
        }
        for (place, box) in boxes.enumerated() {
            #expect(box.left >= 8 && box.right <= 337 && box.top >= 30 && box.bottom <= 474, "\(place): \(box)")
            // The number of the page stands at the bottom right, from 24 points above the edge.
            if place % 2 == 1 { #expect(box.bottom <= 453, "\(place): \(box)") }
            if place + 2 < boxes.count { #expect(box.bottom < boxes[place + 2].top, "\(place) lies on the one under it") }
            if place % 2 == 0 { #expect(box.right < boxes[place + 1].left + 6, "\(place) lies on the one beside it") }
        }
    }

    /// Turned, a round stamp fills no more, an oval a little more, one with corners the most.
    @Test func aTurnedStampFillsWhatItsFormFills() {
        #expect(PassportStamp(form: .circle, ink: .plum, tilt: 9).turned() == (128, 128))
        let oval = PassportStamp(form: .oval, ink: .plum, tilt: 7).turned(), octagon = PassportStamp(form: .octagon, ink: .plum, tilt: 10).turned()
        #expect((104...107).contains(oval.height) && (148...150).contains(oval.width) && (130...132).contains(octagon.height))
        let ticket = PassportStamp(form: .ticket, ink: .plum, tilt: 9)
        #expect((115...116).contains(ticket.turned().height) && ticket.turned(by: 0) == ticket.size)
    }

    /// Month, year and country stay readable: 4.5 : 1 for every ink on the light page and its bright kind on the dark one.
    @Test(arguments: PassportStamp.Ink.allCases)
    func theInksAreReadable(ink: PassportStamp.Ink) {
        #expect(Self.contrast(ink.light, Self.lightPage) >= 4.5)
        #expect(Self.contrast(ink.dark, Self.darkPage) >= 4.5)
    }

    /// The small print is thinner than its colour says, and the paper's waves run behind it. Apple's audit failed the same three lines of a
    /// country's page at 5.0 : 1 and at 6.4 : 1 (Mac runs 51105347887 and 51209013622), and never the line in ink. Nine to one is above both
    /// and still a shade below the ink, in every setting.
    @Test func theSmallPrintIsReadableAsItIsDrawn() {
        #expect(Self.contrast(PassportPrint.light, Self.lightPage) >= 9)
        #expect(Self.contrast(PassportPrint.dark, Self.darkPage) >= 9)
        for failed: UInt32 in [0x675E51, 0x574F44] { #expect(Self.contrast(failed, Self.lightPage) < 9, "a colour the audit failed") }
        #expect(Self.contrast(0xB9AE9E, Self.darkPage) < 9, "and the one it failed on the dark page")
        #expect(Self.contrast(PassportPrint.light, Self.lightPage) < Self.contrast(0x2B2722, Self.lightPage), "the ink stays the strongest")
        #expect(Self.contrast(PassportPrint.dark, Self.darkPage) < Self.contrast(0xF0E9DD, Self.darkPage))
    }

    /// On a page 483 points high: the words under a country's name (34 points, from 286 on) and a page's number (11 points, 13 above the edge).
    @Test func theWavesEndAboveTheSmallPrint() {
        #expect(PassportPrint.quietBelowOnCountry <= 286 + 34)
        #expect(PassportPrint.quietBelow <= 483 - 13 - 13)
        #expect(PassportPrint.fade > 20, "they fade, they do not break off")
    }

    /// The pages as drawn, with their waves and grain: the darkest of the light ones (the stamps) and the lightest dark one, measured in
    /// the pictures of `ScreenImageTests` (Mac run 51105347887). Plain paper is 0xF7F2E8 and 0x2B2621.
    static let lightPage: UInt32 = 0xE9E4DA
    static let darkPage: UInt32 = 0x322F2A

    static func contrast(_ a: UInt32, _ b: UInt32) -> Double {
        let (high, low) = (max(luminance(a), luminance(b)), min(luminance(a), luminance(b)))
        return (high + 0.05) / (low + 0.05)
    }

    private static func luminance(_ color: UInt32) -> Double {
        let parts = [16, 8, 0].map { shift -> Double in
            let value = Double((color >> UInt32(shift)) & 0xFF) / 255
            return value <= 0.03928 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * parts[0] + 0.7152 * parts[1] + 0.0722 * parts[2]
    }
}
