import Foundation
import Testing
@testable import AlbumistCore
@testable import AlbumistMap
@testable import AlbumistSunWidget

/// Which scenes of the sun widget are made for the days to come, and from what (A254, E30-203).
@Suite("Sun widget: what is made for the days to come")
struct SunWidgetSupplyTests {
    typealias Source = SunWidgetSupply.Source

    static func supply(trips: Int = 5, photos: Int = 3, landscapes: [String] = ["hills", "sea"], notes: SunWidgetNotes = .init(),
                       days: [SunWidgetSize: [SunWidgetPlan.Scene?]] = [.large: [nil, nil, nil], .medium: [nil], .small: [nil, nil]]) -> SunWidgetSupply {
        SunWidgetSupply(choice: SunWidgetChoice(SunWidgetChoiceTests.library(trips, photos)), landscapes: landscapes, today: SunWidgetChoiceTests.today,
                        notes: notes, days: days)
    }

    static func scene(_ source: Source, _ size: SunWidgetSize, _ day: Int) -> SunWidgetPlan.Scene {
        var scene = SunWidgetTimelineTests.scene("\(size.rawValue)-\(day)")
        scene.source = source.name
        return scene
    }

    struct Run {
        var asked: [String] = [], shown: [Int] = [], isDone = false
    }

    /// Makes all it is asked for, but for what `refuses` says; the calls in their order, and how many scenes there were each time something
    /// could be shown.
    static func run(_ supply: inout SunWidgetSupply,
                    refuses: (Source, SunWidgetSize) -> SunWidgetSupply.Outcome? = { _, _ in nil }) async -> Run {
        var run = Run()
        run.isDone = await supply.fill { source, size, day in
            run.asked.append("\(size.rawValue) \(day) \(source.name)")
            return refuses(source, size) ?? .made(scene(source, size, day))
        } isUsable: { run.shown.append($0.days.values.joined().count { $0 != nil }) }
        return run
    }

    @Test("Today comes first in every size, then day after day; the small one never gets a photo")
    func order() async {
        var supply = Self.supply()
        let run = await Self.run(&supply)
        #expect(run.asked.map { $0.split(separator: " ").prefix(2).joined(separator: " ") }
                == ["large 0", "medium 0", "small 0", "large 1", "small 1", "large 2"])
        #expect(run.shown == [3, 6] && run.isDone && supply.notes.made == 6 && supply.notes.photos == 15 && supply.notes.trips == 5)
        #expect(Set(supply.scenes[.small]?.map(\.source) ?? []) == ["hills", "sea"])
        #expect(supply.scenes[.large]?.allSatisfy { $0.source.contains("-") } == true)
        #expect(Set(supply.scenes[.large]?.map(\.source) ?? []).count == 3)
    }

    @Test("What is there stays, and nothing is made twice")
    func kept() async {
        let kept = Self.scene(.landscape("kept"), .large, 1)
        var supply = Self.supply(days: [.large: [nil, kept, nil]])
        #expect(await Self.run(&supply).asked.count == 2)
        #expect(supply.scenes[.large]?[1] == kept)
        #expect(await Self.run(&supply).asked.isEmpty)
    }

    @Test("A photo without room for the sun is never tried again in that size, one that is only in iCloud is")
    func refused() async {
        var supply = Self.supply(days: [.large: [nil]])
        let first = SunWidgetChoiceTests.library(5, 3).count
        let run = await Self.run(&supply) { source, _ in if case .photo = source { .noRoom } else { nil } }
        #expect(run.asked.count == first + 1 && supply.scenes[.large]?.first?.source == "hills" || supply.scenes[.large]?.first?.source == "sea")
        var again = Self.supply(notes: supply.notes, days: [.large: [nil], .medium: [nil]])
        let later = await Self.run(&again)
        #expect(later.asked.count == 2 && later.asked[0].hasPrefix("large 0 ") && !later.asked[0].contains("-") && later.asked[1].contains("-"))
        var cloud = Self.supply(days: [.large: [nil]])
        _ = await Self.run(&cloud) { source, _ in if case .photo = source { .notHere } else { nil } }
        #expect(cloud.notes.notHere == first && !cloud.notes.hasNoRoom("0-0", .large))
    }

    @Test("Stopped, it keeps what it has; the day without a scene borrows one")
    func stopped() async {
        var supply = Self.supply(days: [.large: [nil, nil, nil]]), calls = 0
        let isDone = await supply.fill { source, size, day in
            calls += 1
            return calls > 1 ? .stopped : .made(Self.scene(source, size, day))
        } isUsable: { _ in }
        #expect(!isDone && calls == 2 && supply.scenes[.large]?.map(\.name) == ["large-0", "large-0", "large-0"])
    }

    @Test("The next day it goes on where it was; what may not show any more goes, and a trip's new name comes along")
    func goesOn() {
        typealias Days = SunWidgetTimelineTests
        func from(_ day: Int, inUse: Set<SunWidgetSize> = [.large, .small], trips: Int = 5, title: String? = "Italien") -> SunWidgetSupply {
            SunWidgetSupply(from: Days.plan, at: Days.at(9, day: day), today: SunWidgetChoiceTests.today, inUse: inUse, ahead: 2,
                            choice: SunWidgetChoice(SunWidgetChoiceTests.library(trips, 1)), landscapes: ["photo-d"], notes: .init(), calendar: Days.calendar) {
                guard let title, let old = $0.trip else { return nil }
                return .init(id: old.id, firstDay: old.firstDay + 1, title: title, month: .distantPast)
            }
        }
        func names(_ supply: SunWidgetSupply) -> [[String?]] { [SunWidgetSize.large, .medium, .small].map { supply.days[$0]?.map { $0?.name } ?? [] } }
        // The small one's scene of these tests has a trip: a photo, which has no business there.
        #expect(names(from(29)) == [["a", "b"], ["c"], [nil, nil]] && names(from(30)) == [["b", nil], ["c"], [nil, nil]])
        #expect(names(from(29, inUse: [])) == [["a"], ["c"], [nil]] && names(from(29, title: nil)) == [[nil, nil], [nil], [nil, nil]])
        let trip = from(29).days[.large]?[0]?.trip
        #expect(trip?.title == "Italien" && trip?.firstDay == 20_001 && trip?.month == Days.at(12), "The month is the photo's own.")
        // A landscape of the app stays in the small one, and in the others only while there are no photos.
        var plan = Days.plan
        plan.scenes = plan.scenes.mapValues { $0.map { .init(name: $0.name, source: "hills", trip: nil, pictures: $0.pictures) } }
        for (trips, large) in [(5, [nil, nil]), (0, ["a", "b"])] as [(Int, [String?])] {
            let supply = SunWidgetSupply(from: plan, at: Days.at(9), today: 0, inUse: [.large, .small], ahead: 2,
                                         choice: SunWidgetChoice(SunWidgetChoiceTests.library(trips, 1)), landscapes: ["hills"], notes: .init(),
                                         calendar: Days.calendar) { _ in nil }
            #expect(names(supply)[0] == large && names(supply)[2] == ["d", nil])
        }
        let first = SunWidgetSupply(from: nil, at: Days.at(9), today: 0, inUse: [.large], ahead: 7, choice: SunWidgetChoice([]), landscapes: [], notes: .init(),
                                    calendar: Days.calendar) { _ in nil }
        #expect(names(first).map(\.count) == [7, 1, 1] && names(first).joined().allSatisfy { $0 == nil })
    }

    @Test("Without trips and without landscapes there is simply nothing")
    func nothing() async {
        var supply = Self.supply(trips: 0, landscapes: [])
        let run = await Self.run(&supply)
        #expect(run.asked.isEmpty && run.isDone && supply.scenes.isEmpty)
        var landscapes = Self.supply(trips: 0)
        _ = await Self.run(&landscapes)
        #expect(landscapes.scenes[.large]?.count == 3 && landscapes.scenes[.large]?.allSatisfy { ["hills", "sea"].contains($0.source) } == true)
    }

    @Test("The report names numbers only")
    func line() {
        var notes = SunWidgetNotes()
        #expect(notes.line(days: [:], bytes: 0) == "sun widget pictures: none, 0.0 MB; photos that suit 0 of 0 trips, no room 0, not on the iPhone 0; made 0")
        (notes.photos, notes.trips, notes.made) = (140, 12, 9)
        notes.noRoom("a", .large)
        notes.took(3)
        notes.took(2)
        #expect(notes.line(days: [.large: 7, .small: 1], bytes: 24_100_000)
                == "sun widget pictures: small 1 days, large 7 days, 24.1 MB; photos that suit 140 of 12 trips, no room large 1, not on the iPhone 0; "
                + "made 9, the last in 2.0 s, at most 3.0 s")
        #expect((try? JSONDecoder().decode(SunWidgetNotes.self, from: JSONEncoder().encode(notes))) == notes)
    }
}
