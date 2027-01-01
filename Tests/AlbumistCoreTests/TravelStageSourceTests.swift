import Foundation
import Testing
import AlbumistTestSupport
@testable import AlbumistCore

/// What a build on Linux can see of the start page's stage in the app (A204, Fuchs 23.12.2026: „So bauen“, E30-142): it follows the
/// core's rules (`TravelStageTests`, `TravelStageCropTests`, `TravelStageShowTests`), and it never moves, never shows a photo that is not
/// the trip's, and never draws the page anew while it is scrolled. How it looks is `ScreenImageTests+StartPage` on the Mac.
@Suite("The start page's stage in the app")
struct TravelStageSourceTests {
    static func code(_ file: String) throws -> String {
        AppSource.code(try AppSource.read("App/Albumist/Views/Start/Stage/\(file).swift"), keepStrings: true)
    }

    static func body(_ path: [String], _ file: String) throws -> String { try #require(AppSource.body(of: path, in: try code(file)), "\(path)") }

    /// The photos come only from the trip's own cover candidates, without a hidden one, only sharp ones on this iPhone (`CoverLoader`), and
    /// the ground without one is a calm one, never black, with no sign behind the words.
    @Test func thePhotoIsOneOfTheTripsCovers() throws {
        let sections = AppSource.code(try AppSource.read("App/Albumist/Views/Start/StartSections.swift"))
        let made = try #require(AppSource.body(of: "private func stageView(", in: sections))
        #expect(made.contains("covers: text.hidesPreview ? [] : model.proposalCoverIDs(for: proposal), hidesPreview: text.hidesPreview"), "\(made)")
        let loader = try Self.code("TravelStagePhoto")
        #expect(loader.components(separatedBy: "CoverLoader.load(CoverLoader.Request(ids: [id], pixels: size.pixels, least: size.cut))").count == 2)
        #expect(!loader.contains("PHImageManager") && !loader.contains("isNetworkAccessAllowed"), "asked past the covers' loader")
        #expect(loader.contains("TravelStageCrop(") && loader.contains("TravelBookCut.made(image, columns: size.columns"), "not the album's own cut")
        let load = try Self.body(["func load("], "TravelStageState")
        #expect(load.contains("forget(all: wanted)"), "\(load)")
        let forget = try Self.body(["private func forget(all wanted: Wanted)"], "TravelStageState")
        #expect(forget.contains("guard wanted.hidesPreview || photos.contains(where: { !wanted.candidates.contains($0.id) }) else { return }"), "\(forget)")
        #expect(load.contains("CoverLoader.retryDelays"), "Photos that did not answer are not asked again: \(load)")
        let photo = try Self.body(["struct TravelStagePhotoView", "var body: some View"], "TravelStagePhotoView")
        #expect(photo.contains("HiddenCoverPreview()") && photo.contains("TravelStageGround(of: stage,") && !photo.contains("Color.black"), "\(photo)")
        #expect(photo.filter { !$0.isWhitespace }.contains("}elseifisLow{CoverPlaceholder("), "the sign only where no words stand on it: \(photo)")
        #expect(photo.contains("if let title = stage.title, !hidesPreview {"), "\(photo)")
    }

    /// Vision holds the thread it is asked on. Three questions at once on Swift's shared threads stopped all of Albumist for good (UI run
    /// 51527758400): the stage asks on a queue of its own, the film from its two actors, which look at one photo at a time each. The page
    /// asks anew only for another screen or text size, not for the last digit of a layout pass.
    @Test func visionNeverHoldsTheSharedThreads() throws {
        let faces = try Self.body(["enum TravelStageFaces"], "TravelStagePhoto")
        #expect(faces.contains("= OwnQueue(label:") && faces.contains("await looking.run {"), "\(faces)")
        let cut = try Self.body(["enum TravelStageLoader", "private static func cut("], "TravelStagePhoto")
        #expect(cut.contains("await TravelStageFaces.found(in: image)"), "\(cut)")
        let swing = AppSource.code(try AppSource.read("App/Albumist/DesignSystem/PhotoTilt/PhotoDepth.swift"))
        #expect(swing.contains("await TravelStageFaces.found(in: photo, unknown: [perhaps])") && swing.contains("guard faces.isEmpty else"), "\(swing)")
        let callers = try AppSource.swiftFiles(under: "App/Albumist").filter {
            let code = AppSource.code(try AppSource.read($0))
            return ["FilmDepthExtractor.analyzeScene(", "FilmDepthExtractor.faces(", "VNImageRequestHandler("].contains { code.contains($0) }
        }
        #expect(Set(callers.map { ($0 as NSString).lastPathComponent })
            == ["FilmDepthExtractor.swift", "FilmPictureCut.swift", "FilmSwingMaker.swift", "TravelStagePhoto.swift", "TripShare.swift",
                "VoyagePhotoFront.swift"],
                "a new place that holds a thread")
        // A trip's picture to share (A68) looks at up to 14 photos, one after the other.
        let sheet = AppSource.code(try AppSource.read("App/Albumist/Views/TripShare/TripShare.swift"))
        let share = try #require(AppSource.body(of: ["struct TripShareLook"], in: sheet))
        #expect(share.contains("= OwnQueue(label:") && share.contains("await looking.run {"), "\(share)")
        // What stands in front of the thread on the new start page (A299): one photo after the other too.
        let front = AppSource.code(try AppSource.read("App/Albumist/Voyage/Start/VoyagePhotoFront.swift"))
        #expect(front.contains("= OwnQueue(label:") && front.contains("await looking.run {"), "\(front)")
        let page = try Self.code("TravelStagePage")
        #expect(page.components(separatedBy: "TravelStage.measured(").count == 5, "a size with a layout pass's last digit")
    }

    /// Without a film the name stands at the foot beside the arrow, not over the place of a button that is not there (Z571, Fuchs 24.12.2026).
    @Test func withoutAFilmTheNameStandsBesideTheArrow() throws {
        let row = try Self.body(["private struct TravelStageArrowRow: View", "var body: some View"], "TravelStageView")
        let beside = /HStack\(alignment: \.lastTextBaseline, spacing: 0\) \{\s*TravelStageWords\([^\n]*\)\s*Spacer\([^\n]*\)\s*TravelStageArrow\(\)/
        #expect(row.contains(beside), "\(row)")
        #expect(row.contains(".padding(.bottom, -TravelStage.drop("), "\(row)")
    }

    /// It moves at most once a day, on the page in front, and never with Reduce Motion, in Low Power Mode, on a warm iPhone or in a test's
    /// pictures; it stops when the page or the app goes, and settles at a touch, a scroll and the tap on the button.
    @Test func itMovesOnceADayAndNeverAgainstTheUser() throws {
        let due = try Self.body(["enum TravelStageDay", "static var isDue: Bool"], "TravelStageState")
        #expect(due.contains("isCalm && TravelStage.moves(last:"), "\(due)")
        let calm = try Self.body(["enum TravelStageDay", "static var isCalm: Bool"], "TravelStageState")
        for rule in ["!UITestSupport.isRunning", "!Purchases.hostsUnitTests", "!ProcessInfo.processInfo.isLowPowerModeEnabled",
                     "ProcessInfo.ThermalState.serious.rawValue"] {
            #expect(calm.contains(rule), "\(rule): \(calm)")
        }
        let may = try Self.body(["struct TravelStageView: View", "private var mayMove: Bool"], "TravelStageView")
            + Self.body(["struct TravelStageView: View", "private var isInFront: Bool"], "TravelStageView")
        #expect(may.contains("isInFront && "), "\(may)")
        for rule in ["!reduceMotion", "!typeSize.isAccessibilitySize", "scenePhase != .background", "model.isOnScreen",
                     "!flight.isBusy", "$0.showing && $0.path.isEmpty", "TravelStageDay.isDue"] {
            #expect(may.contains(rule), "\(rule): \(may)")
        }
        let view = try Self.body(["struct TravelStageView: View", "var body: some View"], "TravelStageView")
        #expect(view.contains(".onDisappear { stage.stop() }") && view.contains("if phase != .active { stage.stop() }"), "\(view)")
        #expect(view.contains("if scenePhase == .active, mayMove { await stage.movesAgain("), "a new day begins only with a launch: \(view)")
        #expect(view.contains("if reduced { stage.stop() }"), "\(view)")
        let tilts = try Self.body(["struct TravelStageTilts: ViewModifier", "func body(content: Content)"], "TravelStageTilt")
        #expect(tilts.contains(".onChange(of: stage.isAtRest, initial: true) { _, rests in flight.isAtRest = rests }"), "\(tilts)")
        #expect(try Self.body(["var isAtRest: Bool"], "TravelStageState").contains("run == nil && !tilt.reader.isAway"))
        #expect(try Self.body(["private func tapped()"], "TravelStageView").contains("stage.settle(within: 0.24)"))
        #expect(try Self.code("TravelStagePage").contains(".onScrollPhaseChange { _, phase in if phase != .idle { stage.settle() } }"))
        // Nothing runs at rest.
        let show = try Self.body(["struct TravelStageShowView: View", "var body: some View"], "TravelStageShowView")
        #expect(show.hasPrefixIgnoringSpace("if let run = stage.run {") && show.contains("TimelineView(.animation)"), "\(show)")
        let begin = try Self.body(["private func begin(comesIn: Bool)"], "TravelStageState")
        #expect(begin.contains("TravelStageDay.moved()"), "\(begin)")
        // A run of the UI tests begins as on a new day.
        let store = AppSource.code(try AppSource.read("App/Albumist/Model/FilmOfferStore.swift"))
        #expect(try #require(AppSource.body(of: "static func forgetForUITests()", in: store)).contains("TravelStageDay.key"))
    }

    /// The first analysis and an empty library have no big trip, so no stage: the page has its large title then.
    @Test func withoutABigTripThePageIsAsEveryOther() throws {
        let sections = AppSource.code(try #require(AppSource.body(of: ["struct StartSections", "var body: some View"],
                                                                  in: try AppSource.read("App/Albumist/Views/Start/StartSections.swift"))))
        #expect(sections.contains("if let hero { stageView(hero.hero, trip: hero.trip) }"), "\(sections)")
        #expect(sections.contains("stage.shows(!isEmpty)") && sections.contains("flight.stands(nil, trip: nil, screen: stage.screen)"), "\(sections)")
        #expect(sections.contains("isOn: hero != nil && !typeSize.isAccessibilitySize"), "\(sections)")
        let bars = try Self.body(["private struct TravelStageBars", "func body(content: Content)"], "TravelStagePage")
        #expect(bars.contains(".navigationBarTitleDisplayMode(stage.isShown ? .inline : .large)"), "\(bars)")
        #expect(bars.contains(".accessibilityIdentifier(\"overview.settings\")") && bars.contains(".accessibilityLabel(\"Einstellungen\")"), "\(bars)")
        let scroll = try Self.body(["private struct TravelStageScroll", "func body(content: Content)"], "TravelStagePage")
        #expect(scroll.contains(".ignoresSafeArea(.container, edges: stage.isShown ? .top : [])"), "\(scroll)")
    }

    /// On the sheet: what needs the user first, the free films' line, the other trips, "Alben in Fotos", "Deine Welt".
    @Test func theSheetBeginsWithWhatNeedsTheUser() throws {
        let body = AppSource.code(try #require(AppSource.body(of: ["struct StartSections", "var body: some View"],
                                                              in: try AppSource.read("App/Albumist/Views/Start/StartSections.swift"))), keepStrings: true)
        var last = body.startIndex
        for part in ["stageView(hero.hero", "\n                top\n", "underStage(hero.hero", "ForEach(trips)", "ForEach(albums)", "rest.contains(.world)",
                     "\n                foot\n", ".modifier(TravelStageSheet("] {
            let place = try #require(body.range(of: part), "\(part): \(body)")
            #expect(place.lowerBound >= last, "\(part) stands too high")
            last = place.upperBound
        }
    }

    /// The way into the film changes its values with every picture: the page and its cards never read them, only small modifiers do.
    @Test func onlySmallPartsFollowTheWayIntoTheFilm() throws {
        for path in ["App/Albumist/Views/OverviewView.swift", "App/Albumist/Views/Start/StartSections.swift"] {
            let code = AppSource.code(try AppSource.read(path))
            for value in ["flight.words", "flight.sheet", "flight.hidesBars", "flight.isLoading", "flight.isPressed", "stage.isMoving", "stage.showsBar"] {
                #expect(!code.contains(value), "\(path) reads \(value)")
            }
        }
        #expect(try Self.body(["private struct TravelStageSheetWay"], "TravelStagePage").contains("content.offset(y: flight.sheet * distance)"))
        #expect(try Self.body(["private struct TravelStageFollows"], "TravelStageView").contains(".opacity(flight.words)"))
        let bars = try Self.body(["private struct TravelStageBars"], "TravelStagePage")
        #expect(bars.contains(".allowsHitTesting(!flight.isBusy)"), "\(bars)")
        #expect(bars.contains(".toolbarVisibility(flight.hidesBars ? .hidden : .automatic, for: .tabBar)"), "\(bars)")
        // The scrolling is drawn by the system; the state hears only when one of its answers changes.
        let scrolled = try Self.body(["func scrolled("], "TravelStageState")
        #expect(scrolled.components(separatedBy: "if ").count == 4, "\(scrolled)")
    }

    /// The film's album lies over the photo and under the words, all of it under the sheet; none of it takes a touch from the photo.
    @Test func theAlbumLiesBetweenThePhotoAndTheWords() throws {
        let body = try Self.body(["private struct TravelStagePoster", "var body: some View"], "TravelStageView")
        var last = body.startIndex
        for part in ["opening(TravelStagePhotoView(", "TravelStageSlotView(flight: flight)", "TravelStageGrowthView(flight: flight)", "TravelStageShadeView(",
                     "TravelStageVeil(", "TravelStageWords(", "TravelStageButton("] {
            let place = try #require(body.range(of: part), "\(part): \(body)")
            #expect(place.lowerBound >= last, "\(part) lies too deep")
            last = place.upperBound
        }
        // A film begins only where the album's place is on the page: also at the largest text sizes, where it only fades in.
        let view = try Self.body(["struct TravelStageView: View", "var body: some View"], "TravelStageView")
        #expect(view.contains("TravelStageSlotView(flight: flight)") && view.contains("Standing(photo: stage.title, trip: hero.trip"), "\(view)")
    }

    /// VoiceOver: the trip, then its film, in one group; the photo, the shade and the words by themselves say nothing.
    @Test func voiceOverHearsTheTripThenItsFilm() throws {
        let code = try Self.code("TravelStageView") + Self.code("TravelStageLargeWords")
        for name in ["startPage.hero", "startPage.hero.open", "startPage.hero.play", "startPage.hero.look"] {
            #expect(code.components(separatedBy: ".accessibilityIdentifier(\"\(name)\")").count == 2, "\(name)")
        }
        #expect(code.contains(".accessibilityHint(Text(\"Öffnet die Reise\"))") && code.contains(".accessibilityInputLabels([Text(verbatim: words.name)])"))
        #expect(try Self.body(["struct TravelStageWords", "var body: some View"], "TravelStageView").contains(".accessibilityHidden(true)"))
        for view in ["struct TravelStageShadeView", "struct TravelStageVeil", "struct TravelStagePhotoView"] {
            #expect(try Self.body([view, "var body: some View"], "TravelStagePhotoView").contains(".accessibilityHidden(true)"), "\(view)")
        }
    }

    /// The arrow of a trip without a film stands beside the name at the photo's foot, where the shade is at least as strong: white on it reads
    /// 3:1 and more on a white photo, 4.5:1 with Increase Contrast, by the shade alone; its glass is clear and adds nothing.
    @Test func theArrowReadsOnAWhitePhoto() throws {
        let look = try #require(TravelStageShade.Look(columns: 24, rows: 30, bytes: [UInt8](repeating: 255, count: 24 * 30 * 4)))
        for (width, height) in [(402.0, 502.0), (375, 412)] {
            let foot = height - TravelStage.overlap - TravelStage.foot, name = foot + TravelStage.drop(arrow: 50, capitals: 42.3, descender: 14.5)
            let words = TravelStageShade.Words(width: width, height: height, top: name - 96, lineFoot: name - 72, lineEnd: 260, nameFoot: name, nameEnd: 200)
            for increased in [false, true] {
                let shade = TravelStageShade(look, words: words, increased: increased)
                for y in [foot - 50, foot - 25, foot] {
                    let at = y / height, next = try #require(shade.stops.firstIndex { $0.location >= at })
                    let (low, high) = (shade.stops[max(next - 1, 0)], shade.stops[next])
                    let part = high.location > low.location ? (at - low.location) / (high.location - low.location) : 1
                    let opacity = low.opacity + (high.opacity - low.opacity) * part
                    let ground = [shade.tint.x, shade.tint.y, shade.tint.z].map { $0 * opacity + 1 - opacity }
                    let read = TravelHeroVeilTests.contrast(of: [1, 1, 1], on: ground)
                    #expect(read >= (increased ? 4.5 : 3), "\(read):1 at \(y) of \(height), increased \(increased)")
                }
            }
        }
    }

    /// „Heute vor einem Jahr“ and the others are in both languages.
    @Test func theNewWordsAreTranslated() throws {
        let catalog = try AppSource.read("App/Albumist/Resources/Localizable.xcstrings")
        for (german, english) in [("Heute vor einem Jahr", "One year ago today"), ("Heute vor %@ Jahren", "%@ years ago today"),
                                  ("Der Film lädt noch …", "The movie is still loading …")] {
            let entry = try #require(catalog.range(of: "\"\(german)\" : {"), "\(german)")
            #expect(catalog[entry.upperBound...].prefix(300).contains("\"value\" : \"\(english)\""), "\(german)")
        }
        let words = try Self.body(["static func anniversary("], "TravelStageView")
        #expect(words.contains(".spellOut") && words.contains("Bundle.main.preferredLocalizations.first"), "\(words)")
    }
}

private extension String {
    func hasPrefixIgnoringSpace(_ start: String) -> Bool {
        drop { $0.isWhitespace || $0 == "{" }.hasPrefix(start)
    }
}
