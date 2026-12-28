import Foundation
import Testing
import AlbumistTestSupport

/// The way from the start page's photo into the film and back (A204), as far as the app's source tells it: the rules themselves are
/// `TravelStageWayTests`, what is seen is the film box's probe `stage` (`stage_frames.py`).
@Suite("Startseite: the way into the film, in the app")
struct TravelStageFlightSourceTests {
    private static let book = "App/Albumist/Map/World/Film/Book/"
    private static let flight = "App/Albumist/Views/Start/Stage/TravelStageFlight.swift"

    private static func code(_ path: String) throws -> String { AppSource.code(try AppSource.read(path)) }

    private static func inOrder(_ parts: [String], in text: String) -> Bool {
        var from = text.startIndex
        for part in parts {
            guard let found = text.range(of: part, range: from..<text.endIndex) else { return false }
            from = found.upperBound
        }
        return true
    }

    /// No free film left: the purchase sheet comes, and the photo has not moved.
    @Test("The gate of the free films decides before anything moves, a second tap does nothing, and after 0.6 s the page says that it loads")
    func gateFirst() throws {
        let flight = try Self.code(Self.flight)
        let play = try #require(AppSource.body(of: "func play(_ trip: AlbumistID, model: AppModel, purchases: Purchases)", in: flight))
        #expect(play.contains("guard stage == nil, !isPressed, !model.travel.films.starting else { return }"))
        #expect(play.contains("model.travel.films.start({ await model.travel.film(trip, in: model) }, purchases: purchases, answered: answered, "
                              + "play: { admitted = $0 })"))
        #expect(play.contains("if let admitted { await begin(admitted, model, tapped: tapped) }"))
        for moves in ["present(", "TravelBookStage(", "toTop", "slot."] { #expect(!play.contains(moves), "\(moves) before the gate has answered") }
        #expect(flight.contains("static let saysLoadingAfter = Duration.milliseconds(600)"))
        // Whatever the answer is, the button answers again.
        #expect(Self.inOrder(["await begin(", "says.cancel()", "(isPressed, isLoading) = (false, false)"], in: play))
        let start = try #require(AppSource.body(of: "func start(_ ask:", in: try Self.code("App/Albumist/Map/World/Film/FilmStart.swift")))
        #expect(start.contains("defer { answered?() }"))
    }

    @Test("The film's screen comes only once the page stands at its top, the show rests and the album lies exactly over the photo")
    func begins() throws {
        let begin = try #require(AppSource.body(of: "private func begin(_ request: FilmRequest, _ model: AppModel, tapped: Double) async",
                                                in: try Self.code(Self.flight)))
        #expect(Self.inOrder(["await album(photo, request, model, tapped: tapped)", "await toTop?()", "while !isAtRest,", "!slot.fillsScreen",
                              "presentedViewController == nil else { return }", "let made = TravelBookStage(", "request.stage = made",
                              "present(request, false)"],
                             in: begin))
        // Reduce Motion, heat and little memory: no album, the screen fades in, and the report says why.
        #expect(begin.contains("TravelStageMeasurement(problem: request.book == nil ?") && begin.contains(": obstacle), book: TravelBookPlayer?"))
        #expect(begin.contains("made.stillStands = { [weak self] in self?.photo == photo }"))
        // The film's screen did not come: the page stays, and answers.
        #expect(Self.inOrder(["guard self?.stage === made, !made.isOpen else { return }", "present(nil, false)", "self?.ended()"], in: begin))
    }

    /// What the system would move by itself is what tore the draft's end: the old last picture came once more.
    @Test("Nothing of the system's motion lies over the way, and the page is seen through the film's screen only then")
    func noSystemMotion() throws {
        let flight = try Self.code(Self.flight)
        let show = try #require(AppSource.body(of: "private func show(_ request: FilmRequest?, _ isAnimated: Bool)", in: flight))
        #expect(Self.inOrder(["transaction.disablesAnimations = !isAnimated", "withTransaction(transaction) { film = request }"], in: show))
        #expect(flight.contains("onClose: { show(nil, request.stage == nil) }") && flight.contains("TravelStageBackground(isClear: request.stage != nil)"))
        #expect(flight.contains("if isClear { content.presentationBackground(.clear) } else { content }"))
        for file in ["TravelBookStage.swift", "TravelBookCanvasHost.swift"] {
            let text = try Self.code(Self.book + file)
            for motion in ["withAnimation", ".animation(", ".transition(", "UIView.animate"] { #expect(!text.contains(motion), "\(file): \(motion)") }
        }
    }

    @Test("There is one canvas for the album: it goes over in the very picture in which the film's screen is seen, and back the same way")
    func oneCanvas() throws {
        let stage = try Self.code(Self.book + "TravelBookStage.swift")
        let flight = try Self.code(Self.flight)
        #expect(!stage.contains("TravelBookCanvas(") && !flight.contains("TravelBookCanvas("))
        let over = try #require(AppSource.body(of: "private func goOver()", in: stage)).filter { !$0.isWhitespace }
        #expect(over.contains("inOnePicture{host.take(book.canvas)screen?.alpha=1}hasGoneOver=true"))
        let close = try #require(AppSource.body(of: "func close(_ player: FilmPlayer?, book playing: TravelBookPlayer?,", in: stage))
            .filter { !$0.isWhitespace }
        #expect(close.contains("inOnePicture{slot.take(playing.canvas)screen?.alpha=0}"))
        #expect(close.contains("way.turnBack(way:playing.clock.score.way(playing.clock.time)??0)playing.turnBack()"))
        let host = try Self.code(Self.book + "TravelBookCanvasHost.swift")
        #expect(host.contains("if let stage, stage.keeps(canvas) { stage.host = host } else { host.take(canvas) }"))
        // The film's screen is unseen before its first picture, and never the page's own.
        let appeared = try #require(AppSource.body(of: "func appeared(on view: UIView?)", in: stage))
        #expect(Self.inOrder(["guard !hasOpened else { return }", "view.alpha = 0", "book?.start()"], in: appeared))
        #expect(host.contains("controller.parent == nil, controller.presentingViewController != nil"))
    }

    @Test("✕ and „Fertig“ ask the stage first, „Nochmal“ stays on it, and an album closed on its way is not one that was seen")
    func closes() throws {
        let film = try Self.code("App/Albumist/Map/World/Film/TripFlightView.swift")
        let close = try #require(AppSource.body(of: "private func close()", in: film))
        #expect(Self.inOrder(["closing = true", "!stage.isClosed { return stage.close(player, book: album.book) { close() } }", "player?.stop()", "onClose()"],
                             in: close))
        #expect(film.contains("if begins, !closing, !request.isCheck, let trip = request.tripID { TravelBookSeen.insert(trip) }"))
        let again = try #require(AppSource.body(of: "private func playAgain()", in: try Self.code("App/Albumist/Views/Start/StartTravel.swift")))
        #expect(Self.inOrder(["next.stage = request.stage", "films.start(next"], in: again))
        // The way back is worked out from the stage's own clock, and whatever takes the film's screen away leaves the page whole.
        let flight = try Self.code(Self.flight)
        #expect(flight.contains("onDismiss: { flight.ended() }") && flight.contains(".onChange(of: film == nil) { _, isGone in if isGone { flight.ended() } }"))
        let nothing = try #require(AppSource.body(of: "private func leaveNothing()", in: try Self.code(Self.book + "TravelBookStage.swift")))
        for left in ["rest()", "way.reset()", "slot.empty()", "(words, sheet, hidesBars, growing) = (1, 0, false, nil)"] { #expect(nothing.contains(left)) }
    }

    @Test("Nothing stays halfway when the app leaves the screen, and the album made ready goes when memory is short or the page is left")
    func interrupted() throws {
        let host = try Self.code(Self.book + "TravelBookCanvasHost.swift"), flight = try Self.code(Self.flight)
        #expect(host.contains(".onChange(of: scenePhase) { if scenePhase != .active { stage?.settle() } }"))
        // Nor when it had left the screen before the film came (Z607; the rule is `TravelStageWay.beforeIt`).
        let begins = try #require(AppSource.body(of: "private func begins() -> Bool", in: try Self.code(Self.book + "TravelBookStage.swift")))
            .filter { !$0.isWhitespace }
        #expect(begins.contains("isShown:book.isShown,isHeld:!book.clock.isRunning,waits:waits)"))
        let skipped = try #require(begins.range(of: "case.isSkipped:"))
        #expect(begins[skipped.upperBound...].contains("settle()returnfalse}"))
        #expect(flight.contains("UIApplication.didReceiveMemoryWarningNotification)) { _ in flight.release() }"))
        #expect(flight.contains("isWanted: isOnPage && scenePhase == .active && flight.stage == nil && film == nil && !isLocked"))
        #expect(flight.contains("guard wanted.isWanted else { return flight.release() }"))
        let release = try #require(AppSource.body(of: "func release()", in: flight))
        #expect(Self.inOrder(["guard stage == nil, let ready else { return }", "ready.book.close()", "slot.empty()"], in: release))
    }

    /// Z614: little memory, the app not in front or a new map closes the album that is ready, also while the page still comes to rest after
    /// the tap. The film took it all the same: dark for seconds, then no beginning.
    @Test("An album that was closed is none")
    func closedMeanwhile() throws {
        let begin = try #require(AppSource.body(of: "private func begin(_ request: FilmRequest", in: try Self.code(Self.flight)))
        let rests = try #require(begin.range(of: "while !isAtRest")), closed = try #require(begin.range(of: "if book?.isOver == true { (book, "))
        let made = try #require(begin.range(of: "TravelBookStage(photo:"))
        #expect(rests.lowerBound < closed.lowerBound && closed.lowerBound < made.lowerBound)
        #expect(!begin[closed.upperBound..<made.lowerBound].contains("await"), "it may be closed after the look")
        let begun = try #require(AppSource.body(of: "func begun() -> TravelBookPlayer?", in: try Self.code(Self.book + "TravelBookStage.swift")))
        #expect(begun.contains("return isTaken || book?.isOver == true ? nil : book"))
    }

    /// The accepted draft: „Weiche Blende auf das stehende Album mit dem Foto (1,9 s)“, and nothing travels.
    @Test("Without motion the closed album lies there for 1.9 s if it was ready, then the film begins as it does today")
    func calm() throws {
        let stage = try Self.code(Self.book + "TravelBookStage.swift"), flight = try Self.code(Self.flight)
        #expect(stage.contains("private static let stands = 1.9") && stage.contains("way = TravelStageWay(isCalm: book == nil)"))
        #expect(flight.contains("let still = book == nil && isUseful && measured.problem == obstacle && ready?.photo == photo"))
        let film = try Self.code("App/Albumist/Map/World/Film/TripFlightView.swift")
        let prepare = try #require(AppSource.body(of: "private func prepare() async", in: film))
        #expect(Self.inOrder(["await request.stage?.stood()", "let titleSince = CACurrentMediaTime()"], in: prepare), "its title card begins only then")
        // Over the title card and under the buttons.
        #expect(Self.inOrder(["FilmTitleCard(", "TravelBookStillLayer(stage: request.stage)", "let controls = FilmControls("], in: film))
    }

    @Test("The start page's photo lies in the middle of the closing row; films from elsewhere have the trip's photo on the cover")
    func photo() throws {
        let farewell = try Self.code(Self.book + "TravelBookFarewellPlayer.swift")
        let landings = try #require(AppSource.body(of: "private func landings(", in: farewell))
        #expect(landings.contains("TravelBookFlock.row(own:") && landings.contains("if row?[index] == .title { titleIndex = landings.count }"))
        let beginning = try Self.code(Self.book + "TravelBookBeginning.swift")
        #expect(beginning.contains("if asked.cover == nil { asked.cover = if let stage { stage.cover } else { await asked.titlePicture() } }"))
        #expect(try Self.code("App/Albumist/Map/World/WorldMapData.swift").contains("?.coordinate, cover: cover(trip))"))
        // Only a sharp one, and it may not keep the album waiting.
        let cover = try #require(AppSource.body(of: "func titlePicture() async -> CGImage?", in: try Self.code(Self.book + "TravelBookRequest.swift")))
        #expect(cover.contains("ThumbnailRequest.isSharp(") && cover.contains("Task.sleep(for: .milliseconds(800))"))
    }

    @Test("The report has the last way: why there was none, how long it took, and the pictures left out")
    func report() throws {
        let stage = try Self.code(Self.book + "TravelBookStage.swift")
        #expect(stage.contains("WorldMapDiagnostics.store(stage: measurement)"))
        #expect(stage.contains("measurement.picture(after: gap, period: link.duration, isBack: isBack)"))
        let lines = try #require(AppSource.body(of: "static func lines() -> [String]", in: try Self.code("App/Albumist/Map/World/WorldMapDiagnostics.swift")))
        #expect(lines.contains("load(TravelStageMeasurement.self, stageKey).map { [$0.line] } ?? []"))
    }
}
