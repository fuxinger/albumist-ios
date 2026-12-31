import Foundation
import Testing
import AlbumistTestSupport

/// Audit 9.12.2026, KAUF-06: every way a film starts goes through the one gate of the free films (`FilmStart`), and a
/// film takes its free film only after about ten seconds of playing (E30-28 (1)); KAUF-02, KAUF-03 and N-01: the album
/// gates count per album and decide only once the counts and the purchase are read. The app does not build on Linux:
/// its code is read here (`AppSource`). The rules are `FreeFilmsTests`, `FilmWatchClockTests` and
/// `FreeAlbumGateAndLateAlbumTests`; the app's counts `PurchasesFilmsTests` (Mac).
@Suite("Free films and albums: every start goes through its gate")
struct FilmGateSourceTests {
    static func sources() throws -> [(file: String, source: String)] {
        try AppSource.swiftFiles(under: "App/Albumist").map { ($0, try AppSource.read($0)) }
    }

    /// What `name` is set to in `code` (`name = …`, also `self.name = …`; a `let` or `var` of that name sets nothing),
    /// each up to the end of its statement.
    static func assignments(to name: String, in code: String) throws -> [String] {
        let regex = try NSRegularExpression(pattern: "(?<![\\w$])(?<!let )(?<!var )\(name) = ([^\\n;}]*)")
        let text = code as NSString
        return regex.matches(in: code, range: NSRange(location: 0, length: text.length))
            .map { text.substring(with: $0.range(at: 1)).trimmingCharacters(in: .whitespaces) }
    }

    /// Every film request of the app is made with the trip as the free films count it and the homes nothing near goes to Apple
    /// (Z469), both by the map's data, and only as `FilmRequest(…)`, which this finds: never by `.init`. A film the self-test of Fuchs' own
    /// builds plays is none he watched: no free film goes (`OwnerCheckSourceTests.itsFilmsAreNotWatched`). Only the invented trip of those
    /// builds (`OwnWorldSourceTests`) has neither: nobody took it and nobody lives near it.
    @Test func everyFilmRequestCarriesItsFreeFilm() throws {
        var made: [String] = []
        for (file, source) in try Self.sources() {
            for arguments in AppSource.calls(of: "FilmRequest(", in: source) {
                made.append(file)
                let given = arguments.filter { !$0.isWhitespace }
                if file.hasSuffix("/OwnWorldRequest.swift"), given.contains("stops:trip.stops,home:nil"), given.contains("free:nil") { continue }
                let isCheck = file.hasSuffix("OwnerFilms.swift") && given.contains("free:nil,homes:map.summary?.homes(of:trip)")
                #expect(isCheck || ["map", "data"].contains { given.contains("free:\($0).freeFilm(trip),homes:\($0).summary?.homes(of:trip)") },
                        "\(file): FilmRequest(\(arguments))")
            }
            let code = AppSource.code(source)
            #expect(!code.contains("FilmRequest.init(") && !code.contains(".init(trip:"), "\(file)")
        }
        #expect(made.contains("App/Albumist/Views/Start/StartTravel.swift"))
        #expect(made.contains("App/Albumist/Map/World/WorldMapView.swift"))
    }

    /// The start page plays a film only with what the gate let play: its big trip, a trip's "▶" and, in the film,
    /// "Nochmal". The purchase sheet plays the film it was shown for, once bought; while the purchase is not read a note
    /// comes instead, in the film too.
    @Test func theStartPagesFilmsAskTheGate() throws {
        let sections = try AppSource.read("App/Albumist/Views/Start/StartSections.swift")
        let play = AppSource.code(try #require(AppSource.body(of: "private func play(_ id: AlbumistID)", in: sections)))
        #expect(play.contains("travel.films.start({ await travel.film(id, in: model) }, purchases: purchases, play: playFilm)"))
        #expect(AppSource.code(sections).contains(".filmGate(travel.films, play: playFilm)"))
        // `playFilm` is handed only to the gate, never called on its own.
        #expect(AppSource.calls(of: "playFilm(", in: sections).isEmpty)
        // The shelf's "▶" calls `play(_:)`, the stage's button the way into the film, which asks the same gate (`TravelStageFlight.play`).
        let plays = ["hero.trip, model: model, purchases: purchases", "proposal.id"]
        #expect(AppSource.calls(of: "play(", in: sections) == plays)

        let travel = try AppSource.read("App/Albumist/Views/Start/StartTravel.swift")
        let again = AppSource.code(try #require(AppSource.body(of: "private func playAgain()", in: travel)))
        #expect(again.contains("films.start(next, purchases: purchases) { request = $0 }"))
        let film = AppSource.code(try #require(AppSource.body(of: ["struct StartFilm", "var body: some View"], in: travel)))
        #expect(film.contains("TripFlightView(request: request, onClose: onClose, onAgain: playAgain)"))
        #expect(film.contains(".filmGate(films) { request = $0 }"))

        let gate = try AppSource.read("App/Albumist/Map/World/Film/FilmStart.swift")
        let known = AppSource.code(try #require(AppSource.body(of: "func start(_ request: FilmRequest, purchases: Purchases,", in: gate)))
        #expect(known.contains("start({ request }, purchases: purchases, play: play)"))
        let start = AppSource.code(try #require(AppSource.body(of: "func start(_ ask:", in: gate)))
        #expect(start.contains("guard !starting else { return }"))
        // Still wanted when the answers come: a film closed meanwhile starts no other (Z823).
        #expect(start.contains("guard let request = await ask(), isWanted() else { return }"))
        #expect(start.contains("let outcome = await FilmStart.decide(request, purchases: purchases)"))
        #expect(start.contains("guard isWanted() else { return }"))
        #expect(start.contains("switch outcome {"))
        #expect(start.contains("case .play(let request): play(request)"))
        #expect(start.contains("case .unlock(let request): unlock = request"))
        #expect(start.contains("case .wait: waitNote = true"))
        let sheets = AppSource.code(try #require(AppSource.body(of: ["struct FilmGateSheets", "func body(content: Content)"], in: gate)))
        #expect(sheets.contains(".sheet(item: $starter.unlock, onDismiss: playBought) { request in"))
        #expect(sheets.contains("UnlockSheet(reason: .film) { starter.afterUnlock = request }"))
        #expect(sheets.contains(".alert(AppMessage.purchaseNotRead.title, isPresented: $starter.waitNote) {"))
        let bought = AppSource.code(try #require(AppSource.body(of: "private func playBought()", in: gate)))
        #expect(bought.contains("guard let request = starter.afterUnlock else { return }"))
        #expect(bought.contains("play(request)"))
        // The gate is asked only there.
        var asks: [String] = []
        for (file, source) in try Self.sources() where !AppSource.calls(of: "FilmStart.decide(", in: source).isEmpty {
            asks.append(file)
        }
        #expect(asks == ["App/Albumist/Map/World/Film/FilmStart.swift"])
    }

    /// The start page's film is only what the gate let play: the overview sets it from `playFilm` and hands it to the stage's way into
    /// the film (`travelStageFilm`, A204), which clears it on closing; in the film only its own gate changes it ("Nochmal", the
    /// purchase sheet).
    @Test func theStartPagesFilmIsSetOnlyByTheGate() throws {
        let overview = AppSource.code(try AppSource.read("App/Albumist/Views/OverviewView.swift"))
        #expect(try Self.assignments(to: "film", in: overview) == ["$0", "$0"])
        // The page's own films, and the new country's at the end of the passport's moment.
        #expect(overview.components(separatedBy: "playFilm: { film = $0 }").count == 3)
        #expect(overview.components(separatedBy: "$film").count == 2)
        #expect(overview.contains(".travelStageFilm(flight, film: $film, again: { model.travel.film($0, home: model.homes) })"))
        #expect(!overview.contains("fullScreenCover("), "the film shown past the stage's way")
        let travel = try AppSource.read("App/Albumist/Views/Start/StartTravel.swift")
        let film = AppSource.code(try #require(AppSource.body(of: "struct StartFilm", in: travel)))
        #expect(try Self.assignments(to: "request", in: film) == ["$0", "$0"])
        #expect(!film.contains("$request"))
    }

    /// The films of a trip in the passport and of „Neues Land!“ ask the same gate (E30-109).
    @Test func thePassportsFilmsAskTheGate() throws {
        let view = AppSource.code(try AppSource.read("App/Albumist/Views/Passport/PassportView.swift"))
        #expect(try Self.assignments(to: "film", in: view) == ["$0", "nil", "$0"])
        #expect(view.contains(".filmGate(films) { film = $0 }"))
        #expect(view.contains("films.start({ await model.travel.film(id, in: model) }, purchases: purchases, play: { film = $0 })"))
        let moment = AppSource.code(try AppSource.read("App/Albumist/Views/Start/PassportMomentGate.swift"))
        #expect(moment.contains("model.travel.films.start({ await model.travel.film(film, in: model) }, purchases: purchases, play: playFilm)"))
        #expect(AppSource.calls(of: "playFilm(", in: moment).isEmpty)
    }

    /// „▶“ on the globe's cards (E30-111; second check, M4).
    @Test func theGlobesFilmsAskTheGate() throws {
        let screen = AppSource.code(try AppSource.read("App/Albumist/Map/Earth/EarthScreen.swift"))
        #expect(try Self.assignments(to: "film", in: screen) == ["$0", "nil", "$0"])
        #expect(screen.contains(".filmGate(films) { film = $0 }"))
        #expect(screen.contains("films.start({ await model.travel.film(id, in: model) }, purchases: purchases, play: { film = $0 })"))
        for (file, source) in try Self.sources() where file.hasPrefix("App/Albumist/Map/Earth/") && !file.hasSuffix("/EarthScreen.swift") {
            #expect(!AppSource.code(source).contains("FilmRequest"), "\(file) starts a film of its own")
        }
    }

    /// The map plays a film only with what the gate let play (KAUF-06; second check 9.12.2026, M4): the sheet's "Reise
    /// abspielen" and the film's "Nochmal" each through their own gate (`FilmStarter`), never by setting the film.
    @Test func theMapsFilmsAskTheGate() throws {
        let map = try AppSource.read("App/Albumist/Map/World/WorldMapView.swift")
        let code = AppSource.code(map)
        let play = AppSource.code(try #require(AppSource.body(of: "private func play(_ trip: MapTrip, through starter: FilmStarter)", in: map)))
        #expect(play.contains("starter.start({") && play.contains("}, purchases: purchases,") && play.contains("play: playFilm)"))
        #expect(AppSource.calls(of: "play(", in: map).sorted() == ["$0, through: films", "trip, through: filmsAgain"])
        #expect(code.contains(".filmGate(films, play: playFilm)"))
        #expect(code.contains(".filmGate(filmsAgain, play: playFilm)"))
        // Set only by what the gate let play (`playFilm`), cleared by `stopFilm`; `playFilm` is handed only to the gates.
        #expect(try Self.assignments(to: "playing", in: code) == ["request", "nil"])
        let set = AppSource.code(try #require(AppSource.body(of: "private func playFilm(_ request: FilmRequest)", in: map)))
        #expect(set.contains("playing = request"))
        #expect(AppSource.calls(of: "playFilm(", in: map).isEmpty)
        #expect(!code.contains("$playing"))
    }

    /// The lock on a trip's "Film abspielen" and the line under the big trip's are the core's (`FilmGate.badge`,
    /// `FilmBadgeTests`), read with the trip as the free films count it.
    @Test func theLockAndTheLineAreTheCoresBadge() throws {
        let gate = try AppSource.read("App/Albumist/Map/World/Film/FilmStart.swift")
        let badge = AppSource.code(try #require(AppSource.body(of: "func filmBadge(_ free: FreeFilm?, offer: Bool = false)", in: gate)))
        #expect(badge.contains("guard let free else { return .nothing }"))
        #expect(badge.contains("FilmGate.badge(free.trip, in: free.trips, ledger: films, device: device, purchase: purchaseState, offer: offer)"))
        let travel = AppSource.code(try AppSource.read("App/Albumist/Views/Start/StartTravel.swift"))
        #expect(travel.contains("let locked = purchases.filmBadge(free).isLocked"))
        let hero = try StartPageSourceTests.stage()
        #expect(hero.components(separatedBy: "icon: { FilmPlayGlyph(locked: locked) }").count == 3, "on the photo and under it")
        #expect(hero.components(separatedBy: "locked: badge.isLocked").count == 3)
        #expect(hero.contains("locked ? Text(\"\\(title) als Film abspielen, mit der Vollversion\") : Text(\"\\(title) als Film abspielen\")"))
        let sections = AppSource.code(try AppSource.read("App/Albumist/Views/Start/StartSections.swift"))
        #expect(sections.contains("purchases.filmBadge(travel.freeFilm(hero.trip), offer: hero.reason.isOffer)"))
        #expect(sections.contains("badge: badge(hero), stage: stage") && sections.contains("StartFreeFilmsLine(badge: badge(hero))"))
        #expect(sections.contains("free: travel.freeFilm(proposal.id)"))
        let card = AppSource.code(try AppSource.read("App/Albumist/Views/Start/StartTripCard.swift"))
        #expect(card.contains("TripPlayButton(title: text.title, free: free, action: onPlay)"))
    }

    /// A trip's page plays its film too ("Film abspielen" in the bar and "▶" on the photo, Entwurf A, E30-100): through the
    /// same gate, with the same lock, and "Nochmal" in the film through the film's own gate (`StartFilm`).
    @Test func theTripPagesFilmAsksTheGate() throws {
        let words = try AppSource.read("App/Albumist/Views/Start/TripWords.swift")
        let page = AppSource.code(try #require(AppSource.body(of: "struct TripPageFilm: ViewModifier", in: words)))
        #expect(page.contains("films.start({ await model.travel.film(id, in: model) }, purchases: purchases, play: { film = $0 })"))
        #expect(page.contains(".filmGate(films) { film = $0 }"))
        #expect(page.contains("StartFilm(request: request, again: { model.travel.film($0, home: model.homes) }, onClose: { film = nil })"))
        #expect(try Self.assignments(to: "film", in: page) == ["$0", "$0", "nil"])
        #expect(page.components(separatedBy: "$film").count == 2, "the film set by something else than the gate")
        // The page only names its trip; the bar and the photo show the lock where a tap shows the purchase sheet.
        let views = AppSource.code(try AppSource.read("App/Albumist/Views/ProposalViews.swift"), keepStrings: true)
        #expect(try Self.assignments(to: "playing", in: views) == ["proposal.id", "proposal.id"])
        #expect(views.contains(".modifier(TripPageFilm(playing: $playing))"))
        #expect(AppSource.calls(of: "TripPageBar(", in: views).allSatisfy { $0.contains("free: model.travel.freeFilm(proposal.id)") })
        #expect(AppSource.calls(of: "TripCoverPlay(", in: views) == ["free: model.travel.freeFilm(proposal.id)"])
        let bar = AppSource.code(try AppSource.read("App/Albumist/Views/TripPageBar.swift"), keepStrings: true)
        let film = try #require(AppSource.body(of: "private var film: some View", in: bar))
        #expect(film.contains("let locked = purchases.filmBadge(free).isLocked"))
        #expect(film.contains("icon: { FilmPlayGlyph(locked: locked) }"))
        #expect(film.contains("locked ? Text(\"\\(title) als Film abspielen, mit der Vollversion\") : Text(\"\\(title) als Film abspielen\")"))
        let cover = try #require(AppSource.body(of: "struct TripCoverPlay: View", in: bar))
        #expect(cover.contains("if purchases.filmBadge(free).isLocked { FilmLockBadge() }"))
        // Neither without full access, where the page's one filled button is "Einstellungen öffnen".
        #expect(views.contains("private var playsAsFilm: Bool { isTrip && !needsFullAccess && model.travel.plays(proposal.id) }"))
    }

    /// The trips' films are known wherever a trip's page opens, also before the start page loaded them (a suggestion opened
    /// by Siri or from Spotlight; BEFUNDE Z291): the page loads them itself, once for both pages.
    @Test func aTripsPageLoadsTheFilmsItself() throws {
        let views = AppSource.code(try AppSource.read("App/Albumist/Views/ProposalViews.swift"))
        #expect(views.contains("if isTrip { await model.travel.load(model, for: model.startTravelKey) }"))
        let overview = AppSource.code(try AppSource.read("App/Albumist/Views/OverviewView.swift"))
        #expect(overview.contains(".task(id: model.startTravelKey) { await model.travel.load(model, for: model.startTravelKey) }"))
        let load = AppSource.code(try #require(AppSource.body(of: "func load(_ model: AppModel, for key: Key) async",
                                                              in: try AppSource.read("App/Albumist/Views/Start/StartTravel.swift"))))
        #expect(load.contains("guard key.analysedOnce, key != loadedFor else { return }"))
        #expect(load.contains("if let running, running.key == key { return await running.task.value }"), "loaded twice at once")
        var makers: [String] = []
        for (file, source) in try Self.sources() where !AppSource.calls(of: "StartTravel(", in: source).isEmpty { makers.append(file) }
        #expect(makers == ["App/Albumist/Model/AppModel.swift"], "\(makers)")
    }

    /// The map's "Reise abspielen" and each trip's "Abspielen" show the lock where a tap shows the purchase sheet, as the
    /// start page does (BEFUNDE Z150): the same badge of the core, and VoiceOver says it.
    @Test func theMapsPlayButtonsShowTheLock() throws {
        let sheet = AppSource.code(try AppSource.read("App/Albumist/Map/World/WorldMapSheet.swift"))
        #expect(sheet.contains("rowPlayButton(trip, locked: purchases.filmBadge(data.freeFilm(trip)).isLocked)"))
        #expect(sheet.contains("playButton(trip, locked: purchases.filmBadge(data.freeFilm(trip)).isLocked)"))
        #expect(AppSource.calls(of: "onPlay(", in: sheet).isEmpty, "a play button without the lock")
        let source = try AppSource.read("App/Albumist/Map/World/WorldMapSheet+Play.swift")
        let main = try #require(AppSource.body(of: "func playButton(_ trip: MapTrip, locked: Bool)", in: source))
        // The lock at the play symbol, not in its place (A159 point 10, `FilmPlayGlyph`).
        #expect(main.contains("icon: { FilmPlayGlyph(locked: locked) }"))
        #expect(main.contains("locked ? Text(\"Reise abspielen, mit der Vollversion\") : Text(\"Reise abspielen\")"))
        let row = try #require(AppSource.body(of: "func rowPlayButton(_ trip: MapTrip, locked: Bool)", in: source))
        #expect(row.contains("icon: { FilmPlayGlyph(locked: locked) }"))
        #expect(row.contains("locked ? Text(\"\\(trip.title) abspielen, mit der Vollversion\") : Text(\"\\(trip.title) abspielen\")"))
    }

    /// A159 point 10 (Fuchs 17.12.2026, E30-90): a lock in place of the play symbol read as if the whole trip were locked.
    /// Every film button keeps "▶" and gets the lock at its corner (`FilmPlayGlyph`, `FilmLockBadge`); the purchase sheet
    /// says "deine Reisen als Film", not "jede Reise" (a trip at one place has no film yet), and the limit card gives no
    /// tip "weniger auswählen" where fewer picks would not help.
    @Test func theLockSitsAtThePlaySymbol() throws {
        let views = ["App/Albumist/Views/Start/StartTravel.swift", "App/Albumist/Map/World/WorldMapSheet+Play.swift",
                     "App/Albumist/Views/TripPageBar.swift", "App/Albumist/Views/Start/Stage/TravelStageView.swift"]
        for path in views {
            let code = AppSource.code(try AppSource.read(path), keepStrings: true)
            #expect(!code.contains("? \"lock.fill\" : \"play.fill\""), "\(path): the lock in place of the play symbol")
        }
        let travel = AppSource.code(try AppSource.read("App/Albumist/Views/Start/StartTravel.swift"), keepStrings: true)
        let round = try #require(AppSource.body(of: "struct TripPlayButton: View", in: travel))
        #expect(round.contains("Image(systemName: \"play.fill\")"), "\(round)")
        #expect(round.contains(".overlay(alignment: .bottomTrailing) { if locked { FilmLockBadge() } }"), "\(round)")
        let sheet = AppSource.code(try AppSource.read("App/Albumist/Views/Frame/UnlockSheet.swift"), keepStrings: true)
        #expect(!sheet.contains("jede Reise als Film"), "\(sheet)")
        let plan = try AppSource.read("App/Albumist/Views/PlanReviewView.swift")
        let card = AppSource.code(try #require(AppSource.body(of: "struct UnlockCard: View", in: plan)), keepStrings: true)
        #expect(!card.contains("weniger Vorschläge"), "\(card)")
        #expect(card.contains("Text(\"Die Vorschläge bleiben offen und laufen dir nicht weg.\")"), "\(card)")
    }

    /// The free film is taken by the film itself after its ten seconds of playing (`TripFlightView.watch`), never at the
    /// tap; decided and taken in one step (`Purchases.claimFilm`, B11) and nowhere else.
    @Test func theFreeFilmIsTakenOnlyAfterTenSecondsOfPlaying() throws {
        var claims: [String] = []
        var admits: [String] = []
        for (file, source) in try Self.sources() {
            claims += AppSource.calls(of: "claimFilm(", in: source).map { "\(file): \($0)" }
            if !AppSource.calls(of: "admit(", in: source).isEmpty { admits.append(file) }
        }
        #expect(claims == ["App/Albumist/Map/World/Film/TripFlightView.swift: free.trip, in: free.trips"])
        #expect(admits == ["App/Albumist/Platform/Purchases.swift"])
        let flight = try AppSource.read("App/Albumist/Map/World/Film/TripFlightView.swift")
        let watch = AppSource.code(try #require(AppSource.body(of: "private func watch(_ state: FilmWatching)", in: flight)))
        let due = try #require(watch.range(of: "if clock.isDue(at: CACurrentMediaTime(), finished: state.finished) {"))
        let claim = try #require(watch.range(of: "Purchases.shared.claimFilm(free.trip, in: free.trips)"))
        #expect(due.upperBound <= claim.lowerBound)
        #expect(watch.contains("guard let free = request.free, !watched else { return }"))
        #expect(AppSource.code(flight).contains(".task(id: watching) { await watch(watching) }"))
        // Paused, in the background or before the film is worked out with the early pause: the clock stands.
        let watching = AppSource.code(try #require(AppSource.body(of: "private var watching: FilmWatching", in: flight)))
        // Sprint A: while the film waits for its map (`FilmPlayer.waitsForMap`) the clock stands too.
        #expect(watching.contains("let playing = player.map { $0.isRunning && !$0.isFinished && !$0.waitsForMap } ?? (pausedEarly == nil)"))
        // A185: and while the album before the film still plays; closed there, the film has not been played. Z514: nor while a skipped
        // album's clouds cover the film, which is not there yet or whose map still warms up.
        // Z624: nor while the still album lies there without motion.
        #expect(watching.contains("""
            let begun = (!showsBook || album.book?.isAtCut == true && player?.isWarm == true) && (request.stage?.standing ?? 0) < 1
            """))
        #expect(watching.contains(
            "return FilmWatching(playing: playing && begun && scenePhase == .active && !closing, finished: player?.isFinished ?? false)"))
        // Closed before the ten seconds: the clock stands from the tap on, while the film fades out (K4).
        let close = AppSource.code(try #require(AppSource.body(of: "private func close()", in: flight)))
        let closing = try #require(close.range(of: "closing = true"))
        let closed = try #require(close.range(of: "onClose()"))
        #expect(closing.upperBound <= closed.lowerBound)
    }

    /// The film offer is never locked (A92, E30-21): the start page offers a film only while one is free or bought.
    @Test func theOfferShowsOnlyWhileAFilmIsFree() throws {
        let sections = try AppSource.read("App/Albumist/Views/Start/StartSections.swift")
        let page = AppSource.code(try #require(AppSource.body(of: "private func makePage(for visit: StartVisit)", in: sections)))
        #expect(page.contains("offering: FilmOfferStore.shared.mayShow && purchases.mayOfferFilm))"))
        let gate = AppSource.code(try AppSource.read("App/Albumist/Map/World/Film/FilmStart.swift"))
        #expect(gate.contains("var mayOfferFilm: Bool { FilmGate.mayOffer(ledger: films, device: device, purchase: purchaseState) }"))
    }

    /// "Anlegen" on a card waits for the counts and the purchase (N-01) and decides per album (KAUF-03): the purchase
    /// sheet only for a purchase read and not bought (KAUF-02), a message while it is not read.
    @Test func quickCreateCountsPerAlbumAfterTheRead() throws {
        let quick = try AppSource.read("App/Albumist/Model/AppModel+QuickCreate.swift")
        let create = AppSource.code(try #require(AppSource.body(of: "func createNow(_ proposal: AlbumProposal, read: QuickCreateRead? = nil)", in: quick)))
        let ready = try #require(create.range(of: "await Purchases.shared.ready()"))
        let hold = try #require(create.range(of: "if let held = quickCreateHold(made, for: proposal, card: card) { return held }"))
        #expect(ready.upperBound <= hold.lowerBound)
        let gate = AppSource.code(try #require(AppSource.body(of: "private func quickCreateHold(", in: quick)))
        #expect(gate.contains("switch Purchases.shared.decide(made.freeAlbums(applied: false)) {"))
        #expect(gate.contains("case .waitForPurchase:\n            message = .purchaseNotRead\n            return .notNow"))
        #expect(!gate.contains("allows(albums:"))
    }
}

extension FilmGateSourceTests {
    /// A plan's run waits for the counts; a new plan also for the purchase (KAUF-02, N-01), an undo and a continuation
    /// never for the App Store (second check 9.12.2026, F5). Then it decides per album (KAUF-03): "Schalte Albumist frei"
    /// only for a purchase read and not bought, a note while it is not read (second check, F2).
    @Test func aPlanCountsPerAlbumAfterTheRead() throws {
        let model = try AppSource.read("App/Albumist/Model/AppModel.swift")
        let refusal = AppSource.code(try #require(AppSource.body(of: "private func freeAlbumsRefusal(", in: model)))
        let steps = try ["await Purchases.shared.keychainRead()", "guard plan.reverts == nil, !resume else { return nil }",
                         "await Purchases.shared.ready()", "switch Purchases.shared.decide(plan.freeAlbums(applied: false)) {"]
            .map { try #require(refusal.range(of: $0), "\($0)") }
        #expect(zip(steps, steps.dropFirst()).allSatisfy { $0.upperBound <= $1.lowerBound })
        #expect(refusal.contains("case .runs:\n            return nil"))
        #expect(refusal.contains("case .waitForPurchase:\n            return AppMessage.purchaseNotRead.text"))
        // The count per plan (`Purchases.allows(albums:)`, kept for older unit tests) is asked nowhere else in the app.
        var perPlan: [String] = []
        for (file, source) in try Self.sources() where file != "App/Albumist/Platform/Purchases.swift" {
            if AppSource.calls(of: "allows(", in: source).contains(where: { $0.hasPrefix("albums:") }) { perPlan.append(file) }
        }
        #expect(perPlan.isEmpty, "\(perPlan)")
    }
}
