import Foundation
import Testing
import AlbumistTestSupport

/// The album around the trip film (A185) where only the app's own code decides: what it draws the film's last picture from, and how long it
/// waits for Apple's picture of the country. What it draws is worked out and tested in `AlbumistMapTests` (`TravelBook...`).
@Suite("Reisealbum: the app's part")
struct TravelBookSourceTests {
    private static func code(_ name: String) throws -> String {
        AppSource.code(try AppSource.read("App/Albumist/Map/World/Film/Book/" + name))
    }

    /// In recordings 51295351566 and 51310716013 the film's last picture lay black in the closing album: a copy of a view (`drawHierarchy`) does
    /// not hold what the graphics chip draws, first the map, then the light, which even blacked out the still below it. Apple's still does, with
    /// everything on it drawn layer by layer (`TravelBookStillTests` on the Mac), and without one today's ending plays.
    @Test("The film's last picture is Apple's own still of the map, and nothing in the film copies a view from the screen")
    func lastPicture() throws {
        let still = try Self.code("TravelBookStill.swift"), farewell = try Self.code("TravelBookFarewellPlayer.swift")
        #expect(still.contains("flight.lens.still(of: flight.camera(at: flight.farewell ?? flight.duration))"))
        let made = try #require(AppSource.body(of: "static func picture(_ ground: CGImage, of map: FilmMap) -> Picture?", in: still))
        #expect(made.contains("sky: map.atmosphere.glows") && made.contains("map.light.cachedDots.solid"))
        for file in try AppSource.swiftFiles(under: "App/Albumist/Map/World/Film") {
            #expect(!AppSource.code(try AppSource.read(file)).contains("drawHierarchy"), "\(file)")
        }
        let load = try #require(AppSource.body(of: "private func load(_ favourite: @MainActor (Int) -> UIImage?) async", in: farewell))
        let black = try #require(load.range(of: "if let found = ground, TravelBookStill.isBlack(found) == true { ground = nil }"))
        let gives = try #require(load.range(of: "guard ground != nil else {")), ready = try #require(load.range(of: "(made, renderer, true)"))
        #expect(black.upperBound < gives.lowerBound && gives.upperBound < ready.lowerBound)
        // The proof tells a picture nobody could read from a good one.
        #expect(farewell.contains("laid.draft.picture.flatMap(TravelBookStill.isBlack) ?? true"))
    }

    /// Drawn as a whole as the album began, it held the film for 188 to 230 ms on an iPhone (Z517, K1; diagnosis of Build 138).
    @Test("The last picture is drawn off the main thread while the camera rests; the album's first moment has only the places' marks left")
    func lastPictureAhead() throws {
        let farewell = try Self.code("TravelBookFarewellPlayer.swift"), printer = try Self.code("TravelBookPrinter.swift")
        let lay = try #require(AppSource.body(of: "func lay()", in: farewell)), take = try #require(AppSource.body(of: "func take()", in: farewell))
        #expect(lay.contains("await TravelBookPrinter(press: press).last(picture)") && !lay.contains("marks(on:"))
        let before = try #require(printer.range(of: "func last(_ picture: TravelBookStill.Picture)"))
        #expect(printer[..<before.lowerBound].trimmingCharacters(in: .whitespacesAndNewlines).hasSuffix("@concurrent"))
        #expect(take.contains("if laid == nil { layNow() }") && take.contains("press.again(laid.draft, marks.map"))
        // Nothing of the screen goes along to the other thread, and no layer at all: Core Animation is not made for that.
        let still = try Self.code("TravelBookStill.swift")
        let picture = try #require(AppSource.body(of: "struct Picture: @unchecked Sendable", in: still))
        for word in ["UIView", "FilmMap", "CALayer", ".render(in:", "UIGraphics"] { #expect(!picture.contains(word), "\(word)") }
        let goodbye = try #require(AppSource.body(of: "func sayGoodbye()", in: try Self.code("TravelBookLayers.swift")))
        let ahead = try #require(goodbye.range(of: "if time > -TravelBookFarewellPlayer.rest, time < 0 { farewell.lay() }"))
        let stands = try #require(goodbye.range(of: "playback.stand(before: farewell.isWaiting ? starts : nil)"))
        #expect(ahead.upperBound < stands.lowerBound && farewell.contains("static let rest = 0.55"))
    }

    /// In the same recording the land rose white: Apple's picture took longer than the nine seconds it was given.
    @Test("The country waits for Apple's picture and stands in paper meanwhile; the album is told once that is settled, whichever way")
    func country() throws {
        let player = try Self.code("TravelBookPlayer+Country.swift"), land = try Self.code("TravelBookLand.swift")
        #expect(land.contains("static let patience = Duration.seconds(3), timeLimit = Duration.seconds(30)"))
        let load = try #require(AppSource.body(of: "func loadLand()", in: player))
        let paper = try #require(load.range(of: "await self?.make(parts, colours: nil, machine)"))
        let picture = try #require(load.range(of: "if let image = await picture"))
        let settled = try #require(load.range(of: "landIsReady = true"))
        #expect(paper.upperBound < picture.lowerBound && picture.upperBound < settled.lowerBound)
        #expect(player.components(separatedBy: "landIsReady = true").count == 2, "the paper alone must not let the album go on")
        // A country that comes after its page opened is only for the end.
        let show = try #require(AppSource.body(of: ["private func show("], in: player))
        #expect(show.contains("guard clock.time <= clock.score.holds + 0.1"))
    }

    /// The closing album gave up for good when the country was not there at the first try, although it was on its way (Z517, K5).
    @Test("The closing album looks for the country with every picture until the film's end begins, and says so when it never came")
    func lateCountry() throws {
        let farewell = AppSource.code(try AppSource.read("App/Albumist/Map/World/Film/Book/TravelBookFarewellPlayer.swift"), keepStrings: true)
        let prepare = try #require(AppSource.body(of: "func prepare(favourite: @escaping @MainActor (Int) -> UIImage?)", in: farewell))
        let guarded = try #require(prepare.range(of: "guard task == nil, !isReady, problem == nil, book.land != nil else { return }"))
        let begins = try #require(prepare.range(of: "task = Task {"))
        #expect(guarded.upperBound <= begins.lowerBound)
        let givesUp = try #require(AppSource.body(of: "func giveUp()", in: farewell))
        #expect(givesUp.contains("if problem == nil { problem = book.land == nil ? \"country\" : \"late\" }"))
    }

    /// Whoever closes the film stops what it still asks Apple for (Z517, K3): a cancelled task alone does not stop the maker of the pictures.
    @Test("Neither the time limit nor a closed film leaves Apple's maker of pictures at work")
    func snapshotsStop() throws {
        for (file, what) in [("Book/TravelBookStill.swift", "static func taken("), ("FilmGroundPatches.swift", "private static func taken(")] {
            let source = AppSource.code(try AppSource.read("App/Albumist/Map/World/Film/" + file))
            let taken = try #require(AppSource.body(of: what, in: source), "\(file)")
            let cancelled = try #require(taken.range(of: "} onCancel: {"), "\(file)")
            let stops = try #require(taken.range(of: "if picture == nil { snapshotter.cancel() }"), "\(file)")
            #expect(taken.contains("await withTaskCancellationHandler {") && cancelled.upperBound <= stops.lowerBound, "\(file)")
        }
    }
}
