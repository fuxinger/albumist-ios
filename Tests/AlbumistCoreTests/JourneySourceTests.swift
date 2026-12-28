import Foundation
import Testing
@testable import AlbumistCore
import AlbumistTestSupport

/// A195 as the App wires it: which run brings „Deine Zeitreise“, what covers what, and where it ends. The App does not build on Linux,
/// so these tests read its code (`AppSource`). How it runs: `TimeJourneyTests` and the screen images on the Mac.
@Suite("Journey in the App (A195)")
struct JourneySourceTests {
    static let model = "App/Albumist/Model/AppModel.swift"
    static let journey = "App/Albumist/Model/AppModel+TimeJourney.swift"
    static let show = "App/Albumist/Model/TimeJourneyShow.swift"
    static let pictures = "App/Albumist/Model/JourneyPictures.swift"

    static func code(_ path: String) throws -> String { AppSource.code(try AppSource.read(path), keepStrings: true) }

    static func body(_ path: [String], in file: String) throws -> String {
        try #require(AppSource.body(of: path, in: file), "\(path) is not there")
    }

    /// Whether it is owed is read while the marker of an earlier analysis still stands; only the run the user sees brings it, never the
    /// one at night; and every end of that run is told, before the card says „Analyse fertig“.
    @Test func theFirstAnalysisBringsIt() throws {
        let model = try Self.code(Self.model)
        let load = try Self.body(["private func load() async"], in: model)
        let launched = try #require(load.range(of: "TimeJourneyStore.shared.launched()"))
        #expect(launched.upperBound < (try #require(load.range(of: "AnalysisMarker.reset()"))).lowerBound)

        let run = try Self.body(["func startAnalysisNow("], in: model)
        let asked = try #require(run.range(of: "let journey = journeyForRun(scope: scope, mode: mode)"))
        let works = try #require(run.range(of: "pipeline.run(mode: mode, control: control, journey: journey,"))
        let ended = try #require(run.range(of: "journeyRunEnded(finished)"))
        let finished = try #require(run.range(of: "finishMoment.runEnded("))
        #expect(asked.upperBound < works.lowerBound && works.upperBound < ended.lowerBound && ended.upperBound < finished.lowerBound)
        #expect(model.components(separatedBy: "journeyForRun(").count == 2 && model.components(separatedBy: "journey: journey").count == 2)

        let begins = try Self.body(["func journeyForRun("], in: try Self.code(Self.journey))
        for rule in ["TimeJourneyStore.shared.isAllowed", "mode == .incremental", "firstAnalysis: !AnalysisMarker.completedOnce", "onScreen: isOnScreen"] {
            #expect(begins.contains(rule), "\(rule)")
        }
    }

    /// While it lies over the start page nothing under it plays unseen or is read out: the mosaic, the first 100 %, „Analyse fertig“ and
    /// „Neues Land!“ wait, and come once it is gone.
    @Test func nothingPlaysUnseenBehindIt() throws {
        #expect(try Self.code("App/Albumist/Views/RootView.swift").contains("MainTabs()\n                .modifier(JourneyOverTheApp())"))
        #expect(try Self.code("App/Albumist/Views/Journey/JourneyPlaces.swift").contains(".accessibilityHidden(model.timeJourney != nil)"))
        let model = try Self.code(Self.model)
        #expect(try Self.body(["var showsScanShow: Bool"], in: model).contains("timeJourney == nil"))
        #expect(try Self.body(["func claimFinishMoment() -> Bool"], in: model).contains("timeJourney == nil"))
        #expect(try Self.code("App/Albumist/Views/OverviewView.swift").contains("&& model.timeJourney == nil,"))
        for file in ["App/Albumist/Views/Start/RingCard.swift", "App/Albumist/Views/AnalysisProgressCard.swift"] {
            #expect(try Self.code(file).contains(".onChange(of: model.timeJourney == nil)"), "\(file) does not begin once the journey is gone")
        }
    }

    /// A tap on „Analyse fertig“ or a reminder (Z483): the one flight of the first analysis plays on, and the page opens after it; the one
    /// from the settings goes, as every other full screen does.
    @Test func whatANotificationOpensWaitsForTheOneFlight() throws {
        let view = try Self.body(["struct TimeJourneyView", "var body"], in: try Self.code("App/Albumist/Views/Journey/TimeJourneyView.swift"))
        #expect(view.contains(".closesForArrival(show.occasion == .firstAnalysis ? .stays : .closes) { show.leave() }"))
    }

    /// Its photos come from the covers' store alone, which loads nothing from iCloud and changes nothing; no other way to Photos.
    @Test func itsPhotosComeFromTheIPhone() throws {
        let pictures = try Self.code(Self.pictures), show = try Self.code(Self.show)
        #expect(pictures.contains("ThumbnailCache.shared.cover("))
        for way in ["PHImageManager", "PHAsset", "PHPhotoLibrary", "URLSession", "isNetworkAccessAllowed"] {
            #expect(!pictures.contains(way) && !show.contains(way), "\(way)")
        }
    }

    /// Whether it ran smoothly stands in the diagnostic report, also when it was played from the settings: whoever has analysed before
    /// sees it only there (24.12.2026: that way wrote nothing, and Fuchs' question after the 60 pictures a second had stayed open).
    @Test func bothWaysTellHowItRan() throws {
        #expect(try Self.body(["func journeyForRun("], in: try Self.code(Self.journey)).contains("keepJourneyLine(of: show)"))
        #expect(try Self.code("App/Albumist/Views/Journey/JourneyPlaces.swift").contains("if let again { model.keepJourneyLine(of: again) }"))
        let lines = try Self.body(["var journeyLines: [String]"], in: try Self.code(Self.journey))
        #expect(lines.contains("store.lines.first") && lines.contains("store.lines.again"))
        #expect(try Self.code("App/Albumist/Model/AppModel.swift").contains("journeyLines"))
    }

    /// The iPhone may lock itself again as soon as it is over or not in front.
    @Test func theScreenMayLockAgain() throws {
        let show = try Self.code(Self.show)
        #expect(try Self.body(["private func finish()"], in: show).contains("keepsAwake = false"))
        #expect(try Self.body(["func run(_ runs: Bool = true)"], in: show).contains("keepsAwake = false"))
        #expect(show.components(separatedBy: "screen.isOn").count == 2 && show.contains("didSet { screen.isOn = keepsAwake }"))
    }
}
