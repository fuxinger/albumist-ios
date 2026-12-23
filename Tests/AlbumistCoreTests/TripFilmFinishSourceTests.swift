import Foundation
import Testing
import AlbumistTestSupport

/// Film review of 4.12.2026 (review branch): each test reproduces a finding the independent review confirmed on the film
/// demo (e1c108d, 33061f5), read from the app's source as `WorldMapPhotosSourceTests` does (the app is not built on Linux).
/// Each one was red before the commit that brought its change and is green with it.
@Suite("Trip film: buttons, second photos, light and pauses in the app's source")
struct TripFilmFinishSourceTests {
    static let film = "App/Albumist/Map/World/Film/"

    static func code(_ file: String) throws -> String {
        AppSource.code(try AppSource.read(film + file))
    }

    /// P03 (App Review 2.1): the closing titles never offer a button that does nothing („Album ansehen“ as `Button {}`).
    @Test func theClosingTitlesHaveNoButtonWithoutAction() throws {
        let titles = try Self.code("FilmTitles.swift").filter { !$0.isWhitespace }
        #expect(!titles.contains("Button{}label:"), "„Album ansehen“ is a button without an action")
        #expect(!titles.contains("Button(action:{})"))
    }

    /// P06: a second photo Photos did not give (not on the iPhone, or no answer) leaves no task behind, is asked once more
    /// after no answer (as the first photo), and is then left for this film: `keep` does not ask for it every frame.
    @Test func aFailedSecondPhotoIsCleanedUp() throws {
        let pictures = try Self.code("FilmPictures.swift")
        let fetch = try #require(AppSource.body(of: "private func fetchSecond", in: pictures))
        let failed = try #require(fetch.range(of: "case .image(let image, _) = fetch"))
        let rest = String(fetch[failed.upperBound...])
        let elseBranch = rest.split(separator: "let drawn", maxSplits: 1).first.map(String.init) ?? ""
        #expect(elseBranch.contains("secondLoads[stop] = nil"), "a failed second photo keeps its task in secondLoads")
        #expect(elseBranch.contains("unavailableSeconds.insert(stop)"), "a failed second photo is asked for again")
        let keep = try #require(AppSource.body(of: "func keep", in: pictures))
        #expect(keep.contains("!unavailableSeconds.contains(stop)"), "keep asks for a missing second photo every frame")
    }

    /// P45: the softened photo behind each picture is drawn with one shared Core Image context, not a new one per photo.
    @Test func theSoftPhotosShareOneContext() throws {
        let pictures = try Self.code("FilmPictures.swift")
        #expect(!pictures.contains("CIContext().createCGImage("), "a new Core Image context for every photo")
    }

    /// P27: the line's glow goes from one photo's tone to the next without turning grey: not mixed in RGB, where two
    /// opposite tones of the same saturation meet in grey halfway.
    @Test func theLinesToneIsNotMixedInRGB() throws {
        let map = try Self.code("FilmMap+Light.swift")
        let mixed = try #require(AppSource.body(of: "private static func mixed(_ a: UIColor", in: map))
        #expect(!mixed.contains("getRed("), "FilmMap.mixed blends the two tones in RGB")
    }

    /// P31: when the search by MapKit's private class names finds nothing (another iOS), the light line keeps off a
    /// fixed strip at the bottom instead of drawing over Apple's logo and legal link.
    @Test func theLightKeepsOffTheBottomWhenNoLogoIsFound() throws {
        let map = try Self.code("FilmMap+Light.swift")
        let light = try Self.code("FilmLight.swift")
        let attribution = try #require(AppSource.body(of: "func attributionFrames(_ found: [CGRect])", in: map))
        let keepClear = try #require(AppSource.body(of: "func keepClear(of frames: [CGRect])", in: light))
        let shown = try #require(AppSource.body(of: "private func updateAttributionIfNeeded()", in: try Self.code("FilmMap.swift")))
        let fallbackInMap = attribution.contains("found.isEmpty ? fallbackAttributionFrames()")
            && shown.contains("light.keepClear(of: attributionFrames(found)")
        let fallbackInLight = !keepClear.contains("frames.isEmpty ? nil")
        #expect(fallbackInMap || fallbackInLight, "nothing found: no mask, the line may cross Apple's logo")
    }

    /// P36: in the new film the pause button goes once „Nochmal“ and „Fertig“ show (it stood until the film's clock ended,
    /// seconds later). Today's film keeps main's button until its clock ends (E30-42, `FilmSwitchSourceTests.todaysPauseIsMains`).
    @Test func thePauseButtonGoesWithTheClosingButtons() throws {
        let view = try Self.code("FilmControlsView.swift")
        let controls = try #require(AppSource.body(of: ["struct FilmControls", "var body"], in: view))
        #expect(controls.contains("if Self.pauses(player) {"), "the pause button does not ask whether the film still pauses")
        let pauses = try #require(AppSource.body(of: "static func pauses(_ player: FilmPlayer) -> Bool", in: view))
        #expect(pauses.contains("player.endButtons < 0.5"), "the new film's pause button shows until the film's clock ends")
    }

    /// P42: with Reduce Motion the calm film has the Build 58 closing titles: the hidden copy of the light run's titles is
    /// neither laid out nor waited for.
    @Test func theCalmFilmDoesNotMeasureTheLightRunsTitles() throws {
        let view = try Self.code("TripFlightView.swift").filter { !$0.isWhitespace }
        // Sprint A: the plan of the new film is nil with Reduce Motion (`FilmProfile.resolved(reduceMotion:)` gives today's).
        #expect(view.contains("letactivePlan=request.resolvedProfile(reduceMotion:reduceMotion).journeyPlan"))
        #expect(view.contains("ifactivePlan?.ending==.lightRun,player==nil{"), "hidden end card built with Reduce Motion")
        #expect(view.contains("letresolved=request.resolvedProfile(reduceMotion:reduceMotion)letplan=resolved.journeyPlan"))
        #expect(view.contains("ifplan?.ending==.lightRun,titlesTop==nil{"), "300 ms waited with Reduce Motion")
        let profile = try Self.code("FilmProfile.swift").filter { !$0.isWhitespace }
        #expect(profile.contains("funcresolved(reduceMotion:Bool)->FilmProfile{reduceMotion?.today:self}"))
    }

    /// P44: in the new film, leaving the app while the film is worked out counts as a pause: the title card's time does not
    /// run on in the background (`FilmTimeline.longestTitle`). Today's film is main's (`FilmSwitchSourceTests.todaysPauseIsMains`).
    @Test func leavingBeforeThePlayerIsMadePauses() throws {
        let view = try Self.code("TripFlightView.swift")
        let body = try #require(AppSource.body(of: ["struct TripFlightView", "var body"], in: view))
        let handler = try #require(AppSource.body(of: ".onChange(of: scenePhase)", in: body))
        #expect(handler.contains("player == nil"), "in the background before the player exists nothing pauses")
        #expect(handler.contains("pauseEarly()"), "in the background before the player exists nothing pauses")
    }
}
