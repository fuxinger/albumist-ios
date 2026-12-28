import Foundation
import Testing
import AlbumistTestSupport

/// The start page's tiles „Auf dem Tisch“ (A197, E30-145), as far as Linux can see them: a picture whose name is not in the catalog is an empty
/// tile, which no build reports.
@Suite("The tiles' table in the app")
struct StartTableSourceTests {
    static let catalog = AppSource.root.appending(path: "App/Albumist/Resources/Assets.xcassets/Table")

    /// The files of an image set, which name each other.
    private func files(_ name: String) throws -> [String] {
        let folder = Self.catalog.appending(path: name + ".imageset"), data = try Data(contentsOf: folder.appending(path: "Contents.json"))
        let set = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any]), images = try #require(set["images"] as? [[String: Any]])
        let named = images.compactMap { $0["filename"] as? String }
        for file in named { #expect(FileManager.default.fileExists(atPath: folder.appending(path: file).path), "\(name): \(file)") }
        return named
    }

    /// Every name `StartTableDrawing` puts together, in both languages and shapes: the pictures light and dark, a mask for each print.
    @Test func everyPictureIsInTheCatalog() throws {
        var known: Set<String> = ["TableGlobeLight"]
        for wide in ["", "Wide"] {
            for picture in ["TableGlobe", "TablePassDe", "TablePassEn", "TablePassEmptyDe", "TablePassEmptyEn", "TablePassGone"] {
                #expect(try files(picture + wide).count == 2, "\(picture + wide): light and dark")
                known.insert(picture + wide)
            }
            for (name, prints) in [("TableGlobe", wide.isEmpty ? 1 : 2), ("TablePass", wide.isEmpty ? 2 : 3), ("TablePassGone", wide.isEmpty ? 2 : 3)] {
                for number in 1...prints {
                    #expect(try files("\(name)\(wide)Print\(number)").count == 1)
                    known.insert("\(name)\(wide)Print\(number)")
                }
            }
            #expect(try files("TablePass\(wide)Stamp").count == 1)
            known.insert("TablePass\(wide)Stamp")
        }
        #expect(try files("TableGlobeLight").count == 1)
        // The passport's cover alone, for the book taken from the table.
        for name in ["PassportCoverDe", "PassportCoverEn"] {
            #expect(try files(name).count == 2, "\(name)")
            known.insert(name)
        }
        let sets = try FileManager.default.contentsOfDirectory(atPath: Self.catalog.path).filter { $0.hasSuffix(".imageset") }
        #expect(Set(sets.map { String($0.dropLast(".imageset".count)) }) == known, "a picture nobody shows, or one that is missing")
        let view = try AppSource.read("App/Albumist/Views/Start/Tile/StartTable.swift")
        let names = ["\"TableGlobe\"", "\"TablePass\" + language", "\"TablePassEmpty\" + language", "\"TablePassGone\"", "(wide ? \"Wide\" : \"\")",
                     "? \"De\" : \"En\""]
        for name in names {
            #expect(view.contains(name), "\(name)")
        }
    }

    /// The table takes its place in the download: 3.0 MB on 24.12.2026, 0.8 of it the cover alone.
    @Test func thePicturesStaySmall() throws {
        let files = try #require(FileManager.default.enumerator(at: Self.catalog, includingPropertiesForKeys: [.fileSizeKey]))
        var bytes = 0
        for case let file as URL in files { bytes += try file.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0 }
        #expect((1_000_000...3_200_000).contains(bytes), "\(bytes)")
    }

    /// The photos on the table are those of the trips' cards: without the ones taken out, documents and suggestions put aside (Z350), and the
    /// kept globe names a trip, never a photo.
    @Test func onlyPhotosTheCardsShow() throws {
        let tile = AppSource.code(try AppSource.read("App/Albumist/Views/Start/StartWorldTile.swift"))
        #expect(tile.contains("model.proposalCoverIDs(for: trip)") && tile.contains("model.decisions[$0.id] != .reject"))
        #expect(!tile.contains(".cover") && !tile.contains("coverID(for:"))
        let store = AppSource.code(try AppSource.read("App/Albumist/Views/Start/Tile/TileGlobeStore.swift"))
        #expect(!store.contains("AssetID") && store.contains("completeFileProtectionUntilFirstUserAuthentication") && store.contains("URL.cachesDirectory"))
        let reset = try #require(AppSource.body(of: "func resetAnalysis() async -> Bool", in: try AppSource.read("App/Albumist/Model/AppModel.swift")))
        #expect(reset.contains("TileGlobeStore.shared.forget()"))
    }

    /// Only a still picture on the start page: the globe that turns, with its 170 MB, lives in its own screen, and what the tile draws with is
    /// smaller and let go of at once.
    @Test func theTileKeepsNoEarthInMemory() throws {
        for path in AppSource.swiftFiles(under: "App/Albumist/Views/Start") {
            let code = AppSource.code(try AppSource.read(path))
            for heavy in ["EarthRenderer", "EarthSurface", "EarthImages", "MTKView"] { #expect(!code.contains(heavy), "\(path): \(heavy)") }
        }
        let still = AppSource.code(try AppSource.read("App/Albumist/Map/Earth/EarthStill.swift"))
        #expect(still.contains("EarthImages.load(box, width: EarthStill.width)") && still.contains("static let width = 2_048"))
        #expect(!still.contains("static var"))
        // Made ready before a tap it is the smaller pictures only, given away once and let go of when the app is left or memory is short.
        let ahead = AppSource.code(try AppSource.read("App/Albumist/Map/Earth/EarthAhead.swift"))
        #expect(ahead.contains("EarthBrush.make()") && !ahead.contains("EarthImages") && ahead.contains("didReceiveMemoryWarningNotification"))
        #expect(try #require(AppSource.body(of: "func given()", in: ahead)).contains("making = nil"))
        let globe = AppSource.code(try AppSource.read("App/Albumist/Views/Start/Tile/StartGlobe.swift"))
        #expect(globe.contains("if !isOnScreen { EarthAhead.shared.letGo() }"))
        #expect(globe.contains("guard opensSoon, !ProcessInfo.processInfo.isLowPowerModeEnabled else { return }"))
        let soon = try #require(AppSource.body(of: "private var opensSoon: Bool", in: globe))
        #expect(soon.contains("isSeen") && soon.contains("!reduceMotion"), "\(soon)")
    }

    /// Metal's loader takes the bytes of a smaller picture in another order than ImageIO makes them: the countries were violet for half a second on
    /// the way out of the tile (Mac run 51514843320). So they are drawn into the texture's order first; on the Mac `theSmallerDayHasItsColours`.
    @Test func theSmallerDayKeepsItsColours() throws {
        for path in AppSource.swiftFiles(under: "App/Albumist") {
            #expect(!AppSource.code(try AppSource.read(path)).contains("newTexture(cgImage"), "\(path)")
        }
        let images = AppSource.code(try AppSource.read("App/Albumist/Map/Earth/EarthImages.swift"))
        let smaller = try #require(AppSource.body(of: "private static func smaller(", in: images))
        #expect(smaller.contains("pixelFormat: .rgba8Unorm") && smaller.contains("CGImageAlphaInfo.noneSkipLast"), "\(smaller)")
        #expect(images.contains("detail + mask + (width == nil ? [] : [day])"), "the smaller day has no smaller sizes of itself")
    }

    /// The tile's picture of the globe gives way to the drawn earth, so the way out of the tile begins only once that can be drawn: begun
    /// before, one saw the continents twice (Mac run 51505465372).
    @Test func theGlobeGrowsOnlyOnceItIsDrawn() throws {
        let way = AppSource.code(try AppSource.read("App/Albumist/Map/Earth/EarthModel+Way.swift"))
        #expect(try #require(AppSource.body(of: "func goOn(by seconds: Double)", in: way))
            .contains("now.part > 0 || now.waited >= Way.patience || isOpen && appear > 0 && now.room == motion.frame"))
        let load = try #require(AppSource.body(of: "func load()", in: AppSource.code(try AppSource.read("App/Albumist/Map/Earth/EarthRenderer.swift"))))
        #expect(load.contains("model.way != nil, let first = await EarthAhead.shared.given()"))
    }

    /// The globe and the passport come out of their tiles and go back (`TileOpening`) only where nothing speaks against it: never with Reduce
    /// Motion, never into a start page that looks different by now. A way that never ends lets no one wait, and what stands on the opened page
    /// comes once the thing has its place there.
    @Test func thePagesOpenOutOfTheirTilesOnlyWhenTheyMay() throws {
        let tile = AppSource.code(try AppSource.read("App/Albumist/Views/Start/StartWorldTile.swift"))
        #expect(try #require(AppSource.body(of: "private func open(", in: tile)).contains("guard !reduceMotion, let navigator else {"))
        let still = AppSource.code(try AppSource.read("App/Albumist/Views/Start/Tile/TileStill.swift"))
        #expect(still.contains("guard opening.isInSight(top: insets.top + Self.bar, bottom: Self.tabBar),"))
        let earth = AppSource.code(try AppSource.read("App/Albumist/Map/Earth/EarthScreen.swift"))
        let passport = AppSource.code(try AppSource.read("App/Albumist/Views/Passport/PassportView.swift"))
        for (page, code) in [("globe", earth), ("passport", passport)] {
            let close = try #require(AppSource.body(of: "private func close()", in: code), "\(page)")
            for part in ["still.isCurrent", "!reduceMotion", "return dismiss()"] {
                #expect(close.contains(part), "\(page): \(part)")
            }
            #expect(code.contains("navigator.leave(ifStill: mark, showBar: { showsTabBar = true })"), "\(page)")
            #expect(code.contains(".navigationTransition(.zoom(sourceID: Self.zoomSource, in: zoom))"), "\(page): iOS' own way when there is none")
        }
        #expect(earth.contains("Task.sleep(for: .seconds(3))") && earth.contains("earth.stopWaiting()") && !earth.contains("earth.arrive()"))
        #expect(try #require(AppSource.body(of: "private func close()", in: earth)).contains("earth.landing == 0"), "Apple's map does not shrink into a tile")
        // Whoever closes the page within these seconds is not thrown back into it.
        let way = AppSource.code(try AppSource.read("App/Albumist/Map/Earth/EarthModel+Way.swift"))
        #expect(try #require(AppSource.body(of: "func stopWaiting()", in: way)).contains("if way?.goesBack == false { arrive() }"))
        let watch = AppSource.code(try AppSource.read("App/Albumist/Views/Passport/PassportWay.swift"))
        #expect(try #require(AppSource.body(of: "func watch(", in: watch)).contains("if !Task.isCancelled, done == nil { arrive(turner) }"))
        #expect(passport.contains(".task { await way.watch(turner) }") && passport.contains(".allowsHitTesting(way.isOpen && !way.isClosing)"))
        let stage = AppSource.code(try AppSource.read("App/Albumist/Map/Earth/EarthStage.swift"))
        #expect(stage.contains(".allowsHitTesting(earth.opening == nil)"))
        #expect(stage.components(separatedBy: ".modifier(EarthArrives(earth: earth))").count == 4)
    }

    /// X on the passport scrolled down, and a tap on a trip within the quarter of a second it scrolls up; or Siri, Spotlight or a shortcut opens
    /// something during the way back of either: the page below stayed a picture of the start page that takes no tap, without an X and without
    /// the tab bar (finding Z612). It takes no tap from the X on, looks once more before it flies, and opens again when it cannot go.
    @Test func aPageThatCannotGoBackOpensAgain() throws {
        let still = AppSource.code(try AppSource.read("App/Albumist/Views/Start/Tile/TileStill.swift"))
        let leave = try #require(AppSource.body(of: "func leave(ifStill mark: Mark", in: still))
        #expect(leave.components(separatedBy: "guard self.mark == mark else { return false }").count == 3, "before and after the pause: \(leave)")
        let passport = AppSource.code(try AppSource.read("App/Albumist/Views/Passport/PassportView.swift"))
        let close = try #require(AppSource.body(of: "private func close()", in: passport))
        let marked = try #require(close.range(of: "way.isClosing = true")), scrolled = try #require(close.range(of: "scroll.scrollTo(edge: .top)"))
        let asked = try #require(close.range(of: "guard navigator.mark == mark else { return way.isClosing = false }"))
        let flies = try #require(close.range(of: "way.goBack(turner)")), opens = try #require(close.range(of: "way.open(turner)"))
        #expect(marked.lowerBound < scrolled.lowerBound && scrolled.lowerBound < asked.lowerBound && asked.lowerBound < flies.lowerBound
                && flies.lowerBound < opens.lowerBound)
        let way = AppSource.code(try AppSource.read("App/Albumist/Views/Passport/PassportWay.swift"))
        #expect(try #require(AppSource.body(of: "func open(_ turner: PassportTurner)", in: way)).contains("(isOpen, isClosing) = (true, false)"))
        let earth = AppSource.code(try AppSource.read("App/Albumist/Map/Earth/EarthScreen.swift"))
        #expect(try #require(AppSource.body(of: "private func leave(_ navigator: Navigator", in: earth)).contains("guard earth.stay() else { return }"))
        #expect(try #require(AppSource.body(of: "private func close()", in: earth)).components(separatedBy: "leave(navigator, ifStill: mark)").count == 3)
        for page in [passport, earth] { #expect(page.contains("showsTabBar = false")) }
    }

    /// iOS refuses an app in the background the graphics chip: left while the globe or its tile was drawn, Albumist said "lässt sich auf diesem
    /// iPhone gerade nicht zeichnen", and the tile stayed blue until the next launch (finding Z613). Both ask whether the app was there all along.
    @Test func whatFailedInTheBackgroundIsDrawnAgain() throws {
        let model = AppSource.code(try AppSource.read("App/Albumist/Map/Earth/EarthModel.swift"))
        let failed = try #require(AppSource.body(of: "func failed(_ message: String", in: model))
        let asked = try #require(failed.range(of: "!BackOnScreen.shared.stayed(since: begun)")), told = try #require(failed.range(of: "problem = message"))
        #expect(asked.lowerBound < told.lowerBound)
        let renderer = AppSource.code(try AppSource.read("App/Albumist/Map/Earth/EarthRenderer.swift"))
        let load = try #require(AppSource.body(of: "func load()", in: renderer))
        #expect(load.contains("begun = BackOnScreen.shared.times") && load.contains("model.failed(error.message, begun: begun)"))
        // Also when the small pictures from the tile are there already.
        #expect(try #require(AppSource.body(of: "private func loadAgain()", in: renderer)).contains("!isWhole, !inks.isEmpty, !isStopped, loading == nil"))
        #expect(AppSource.code(try AppSource.read("App/Albumist/Map/Earth/EarthScreen.swift")).contains("if now == .active { earth.needsPicture() }"))
        let store = AppSource.code(try AppSource.read("App/Albumist/Views/Start/Tile/TileGlobeStore.swift"))
        let show = try #require(AppSource.body(of: "func show(_ globe: TileGlobe", in: store))
        #expect(show.contains("begun = BackOnScreen.shared.times")
            && show.contains("if BackOnScreen.shared.stayed(since: begun) { return EarthDiagnostics.store("))
        let globe = AppSource.code(try AppSource.read("App/Albumist/Views/Start/Tile/StartGlobe.swift"))
        #expect(globe.contains("tries: store.tries)") && globe.contains(".onChange(of: BackOnScreen.shared.times) { store.cameBack() }"))
    }

    /// Nothing on the table moves by itself but the globe once, to a new trip: only where one sees it, never with Reduce Motion, in UI runs or
    /// while the first analysis finds one trip after the other.
    @Test func theGlobeTurnsOnlyWhereItIsSeen() throws {
        let globe = AppSource.code(try AppSource.read("App/Albumist/Views/Start/Tile/StartGlobe.swift"))
        #expect(globe.contains("turns: !reduceMotion && model.analysedOnce && TravelStageDay.isCalm)"))
        #expect(globe.contains(".onScrollVisibilityChange(threshold: 0.6) { isInSight = $0 }"))
        #expect(globe.contains("if reduceMotion { store.arrive() } else { await store.turn() }"))
        #expect(try #require(AppSource.body(of: "private var turnsNow: Bool", in: globe)).contains("store.next != nil && isSeen"))
        let seen = try #require(AppSource.body(of: "private var isSeen: Bool", in: globe))
        for rule in ["isInSight", "model.isOnScreen", "$0.showing && $0.path.isEmpty"] { #expect(seen.contains(rule), "\(rule): \(seen)") }
        #expect(!globe.contains("TimelineView") && !globe.contains("repeatForever"))
        let shader = try AppSource.read("App/Albumist/Map/Earth/EarthShader.swift")
        #expect(shader.contains("inks[here].level.x > 0.0 ? 1.0 : 0.0"), "a country whose colour only comes has its place from the start")
    }

    /// The shader reads the numbers in the order Swift writes them.
    @Test func theShaderReadsWhatIsWritten() throws {
        let renderer = AppSource.code(try AppSource.read("App/Albumist/Map/Earth/EarthRenderer.swift"))
        let shader = try AppSource.read("App/Albumist/Map/Earth/EarthShader.swift")
        let written = try #require(AppSource.body(of: "struct Uniforms", in: renderer))
        let read = try #require(shader.components(separatedBy: "struct EarthUniforms {").last?.components(separatedBy: "};").first)
        let fields = written.matches(of: #/\b([a-z]\w*)(?=\s*[:,=])/#).map { String($0.1) }
        let wanted = read.matches(of: #/float\d?\s+(\w+);/#).map { String($0.1) }
        #expect(fields == wanted && wanted.count == 14, "\(fields) \(wanted)")
    }
}
