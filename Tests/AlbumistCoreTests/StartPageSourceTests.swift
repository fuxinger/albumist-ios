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

    /// The file of a trip's card on the shelf (`StartTripCard`).
    static func startCard() throws -> String {
        try AppSource.read("App/Albumist/Views/Start/StartTripCard.swift")
    }

    /// The code of the big trip on its stage (`TravelStageView`, A204), its comments blanked.
    static func stage() throws -> String {
        try ["TravelStageView", "TravelStageLargeWords"].map {
            AppSource.code(try AppSource.read("App/Albumist/Views/Start/Stage/\($0).swift"), keepStrings: true)
        }.joined(separator: "\n")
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
        #expect(!covers[..<cached.lowerBound].contains("SuggestionCovers("), "worked out before the cache is asked")
        #expect(covers[cached.lowerBound...].contains("MainThreadWatch.shared.section(\"cover candidates\")"))
        #expect(covers[cached.lowerBound...].contains("SuggestionCovers(dates: dates, ranks: ranks, facts: facts).candidates(of: proposal"))
        let page = AppSource.code(try #require(AppSource.body(of: ["struct StartSections", "var body: some View"],
                                                              in: try Self.startSections())), keepStrings: true)
        #expect(page.contains("MainThreadWatch.shared.count(\"start page body\")"))
    }

    /// Finding 4: a swipe back shows the page at its start, while the preview is still on the
    /// path and its picks still chosen; a visit begun then had no "Deine ersten Alben" until the
    /// swipe ended. A visit begins only when the stack is back at the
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
    /// "„Kyoto, Oktober 2024“ anlegen", dimmed, and nothing about the work. The card says what the
    /// suggestion list says then: a trip of the shelf has no button (Entwurf A, E30-100), its
    /// turning ring stands where "▶" was and says it.
    @Test func aWorkingCardSaysWhatRuns() throws {
        let file = AppSource.code(try Self.startCard(), keepStrings: true)
        let card = try #require(AppSource.body(of: "struct StartTripCard", in: file))
        #expect(card.contains(".coverAccessory(corner)"))
        let corner = try #require(AppSource.body(of: "private var corner", in: card))
        #expect(corner.contains("if working { return AnyView(TripWorkingRing(spoken: workingLabel)) }"), "\(corner)")
        let ring = try #require(AppSource.body(of: "private struct TripWorkingRing", in: file))
        #expect(ring.contains("ProgressView()") && ring.contains(".accessibilityLabel(spoken)"), "\(ring)")
        let label = try #require(AppSource.body(of: "private var workingLabel", in: card))
        #expect(label.contains("Text(\"Album wird angelegt\")"))
        #expect(label.contains("Text(\"Wird vorbereitet\")"))
        let list = AppSource.code(try AppSource.read("App/Albumist/Views/ProposalViews.swift"), keepStrings: true)
        #expect(list.contains("Text(\"Album wird angelegt\")"), "the list's words")
        #expect(list.contains("\"Wird vorbereitet\""), "the list's words")
    }

    /// A trip on the page shows the trip, not an album's order (Entwurf A, E30-100; D-2 of A144): one line with its time,
    /// days, places and photos (`TripWords`), the same words on the shelf, on the big trip, in "Schon gefunden" and on the
    /// trip's own page, never an album's status put together here. No card of the page has a button of its own but the big
    /// trip, "Deine ersten Alben" and "Weitere Alben" (A159, point 2).
    @Test func aTripShowsOneLineOfFacts() throws {
        let file = AppSource.code(try Self.startCard(), keepStrings: true)
        let card = try #require(AppSource.body(of: "struct StartTripCard", in: file))
        #expect(card.contains("title: Text(verbatim: words.name), subtitle: Text(verbatim: words.line)"), "another line than the trip's")
        #expect(!card.contains("lock.fill"), "the lock drawn by the page")
        #expect(!card.contains("subtitleParts") && !card.contains("styledSubtitle"), "an album's status on the trip")
        #expect(AppSource.calls(of: "Button(", in: card).isEmpty && !card.contains("CardActionButtonStyle"), "a button on the trip's card")
        let sections = AppSource.code(try Self.startSections(), keepStrings: true)
        #expect(sections.components(separatedBy: "model.tripWords(for: proposal, card: text)").count - 1 == 3)
        let page = AppSource.code(try AppSource.read("App/Albumist/Views/ProposalViews.swift"), keepStrings: true)
        #expect(page.contains("Text(verbatim: model.tripWords(for: proposal, card: card).lineBesideTitle)"))
        // Its photos are the card's count, the same in every view: a photo taken out of the suggestion is not counted
        // (`proposal.assetIDs` still holds it).
        let words = AppSource.code(try AppSource.read("App/Albumist/Views/Start/TripWords.swift"))
        #expect(words.contains("photos = card.photoCount") && !words.contains("proposal.assetIDs"), "\(words)")
        // Its days and places are the map's and its film's, never the iPhone's clock or another count (second check
        // 22.12.2026, M1 and M5): by the trip's geometry, before the map by its photos' own days.
        #expect(words.contains("(geometry.firstDay, geometry.lastDay)") && words.contains("places[proposal.id]"), "\(words)")
        #expect(!words.contains("Calendar.current") && !words.contains("dateRange") && !words.contains("FilmFacts("), "\(words)")
        let travel = AppSource.code(try AppSource.read("App/Albumist/Views/Start/StartTravel.swift"))
        #expect(AppSource.calls(of: "FilmJourney.countedPlaces(", in: travel)
                    == ["geometry: trip.geometry, ownFacts: ownFacts[trip.id] ?? [], choices: FilmPictures.choices"])
        let model = AppSource.code(try AppSource.read("App/Albumist/Model/AppModel+Start.swift"))
        #expect(model.contains("days: removed.isEmpty ? factsByID.tripDays[proposal.id] : factsByID.days(of: proposal.assetIDs.subtracting(removed)),"))
        #expect(model.contains("named: userTitles[proposal.id] != nil)"))
        // One place works the words out.
        var makers: [String] = []
        for path in AppSource.swiftFiles(under: "App/Albumist") where !AppSource.calls(of: "TripWords(", in: try AppSource.read(path)).isEmpty {
            makers.append(path)
        }
        #expect(makers == ["App/Albumist/Views/Start/TripWords.swift"], "\(makers)")
    }

    /// One thing, one number (A159, point 1; Entwurf A, E30-100): the page itself writes the number of open suggestions
    /// once, on "Weitere Alben". "Deine ersten Alben" shows its photos instead of a number (VoiceOver hears how many), and
    /// neither the ring card nor "Analyse fertig" counts suggestions or photos again.
    @Test func thePageWritesOneNumberOfSuggestions() throws {
        let cards = AppSource.code(try AppSource.read("App/Albumist/Views/Start/StartPageCards.swift"), keepStrings: true)
        let more = try #require(AppSource.body(of: "struct StartMoreAlbumsRow", in: cards))
        #expect(more.contains("Text(more.openCount.formatted())"), "\(more)")
        let starter = try #require(AppSource.body(of: ["struct StarterSetCard", "var body: some View"], in: cards))
        #expect(starter.contains("StarterSetMosaic(albums: StarterCovers.make(set.map { model.proposalCoverIDs(for: $0) }))"), "\(starter)")
        #expect(starter.components(separatedBy: "set.count").count - 1 == 2, "a number on the card: \(starter)")
        #expect(starter.contains(#".accessibilityLabel(Text("\(set.count) \(set.count.formatted()) Alben ansehen"))"#))
        let sections = AppSource.code(try Self.startSections(), keepStrings: true)
        #expect(!sections.contains("openCount") && !sections.contains(".formatted()"), "a number of the page's own")
        let overview = AppSource.code(try AppSource.read("App/Albumist/Views/OverviewView.swift"), keepStrings: true)
        #expect(!overview.contains("Vorschläge bereit"), "the number of suggestions a second time")
        let finished = AppSource.code(try AppSource.read("App/Albumist/Views/AnalysisProgressCard.swift"), keepStrings: true)
        let card = try #require(AppSource.body(of: "struct AnalysisFinishedView", in: finished))
        #expect(!card.contains(".formatted()") && !card.contains("Fotos analysiert"), "\(card)")
    }

    /// The place stands alone and its time over or under it, on one line each (Fuchs 23.12.2026, E30-138, E30-139): „Kein
    /// Zeilenumbruch-Sprung mehr … sitzen alle Karten im horizontalen Scroll auf einer exakt durchgehenden Grundlinie“. How a
    /// name is taken apart: `TripTimeTests.thePlaceAndItsTimeApart`. VoiceOver, the trip's page and its film's button keep the
    /// whole name, and a name of the user stays whole.
    @Test func aTripsPlaceStandsAloneOnOneLine() throws {
        let words = AppSource.code(try AppSource.read("App/Albumist/Views/Start/TripWords.swift"), keepStrings: true)
        #expect(words.contains("title: card.title, ownName: !named && card.title == proposal.title)"), "a name of the user taken apart")
        #expect(words.contains("count > 1 ? String(localized: \"\\(count) \\(count.formatted()) Orte\") : nil"), "\"1 Ort\" said")
        #expect(words.contains("[line, Self.line([when, days, photos]), Self.line([when, days]), when]"), "the places go first where it is narrow")
        // The same card on the shelf, in "Schon gefunden" and in the passport, each with the whole name for VoiceOver.
        let shelf = AppSource.code(try Self.startCard()), found = AppSource.code(try Self.startSections())
        let passport = AppSource.code(try AppSource.read("App/Albumist/Views/Passport/PassportTrips.swift"))
        for file in [shelf, found] {
            #expect(file.contains("title: Text(verbatim: words.name)") && file.contains(".singleLines(words.lines, spoken: words.spoken(title: text.title))"))
        }
        #expect(passport.contains("title: words.name, line: words.line, lines: words.lines, fullTitle: text.title"))
        #expect(passport.contains(".singleLines(trip.lines, spoken: trip.spoken)") && passport.contains("TripPlayButton(title: trip.fullTitle,"))
        let card = AppSource.code(try AppSource.read("App/Albumist/DesignSystem/PhotoCard.swift"))
        let texts = try #require(AppSource.body(of: "private var texts: some View", in: card))
        #expect(texts.contains("let shorter = typeSize.isAccessibilitySize ? nil : singleLines"), "\(texts)")
        #expect(texts.contains(".compactLineLimit(shorter == nil ? 2 : 1)") && texts.contains("singleLines: shorter != nil"), "\(texts)")
        #expect(texts.contains(".minimumScaleFactor(shorter == nil ? 1 : CardTextMetrics.smallestSingleLine)"), "\(texts)")
        let label = try #require(AppSource.body(of: "private var spokenTitle: Text", in: card))
        #expect(label.contains("if let spoken { return spoken }"), "\(label)")
        // Every card keeps the same height, and a name written smaller stands on its neighbours' base line.
        let layout = AppSource.code(try AppSource.read("App/Albumist/DesignSystem/CardTextLayout.swift"))
        #expect(layout.contains("static let smallestSingleLine: CGFloat = 0.85"))
        #expect(layout.contains("height = CardTextMetrics.singleHeight(lines: lines, spacing: spacing)"))
        #expect(layout.contains("let down = whole[.lastTextBaseline] - subviews[0].dimensions(in: title)[.lastTextBaseline]"))
    }

    /// The big trip is the page's stage and always has its one action (A159, points 2 and 18): its film, or the trip where it has
    /// none. That is the photo itself, with a small arrow of glass and no button beside it (Fuchs 23.12.2026, E30-137); the words on the
    /// photo let the touch through. At the accessibility sizes nothing lies on the photo (A204): the words and the button stand under it,
    /// "Reise ansehen" too, and the photo is so low there that the button is on screen without scrolling (`TravelStageTests`).
    @Test func theBigTripAlwaysHasItsOneAction() throws {
        let hero = try Self.stage()
        let poster = try #require(AppSource.body(of: ["private struct TravelStagePoster", "var body: some View"], in: hero))
        let one = /action: onPlay\)\s*\.padding\(\.top, 14\)\s*\} else \{\s*TravelStageArrowRow\([^\n]*\)\s*\.allowsHitTesting\(false\)/
        #expect(poster.contains(one) && poster.contains("if plays {"), "\(poster)")
        // Without a film the name stands at the foot beside the arrow, not over the place of a button that is not there (Fuchs 24.12.2026).
        let row = try #require(AppSource.body(of: ["private struct TravelStageArrowRow: View", "var body: some View"], in: hero))
        let beside = /HStack\(alignment: \.lastTextBaseline, spacing: 0\) \{\s*TravelStageWords\([^\n]*\)\s*Spacer\([^\n]*\)\s*TravelStageArrow\(\)/
        #expect(row.contains(beside), "\(row)")
        #expect(row.contains(".padding(.bottom, -TravelStage.drop("), "\(row)")
        let words = try #require(poster.range(of: "TravelStageWords(hero: hero"))
        let through = try #require(poster[words.upperBound...].range(of: ".allowsHitTesting(false)"), "the words keep the touch from the photo: \(poster)")
        let film = try #require(poster.range(of: "TravelStageButton("))
        #expect(through.upperBound < film.lowerBound, "\(poster)")
        let button = try #require(AppSource.body(of: ["private struct TravelStageButton: View", "var body: some View"], in: hero))
        #expect(button.contains("Button(action: action)") && button.contains("Text(\"Film abspielen\")"), "\(button)")
        let arrow = try #require(AppSource.body(of: "private struct TravelStageArrow: View", in: hero))
        #expect(arrow.contains(".glassEffect(.clear, in: .circle)") && arrow.contains(".accessibilityHidden(true)"), "\(arrow)")
        #expect(!arrow.contains("Button("), "\(arrow)")
        let opens = try #require(AppSource.body(of: "private func opening(", in: hero))
        #expect(opens.contains("onOpen()") && opens.contains("startPage.hero.open"), "\(opens)")
        let large = try #require(AppSource.body(of: ["struct TravelStageLargeWords: View", "private var mainButton: some View"], in: hero))
        #expect(large.contains("if plays {") && large.contains("} else {"), "\(large)")
        #expect(large.contains("\"Film abspielen\"") && large.contains("action: onPlay"), "\(large)")
        #expect(large.contains("\"Reise ansehen\"") && large.contains("action: onOpen") && large.contains("startPage.hero.look"), "\(large)")
        let body = try #require(AppSource.body(of: ["struct TravelStageView: View", "var body: some View"], in: hero))
        let low = try #require(AppSource.body(of: "if largest", in: body))
        #expect(low.contains("words: nil)") && low.contains("TravelStageLargeWords("), "\(low)")
        #expect(body.contains("let largest = typeSize.isAccessibilitySize") && body.contains("stage.height(largest: largest)"), "\(body)")
    }

    /// "Alben in Fotos" never stands alone, and the page's own card (a longer check, the trial year), which asks for nothing,
    /// closes the page (E30-100, E30-134).
    @Test func theNoteClosesThePage() throws {
        let body = AppSource.code(try #require(AppSource.body(of: ["struct StartSections", "var body: some View"],
                                                              in: try Self.startSections())), keepStrings: true)
        #expect(body.contains("if split != nil, showsNote || !albums.isEmpty {"))
        let title = try #require(body.range(of: "StartSectionHeader(title: Text(\"Alben in Fotos\"))"))
        let cards = try #require(body.range(of: "ForEach(albums)"))
        let note = try #require(body.range(of: "if showsNote { note }"))
        #expect(title.upperBound < cards.lowerBound && cards.upperBound < note.lowerBound)
    }

    /// Finding 8: at the largest text sizes on a small iPhone "Was heißt sortiert?" is taller
    /// than the room beside the ring: it scrolls then, as it is at every other size.
    @Test func whatSortedScrollsWhenItDoesNotFit() throws {
        let section = AppSource.code(try AppSource.read("App/Albumist/Views/LibraryStatusSection.swift"))
        let popover = try #require(AppSource.body(of: ".popover(isPresented: $showsWhat)", in: section))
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
        #expect(rows.contains("if withTrial, case .year(let year) = model.analysisScope, Self.trialNoteShows(empty: empty, scope: model.analysisScope) {"))
        let note = try #require(AppSource.body(of: "static func trialNoteShows(", in: overview))
        #expect(note.contains("return empty?.offersAllYears != true"), "\(note)")
        #expect(overview.contains("StartAnalysisRows(empty: empty, withAnalysis: place != .settingsOnly, showAnalysis: $showAnalysis)"))
        // The analysis above everything has the year at the page's end, never on both cards.
        #expect(overview.contains("StartAnalysisRows(empty: nil, withAnalysis: true, withTrial: false, showAnalysis: $showAnalysis)"))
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
        let shelf = AppSource.code(try #require(AppSource.body(of: "private func shelf(", in: file)), keepStrings: true)
        #expect(shelf.contains(#"StartSectionHeader(title: shelf.finding ? Text("Schon gefunden") : Text("Deine Reisen"), showsAll: shelf.showsAll,"#))
        #expect(shelf.contains(#"identifier: "startPage.all.trips""#), "\(shelf)")
    }
}

// MARK: - The film offer in the app

    /// The big trip says "Neueste Reise" over the newest trip and nothing over the film offer (Fuchs 17.12.2026: „Warum
    /// eigentlich deine Reisen mit den meisten Lieblingsfotos? Wer soll das wissen?“): why its trip was chosen is the
    /// app's sum. Neither the photo nor VoiceOver says it; which trip is offered is `FilmOfferTests`. "Neueste Reise" stands in
    /// the small line with the time, on no white ground of its own (Fuchs 23.12.2026, E30-137), so it reads as that line does
    /// (`TravelStageTests`; black on 10 % white failed Apple's audit, PR #102). VoiceOver hears the same line (A204).
    @Test func theFilmOfferSaysNothingOfWhy() throws {
        let code = try StartPageSourceTests.stage()
        #expect(!code.contains("meisten Lieblingsfotos") && !code.contains("meisten Fotos"))
        let line = try #require(AppSource.body(of: "static func line(_ hero: TravelHero, _ words: TripWords)", in: code))
        #expect(line.contains("case .mostFavorites, .mostPhotos: words.when"), "\(line)")
        #expect(line.contains("case .newest: Counted.join([String(localized: \"Neueste Reise\"), words.when]"), "\(line)")
        #expect(code.components(separatedBy: "\"Neueste Reise\"").count == 2, "said somewhere else too")
        let opens = try #require(AppSource.body(of: "private func opening(", in: code))
        #expect(opens.contains("Counted.join([TravelStageWords.line(hero, words), words.name]"), "\(opens)")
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
        #expect(AppSource.calls(of: ".modifier(", in: page)
                == ["TravelStageSheet(stage: stage, flight: flight, isOn: hero != nil && !typeSize.isAccessibilitySize)", "FilmOfferSeen(page: page)"],
                "the page does not tell what it shows")
        let file = try AppSource.read("App/Albumist/Views/Start/FilmOfferSeen.swift")
        let seen = AppSource.code(try #require(AppSource.body(of: "struct FilmOfferSeen: ViewModifier", in: file)))
        #expect(!seen.contains("@State"), "the page keeps its own appear state again")
        let body = try #require(AppSource.body(of: "func body(content: Content) -> some View", in: seen))
        #expect(body.contains(".onAppear { seen() }"), "the page that comes is not seen")
        #expect(!body.contains(".onDisappear"), "the page's own appear events decide again")
        #expect(body.contains(".onChange(of: page.hero) { seen() }"), "a big trip that changes is not seen")
        #expect(body.contains(".onChange(of: onTop) { seen() }"), "the page back on top or its tab chosen again is not seen")
        #expect(body.contains(".onChange(of: model.isOnScreen) { seen() }"), "Albumist back on screen is not seen")
        #expect(seen.contains("private var onTop: Bool { navigator.map { $0.showing && $0.path.isEmpty } ?? true }"))
        let check = try #require(AppSource.body(of: "private func seen()", in: seen))
        #expect(check.contains("guard model.isOnScreen, onTop else { return }"), "the offer begins in the background")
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
