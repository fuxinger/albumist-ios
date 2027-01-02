import Foundation
import Testing
import AlbumistCore
import AlbumistTestSupport
@testable import AlbumistVoyage

/// Which trip lies where, which photo stands for it, and what the capsule says (A299).
struct VoyagePageTests {
    @Test func theNewestTripIsTheLast() {
        #expect(VoyageOrder.inTime([("new", 300...310), ("unknown", nil), ("old", 5...9), ("same end", 290...310), ("mid", 100...101)])
                == ["unknown", "old", "mid", "same end", "new"])
        #expect(VoyageOrder.inTime([("a", nil), ("b", nil)]) == ["a", "b"] && VoyageOrder.inTime([(id: String, days: ClosedRange<Int>?)]()).isEmpty)
    }

    @Test func uprightPhotosComeFirst() {
        let row: [(id: Int, aspect: Double?)] = [(1, 1.33), (2, 0.75), (3, nil), (4, 0.75), (5, 1), (6, 0.56), (7, 0.75), (8, 0.75)]
        #expect(VoyageOrder.tries(row) == [2, 4, 6, 1, 3])
        #expect(VoyageOrder.tries([(id: 1, aspect: 1.5), (id: 2, aspect: 1.78)]) == [1, 2] && VoyageOrder.tries([(id: Int, aspect: Double?)]()).isEmpty)
        // One far down the row is not good enough any more.
        #expect(VoyageOrder.tries((0..<30).map { (id: $0, aspect: $0 == 20 ? 0.75 : 1.5) }) == [0, 1, 2, 3, 4])
    }

    /// „Zeig mir Meer“: the trips with the sea in them, the newest first.
    @Test func aSearchFindsTrips() {
        typealias Trip = VoyageOrder.Trip<String, Int>
        let trips = [Trip(id: "old", photos: Set(0..<100), covers: [5, 7]), Trip(id: "one by chance", photos: Set(100..<200), covers: [100]),
                     Trip(id: "short", photos: Set(200..<212)), Trip(id: "new", photos: Set(300..<400), covers: [399, 301])]
        let worth: (Int) -> Double? = { $0 == 7 || $0 == 205 ? 1 : 0.5 }
        let found = VoyageOrder.found([301, 302, 303, 205, 204, 150, 9, 7, 8], in: trips, worth: worth)
        // A trip's own cover where the search found it, else the best photo it found there.
        #expect(found.map(\.id) == ["new", "short", "old"] && found.map(\.photo) == [301, 205, 7])
        // Of two that are as good the first one; a photo of no trip, and one the person took out of its trip, count nowhere.
        #expect(VoyageOrder.found([9, 8, 10, 999], in: trips).map(\.photo) == [9])
        #expect(VoyageOrder.found([11, 12, 13], in: [Trip(id: "taken out", photos: [1, 11, 12, 13], covers: [2])]).map(\.photo) == [11])
        // Nowhere more than one: then that one is the answer.
        #expect(VoyageOrder.found([150], in: trips).map(\.id) == ["one by chance"])
        // A paper nobody shall see stands for no trip; the trip is found all the same.
        #expect(VoyageOrder.found([150], in: trips) { _ in nil }.map(\.photo) == [nil])
        #expect(VoyageOrder.found([], in: trips).isEmpty && VoyageOrder.found([1], in: [Trip]()).isEmpty)
    }

    /// Fifty thousand hits in three hundred trips, at every letter one types: fast enough.
    @Test func aLargeSearchIsSortedQuickly() {
        let trips = (0..<300).map { trip in VoyageOrder.Trip(id: trip, photos: Set((0..<200).map { trip * 200 + $0 }), covers: [trip * 200 + 5]) }
        let hits = Array((0..<50_000).reversed()), began = ContinuousClock.now
        let found = VoyageOrder.found(hits, in: trips) { Double($0 % 7) }, took = ContinuousClock.now - began
        #expect(found.count == 250 && found.first?.id == 249 && found.first?.photo == 249 * 200 + 5)
        #expect(took < .seconds(2), "\(took)")
    }

    @Test func theMostPressingIsNamedFirst() {
        #expect(VoyageNeed.first(of: []) == nil)
        let some = VoyageNeed.first(of: [.waiting, .home, .unfinishedAlbums])
        #expect(some?.need == .unfinishedAlbums && some?.more == 2)
        #expect(VoyageNeed.allCases.sorted() == [.unfinishedAlbums, .backup, .home, .rechecked, .access, .paused, .waiting])
    }
}

/// What one writes on the thread, and how it goes on, from a small library of photos.
struct VoyageAskTests {
    private static let index: SearchIndex = {
        let places = [("IT", "Italien", "Rom"), ("IT", "Italien", "Rom"), ("IT", "Italien", "Rimini"), ("DE", "Deutschland", "München"),
                      ("DE", "Deutschland", "Garmisch-Partenkirchen")]
        return SearchIndex(facts: places.enumerated().map { number, place in
            var fact = AssetFacts(asset: AssetSnapshot(id: AssetID("photo-\(number)"), kind: .image, creationDate: Fixture.date("2024-05-1\(number)"),
                                                       location: number < 3 ? Fixture.Places.rome : Fixture.Places.munichHome))
            fact.place = PlaceComponents(isoCountryCode: place.0, country: place.1, locality: place.2)
            fact.placeSource = .gpsReverseGeocoded
            return fact
        }, calendar: Fixture.calendar)
    }()

    private static func asks(_ text: String, in index: SearchIndex = index) -> [VoyageAsk] {
        VoyageAsk.all(index.search(text), beside: index.suggestions(for: text, limit: 40), for: text)
    }
    private static func ask(_ text: String) -> VoyageAsk? { asks(text).first }

    /// „Ro“ finds nothing, but Rom is there: it is what is searched, and the rest of it stands behind what is typed.
    @Test func aWordThatIsNoneYetGoesOn() throws {
        let rome = try #require(Self.ask("Ro"))
        #expect(rome.whole == "Rom" && rome.rest(after: "Ro") == "m" && Self.index.search(rome.whole).ids.count == 2)
        // It stays while one types on towards it, and goes as soon as one types something else, or nothing.
        #expect(rome.rest(after: "ro") == "m" && rome.rest(after: "Rom") == nil && rome.rest(after: "Rot") == nil && rome.rest(after: "") == nil)
        let second = try #require(Self.ask("Italien ri"))
        #expect(second.whole == "Italien Rimini" && second.rest(after: "Italien ri") == "mini" && Self.index.search(second.whole).ids.count == 1)
        // Without its dots, and the middle of a name.
        #expect(Self.ask("mun")?.rest(after: "mun") == "chen")
        let middle = try #require(Self.ask("Parten"))
        #expect(middle.rest(after: "Parten")?.trimmingCharacters(in: .whitespaces) == "Garmisch-Partenkirchen" && middle.rest(after: "Partenk") == nil)
    }

    /// „Me“ with a hundred photos of the sea and three of Meran: the place comes first, the sea after it. „me“ is a word of its own too, which the
    /// search passes over: with it the page stayed empty (Mac run 53223391831).
    @Test func aPlaceComesBeforeEverythingElse() {
        let index = SearchIndex(facts: (0..<103).map { number in
            var fact = AssetFacts(asset: AssetSnapshot(id: AssetID("photo-\(number)"), kind: .image, creationDate: Fixture.date("2024-05-10"),
                                                       location: number < 3 ? Fixture.Places.rome : nil))
            if number < 3 {
                fact.place = PlaceComponents(isoCountryCode: "IT", country: "Italien", locality: "Meran")
                fact.placeSource = .gpsReverseGeocoded
            } else {
                fact.categories["nature.sea"] = .certain
            }
            return fact
        }, calendar: Fixture.calendar)
        let words = Self.asks("Me", in: index).map(\.word)
        #expect(index.suggestions(for: "Me").first?.label == "Meer" && words.first == "Meran" && words.contains("Meer"), "\(words)")
        #expect(Self.asks("Meran", in: index).isEmpty)
    }

    @Test(arguments: ["Rom", "Rom ", "Italien", "R", "xyzzy", "Ro ", ""]) func aWholeWordOrAnUnknownOneDoesNot(text: String) {
        #expect(Self.ask(text) == nil)
    }
}

/// Where the words stand on the page and where the thread may lie (A299), as the draft has them.
struct VoyagePlanTests {
    @Test func itIsTheDraftsPageOnTheDraftsScreen() {
        let plan = VoyageScenes.pro
        // Measured in the draft: the button ends 60 points over the screen's foot, the name's capitals begin at 633.
        #expect(plan.end == 814 && plan.button == 48 && plan.room.width == 402 && plan.room.height == 874)
        #expect(abs(plan.end - plan.button - plan.row - plan.line - VoyagePlan.air) < 1e-9 && plan.top + plan.name + VoyagePlan.under == plan.row)
        #expect(plan.room.top == 112 && plan.room.foot == plan.top - 25)
    }

    @Test(arguments: [VoyageScenes.pro, VoyageScenes.small, VoyageScenes.largest]) func theWordsStandUnderTheThreadOnEveryScreen(plan: VoyagePlan) {
        let words = plan.words
        #expect(plan.room.isSound && plan.room.foot < plan.top && plan.top < plan.row && plan.row + plan.line < plan.end - plan.button)
        #expect(words.top < words.line.lowerBound && words.line.upperBound < words.foot && words.foot < 1 && plan.end < plan.height)
        #expect(plan.room.foot - plan.room.top > 180, "the thread has \(plan.room.foot - plan.room.top) points")
    }

    @Test func aRoomTooSmallOrWrongIsNone() {
        #expect(!VoyageRoom(width: 402, height: 874, top: 130, foot: 160).isSound && !VoyageRoom(width: 0, height: 0, top: 0, foot: 0).isSound)
        #expect(!VoyageRoom(width: .nan, height: 874, top: 130, foot: 500).isSound && VoyageScenes.pro.room.isSound)
        #expect(VoyageScenes.pro.room.step == 402 + VoyageRoom.gap)
    }
}

/// „Neue Startseite (Test)“: off, the app is the one it was; on, no duty of the tabs is lost. Read in the app's source.
struct VoyageRootSourceTests {
    static func part(_ file: String, from: String, until: String) throws -> String {
        let code = AppSource.code(try AppSource.read(file), keepStrings: true)
        let start = try #require(code.range(of: from), "\(file): \(from)")
        let end = code.range(of: until, range: start.upperBound..<code.endIndex)?.lowerBound ?? code.endIndex
        return String(code[start.lowerBound..<end])
    }

    /// Whatever the tabs do for the whole app the new root does too. A new duty in `MainTabs` needs a decision here.
    @Test func theNewRootHasEveryDutyOfTheTabs() throws {
        let tabs = try Self.part("App/Albumist/Views/RootView.swift", from: "struct MainTabs", until: "struct RouteDestination")
        let root = try AppSource.read("App/Albumist/Voyage/Start/VoyageRoot.swift")
        for duty in [".showsQuickCreateBanner()", "quickCreate: true", ".watchesTheNextTap()", "AppStateReporter.shared.shows(",
                     ".onChange(of: model.route, initial: true)", "model.tripsWithThoseSetAside", ".push(.route(target))", "model.route = nil",
                     ".opensArrivals {", ".alert(model.message?.title", ".sensoryFeedback(.success, trigger: model.quickCreateBanner?.id)",
                     "model.quickCreatePurchase = $0", "UnlockSheet(reason: .quickCreate)", "model.continueQuickCreate(after: request)",
                     ".task(id: ReviewPrompt.shared.due)", "if ReviewPrompt.shared.confirm(moment, model: model) { requestReview() }"] {
            #expect(tabs.contains(duty), "MainTabs lost \(duty): is it still a duty?")
            #expect(root.contains(duty), "the new root lacks \(duty)")
        }
        // Everything the tabs hang on themselves is known: what only the tabs need, and the duties above.
        let body = try Self.part("App/Albumist/Views/RootView.swift", from: "        .searchField(search, on: .tabView)",
                                 until: "    private func askForRatingIfDue")
        let hung = Set(body.split(separator: "\n").filter { $0.hasPrefix("        .") && !$0.hasPrefix("         ") }
            .map { String($0.dropFirst(9).prefix { $0.isLetter }) })
        #expect(hung == ["searchField", "tabViewStyle", "tabBarMinimizeBehavior", "overlay", "watchesTheNextTap", "onChange", "opensArrivals", "alert",
                         "sensoryFeedback", "sheet", "task"], "\(hung.sorted())")
        #expect(body.components(separatedBy: "\n        .onChange(").count == 4, "undo notes, screen names and routes")
    }

    /// The picture tests draw today's settings in English too: a German word there was red only on the Mac, after 98 minutes (CI 53042748071).
    @Test func itsLinesInTheSettingsHaveEnglishWords() throws {
        let section = try Self.part("App/Albumist/Voyage/VoyageSwitch.swift", from: "struct VoyageSection", until: "private func words(")
        let pairs = section.matches(of: /words\((?:"[^"]*"\s*\+?\s*)+,\s*"([^"]*)"\)/).map { String($0.1) }
        #expect(pairs.count == 5 && !section.contains("Text(verbatim: \""), "a text without its English words: \(pairs)")
        #expect(pairs.allSatisfy { ScreenChecks.germanWord(in: $0) == nil }, "\(pairs)")
    }

    @Test func itIsOffFromTheStartAndTodaysAppStays() throws {
        let root = try Self.part("App/Albumist/Views/RootView.swift", from: "struct RootView", until: "struct NoPhotoAccessView")
        #expect(root.contains("#if ALBUMIST_OWNER\n        case .ready where VoyageSwitch.shared.isOn:\n            VoyageRoot()"))
        #expect(root.contains("#endif\n        case .ready:\n            MainTabs()\n"))
        // Dark from the first moment: a white wheel came before the dark page.
        #expect(root.contains("#if ALBUMIST_OWNER\n        case .loading where VoyageSwitch.shared.isOn:\n            VoyageWaits()\n"))
        let store = try AppSource.read("App/Albumist/Voyage/VoyageSwitch.swift")
        #expect(store.contains("kept?.bool(forKey: Self.key) ?? false"))
        // Outside of its folder the app names it only behind the condition.
        for file in AppSource.swiftFiles(under: "App/Albumist") where !file.contains("/Voyage/") {
            var depth = 0
            for line in try AppSource.read(file).split(separator: "\n", omittingEmptySubsequences: false) {
                let text = line.trimmingCharacters(in: .whitespaces)
                if text == "#if ALBUMIST_OWNER" { depth += 1 } else if text.hasPrefix("#if") { depth += depth > 0 ? 1 : 0 }
                if text == "#endif", depth > 0 { depth -= 1 }
                if !text.hasPrefix("//"), depth == 0 { #expect(!text.contains("Voyage") && !text.contains(".voyage("), "\(file): \(text)") }
            }
        }
    }

    /// What was found in the photos waits on the iPhone only (docs/PRIVACY.md), and is gone with the analysis and with the switch.
    @Test func whatIsKeptOfThePhotosGoesWithTheAnalysis() throws {
        let store = try AppSource.read("App/Albumist/Voyage/Start/VoyageKeptStore.swift")
        #expect(store.contains("URL.cachesDirectory") && store.contains("options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication]"))
        #expect(store.contains("static let most = 12\n") && store.contains("static let days = 30.0\n"))
        let model = try AppSource.read("App/Albumist/Model/AppModel.swift")
        #expect(model.contains("await SunWidgetMaker.shared.forget()\n        VoyageKeptStore.forget()\n        #endif\n        await refreshDerived()"))
        #expect(try AppSource.read("App/Albumist/Voyage/VoyageSwitch.swift").contains("if !on, kept != nil { VoyageKeptStore.forget() }"))
        let words = try AppSource.read("docs/PRIVACY.md")
        for said in ["höchstens zwölf\n", "seine Farben in 12 mal 30 Punkten", "nach 30 Tagen, in denen das Foto"] { #expect(words.contains(said), "\(said)") }
    }

    /// The first day held the app for good (Mac proof 53015406545): the pages were as large as their own measure, and that grew with them.
    @Test func theScreenIsMeasuredBesideThePages() throws {
        let start = try AppSource.read("App/Albumist/Voyage/Start/VoyageStart.swift")
        #expect(!start.contains("onGeometryChange") && start.contains("ZStack {\n            // A pushed page has another bar for a moment; the photos stay as "
            + "they are cut.\n            VoyageMeasure(screen: $bare"))
        #expect(start.components(separatedBy: "ignoresSafeArea").count == 2, "the whole page once, no part of it")
        let measure = try AppSource.read("App/Albumist/Voyage/Start/VoyageMeasure.swift")
        #expect(measure.contains("Color.clear\n            .onGeometryChange(for: VoyageScreen.self)"))
        // They lie in the scroll view that is pulled up; one of their own would share its place and its stops.
        for file in ["VoyageFirstDay", "VoyageBelow", "VoyagePageView"] {
            #expect(!(try AppSource.read("App/Albumist/Voyage/Start/\(file).swift")).contains("ScrollView("), "\(file)")
        }
    }

    /// After the first opening a dark arc stood at the photo's foot until the earth was drawn (film 53286833904).
    @Test func noDarkShapeStandsAtThePhotosFoot() throws {
        let below = try AppSource.read("App/Albumist/Voyage/Start/VoyageBelow.swift"), earth = try AppSource.read("App/Albumist/Voyage/Start/VoyageEarth.swift")
        #expect(below.contains("if earth.still == nil, earth.isPulled { shape }"), "it stands in for the earth only once the page is pulled up")
        #expect(earth.contains("if isPulled != (share > 0) { isPulled = share > 0 }"))
    }

    @Test func aNoteAtTheFootMovesOnlyTheWords() {
        let bare = VoyageScreen(size: CGSize(width: 402, height: 874), top: 116, foot: 34)
        #expect(!VoyageScreen().isMeasured && VoyageScreen().measured(bare) == bare)
        var noted = bare
        noted.foot = 96
        let with = bare.measured(noted)
        #expect(with == VoyageScreen(size: bare.size, top: 116, foot: 34, note: 62))
        // Asked again it says the same, and without the note it is as before.
        #expect(with.measured(noted) == with && with.measured(bare) == bare)
        // It came up with the note there: the first one without it counts from then on.
        #expect(VoyageScreen().measured(noted).measured(bare) == bare)
        // Another screen, turned: its own foot. Nothing measured: as it was.
        let turned = VoyageScreen(size: CGSize(width: 874, height: 402), top: 54, foot: 21)
        #expect(with.measured(turned) == turned && with.measured(VoyageScreen()) == with)
    }

    /// „Film ansehen“ lay under the note after „Anlegen“: the stack tells its pages nothing of it, so it is measured outside.
    @Test func aNoteOutsideTheStackMakesRoomToo() throws {
        let small = VoyageScreen(size: CGSize(width: 375, height: 667), top: 74, foot: 0)
        #expect(small.under(foot: 56) == VoyageScreen(size: small.size, top: 74, foot: 0, note: 56))
        let large = VoyageScreen(size: CGSize(width: 402, height: 874), top: 116, foot: 34)
        #expect(large.under(foot: 96).note == 62 && large.under(foot: 34) == large && large.under(foot: 0) == large)
        // Told of it both ways: counted once. Nothing measured yet: nothing to make room on.
        var told = large
        told.foot = 96
        #expect(large.measured(told).under(foot: 96).note == 62 && VoyageScreen().under(foot: 96) == VoyageScreen())
        let root = try AppSource.read("App/Albumist/Voyage/Start/VoyageRoot.swift")
        #expect(root.contains(/\.background\(VoyageFootMeasure\(backdrop: backdrop\)\)\s*\.showsQuickCreateBanner\(\)/), "measured where no note is")
    }

    /// „Zeig mir“: calm until one writes, then the trips, and a tap leads back to the photo, which the thread fetches.
    @Test func theSearchLeadsToTheTrips() throws {
        let page = try AppSource.read("App/Albumist/Views/SearchView.swift")
        for quiet in ["if !input.hasOwnField { startingPoints }", "if !suggestions.isEmpty, !input.hasOwnField { suggestionList }",
                      "if !result.tokens.isEmpty, !input.hasOwnField {", "if !result.top.isEmpty, !input.hasOwnField {"] {
            #expect(page.contains(quiet), "the calm page lost \(quiet)")
        }
        let hits = try AppSource.read("App/Albumist/Voyage/Start/VoyageHits.swift"), start = try AppSource.read("App/Albumist/Voyage/Start/VoyageStart.swift")
        #expect(hits.contains(/backdrop\?\.wanted = hit\.id\s*navigator\?\.path = \[\]/), "a tap closes the search and names the trip")
        #expect(start.contains(".onChange(of: backdrop?.wanted, initial: true) { _, trip in if let trip { fetches(trip) } }"))
        #expect(start.contains("strip.holds()") && start.contains("strip.fetches()"))
    }

    /// The first screen shows one trip; trips, albums and the settings are two taps away: the globe or a pull, then a row under the earth. What belongs
    /// to the albums stands on their page: the suggestions, and „Verlauf und Rückgängig“ as in today's app.
    @Test func theRowsUnderTheEarthLeadToTodaysPages() throws {
        let ways = ["VoyageBelow": [".areaProposals(.trips)", "VoyageEntry(place: .albums)", "VoyageEntry(place: .settings)", "action: onNeeds"],
                    "VoyageSettings": ["SettingsView()", ".environment(\\.quietRows, true)"],
                    "VoyageStart": ["VoyageNeedsSheet()", ".push(.world(", "VoyageEntry(place: .search"],
                    "VoyageEntry": [".environment(\\.albumIdeas, model.voyageOpenAlbums)", "LibraryView()", "VoyageSearch()", "VoyageSettings()"],
                    "VoyageSearch": ["SearchView(input: input)"],
                    "VoyageNeeds": ["StartTopCards(empty: EmptyLibraryCard.state(for: model)"]]
        for (file, parts) in ways {
            let code = try AppSource.read("App/Albumist/Voyage/Start/\(file).swift")
            for part in parts { #expect(code.contains(part), "\(file): \(part)") }
        }
        let albums = try AppSource.read("App/Albumist/Views/Albums/AlbumRowsCard.swift")
        for part in ["PushLink(.moreAlbums(withTrips: false)", "PushLink(.history", "@Entry var albumIdeas: Int?\n"] {
            #expect(albums.contains(part), "\(part)")
        }
    }
}
