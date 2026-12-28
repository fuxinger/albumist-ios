import Foundation
import Testing
@testable import AlbumistEngine
@testable import AlbumistCore

/// E30-176 (finding Z670): the diagnostic report says how many photos a minute the image step looks at, on screen and in the
/// background apart and per build, so that builds with and without the right to use the Neural Engine there can be compared.
@Suite("Photos per minute, on screen and in the background")
struct ImageStepPaceTests {
    static func seen(_ seconds: TimeInterval, _ completed: Int, onScreen: Bool = true, analysing: Bool = true,
                     stage: AnalysisPipeline.Stage? = .content) -> BatteryStretchTracker.Observation {
        BatteryUseTests.seen(seconds, analysing: analysing, onScreen: onScreen, stage: stage, completed: completed, BatteryUseTests.device(0.8))
    }

    /// Readings every two seconds, `rate` photos each; returns the second after the last one and its count.
    @discardableResult
    static func work(_ pace: inout ImageStepPace, from start: TimeInterval = 0, completed: Int = 0, steps: Int, rate: Int, onScreen: Bool = true,
                     build: String = "129") -> (TimeInterval, Int) {
        for step in 0...steps {
            pace.observe(seen(start + Double(step) * 2, completed + step * rate, onScreen: onScreen), build: build)
        }
        return (start + Double(steps) * 2, completed + steps * rate)
    }

    @Test func onScreenAndInTheBackgroundApart() throws {
        var pace = ImageStepPace()
        let (time, count) = Self.work(&pace, steps: 31, rate: 100)
        Self.work(&pace, from: time + 1, completed: count + 5, steps: 30, rate: 20, onScreen: false)
        let build = try #require(pace.builds.first)
        // The first step only settles the count; the second around the change of place belongs to neither.
        #expect(build.foreground == .init(photos: 3_000, seconds: 60))
        #expect(build.background == .init(photos: 600, seconds: 60))
        #expect(pace.line == "photos per minute (image step): build 129 on screen 3000 (3000 in 60 s), background 600 (600 in 60 s)")
    }

    @Test func theCountOfTheStepBeforeIsNoWork() {
        var pace = ImageStepPace()
        pace.observe(Self.seen(0, 0, stage: .places), build: "1")
        // The app sets the step before its count: 6,000 places, then the 13,990 photos looked at before.
        pace.observe(Self.seen(1, 6_000), build: "1")
        pace.observe(Self.seen(2, 13_990), build: "1")
        pace.observe(Self.seen(3, 14_000), build: "1")
        #expect(pace.builds.map(\.foreground) == [.init(photos: 10, seconds: 1)])
    }

    @Test func aHeldAppAPauseAnotherStepAndANewRunCountNothing() {
        var pace = ImageStepPace()
        pace.observe(Self.seen(0, 0, onScreen: false), build: "1")
        pace.observe(Self.seen(2, 0, onScreen: false), build: "1")
        pace.observe(Self.seen(13, 500, onScreen: false), build: "1") // iOS held the app
        #expect(pace.builds.isEmpty)
        pace.observe(Self.seen(14, 500, onScreen: false, analysing: false), build: "1") // heat, battery, Pause
        pace.observe(Self.seen(15, 510, onScreen: false), build: "1")
        pace.observe(Self.seen(16, 5, onScreen: false), build: "1")
        pace.observe(Self.seen(17, 0, onScreen: false), build: "1") // a new run counts from the start
        pace.observe(Self.seen(18, 0, onScreen: false, stage: .text), build: "1")
        #expect(pace.builds.isEmpty)
        pace.observe(Self.seen(19, 0, onScreen: false), build: "1")
        pace.pause()
        pace.observe(Self.seen(20, 90, onScreen: false), build: "1")
        #expect(pace.builds.isEmpty)
        pace.observe(Self.seen(21, 90, onScreen: false), build: "1")
        #expect(pace.builds.isEmpty, "the first two readings after a break only settle the count")
        pace.observe(Self.seen(22, 90, onScreen: false), build: "1")
        #expect(pace.builds.map(\.background) == [.init(photos: 0, seconds: 1)], "a second of the step without a photo done is slow work")
    }

    @Test func buildsAreKeptApartAndTheOldestGoes() {
        var pace = ImageStepPace()
        for number in 1...6 { Self.work(&pace, from: Double(number) * 1_000, steps: 11, rate: number * 10, build: "\(number)") }
        #expect(pace.builds.map(\.number) == ["3", "4", "5", "6"])
        // An older build installed again goes on where it was, as the newest.
        Self.work(&pace, from: 9_000, steps: 11, rate: 10, build: "4")
        #expect(pace.builds.map(\.number) == ["3", "5", "6", "4"])
        #expect(pace.line.hasPrefix("photos per minute (image step): build 4 on screen 750 (500 in 40 s), background - (0 in 0 s); build 6 on screen 1800"))
    }

    @Test func littleIsSaidAsLittle() {
        var pace = ImageStepPace()
        #expect(pace.line == "photos per minute (image step): not measured yet")
        Self.work(&pace, steps: 3, rate: 40)
        #expect(pace.line.contains("on screen too little (80 in 4 s)"))
    }

    @Test func whatIsKeptBetweenLaunchesAndADamagedOne() throws {
        var pace = ImageStepPace()
        let (time, count) = Self.work(&pace, steps: 11, rate: 50)
        var again = try JSONDecoder().decode(ImageStepPace.self, from: JSONEncoder().encode(pace))
        #expect(again == pace)
        // The time between the launches is no work, however short it was.
        again.observe(Self.seen(time + 1, count + 40), build: "129")
        #expect(again == pace)
        let damaged = #"{"builds":[{"number":"1","foreground":{"photos":9223372036854775807,"seconds":1e300},"background":{"photos":-5,"seconds":-1}}]}"#
        var odd = try JSONDecoder().decode(ImageStepPace.self, from: Data(damaged.utf8))
        Self.work(&odd, steps: 11, rate: 50, build: "1")
        #expect(odd.builds.first?.foreground.photos == Int.max)
        #expect(odd.line.contains("build 1 on screen"))
        odd.observe(Self.seen(100, Int.min), build: "1")
        odd.observe(Self.seen(101, Int.min), build: "1")
        odd.observe(Self.seen(102, Int.max), build: "1")
        #expect(odd.builds.count == 1)
    }
}
