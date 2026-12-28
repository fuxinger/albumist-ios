import SwiftUI
import Testing
import UIKit
import AlbumistCore
import AlbumistEngine
@testable import Albumist

/// „Deine Zeitreise“ (A195) as it runs: when the flight begins, when it goes by itself and who is told. Where everything stands at which
/// time is in the core and tested on Linux (`JourneyFlightTests`, `JourneyScreenTests`).
@Suite("Time journey")
@MainActor
struct TimeJourneyTests {
    /// Drawn pictures: no photo in the public repository.
    static func picture(_ id: AssetID, _ size: CGSize) -> CoverFetch {
        let number = Int(id.rawValue.filter(\.isNumber)) ?? 0, hue = CGFloat(number * 37 % 100) / 100
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let image = UIGraphicsImageRenderer(size: size, format: format).image { context in
            UIColor(hue: hue, saturation: 0.35, brightness: 0.85, alpha: 1).setFill()
            context.fill(CGRect(origin: .zero, size: size))
            UIColor(hue: hue, saturation: 0.6, brightness: 0.45, alpha: 1).setFill()
            context.fill(CGRect(x: 0, y: size.height * 0.62, width: size.width, height: size.height * 0.38))
            UIColor(white: 1, alpha: 0.9).setFill()
            context.cgContext.fillEllipse(in: CGRect(x: size.width * 0.62, y: size.height * 0.16, width: size.width * 0.18, height: size.width * 0.18))
        }
        return .image(image, screenshot: false)
    }

    static let places: [TimeJourney.Place] = [.init(german: "Italien", english: "Italy"), .init(german: "Japan", english: "Japan"),
                                              .init(german: "Norwegen", english: "Norway"), .init(german: "Vereinigtes Königreich", english: "United Kingdom")]

    static func journey(years: [Int] = [2016, 2018, 2019, 2022, 2025]) -> TimeJourney {
        TimeJourney(stops: years.enumerated().map { index, year in
            .init(year: year, places: index == 3 ? [places[3], places[0]] : [places[index % 3]], photos: (0..<5).map { number in
                .init(id: AssetID("journey-\(year)\(number)"), aspect: index % 2 == 1 && number == 0 ? 1.5 : 0.75)
            })
        })
    }

    static func news(_ journey: TimeJourney?, isOver: Bool = true, wasStopped: Bool = false) -> JourneyNews {
        JourneyNews(journey: journey, isOver: isOver, wasStopped: wasStopped,
                    photosPerYear: [2016: 900, 2018: 2_400, 2019: 3_100, 2020: 700, 2022: 4_000, 2025: 2_500], looked: 1_240)
    }

    static func show(_ occasion: TimeJourneyShow.Occasion = .firstAnalysis) -> TimeJourneyShow {
        let show = TimeJourneyShow(occasion, pictures: JourneyPictures(source: { picture($0, $1) }), runsByItself: false)
        show.stands(in: JourneyLayout(width: 402, height: 874, top: 62, bottom: 34))
        return show
    }

    /// Moves its time on in sixtieths, letting the pictures come in, until `done` or `seconds` are over.
    static func play(_ show: TimeJourneyShow, seconds: Double, until done: (TimeJourneyShow) -> Bool = { _ in false }) async {
        for picture in 0..<Int(seconds * 60) where !show.isOver && !done(show) {
            show.step(1 / 60.0)
            if picture % 6 == 0 { await Task.yield() }
        }
    }

    @Test func itWaitsForTheNumberThenFliesAndEndsOnce() async {
        let show = Self.show()
        var flights = 0, ends = 0
        show.onFlight = { flights += 1 }
        show.onEnd = { ends += 1 }
        show.report(read: 0, of: 14_776)
        show.request.onNews(Self.news(Self.journey()))
        await Self.play(show, seconds: 1)
        // The photos are there, but the number has not been read yet.
        #expect(show.moment.clock == nil && flights == 0)
        show.report(read: 14_776, of: 14_776)
        await Self.play(show, seconds: 6) { $0.moment.clock != nil }
        #expect(show.moment.clock != nil && flights == 1)
        #expect(Int(show.moment.counted) == 14_776)
        #expect(show.isDark)
        await Self.play(show, seconds: 90) { $0.moment.clock?.isLanding == true }
        #expect(show.moment.clock?.isLanding == true && !show.isDark && ends == 0)
        await Self.play(show, seconds: 10)
        #expect(show.isOver && ends == 1 && flights == 1)
        // Its photos are given back.
        #expect(show.pictures.images.isEmpty && show.pictures.rooms.isEmpty)
    }

    /// Too few years: the start page comes without a flight, and it is not owed any more. Stopped: the next run may bring it.
    @Test func withoutAJourneyItGoes() async {
        for wasStopped in [false, true] {
            let show = Self.show()
            var flights = 0, ends = 0
            show.onFlight = { flights += 1 }
            show.onEnd = { ends += 1 }
            show.request.onNews(Self.news(nil, wasStopped: wasStopped))
            await Self.play(show, seconds: 2)
            #expect(show.isOver && ends == 1 && flights == 0)
            #expect(show.wasStopped == wasStopped && show.foundNothing)
        }
    }

    /// The run ends before the flight: with photos to show it still flies (Albumist was in the background), without any it goes.
    @Test func theRunEndsFirst() async {
        let waiting = Self.show()
        await Self.play(waiting, seconds: 0.5)
        waiting.stop()
        await Self.play(waiting, seconds: 1)
        #expect(waiting.isOver && waiting.wasStopped)

        let found = Self.show()
        found.report(read: 5_000, of: 5_000)
        found.request.onNews(Self.news(Self.journey()))
        found.stop()
        await Self.play(found, seconds: 8) { $0.moment.clock != nil }
        #expect(found.moment.clock != nil && !found.wasStopped)
    }

    /// „Im Hintergrund“ works from the first second on, and in flight; it goes within half a second.
    @Test func itCanBeLeftAtAnyTime() async {
        for after in [0.1, 5.0] {
            let show = Self.show()
            show.report(read: 5_000, of: 5_000)
            show.request.onNews(Self.news(Self.journey()))
            await Self.play(show, seconds: after)
            show.leave()
            await Self.play(show, seconds: 0.7)
            #expect(show.isOver && !show.wasStopped)
        }
    }

    /// A photo that is gone meanwhile: the year flies past without it, and the flight begins all the same.
    @Test func aPhotoThatIsGoneHoldsNothingUp() async {
        let show = TimeJourneyShow(.again, pictures: JourneyPictures(source: { id, size in
            id.rawValue.hasSuffix("0") ? .missing : Self.picture(id, size)
        }), runsByItself: false)
        show.stands(in: JourneyLayout(width: 375, height: 667, top: 20, bottom: 0))
        show.request.onNews(Self.news(Self.journey()))
        await Self.play(show, seconds: 3) { $0.moment.clock != nil }
        #expect(show.moment.clock != nil)
    }

    /// Which run brings it, and when never again. No pause in it, so no other test sees its store or the marker.
    @Test func theFirstAnalysisBringsItOnce() throws {
        let suite = "albumist.tests.journey.\(UUID().uuidString)", kept = TimeJourneyStore.shared
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer {
            defaults.removePersistentDomain(forName: suite)
            TimeJourneyStore.shared = kept
            AnalysisMarker.reset()
        }
        AnalysisMarker.reset()
        TimeJourneyStore.shared = TimeJourneyStore(defaults: defaults, isAllowed: true)
        let model = ScreenFixture.model()
        #expect(model.journeyForRun(scope: nil, mode: .refinement) == nil)
        model.isOnScreen = false
        #expect(model.journeyForRun(scope: nil, mode: .incremental) == nil)
        model.isOnScreen = true

        // The run ends before the flight, without the user's word: the next one brings it again, also while the first still goes.
        #expect(model.journeyForRun(scope: nil, mode: .incremental) != nil)
        let first = try #require(model.timeJourney)
        model.journeyRunEnded(nil)
        #expect(model.journeyForRun(scope: nil, mode: .incremental) != nil)
        let second = try #require(model.timeJourney)
        #expect(second !== first)
        for _ in 0..<12 { first.step(0.1) }
        #expect(first.isOver && model.timeJourney === second && TimeJourneyStore.shared.occasion == .owed)

        // „Im Hintergrund“: not again by itself, also after the next launch.
        second.leave()
        #expect(model.journeyForRun(scope: nil, mode: .incremental) == nil)
        for _ in 0..<12 { second.step(0.1) }
        #expect(model.timeJourney == nil && TimeJourneyStore.shared.occasion == .spent)
        #expect(model.journeyForRun(scope: nil, mode: .incremental) == nil)
        #expect(TimeJourneyStore(defaults: defaults, isAllowed: true).occasion == .spent)

        // Analysed before this version: never by itself.
        defaults.removePersistentDomain(forName: suite)
        AnalysisMarker.finished()
        #expect(TimeJourneyStore(defaults: defaults, isAllowed: true).occasion == .spent)
    }

    /// The last photo lands on the first card only where that is wholly on screen.
    @Test(arguments: [(CGRect(x: 20, y: 420, width: 240, height: 180), true), (CGRect(x: 20, y: 760, width: 240, height: 180), false)])
    func itLandsOnACardThatIsSeen(_ card: CGRect, _ lands: Bool) async {
        let show = Self.show()
        show.report(read: 5_000, of: 5_000)
        show.request.onNews(Self.news(Self.journey(years: [2018, 2019, 2022])))
        show.firstCard(card, on: ObjectIdentifier(show))
        await Self.play(show, seconds: 90) { $0.moment.clock?.isLanding == true }
        #expect(show.landsOn == (lands && !show.isStill ? card : nil))
    }

    /// The page draws the shelf anew: the one that goes does not take away what the new one said.
    @Test func aShelfTakesOnlyItsOwnWordBack() {
        let show = Self.show(), (old, new) = (NSObject(), NSObject()), card = CGRect(x: 16, y: 500, width: 240, height: 180)
        show.firstCard(CGRect(x: 16, y: 400, width: 240, height: 180), on: ObjectIdentifier(old))
        show.firstCard(card, on: ObjectIdentifier(new))
        show.firstCard(nil, on: ObjectIdentifier(old))
        #expect(show.firstCard == card)
        show.firstCard(nil, on: ObjectIdentifier(new))
        #expect(show.firstCard == nil)
    }

    /// iOS warns that memory runs low while a photo shines: from then on none does, and the flight goes on. The report's line has what was.
    @Test func aMemoryWarningTurnsTheLightOff() async {
        let show = Self.show(.again)
        show.request.onNews(Self.news(Self.journey()))
        await Self.play(show, seconds: 12) { $0.shining == 0 }
        #expect(show.shining == 0)
        show.shone(0)
        show.memoryRunsLow()
        #expect(show.shining == nil)
        await Self.play(show, seconds: 3)
        #expect(show.shining == nil && show.moment.clock?.shining != nil, "the next year stands there, in ordinary light")
        #expect(show.pace.bright == 1 && (show.pace.megabytes ?? 0) > 0)
        #expect(show.pace.line.hasPrefix("60 pictures a second, 0 of "))
    }

    @Test func thePhotosLookedAtOnlyRise() {
        let show = Self.show()
        show.report(looked: 300)
        show.report(looked: 120)
        #expect(show.looked == 300)
    }
}
