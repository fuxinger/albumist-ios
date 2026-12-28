import Foundation
import SwiftUI
import Testing
import UIKit
import AlbumistCore
@testable import Albumist

/// „Deine Zeitreise“ (A195) at its moments, with drawn pictures: the pictures of the PR (`PREVIEW_JPEG screen-journey-…`), checked as
/// every screen. Its time stands still for the picture (`TimeJourneyShow.runsByItself`).
extension ScreenImageTests {
    enum JourneyMoment: String, CaseIterable, Sendable {
        /// The lights around the number; the title alone; a year with two countries and a wide photo; between two years; the landing.
        case reading, title, year, between, landing

        var expected: [String] {
            switch self {
            case .reading: ["journey.reading"]
            case .title, .landing: ["journey.title"]
            case .year, .between: ["journey.year"]
            }
        }

        /// Where the show's time stands.
        @MainActor
        func isReached(_ show: TimeJourneyShow) -> Bool {
            guard let clock = show.moment.clock else { return self == .reading && show.moment.seconds > 2.4 }
            switch self {
            case .reading: return false
            case .title: return clock.time > 1
            // The fourth of the five years.
            case .year: return clock.time > clock.flight.arrival(at: 3) + 0.4
            case .between: return clock.time > clock.flight.arrival(at: 2) - 0.55
            case .landing: return clock.landing > 0.45
            }
        }
    }

    @Test(arguments: ScreenVariant.forAnAlwaysDarkScreen + [.pro])
    func theJourneyAtItsMoments(_ variant: ScreenVariant) async throws {
        let model = ScreenFixture.model()
        for moment in JourneyMoment.allCases {
            let show = TimeJourneyShow(.firstAnalysis, pictures: JourneyPictures(source: { TimeJourneyTests.picture($0, $1) }), runsByItself: false)
            show.report(read: moment == .reading ? 9_300 : 14_776, of: 14_776)
            show.firstCard(CGRect(x: 16, y: variant.top + 250, width: 240, height: 180), on: ObjectIdentifier(show))
            let page = ZStack {
                Theme.background.ignoresSafeArea()
                TimeJourneyView(show: show)
            }
            // The first picture gives the show its room; its time goes on only here.
            let shown = try await ScreenRendering.render(AnyView(page), variant, model: model, expecting: ["journey.leave"])
            defer { shown.close() }
            if moment != .reading { show.request.onNews(TimeJourneyTests.news(TimeJourneyTests.journey())) }
            await TimeJourneyTests.play(show, seconds: 60) { moment.isReached($0) }
            #expect(moment.isReached(show), "\(moment.rawValue) was not reached")
            await ScreenRendering.settle(shown)
            let name = "journey-\(moment.rawValue)"
            ScreenRendering.emit("screen-\(name)-\(variant.name)", shown)
            let elements = shown.elements()
            #expect(ScreenTree.shows(elements, moment.expected), "\(name) \(variant.name): none of \(moment.expected) read back")
            // It covers the whole screen and knows what the clock and the home bar take of it. (On the large simulator that is its own clock,
            // also in a window as large as the small iPhone's: Mac run 51539492875.)
            let layout = try #require(show.layout), safe = try #require(shown.window.rootViewController?.view.safeAreaInsets)
            #expect(layout.height == variant.height && layout.top == safe.top && layout.top > 0 && layout.bottom == safe.bottom,
                    "\(name) \(variant.name): \(layout.height) high, \(layout.top) above, \(layout.bottom) below, not \(safe)")
            // On its way to the start page everything fades: nothing of it is read any more. Until then the way out is there.
            guard moment != .landing else { continue }
            #expect(elements.contains { $0.identifier == "journey.leave" }, "\(name) \(variant.name): no way out")
            Self.check(name, variant, elements: elements, in: shown, fonts: ScreenRendering.lineFonts(variant))
        }
    }
}
