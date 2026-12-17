import Foundation
import Testing
@testable import AlbumistCore

/// Fuchs' hidden switch „Entwurf (Test)“ (17.12.2026: „Ja nur Reisen und Reise seiten von beiden“): today's design stays
/// the standard and anything unknown is today's; draft A puts the big trip, the other trips and then "Deine Welt" (E30-71,
/// M2); draft B keeps every trip for the book's chapters, one per year (`TripBook`), and lays out a day's photos
/// (`DayPhotoLayout`). Today's page is unchanged (`StartPageTests`).
@Suite("Design drafts")
struct DesignDraftTests {
    typealias Page = StartPageTests

    static func page(_ proposals: [AlbumProposal], draft: DesignDraft, analysedOnce: Bool = true,
                     facts: [AlbumistID: StartPage.TripFacts]? = nil, offering: Bool = false,
                     complete: [AlbumProposal] = []) -> StartPage {
        StartPage.make(.init(proposals: proposals, open: Set(proposals.map(\.id)).subtracting(complete.map(\.id)),
                             complete: Set(complete.map(\.id)), areas: Page.areas, analysedOnce: analysedOnce,
                             tripFacts: facts, offering: offering, draft: draft))
    }

    @Test func theSwitchReadsOnlyWhatItKnows() {
        #expect(DesignDraft(stored: nil) == .today)
        #expect(DesignDraft(stored: "a") == .a)
        #expect(DesignDraft(stored: "b") == .b)
        #expect(DesignDraft(stored: "c") == .today)
        #expect(DesignDraft(stored: "") == .today)
        #expect(DesignDraft(arguments: ["app", "-AlbumistUITestDesignDraft", "B"], flag: "-AlbumistUITestDesignDraft") == .b)
        #expect(DesignDraft(arguments: ["app", "-AlbumistUITestDesignDraft"], flag: "-AlbumistUITestDesignDraft") == .today)
        #expect(DesignDraft(arguments: ["app"], flag: "-AlbumistUITestDesignDraft") == .today)
        #expect(!DesignDraft.today.worldBelowTrips && DesignDraft.a.worldBelowTrips && DesignDraft.b.worldBelowTrips)
        #expect(DesignDraft.b.keepsEveryTrip && !DesignDraft.a.keepsEveryTrip && !DesignDraft.today.keepsEveryTrip)
    }

    /// Today's page as before: "Deine Welt" first, the big trip one of the shelf's, no trips kept for a book.
    @Test func todayKeepsItsOrder() {
        let all = [Page.rome, Page.kyoto, Page.split, Page.italy]
        let page = Self.page(all, draft: .today, facts: Page.facts(all))
        #expect(Page.names(page) == ["world", "hero", "shelf", "suggestions", "row.places", "allSuggestions"])
        #expect(page.shelf?.trips.contains(Page.kyoto.id) == true)
        #expect(page.everyTrip.isEmpty)
    }

    /// Draft A: the big trip, the other trips newest first without it (M2), then "Deine Welt" (E30-71); "Alle anzeigen"
    /// counts every trip. The offer's trip leaves the shelf too.
    @Test func draftAPutsTheWorldUnderTheOtherTrips() {
        let all = [Page.rome, Page.kyoto, Page.split, Page.italy]
        let newest = Self.page(all, draft: .a, facts: Page.facts(all))
        #expect(Page.names(newest) == ["hero", "shelf", "world", "suggestions", "row.places", "allSuggestions"])
        #expect(newest.hero == TravelHero(trip: Page.kyoto.id, reason: .newest))
        #expect(newest.shelf?.trips == [Page.split.id, Page.rome.id])
        #expect(newest.shelf?.showsAll == true)
        let offer = Self.page(all, draft: .a, facts: Page.facts(all, favorites: [Page.rome.id: 4]), offering: true)
        #expect(offer.hero == TravelHero(trip: Page.rome.id, reason: .mostFavorites))
        #expect(offer.shelf?.trips == [Page.kyoto.id, Page.split.id])
        // One trip: the big one alone, no shelf under it; "Deine Welt" still under the trips.
        let one = Self.page([Page.kyoto, Page.italy], draft: .a, facts: Page.facts([Page.kyoto]))
        #expect(Page.names(one) == ["hero", "world", "suggestions", "row.places", "allSuggestions"])
        #expect(one.everyTrip.isEmpty)
    }

    /// Draft A takes the big trip off the shelf, yet while it is open the page never says "Alles erledigt" beside it, as
    /// today's never does (second check of 97ee23f, M1); with every trip made both say it.
    @Test func draftANeverSaysAllDoneBesideAnOpenBigTrip() {
        let trips = [Page.kyoto, Page.rome]
        for draft in [DesignDraft.today, .a] {
            let one = Self.page([Page.kyoto], draft: draft, facts: Page.facts([Page.kyoto]))
            #expect(one.hero?.trip == Page.kyoto.id)
            #expect(!Page.names(one).contains("caughtUp"), "\(draft): \(Page.names(one))")
            let newestOpen = Self.page(trips, draft: draft, facts: Page.facts(trips), complete: [Page.rome])
            #expect(newestOpen.hero?.trip == Page.kyoto.id)
            #expect(!Page.names(newestOpen).contains("caughtUp"), "\(draft): \(Page.names(newestOpen))")
            let allMade = Self.page(trips, draft: draft, facts: Page.facts(trips), complete: trips)
            #expect(Page.names(allMade).contains("caughtUp"), "\(draft): \(Page.names(allMade))")
        }
    }

    /// Draft B: every trip of the page for the book, past the shelf's limit of ten, made ones too; the order as draft A.
    /// While the first analysis runs no book yet ("Schon gefunden" stays).
    @Test func draftBKeepsEveryTripForTheBook() {
        let trips = (0..<14).map { Page.trip("Reise \($0)", daysAgo: Double(10 + $0 * 40)) }
        let page = Self.page(trips + [Page.italy], draft: .b, facts: Page.facts(trips), complete: [trips[3]])
        #expect(Page.names(page) == ["hero", "shelf", "world", "suggestions", "row.places", "allSuggestions"])
        #expect(page.shelf?.trips.count == StartPage.rowLimit)
        #expect(page.everyTrip == trips.map(\.id), "newest first, the one with its album in Photos too")
        let finding = Self.page(trips, draft: .b, analysedOnce: false)
        #expect(finding.everyTrip.isEmpty)
        #expect(finding.shelf?.finding == true)
    }

    // MARK: The book

    static let berlin = TimeZone(identifier: "Europe/Berlin") ?? .gmt

    static var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = berlin
        return calendar
    }

    /// A trip from `day`.`month`.`year` 10:00 for `days` days on Berlin's wall clock.
    static func trip(_ name: String, _ year: Int, _ month: Int, _ day: Int, days: Int) -> TripBook.Trip {
        let start = calendar.date(from: DateComponents(year: year, month: month, day: day, hour: 10)) ?? .distantPast
        let end = calendar.date(byAdding: .day, value: days - 1, to: start)?.addingTimeInterval(3_600) ?? start
        return TripBook.Trip(id: AlbumistID(name), start: start, end: end)
    }

    @Test func theBookHasOneChapterPerYearNewestFirst() {
        let trips = [Self.trip("roma", 2024, 10, 3, days: 3), Self.trip("lisboa", 2025, 5, 1, days: 9),
                     Self.trip("oslo", 2025, 12, 30, days: 4), Self.trip("kyoto", 2025, 3, 2, days: 1),
                     Self.trip("split", 2022, 8, 10, days: 7), Self.trip("bergen", 2025, 7, 7, days: 2)]
        let book = TripBook.make(trips, calendar: Self.calendar)
        #expect(book.chapters.map(\.year) == [2025, 2024, 2022])
        #expect(book.chapters[0].trips.map(\.rawValue) == ["oslo", "bergen", "lisboa", "kyoto"], "newest first")
        #expect(book.chapters[0].days == 4 + 2 + 9 + 1, "a trip over the new year counts in the year it began")
        #expect(book.largeTrips.map(\.rawValue) == ["oslo", "bergen", "lisboa"])
        #expect(book.hasMoreInNewestYear)
        #expect(book.earlierYears.map(\.year) == [2024, 2022])
        #expect(TripBook.make([], calendar: Self.calendar).chapters.isEmpty)
        let three = TripBook.make(Array(trips.prefix(3)), calendar: Self.calendar)
        #expect(!three.hasMoreInNewestYear, "two trips in 2025: no row for more")
    }

    /// A trip's days run from its first to its last on the wall clock, at least one: an evening flight home still counts.
    @Test func aTripCountsItsDaysOnTheWallClock() {
        let start = Self.calendar.date(from: DateComponents(year: 2025, month: 6, day: 1, hour: 23)) ?? .distantPast
        let overnight = TripBook.Trip(id: AlbumistID("a"), start: start, end: start.addingTimeInterval(2 * 3_600))
        #expect(TripBook.days(overnight, zone: Self.berlin) == 2)
        let instant = TripBook.Trip(id: AlbumistID("b"), start: start, end: start)
        #expect(TripBook.days(instant, zone: Self.berlin) == 1)
    }

    // MARK: A day of the trip's page

    static func ids(_ count: Int) -> [AssetID] { (0..<count).map { AssetID("p\($0)") } }

    @Test func aDayShowsFivePhotosAndNeverOneAloneInHalfARow() {
        let six = DayPhotoLayout.make(Self.ids(6), avoiding: [])
        #expect(six.lead == AssetID("p0"))
        #expect(six.pairs == Self.ids(5).suffix(4).map { $0 })
        #expect(six.wide == nil && six.offersAll && six.rest.isEmpty)
        let four = DayPhotoLayout.make(Self.ids(4), avoiding: [])
        #expect(four.pairs == [AssetID("p1"), AssetID("p2")] && four.wide == AssetID("p3") && !four.offersAll)
        let one = DayPhotoLayout.make(Self.ids(1), avoiding: [])
        #expect(one.lead == AssetID("p0") && one.pairs.isEmpty && one.wide == nil && one.ordered == Self.ids(1))
        let none = DayPhotoLayout.make([], avoiding: [])
        #expect(none.lead == nil && none.ordered.isEmpty && !none.offersAll)
    }

    /// The day begins with another photo than the collage's at the top where it has one; "Alle N Fotos ansehen" shows
    /// every other photo of the day, each once.
    @Test func aDayAvoidsTheCollageAndShowsAllOnRequest() {
        let ids = Self.ids(9)
        let avoiding = DayPhotoLayout.make(ids, avoiding: [AssetID("p0"), AssetID("p1")])
        #expect(avoiding.lead == AssetID("p2"))
        let all = DayPhotoLayout.make(ids, avoiding: [AssetID("p0")], all: true)
        #expect(all.ordered.count == 9 && Set(all.ordered) == Set(ids))
        #expect(!all.offersAll)
        let onlyCollage = DayPhotoLayout.make([AssetID("p0")], avoiding: [AssetID("p0")])
        #expect(onlyCollage.lead == AssetID("p0"))
    }

    /// "Tag 3" is the trip's third day, also where the day between has no photos; photos without a date have no number.
    @Test func aDayKeepsItsPlaceInTheTrip() {
        #expect(TripBook.dayNumbers([9_000, 9_002, 9_004, nil]) == [1, 3, 5, nil])
        #expect(TripBook.dayNumbers([9_001]) == [1])
        #expect(TripBook.dayNumbers([nil]) == [nil])
        #expect(TripBook.dayNumbers([]).isEmpty)
    }
}
