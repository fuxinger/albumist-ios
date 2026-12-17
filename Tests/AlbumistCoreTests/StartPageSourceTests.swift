import Foundation
import Testing
import AlbumistTestSupport

/// The start page's app code after review A of design wave 1 (20.11.2026), read from the source
/// (the app does not build on Linux): the cards' cover candidates are kept, a visit begins when
/// the page is really back on top and when the app comes back, an album made after the purchase
/// sheet says "Angelegt", "Ergänzen …" pushes only where it was asked for, a working card says
/// what runs, and "Was heißt sortiert?" scrolls when it does not fit.
@Suite("Start page source")
struct StartPageSourceTests {
    static func startSections() throws -> String {
        try AppSource.read("App/Albumist/Views/Start/StartSections.swift")
    }

    /// The file of a suggestion's card on the page (`StartProposalCard`).
    static func startCard() throws -> String {
        try AppSource.read("App/Albumist/Views/Start/StartProposalCard.swift")
    }

    /// The body of `StartSections`, its comments blanked.
    static func startBody() throws -> String {
        let file = try startSections()
        return AppSource.code(try #require(AppSource.body(of: ["struct StartSections", "var body: some View"], in: file)))
    }

    /// Finding 1: every card asked for its cover candidates in each pass of the start page's
    /// body (and of the list's), one pass over all photos of its suggestion each. They are kept
    /// per suggestion now (`CoverCandidatesCache`) and worked out in a marked section of the
    /// main thread (`MainThreadWatch`), which also counts the page's passes.
    @Test func coverCandidatesAreKeptPerSuggestion() throws {
        let model = try AppSource.read("App/Albumist/Model/AppModel+ProposalCard.swift")
        let covers = AppSource.code(try #require(AppSource.body(of: "func proposalCoverIDs(", in: model)), keepStrings: true)
        let cached = try #require(covers.range(of: "CoverCandidatesCache.shared.candidates("),
                                  "worked out again at every call")
        #expect(!covers[..<cached.lowerBound].contains("PreviewPicker.coverCandidates("), "worked out before the cache is asked")
        #expect(covers[cached.lowerBound...].contains("MainThreadWatch.shared.section(\"cover candidates\")"))
        #expect(covers[cached.lowerBound...].contains("PreviewPicker.coverCandidates("))
        let page = AppSource.code(try #require(AppSource.body(of: ["struct StartSections", "var body: some View"],
                                                              in: try Self.startSections())), keepStrings: true)
        #expect(page.contains("MainThreadWatch.shared.count(\"start page body\")"))
    }

    /// Finding 4: a swipe back shows the page at its start, while the preview is still on the
    /// path and its picks still chosen; a visit begun then had no "Dein Startpaket" and showed
    /// "Neue Reisen" until the swipe ended. A visit begins only when the stack is back at the
    /// page: on appearing at the top, and when the path empties.
    @Test func aVisitBeginsWhenThePageIsBackOnTop() throws {
        let body = try Self.startBody()
        let appear = try #require(AppSource.body(of: ".onAppear", in: body))
        #expect(appear.contains("navigator?.path.isEmpty != false"), "begins under a swipe back that has not ended")
        #expect(AppSource.calls(of: "beginVisit(", in: appear) == [""])
        let back = try #require(AppSource.body(of: ".onChange(of: navigator?.path.isEmpty", in: body),
                                "the end of a swipe back begins no visit")
        #expect(AppSource.calls(of: "beginVisit(", in: back) == [""])
        // Only `beginVisit` makes a fresh visit.
        #expect(!body.contains("StartVisit(lastMade:"))
    }

    /// Finding 10: the app opened again from the background is a new visit too (what the
    /// visit's own documentation says): the "Angelegt" cards and big cards of hours ago go.
    @Test func aVisitBeginsWhenTheAppComesBack() throws {
        let body = try Self.startBody()
        let phase = try #require(AppSource.body(of: ".onChange(of: scenePhase", in: body), "the app's return begins no visit")
        #expect(phase.contains(".background"))
        #expect(phase.contains(".active"))
        #expect(AppSource.calls(of: "beginVisit(", in: phase) == [""])
    }

    /// Finding 10: an album made after the purchase sheet ("Anlegen" with the free albums used
    /// up, `continueQuickCreate`) was never told to the visit; its banner tells it now, as it
    /// does for one made at once.
    @Test func theBannerTellsTheVisitWhatWasMade() throws {
        let body = try Self.startBody()
        let banner = try #require(AppSource.body(of: ".onChange(of: model.quickCreateBanner?.id", in: body),
                                  "the banner of an album made after the purchase sheet is not told to the visit")
        #expect(!AppSource.calls(of: "visit.announced(", in: banner).isEmpty)
    }

    /// Finding 6: "Ergänzen …" whose plan turned out empty pushed the suggestion with
    /// `open(_:)`, without asking whether the page is still on top: onto a list opened
    /// meanwhile, or onto the stack of a tab the user left. Every push of the preview asks.
    @Test func ergaenzenPushesOnlyWhereItWasAskedFor() throws {
        let preview = AppSource.code(try #require(AppSource.body(of: ["enum StartPreview", "static func show("],
                                                                 in: try AppSource.read("App/Albumist/Views/Start/StartPreview.swift"))))
        #expect(AppSource.calls(of: "open(", in: preview).isEmpty, "a push that does not ask")
        let pushes = AppSource.calls(of: "Navigator.push(", in: preview)
        #expect(pushes.count == 2)
        #expect(pushes.allSatisfy { $0.contains("ifStill: request.mark") }, "\(pushes)")
    }

    /// Finding 7: while its album is made (or its preview prepared), a card's button said
    /// "„Kyoto, Oktober 2024“ anlegen", dimmed, and nothing about the work. It says what the
    /// suggestion list says then.
    @Test func aWorkingCardSaysWhatRuns() throws {
        let file = AppSource.code(try Self.startCard(), keepStrings: true)
        let card = try #require(AppSource.body(of: "struct StartProposalCard", in: file))
        #expect(card.contains(".accessibilityLabel(working ? workingLabel : text.spokenAction)"))
        let label = try #require(AppSource.body(of: "private var workingLabel", in: card))
        #expect(label.contains("Text(\"Album wird angelegt\")"))
        #expect(label.contains("Text(\"Wird vorbereitet\")"))
        let list = AppSource.code(try AppSource.read("App/Albumist/Views/ProposalViews.swift"), keepStrings: true)
        #expect(list.contains("Text(\"Album wird angelegt\")"), "the list's words")
        #expect(list.contains("\"Wird vorbereitet\""), "the list's words")
    }

    /// Review B of design wave 1, 5, on the start page: a card's status line is the list's
    /// (`ProposalCardText.styledSubtitle`): "🔒 Persönlicher Inhalt" first, the count below it is
    /// what a two-line name cuts, and VoiceOver hears the status in words (`spokenStatus`), never
    /// the lock's symbol. The page built a line of its own, count first.
    @Test func aCardsStatusLineIsTheLists() throws {
        let file = AppSource.code(try Self.startCard(), keepStrings: true)
        let card = try #require(AppSource.body(of: "struct StartProposalCard", in: file))
        #expect(card.contains("subtitle: text.styledSubtitle"), "a status line of the page's own")
        #expect(!card.contains("lock.fill"), "the lock drawn by the page")
        #expect(!card.contains("subtitleParts"), "the status line's parts put together by the page")
    }

    /// Finding 8: at the largest text sizes on a small iPhone "Was heißt sortiert?" is taller
    /// than the room beside the ring: it scrolls then, as it is at every other size.
    @Test func whatSortedScrollsWhenItDoesNotFit() throws {
        let overview = AppSource.code(try AppSource.read("App/Albumist/Views/OverviewView.swift"))
        let popover = try #require(AppSource.body(of: ".popover(isPresented: $showsWhat)", in: overview))
        #expect(popover.contains("ViewThatFits(in: .vertical)"))
        #expect(popover.contains("ScrollView"))
    }

    /// An empty trial year: the card says it and offers the whole library, so the note under the
    /// analysis stays away meanwhile (`EmptyLibraryState.offersAllYears`). The flow tests know a
    /// trial year by the note or by that card (`UITestScreens.TrialYear.shown`), test6 and
    /// `prepare` alike.
    @Test func anEmptyTrialYearSaysItOnce() throws {
        let overview = AppSource.code(try AppSource.read("App/Albumist/Views/OverviewView.swift"))
        let rows = try #require(AppSource.body(of: "private func analysisRows(", in: overview), "the analysis rows do not know the card")
        #expect(rows.contains("if case .year(let year) = model.analysisScope, trialNoteShows(empty: empty) {"))
        let note = try #require(AppSource.body(of: "private func trialNoteShows(", in: overview))
        #expect(note.contains("return empty?.offersAllYears != true"), "\(note)")
        #expect(overview.contains("analysisRows(empty: empty)"))
        let screens = try UITestScreensSource.read()
        let trialYear = try #require(AppSource.body(of: "enum TrialYear", in: screens))
        let shown = try #require(AppSource.body(of: "static func shown(", in: trialYear), "the UI tests know the trial year by its note only")
        #expect(shown.contains("analysis.trial") && shown.contains("Keine Fotos aus "))
        let flow = try AppSource.read("App/AlbumistUITests/AlbumistFlowUITests.swift")
        #expect(!flow.contains(#"["analysis.trial"]"#), "a flow test still looks for the note only")
        let prepare = try #require(AppSource.body(of: "private func prepare(", in: flow))
        #expect(prepare.contains("UITestScreens.TrialYear.shown(app)"))
        let test6 = try #require(AppSource.body(of: "func test6_AnalysisKeepsGoingThroughBackgroundAndTabs(", in: flow))
        #expect(test6.contains("UITestScreens.TrialYear.shown(app)"))
    }

    /// Fuchs' iPhone finding I-15 (2.12.2026): "Reisen · Alle N" counted the open suggestions
    /// only, yet read as all trips beside the map's number of trips. A row's title has "Alle
    /// anzeigen" beside it, without a number, as in Apple's own apps; VoiceOver names the area
    /// (every row has one), Voice Control also knows the words it shows. What each number means:
    /// `StartPageTests.theShelfShowsTheOpenTripsAndThoseWithAnAlbumTheMapEveryTripFound`.
    @Test func theHeaderShowsNoNumber() throws {
        let file = try Self.startSections()
        let headerFile = try AppSource.read("App/Albumist/Views/Start/StartSectionHeader.swift")
        let header = AppSource.code(try #require(AppSource.body(of: "struct StartSectionHeader", in: headerFile)), keepStrings: true)
        #expect(header.contains("Text(\"Alle anzeigen\")"))
        #expect(!header.contains(".formatted()") && !header.contains(": Int"), "a number beside the title again")
        #expect(header.contains(".accessibilityLabel(spokenAll)"))
        #expect(header.contains(".accessibilityInputLabels([Text(\"Alle anzeigen\"), spokenAll])"))
        #expect(header.contains("Text(\"\\(title), alle anzeigen\")"))
        let row = AppSource.code(try #require(AppSource.body(of: ["struct StartSections", "private func row("], in: file)),
                                 keepStrings: true)
        #expect(row.contains("StartSectionHeader(title: Text(row.area.title), showsAll: row.showsAll,"))
        #expect(!row.contains("openCount"), "the row's number reaches the page again")
    }
}

// MARK: - The film offer in the app

    /// The big trip says "Neueste Reise" over the newest trip and nothing over the film offer (Fuchs 17.12.2026: „Warum
    /// eigentlich deine Reisen mit den meisten Lieblingsfotos? Wer soll das wissen?“): why its trip was chosen is the
    /// app's sum. Neither the photo nor VoiceOver says it; which trip is offered is `FilmOfferTests`.
    @Test func theFilmOfferSaysNothingOfWhy() throws {
        let card = try AppSource.read("App/Albumist/Views/Start/StartTravel.swift")
        let code = AppSource.code(card, keepStrings: true)
        #expect(!code.contains("meisten Lieblingsfotos") && !code.contains("meisten Fotos"))
        let line = try #require(AppSource.body(of: "private var reasonLine: Text?", in: card))
        #expect(AppSource.code(line, keepStrings: true).contains("hero.reason.isOffer ? nil : Text(\"Neueste Reise\")"))
        #expect(code.contains("if let reasonLine { badgeLabel(reasonLine, onPhoto: true)"))
        #expect(code.contains("if let reasonLine { badgeLabel(reasonLine, onPhoto: false) }"))
        #expect(code.contains(".accessibilityValue(reasonLine ?? Text(verbatim: \"\"))"))
    }

extension StartPageSourceTests {
    /// The film offer (A92 in draft 1 of A95) ends as `FilmOffer` decides only when the app tells it what happens: the
    /// first film played, wherever it plays (the start page and the map show the same `TripFlightView`), and every
    /// opening of the app, at launch and back from the background. It begins only where the user sees the start page
    /// show it (`FilmOfferSeen`: on screen, on top of its stack, the page's own big trip), never from the trips' facts,
    /// which began it for any trip that played (second check 4.12.2026, K2; BEFUNDE Z130). The rule itself is
    /// `FilmOfferTests` and `FilmOfferSeenTests`; the button and the film it opens, `WorldMapUITests.startPageFilm`.
    @Test func theAppTellsTheFilmOfferWhatHappens() throws {
        let film = try AppSource.read("App/Albumist/Map/World/Film/TripFlightView.swift")
        let flight = AppSource.code(try #require(AppSource.body(of: ["struct TripFlightView: View", "var body: some View"], in: film)))
        #expect(flight.contains(".onAppear { FilmOfferStore.shared.filmPlayed() }"), "the first film played ends it")
        let app = try AppSource.read("App/Albumist/App/AlbumistApp.swift")
        let launch = AppSource.code(try #require(AppSource.body(of: ["var body: some Scene", ".task"], in: app)))
        #expect(AppSource.calls(of: "FilmOfferStore.shared.appOpened(", in: launch).count == 1, "an opening at launch")
        let back = AppSource.code(try #require(AppSource.body(of: ["var body: some Scene", "if wasInBackground"], in: app)))
        #expect(AppSource.calls(of: "FilmOfferStore.shared.appOpened(", in: back).count == 1, "an opening back from the background")
        #expect(AppSource.calls(of: "FilmOfferStore.shared.appOpened(", in: app).count == 2, "no other opening counts")
        try Self.theOpeningCountsBeforeThePageSeesTheOffer(app)
        try Self.theOfferBeginsOnlyWhereThePageShowsIt()
        var others: [String] = []
        for path in AppSource.swiftFiles(under: "App/Albumist") where !path.hasSuffix("FilmOfferStore.swift") {
            let code = AppSource.code(try AppSource.read(path))
            if code.contains("FilmOfferStore.shared.filmPlayed()") && !path.hasSuffix("TripFlightView.swift") { others.append(path) }
        }
        #expect(others.isEmpty, "a film offer ended elsewhere: \(others)")
    }

    /// The opening of the app is counted before the start page can see the offer in it, so the opening in which the
    /// offer begins is its first, never its second (`FilmOffer.saw` sets 1, `appOpened` adds one): at launch before the
    /// first `await` (the page has no trips before `bootstrap`), back from the background in the step that puts
    /// Albumist on screen (`FilmOfferSeen` sees `isOnScreen` change only after that step), never later in a task.
    static func theOpeningCountsBeforeThePageSeesTheOffer(_ app: String) throws {
        let code = AppSource.code(app)
        let launch = try #require(AppSource.body(of: ["var body: some Scene", ".task"], in: code))
        let atLaunch = try #require(launch.range(of: "FilmOfferStore.shared.appOpened()"))
        #expect(!launch[..<atLaunch.lowerBound].contains("await"), "the opening at launch counted after the page loaded")
        let scene = try #require(AppSource.body(of: ["var body: some Scene", ".onChange(of: scenePhase)"], in: code))
        #expect(scene.contains("model.sceneChanged(onScreen: phase == .active)"))
        let back = try #require(scene.range(of: "FilmOfferStore.shared.appOpened()"))
        let before = scene[..<back.lowerBound]
        #expect(!before.contains("Task") && !before.contains("await"), "the opening back from the background counted late")
    }

    /// BEFUNDE Z130: the page shows the offer to the user (`FilmOfferSeen`), and only that begins it: the page's own
    /// big trip, while Albumist is on screen (not in the background, where the first analysis may end; second check of
    /// A117, M1), the page's tab chosen (`Navigator.showing`, not the page's own appear events) and the page on top of
    /// its stack; the store hands the page to the core's rule (`FilmOffer.saw`). The trips' facts (`StartTravel`)
    /// begin nothing.
    static func theOfferBeginsOnlyWhereThePageShowsIt() throws {
        let travel = AppSource.code(try AppSource.read("App/Albumist/Views/Start/StartTravel.swift"))
        #expect(!travel.contains("FilmOfferStore"), "the trips' facts begin the offer again")
        let page = try Self.startBody()
        #expect(AppSource.calls(of: ".modifier(", in: page) == ["FilmOfferSeen(page: page)"], "the page does not tell what it shows")
        let file = try AppSource.read("App/Albumist/Views/Start/FilmOfferSeen.swift")
        let seen = AppSource.code(try #require(AppSource.body(of: "struct FilmOfferSeen: ViewModifier", in: file)))
        #expect(!seen.contains("@State"), "the page keeps its own appear state again")
        let body = try #require(AppSource.body(of: "func body(content: Content) -> some View", in: seen))
        #expect(body.contains(".onAppear { seen() }"), "the page that comes is not seen")
        #expect(!body.contains(".onDisappear"), "the page's own appear events decide again")
        #expect(body.contains(".onChange(of: page.hero) { seen() }"), "a big trip that changes is not seen")
        #expect(body.contains(".onChange(of: onTop) { seen() }"), "the page back on top or its tab chosen again is not seen")
        #expect(body.contains(".onChange(of: model.isOnScreen) { seen() }"), "Albumist back on screen is not seen")
        #expect(body.contains(".onChange(of: shown) { seen() }"), "a big trip that comes on screen is not seen")
        #expect(seen.contains("private var onTop: Bool { navigator.map { $0.showing && $0.path.isEmpty } ?? true }"))
        let check = try #require(AppSource.body(of: "private func seen()", in: seen))
        // `shown`: draft B's bookmark waits beside an interrupted plan (E30-84); today's page always shows its big trip.
        #expect(check.contains("guard model.isOnScreen, onTop, shown else { return }"), "the offer begins in the background")
        #expect(seen.contains("var shown = true"), "today's page has to tell what it shows")
        #expect(AppSource.calls(of: "FilmOfferStore.shared.saw(", in: check) == ["page"])
        let store = AppSource.code(try AppSource.read("App/Albumist/Model/FilmOfferStore.swift"))
        #expect(store.contains("func saw(_ page: StartPage) { change { $0.saw(page) } }"))
        #expect(store.contains("var mayShow: Bool { offer.mayShow }"), "the page asks the store something else")
        #expect(AppSource.calls(of: "begin(", in: store).isEmpty, "the store begins the offer by itself")
        var begins: [String] = []
        for path in AppSource.swiftFiles(under: "App/Albumist") where !path.hasSuffix("FilmOfferStore.swift") {
            if !AppSource.calls(of: "FilmOfferStore.shared.saw(", in: try AppSource.read(path)).isEmpty { begins.append(path) }
        }
        #expect(begins == ["App/Albumist/Views/Start/FilmOfferSeen.swift"], "the offer begun elsewhere: \(begins)")
    }
}
