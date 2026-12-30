import Foundation
import Testing
import AlbumistTestSupport

/// What a build on Linux can see of the photos that answer a tilt in the app (A220, E30-155): the rules are `PhotoTiltTests` and
/// `JourneyLeanTests`. The sensors are read in one place, only while a photo may answer, and what they say goes nowhere.
@Suite("Photos that answer a tilt, in the app")
struct PhotoTiltSourceTests {
    private static let folder = "App/Albumist/DesignSystem/PhotoTilt/"
    private static let stage = "App/Albumist/Views/Start/Stage/"

    private static func code(_ path: String) throws -> String { AppSource.code(try AppSource.read(path), keepStrings: true) }

    /// `docs/PRIVACY.md`: read only for the photo, neither kept nor passed on. Apple allows one motion manager for the whole app.
    @Test func theSensorsAreReadInOnePlaceAndGoNowhere() throws {
        let readers = try AppSource.swiftFiles(under: "App/Albumist").filter {
            let code = AppSource.code(try AppSource.read($0))
            return ["import CoreMotion", "CMMotion", "CMDeviceMotion", "UIInterpolatingMotionEffect"].contains { code.contains($0) }
        }
        #expect(readers.map { ($0 as NSString).lastPathComponent } == ["PhotoTiltReader.swift"])
        let reader = try Self.code(Self.folder + "PhotoTiltReader.swift")
        #expect(reader.components(separatedBy: "CMMotionManager()").count == 2 && reader.contains("static let shared = PhotoTiltSensor()"))
        for goes in ["UserDefaults", "Logger", "print(", "write(", "FileManager", "URLSession", "NotificationCenter"] {
            #expect(!reader.contains(goes), "the sensors' words go into \(goes)")
        }
        // Nothing asks for more than the way it turns: no steps, no activity, no compass.
        for more in ["CMPedometer", "CMMotionActivity", "CMAltimeter", "xMagneticNorth", "xTrueNorth", "Magnetometer"] {
            #expect(!reader.contains(more), "\(more)")
        }
        let end = try #require(AppSource.body(of: "private func end()", in: reader))
        #expect(end.contains("motion.stopDeviceMotionUpdates()") && end.contains("link?.invalidate()"), "\(end)")
    }

    /// Z797: setting the sensors up waits for a thread of theirs. The start page comes to rest at every start, before any photo answers: that
    /// must not set them up, nor may a run without sensors ask for them.
    @Test func theSensorsAreSetUpOnlyWhenAPhotoMayAnswer() throws {
        let reader = try Self.code(Self.folder + "PhotoTiltReader.swift")
        #expect(reader.contains("private lazy var motion = CMMotionManager()"), "the sensor's object sets them up at once")
        let stop = try #require(AppSource.body(of: "fileprivate func stop(_ reader: PhotoTiltReader) -> Bool", in: reader))
        let first = stop.drop { $0.isWhitespace || $0 == "{" }
        #expect(first.hasPrefix("guard self.reader === reader else { return false }") && !stop.contains("motion"), "\(stop)")
        let allowed = try #require(AppSource.body(of: "static var isAllowed: Bool", in: reader)).filter { !$0.isWhitespace && $0 != "{" && $0 != "}" }
        #expect(allowed.hasSuffix("&&sensor.isThere)") && allowed.components(separatedBy: "isThere").count == 2, "asked before the rest: \(allowed)")
    }

    /// Never in UI runs and the unit tests' host, never while something else moves the photo, and off at once when the page goes.
    @Test func thePageLetsItAnswerOnlyAtRest() throws {
        let allowed = try #require(AppSource.body(of: "static var isAllowed: Bool", in: try Self.code(Self.folder + "PhotoTiltReader.swift")))
        for rule in ["!UITestSupport.isRunning", "!Purchases.hostsUnitTests", "FilmSwingMaker.isOn"] { #expect(allowed.contains(rule), "\(allowed)") }
        let tilts = try #require(AppSource.body(of: ["struct TravelStageTilts: ViewModifier", "func body(content: Content)"],
                                                in: try Self.code(Self.stage + "TravelStageTilt.swift")))
        for rule in ["mayMove && stage.isAtTop && stage.run == nil", "!now.lowPower && !now.hot", "PhotoTiltReader.isAllowed",
                     // Under a sheet, a film or the photo viewer the page stays in front of its tab, and nobody sees it (Z603).
                     "stage.run == nil && CoverStack.shared.open.isEmpty &&",
                     "stage.run == nil && !flight.isPressed && !flight.isBusy", ".onDisappear { stage.tilt.reader.stop() }", "stage.tilt.release()"] {
            #expect(tilts.contains(rule), "\(rule): \(tilts)")
        }
        let view = try Self.code(Self.stage + "TravelStageView.swift")
        #expect(view.contains("mayMove: isInFront && scenePhase == .active && model.timeJourney == nil"))
        let settle = try #require(AppSource.body(of: "func settle(within", in: try Self.code(Self.stage + "TravelStageState.swift")))
        let first = settle.drop { $0.isWhitespace || $0 == "{" }
        #expect(first.hasPrefix("tilt.reader.rest()"), "a touch does not let it rest while no show runs: \(settle)")
    }

    /// The photo keeps the light it lay there with (HDR, E30-140): the drawn one is just as bright, or it does not answer at all.
    @Test func thePhotoKeepsItsLight() throws {
        let light = try Self.code(Self.stage + "TravelStagePhotoView.swift")
        #expect(light.contains("stage.tilt.shines(bright)") && light.contains(".onDisappear { stage.tilt.shines(nil) }"))
        let journey = try Self.code("App/Albumist/Views/Journey/TimeJourneyView.swift")
        #expect(journey.contains("tilt.shines(picture, of: id)") && journey.contains("tilt.shines(nil, of: id)"))
        for path in [Self.stage + "TravelStageTilt.swift", "App/Albumist/Model/JourneyTilt.swift"] {
            let code = try Self.code(path)
            #expect(code.contains("isDull"), "\(path) shows a photo whose light could not be drawn")
        }
        let texture = try Self.code("App/Albumist/DesignSystem/PhotoLight/PhotoLightTexture.swift")
        for rule in [".softened: .constrainedHigh", ".full: .high", "rgba16Float", "extendedDisplayP3", "contentsHeadroom"] {
            #expect(texture.contains(rule), "\(rule)")
        }
    }

    /// The page draws the photo as soon as its depth is there. SwiftUI tells it only of what it asked for: the first Mac run showed a start page
    /// whose photo never answered, because an unobserved value was asked first and the observed one never.
    @Test func thePageHearsOfTheDepth() throws {
        let tilt = try Self.code(Self.stage + "TravelStageTilt.swift")
        let asks = try #require(AppSource.body(of: "func photo(_ photo: TravelStagePhoto)", in: tilt))
        #expect(asks.drop { $0.isWhitespace || $0 == "{" }.hasPrefix("shown."), "\(asks)")
        #expect(!asks.contains("known") && !tilt.contains("@ObservationIgnored private var shown"), "\(asks)")
        let journey = try #require(AppSource.body(of: "func photo(_ id: AssetID)", in: try Self.code("App/Albumist/Model/JourneyTilt.swift")))
        #expect(journey.drop { $0.isWhitespace || $0 == "{" }.hasPrefix("photos[id]"), "\(journey)")
    }

    /// At rest nothing is drawn, and the values that change with every picture are read only by small views.
    @Test func atRestNothingIsDrawn() throws {
        let code = try Self.code(Self.folder + "PhotoDepth.swift")
        let picture = try #require(AppSource.body(of: ["struct PhotoTiltPicture: View", "var body: some View"], in: code))
        #expect(picture.contains("guard pose != .rest else { return }"), "\(picture)")
        for path in ["App/Albumist/Views/OverviewView.swift", "App/Albumist/Views/Start/StartSections.swift", Self.stage + "TravelStageView.swift",
                     Self.stage + "TravelStagePage.swift"] {
            #expect(!(try Self.code(path)).contains("reader.pose"), "\(path)")
        }
    }

    /// In the first analysis it gives way: one depth at a time, none after the show stuttered or iOS warned about memory.
    @Test func inTheJourneyTheAnalysisComesFirst() throws {
        let tilt = try Self.code("App/Albumist/Model/JourneyTilt.swift")
        for rule in ["guard working == nil", "prefix(2)", "if pace.stutters(since: before), !staysOn { return leaveOut(",
                     "if watch.stutters(pace, while: reader.isAway), !staysOn { return leaveOut(",
                     "var staysOn = false", "guard PhotoTiltReader.isAllowed, let journey, let clock, !clock.isLanding"] {
            #expect(tilt.contains(rule), "\(rule)")
        }
        #expect(!tilt.contains("staysOn = true"), "only the Mac's proof lets it go on")
        let show = try Self.code("App/Albumist/Model/TimeJourneyShow.swift")
        #expect(show.contains("mayTilt = !isStill && !isShortOfMemory && !isLeaving && !PhotoLightNow.shared.hot"))
        #expect(try Self.code("App/Albumist/Model/AppModel+TimeJourney.swift").contains("show.tilt.line"), "the report does not say how it went")
    }
}
