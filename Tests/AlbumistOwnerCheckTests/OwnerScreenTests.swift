import Foundation
import Testing
import AlbumistCore
@testable import AlbumistOwnerCheck

/// What the big self-test says of the pages it opened on the iPhone (A228, third part): each fault planted once, and nothing on a good one.
/// That the pages open and are measured is a Mac's to show (`OwnerScreensTests`).
struct OwnerScreenTests {
    typealias Screen = OwnerScreen

    static func good(_ page: Screen.Page = .albums, thing: String? = nil, place: Int = 1) -> Screen {
        let covers = Screen.Covers(asked: 9, sharp: 9, slowest: 240)
        let opening = Screen.Opening(shown: 90, ready: 620, stand: 130, standAt: 210, covers: covers, scroll: OwnerFrames(ticks(300)), screens: 3.4,
                                     memoryLeft: 2_100)
        return .init(stop: .init(page: page, thing: thing, place: place), opened: OwnerCheckWorld.made, build: "1.0 (131)", seconds: 14, opening: opening,
                     readings: Screen.Look.allCases.map { .init(look: $0, screens: 4, isWhole: true, texts: 60, cuts: [], covers: covers) })
    }

    /// `count` pictures at 120 a second; those in `late` came that many seconds later than due.
    static func ticks(_ count: Int, late: [Int: Double] = [:]) -> [OwnerFrames.Tick] {
        var at = 0.0
        return (0..<count).map { index in
            at += 1 / 120 + (late[index] ?? 0)
            return .init(at: at, due: at + 1 / 120)
        }
    }

    static func rules(_ change: (inout Screen) -> Void) -> [Screen.Rule] {
        var screen = good()
        change(&screen)
        return screen.faults.map(\.rule)
    }

    // MARK: The rules

    @Test func aGoodPageHasNoFault() {
        #expect(Self.good().faults.isEmpty && !Self.good().isFaulty)
        #expect(Self.rules { ($0.opening.scroll, $0.opening.memoryLeft, $0.opening.covers) = (nil, nil, .init()) }.isEmpty)
    }

    @Test func eachPlantedFaultIsFound() {
        #expect(Self.rules { ($0.opening.shown, $0.opening.ready) = (nil, nil) } == [.empty])
        #expect(Self.rules { ($0.opening.ready, $0.opening.covers.silent) = (nil, 2) } == [.loading])
        #expect(Self.rules { $0.opening.stand = 999 }.isEmpty && Self.rules { $0.opening.stand = 1_000 } == [.stands])
        #expect(Self.rules { $0.opening.scroll = OwnerFrames(Self.ticks(300, late: [150: 0.3])) } == [.frames])
        #expect(Self.rules { $0.opening.scroll = OwnerFrames(Self.ticks(300, late: Dictionary(uniqueKeysWithValues: (1..<9).map { ($0 * 30, 0.02) }))) }
                == [.frames], "eight short ones in two and a half seconds")
        #expect(Self.rules { $0.opening.memoryLeft = 120 } == [.memory])
        #expect(Self.rules { $0.readings[1].covers.noneSharp = 1 } == [.covers])
        #expect(Self.rules { $0.opening.covers.slowest = 4_200 } == [.late])
        let cut = Screen.Cut(lines: 1, letters: 18, width: 160, lineHeight: 20, screen: 2)
        #expect(Self.rules { $0.readings[0].cuts = [cut] } == [.cut] && Self.rules { $0.readings[1].cuts = [cut] } == [.cutLargest])
        #expect(Screen.Rule.allCases.filter(\.isFault) == [.empty, .loading, .stands, .frames, .memory])
        var screen = Self.good()
        screen.readings[0].cuts = [cut]
        #expect(!screen.isFaulty && screen.faults.map(\.words) == ["1: screen 2, 1 lines of 160 pt, 20 pt high"])
    }

    // MARK: The pictures

    @Test func latePicturesAreCounted() {
        let calm = OwnerFrames(Self.ticks(241))
        #expect(calm.pictures == 240 && calm.seconds == 2 && calm.hitches == 0 && calm.lost == 0 && calm.longest == 8)
        let late = OwnerFrames(Self.ticks(241, late: [120: 0.1]))
        #expect(late.hitches == 1 && late.longest == 108 && late.longestAt == 1_100 && abs(late.lost - 47.6) < 0.2, "\(late)")
        // Half a picture late is no hitch, and a screen that shows sixty a second is not late.
        #expect(OwnerFrames(Self.ticks(241, late: [120: 0.003])).hitches == 0)
        let sixty = (0..<120).map { OwnerFrames.Tick(at: Double($0) / 60, due: Double($0 + 1) / 60) }
        #expect(OwnerFrames(sixty).lost == 0 && OwnerFrames(sixty).hitches == 0)
        #expect(OwnerFrames([]) == .init() && OwnerFrames(Array(sixty.prefix(1))) == .init())
    }

    // MARK: The report

    @Test func theReportHasThePages() async throws {
        let world = try await OwnerReportTests.decided.value
        let trips = try #require(try await world.pipeline.latestProposals()).proposals.filter { $0.kind == .trip }
        let first = try #require(trips.first)
        var bad = Self.good(.trip, thing: first.id.rawValue), album = Self.good(.album, thing: "album-of-his", place: 3)
        bad.opening.stand = 2_300
        album.readings[0].cuts = [.init(lines: 1, letters: 18, width: 160, lineHeight: 20, screen: 1)]
        var surroundings = world.surroundings()
        surroundings.screens = [album, Self.good(.trip, thing: "trip-gone", place: 2), bad, Self.good(.start)]
        let report = try await world.work.run(surroundings, made: OwnerCheckWorld.made)
        let screens = try #require(report.screens), json = try #require(String(bytes: try report.encoded(), encoding: .utf8))
        #expect(screens.map(\.page) == [.start, .trip, .trip, .album] && screens.last?.number == 3 && screens[1].number != nil && screens[2].number == nil)
        for secret in OwnerCheckWorld.secrets + [first.id.rawValue, "trip-gone", "album-of-his"] {
            #expect(!json.localizedCaseInsensitiveContains(secret), "\(secret)")
        }
        let checks = report.checks.filter { $0.code.hasPrefix("B") }
        #expect(checks.map(\.code) == Screen.Rule.allCases.map(\.rawValue) && checks.allSatisfy { $0.tried == "4 pages" })
        let stands = try #require(checks.first { $0.code == Screen.Rule.stands.rawValue }), number = try #require(screens[1].number)
        #expect(stands.count == 1 && stands.suggestions == [number] && stands.how == ["trip \(number): 2300 ms, at 210 ms"])
        #expect(checks.first { $0.code == Screen.Rule.cut.rawValue }?.how == ["album 3: 1: screen 1, 1 lines of 160 pt, 20 pt high"])
        #expect(checks.first { $0.code == Screen.Rule.cut.rawValue }?.suggestions.isEmpty == true, "an album's place is no suggestion's number")
        #expect(try OwnerReport.decoded(report.encoded()).screens == screens)
    }

    @Test func withoutAPageTheReportSaysNothing() async throws {
        let report = try await OwnerReportTests.report.value
        #expect(report.screens == nil && !report.checks.contains { $0.code.hasPrefix("B") })
    }

    @Test func aStoppedTimeGoesOnWithWhatIsLeft() {
        let plan = [Screen.Stop(page: .start), .init(page: .trip, thing: "a"), .init(page: .trip, thing: "b", place: 2)].map(\.id)
        var kept = OwnerKept<Screen>(build: "131")
        kept.keep(Self.good(.trip, thing: "a"))
        #expect(plan == ["start", "trip a", "trip b"] && kept.left(of: plan) == ["start", "trip b"])
        #expect(kept.counts(of: plan) == (1, 0) && kept.seconds(for: 2, usual: 20, between: 1) == 30)
    }
}
