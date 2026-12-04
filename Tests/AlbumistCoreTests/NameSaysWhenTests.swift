import Foundation
import Testing
@testable import AlbumistCore
import AlbumistTestSupport

/// A trip's name that already says when it was: the line under it says the month once, in the map's list "Deine
/// Reisen" and under the big trip of the start page (Fuchs' iPhone, 4.12.2026: a name with its month and year over
/// that month and year). S-37 had caught only a name holding the line's words exactly; a name over two months
/// ("Juli–August 2025") still stood over "Juli – August 2025". The gap: no test fed the titles the app makes.
@Suite("A trip's name that says when")
struct NameSaysWhenTests {
    /// Every period an album title can carry (`DateRangeFormatter.period`, German and English, plain and precise) counts
    /// as said for the months it covers, so no title form the app makes shows its month twice.
    /// A trip's first and last day and the months they span.
    struct Span {
        var start: String
        var end: String
        var months: [(year: Int, month: Int)]
    }

    @Test(arguments: [TitleLanguage.german, .english])
    func everyTitleTheAppMakesSaysItsMonths(_ language: TitleLanguage) {
        let formatter = DateRangeFormatter(language: language, timeZone: Fixture.utc)
        let trips = [
            Span(start: "2026-04-03", end: "2026-04-14", months: [(2026, 4)]),
            Span(start: "2025-07-28", end: "2025-08-03", months: [(2025, 7), (2025, 8)]),
            Span(start: "2024-12-28", end: "2025-01-04", months: [(2024, 12), (2025, 1)]),
            Span(start: "2025-03-01", end: "2025-03-02", months: [(2025, 3)]),
            Span(start: "2026-06-30", end: "2026-07-02", months: [(2026, 6), (2026, 7)]),
        ]
        for trip in trips {
            for precise in [false, true] {
                let period = formatter.period(start: Fixture.date(trip.start), end: Fixture.date(trip.end), precise: precise)
                let title = "Lissabon, \(period)"
                #expect(NameSaysWhen.check(title, months: trip.months), "\(title) for \(trip.months)")
            }
        }
    }

    @Test func aNameSaysWhenWithItsMonthAndYear() {
        #expect(NameSaysWhen.check("Kyoto, Oktober 2024", months: [(2024, 10)]))
        #expect(NameSaysWhen.check("Kyoto, October 2024", months: [(2024, 10)]))
        #expect(NameSaysWhen.check("Kopenhagen, Juni–Juli 2026", months: [(2026, 6), (2026, 7)]))
        #expect(NameSaysWhen.check("Silvester in Wien, Dezember 2024 – Januar 2025", months: [(2024, 12), (2025, 1)]))
        #expect(NameSaysWhen.check("Rom, 3.–5. Mai 2025", months: [(2025, 5)]))
        #expect(NameSaysWhen.check("Sylt, MÄRZ 2026", months: [(2026, 3)]), "any case, with or without its umlaut")
        #expect(NameSaysWhen.check("Sylt, Marz 2026", months: [(2026, 3)]))
        // A trip into the next month whose name names its first month.
        #expect(NameSaysWhen.check("Porto, April 2025", months: [(2025, 4), (2025, 5)]))
    }

    @Test func aNameWithoutItsMonthDoesNot() {
        #expect(!NameSaysWhen.check("Hochzeit Anna", months: [(2025, 5)]))
        #expect(!NameSaysWhen.check("Japan 2024", months: [(2024, 10)]), "the year alone")
        #expect(!NameSaysWhen.check("Rom · 12.05.–19.05.2024", months: [(2024, 5)]), "a date in digits says no month by name")
        #expect(!NameSaysWhen.check("Mailand 2025", months: [(2025, 5)]), "\"Mai\" in \"Mailand\" is no word of its own")
        #expect(!NameSaysWhen.check("Lissabon, Juni 2026", months: [(2026, 7)]), "another month")
        #expect(!NameSaysWhen.check("Lissabon, Juli 2025", months: [(2026, 7)]), "another year")
        #expect(!NameSaysWhen.check("Juli", months: [(2026, 7)]), "a month without its year")
        #expect(!NameSaysWhen.check("Lissabon, Juli 2026", months: []), "no months")
        #expect(!NameSaysWhen.check("Lissabon, Juli 2026", months: [(2026, 13)]), "a month out of range")
    }

    @Test func aTripsMonthsRunFromItsFirstToItsLast() {
        func pairs(_ months: [(year: Int, month: Int)]) -> [[Int]] { months.map { [$0.year, $0.month] } }
        #expect(pairs(NameSaysWhen.months(from: (2026, 9), to: (2026, 9))) == [[2026, 9]])
        #expect(pairs(NameSaysWhen.months(from: (2024, 11), to: (2025, 2))) == [[2024, 11], [2024, 12], [2025, 1], [2025, 2]])
        #expect(NameSaysWhen.months(from: (2026, 9), to: (2026, 8)).isEmpty, "the end before the start")
        #expect(NameSaysWhen.months(from: (2026, 0), to: (2026, 8)).isEmpty, "a month out of range")
        #expect(NameSaysWhen.months(from: (2000, 1), to: (2026, 1)).count == 36, "at most 36")
    }
}
