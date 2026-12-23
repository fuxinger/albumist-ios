import Foundation
import Testing
@testable import AlbumistCore
@testable import AlbumistMap

/// Which trips and photos the album's pages show, and where (`TravelBookPages`).
@Suite("Reisealbum: its pages")
struct TravelBookPagesTests {
    static let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        return calendar
    }()

    /// A trip in `year` with `count` photos three hours apart.
    static func trip(_ name: String, _ year: Int, _ count: Int, aspect: Double = 1.5, moves: Set<Int> = [], every: Double = 10_800,
                     keywords: Set<String> = []) -> TravelBookTrip {
        let start = calendar.date(from: DateComponents(year: year, month: 5, day: 3)) ?? .distantPast
        let photos = (0..<count).map { AssetID("\(name)-\($0)") }
        let looks = photos.enumerated().map { index, photo in
            (photo, PhotoPair.Look(taken: start.addingTimeInterval(Double(index) * every), keywords: keywords, aspect: aspect, beauty: 0.5,
                                   moves: moves.contains(index)))
        }
        return TravelBookTrip(id: AlbumistID(name), title: name, start: start, end: start.addingTimeInterval(600_000), photos: photos,
                              looks: Dictionary(uniqueKeysWithValues: looks))
    }

    static func pages(_ own: TravelBookTrip, _ others: [TravelBookTrip], _ version: TravelBookScore.Version = .long) -> TravelBookPages {
        TravelBookPages(trip: own, others: others, version: version, calendar: calendar)
    }

    @Test("The trip's own page is always the last on the right; before it an even number of pages of the others", arguments: 0...12)
    func anyNumberOfTrips(count: Int) {
        let own = Self.trip("own", 2025, 6), others = (0..<count).map { Self.trip("trip\($0)", 2010 + $0, 1 + $0 % 6) }
        let pages = Self.pages(own, others)
        #expect(pages.right.last?.trip == own.id && pages.left.count == pages.right.count - 1 && pages.leaves <= 3)
        #expect((pages.left + pages.right.dropLast()).allSatisfy { $0.trip != own.id && !$0.prints.isEmpty })
        #expect(count < 2 ? pages.leaves == 1 : pages.leaves >= 2)
        #expect(pages.years == (count == 0 ? 2025...2025 : 2010...2025))
        let shown = (pages.left + pages.right).flatMap(\.prints).map(\.photo)
        #expect(Set(shown).count == shown.count, "a photo twice")
    }

    @Test("One other trip with photos enough fills two pages; with one photo it gets none")
    func oneOther() {
        let own = Self.trip("own", 2025, 6)
        #expect(Self.pages(own, [Self.trip("a", 2023, 5)]).leaves == 2)
        #expect(Self.pages(own, [Self.trip("a", 2023, 1)]).leaves == 1)
    }

    @Test("Other trips come in the order they were made, the same for the same trip, others for another one")
    func order() {
        let others = (0..<20).map { Self.trip("trip\($0)", 2005 + $0, 5) }
        let one = Self.pages(Self.trip("own", 2025, 6), others), again = Self.pages(Self.trip("own", 2025, 6), others.reversed())
        #expect(one == again)
        let trips = zip(one.right, one.left).flatMap { [$0.trip.rawValue, $1.trip.rawValue] }
        let years = trips.compactMap { name in others.firstIndex { $0.id.rawValue == name } }
        #expect(years == years.sorted() && years.count == 4)
        let different = (0..<6).map { Self.pages(Self.trip("other\($0)", 2025, 6), others).right.map(\.trip) }
        #expect(Set(different.map { $0.dropLast().map(\.rawValue) }).count > 1)
    }

    @Test("A trip without a photo to show gets no page, and its own page stays paper with its name")
    func noPhotos() {
        let pages = Self.pages(Self.trip("own", 2025, 0), [Self.trip("a", 2023, 0), Self.trip("b", 2022, 0)])
        #expect(pages.leaves == 1 && pages.right[0].prints.isEmpty && pages.right[0].hasTitle && pages.years == 2022...2025)
    }

    @Test("The trip itself never stands among the others; watched again it is only its own page")
    func ownAndShort() {
        let own = Self.trip("own", 2025, 6), others = [own] + (0..<5).map { Self.trip("trip\($0)", 2015 + $0, 5) }
        #expect(Self.pages(own, others).right.dropLast().allSatisfy { $0.trip != own.id })
        let short = Self.pages(own, others, .short)
        #expect(short.leaves == 1 && short.left.isEmpty && short.right[0].trip == own.id && short.years == 2015...2025)
    }

    @Test("Every photo lies on its page with its white rim, and none covers much of another", arguments: [0.46, 0.75, 1, 1.33, 1.78, 4.2], 1...5)
    func onThePage(aspect: Double, count: Int) {
        let pages = Self.pages(Self.trip("own", 2025, count, aspect: aspect), [Self.trip("a", 2020, count, aspect: aspect), Self.trip("b", 2021, 5)])
        for page in pages.right + pages.left {
            for print in page.prints {
                let wide = (print.width * abs(cos(print.turn)) + print.height * abs(sin(print.turn))) / 2 + TravelBookPage.rim
                let tall = (print.height * abs(cos(print.turn)) + print.width * abs(sin(print.turn))) / 2 + TravelBookPage.rim
                #expect(print.x - wide > 20 && print.x + wide < TravelBookPage.width - 20 && print.y + tall < TravelBookPage.height - 20)
                #expect(print.y - tall > (page.hasTitle ? 330 : 20), "\(page.prints.count) photos, over the title")
                let window = TravelBookPages.window(photo: aspect, place: print.width / print.height)
                #expect(window.left >= 0 && window.top >= 0 && window.left + window.width <= 1.000_1 && window.top + window.height <= 1.000_1)
            }
        }
    }

    @Test("A photo that moves comes first and lives, one on a page with a title, two at most on the other")
    func living() {
        let pages = Self.pages(Self.trip("own", 2025, 8, moves: [2, 4, 5]), [Self.trip("a", 2020, 5, moves: [0, 1, 2, 3, 4])])
        for page in pages.right + pages.left { #expect(page.prints.filter(\.lives).count == (page.hasTitle ? 1 : 2)) }
        #expect(pages.right.last?.prints.first(where: \.lives)?.photo == AssetID("own-2"))
        #expect((pages.right + pages.left).allSatisfy { page in page.prints.filter(\.lives).allSatisfy(\.moves) })
        // Where nothing moves by itself, the best one comes nearer; that is all.
        let still = Self.pages(Self.trip("own", 2025, 5), [Self.trip("a", 2020, 6)])
        for page in still.right + still.left {
            #expect(page.prints.filter(\.lives).map(\.photo.rawValue) == [page.prints.map(\.photo.rawValue).min()] && !page.prints.contains(where: \.moves))
        }
    }

    @Test("Of photos taken one right after the other only one is on the pages")
    func noTwins() {
        #expect(TravelBookPages.chosen(Self.trip("own", 2025, 20, every: 20), most: 5).count <= 4)
        #expect(TravelBookPages.chosen(Self.trip("own", 2025, 20, every: 600, keywords: ["beach", "sea"]), most: 3) == [0, 4, 8].map { AssetID("own-\($0)") })
        #expect(TravelBookPages.chosen(Self.trip("own", 2025, 20), most: 5).count == 5)
    }
}
