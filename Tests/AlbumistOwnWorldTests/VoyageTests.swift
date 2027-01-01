import Foundation
import Testing
import AlbumistTestSupport
@testable import AlbumistVoyage

/// How the one thread lies in the photos of „Eine Reise durch deine Reisen“ and moves between them (A299).
struct VoyageThreadTests {
    /// iPhone 18 Pro, iPhone SE, and the largest text, which leaves the thread little room.
    static let rooms = [VoyageRoom(width: 402, height: 874, top: 130, foot: 600), VoyageRoom(width: 375, height: 667, top: 78, foot: 420),
                        VoyageRoom(width: 402, height: 874, top: 130, foot: 330)]

    static func rest(_ trip: UInt64, free: Bool = false, faces: [SIMD3<Double>] = [], in room: VoyageRoom) -> VoyageRest {
        VoyageRest(from: VoyageRest.seam(after: trip &- 1, in: room), until: free ? nil : VoyageRest.seam(after: trip, in: room), trip: trip,
                   people: faces.map { VoyageBox.person(face: $0.x, $0.y, width: $0.z, height: $0.z * 1.3) }, in: room)
    }

    @Test(arguments: rooms) func itStaysInItsRoomInEveryPhoto(room: VoyageRoom) {
        for trip in UInt64(1)...60 {
            for free in [false, true] {
                let rest = Self.rest(trip &* 0x9E37_79B9_7F4A_7C15, free: free, in: room), points = SilkWay(through: rest.knots).points
                #expect(rest.knots.count == VoyageLay.knots && rest.isFree == free && rest.seen == nil)
                #expect(points.allSatisfy { $0.y > room.top - 14 && $0.y < room.foot + 14 }, "trip \(trip), free \(free)")
                if free { #expect(points.allSatisfy { $0.x < room.width + 2 }, "the one free end is seen: trip \(trip)") }
            }
        }
    }

    /// One thread: where a photo ends the next one goes on, level and as wide, without a corner or a jump.
    @Test(arguments: rooms) func itGoesFromPhotoToPhotoWithoutACorner(room: VoyageRoom) throws {
        let trips: [UInt64] = [11, 12, 13, 14, 15]
        let pages = trips.enumerated().map { VoyageThread.Page(number: $0.offset, rest: Self.rest($0.element, free: $0.offset == trips.count - 1, in: room)) }
        for place in [0, 0.25, 1.5, 2.9, 4] {
            let pieces = VoyageThread.pieces(of: pages, at: place, VoyageSway(), in: room)
            #expect(pieces.map(\.number) == [0, 1, 2, 3, 4])
            #expect(pieces.map(\.way.points.count) == Array(repeating: VoyageThread.points, count: 4) + [VoyageThread.freePoints])
            for (one, next) in zip(pieces, pieces.dropFirst()) {
                let end = try #require(one.way.points.last), start = next.way.points[0]
                #expect(abs(end.x - start.x) < 1e-6 && abs(end.y - start.y) < 1e-6 && abs(end.width - start.width) < 1e-6)
                let a = one.way.points[one.way.points.count - 2], b = next.way.points[1]
                let before = atan2(end.y - a.y, end.x - a.x), after = atan2(b.y - start.y, b.x - start.x)
                #expect(abs(before - after) < 0.2, "a corner at the seam of \(one.number), place \(place)")
            }
        }
    }

    @Test func itLiesBesideAPersonOrGoesBehindThem() {
        let room = Self.rooms[0]
        var beside = 0
        for trip in UInt64(1)...40 {
            for face in [SIMD3(170.0, 260, 60), SIMD3(40, 330, 80), SIMD3(300, 420, 44)] {
                let rest = Self.rest(trip &* 77_777, faces: [face], in: room)
                let person = VoyageBox.person(face: face.x, face.y, width: face.z, height: face.z * 1.3)
                let points = SilkWay(through: rest.knots, pieces: Array(repeating: VoyageThread.pieces, count: rest.knots.count - 1)).points
                if let seen = rest.seen {
                    #expect(seen.count == points.count)
                    for (point, share) in zip(points, seen) where person.head.holds(point.x, point.y, air: 0) { #expect(share == 0) }
                } else {
                    beside += 1
                    #expect(!points.contains { person.head.holds($0.x, $0.y, air: 0) || person.body.holds($0.x, $0.y, air: 0) })
                }
            }
        }
        #expect(beside > 30, "it finds a way beside a person for \(beside) of 120")
    }

    /// The same trip has the same thread each time.
    @Test func itIsAlwaysTheSame() {
        for room in Self.rooms { #expect(Self.rest(99, in: room) == Self.rest(99, in: room)) }
        #expect(VoyageThread.yarn(for: 3, isFree: false) == VoyageThread.yarn(for: 3, isFree: false))
    }

    @Test(arguments: [1.0 / 60, 1.0 / 120]) func itTightensUnderTheFingerAndComesToRest(beat: Double) {
        var sway = VoyageSway(), time = 0.0
        #expect(sway.rests)
        while time < 0.4 {
            sway.goesOn(by: beat, place: time / 0.8, speed: 1.25, touch: SIMD2(200 - time * 300, 500))
            time += beat
        }
        #expect(sway.pull > 0.4 && sway.hold > 0.9 && !sway.rests)
        var after = 0.0
        while !sway.rests, after < 5 {
            sway.goesOn(by: beat, place: 1, speed: 0, touch: nil)
            after += beat
        }
        #expect(after > 0.5 && after < 2.5, "it rests after \(after) s")
        // A picture that came late moves it on, not away.
        sway.goesOn(by: 3, place: 1.5, speed: 40, touch: SIMD2(0, 0))
        #expect(abs(sway.pull) < 2 && abs(sway.lag) < 60)
    }

    @Test func aRoomTooSmallIsNone() {
        #expect(!VoyageRoom(width: 402, height: 874, top: 130, foot: 160).isSound && !VoyageRoom(width: 0, height: 0, top: 0, foot: 0).isSound)
        #expect(!VoyageRoom(width: .nan, height: 874, top: 130, foot: 500).isSound && Self.rooms.allSatisfy(\.isSound))
    }
}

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

    @Test func aPhotoInLandscapeFormatKeepsMoreOfItself() {
        #expect(VoyagePhotoPlan.height(aspect: 0.75, width: 402, height: 874) > 0.99 && VoyagePhotoPlan.height(aspect: 0.56, width: 402, height: 874) == 1)
        let wide = VoyagePhotoPlan.height(aspect: 4.0 / 3, width: 402, height: 874)
        // Of its width so much is seen: the page's shape over the photo's.
        #expect(abs(402 / (874 * wide) / (4.0 / 3) - VoyagePhotoPlan.seen) < 0.01 && VoyagePhotoPlan.melts(from: wide) != nil)
        #expect(VoyagePhotoPlan.height(aspect: 5, width: 402, height: 874) == VoyagePhotoPlan.lowest && VoyagePhotoPlan.melts(from: 1) == nil)
        for wrong in [0, -1, .nan, .infinity] { #expect(VoyagePhotoPlan.height(aspect: wrong, width: 402, height: 874) == 1) }
    }

    @Test func theMostPressingIsNamedFirst() {
        #expect(VoyageNeed.first(of: []) == nil)
        let some = VoyageNeed.first(of: [.waiting, .home, .unfinishedAlbums])
        #expect(some?.need == .unfinishedAlbums && some?.more == 2)
        #expect(VoyageNeed.allCases.sorted() == [.unfinishedAlbums, .backup, .home, .rechecked, .access, .paused, .waiting])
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
        #expect(pairs.count == 4 && !section.contains("Text(verbatim: \""), "a text without its English words: \(pairs)")
        #expect(pairs.allSatisfy { ScreenChecks.germanWord(in: $0) == nil }, "\(pairs)")
    }

    @Test func itIsOffFromTheStartAndTodaysAppStays() throws {
        let root = try Self.part("App/Albumist/Views/RootView.swift", from: "struct RootView", until: "struct NoPhotoAccessView")
        #expect(root.contains("#if ALBUMIST_OWNER\n        case .ready where VoyageSwitch.shared.isOn:\n            VoyageRoot()"))
        #expect(root.contains("#endif\n        case .ready:\n            MainTabs()\n"))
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

    /// The first day held the app for good (Mac proof 53015406545): the pages were as large as their own measure, and that grew with them.
    @Test func theScreenIsMeasuredBesideThePages() throws {
        let start = try AppSource.read("App/Albumist/Voyage/Start/VoyageStart.swift")
        #expect(!start.contains("onGeometryChange") && start.contains("ZStack {\n            // A pushed page has another bar for a moment; the photos stay as "
            + "they are cut.\n            VoyageMeasure(screen: $bare"))
        #expect(start.components(separatedBy: "ignoresSafeArea").count == 2, "the whole page once, no part of it")
        let pages = try AppSource.read("App/Albumist/Voyage/Start/VoyagePageView.swift")
        #expect(pages.contains("Color.clear\n            .onGeometryChange(for: VoyageScreen.self)"))
        // They lie in the scroll view that is pulled up; one of their own would share its place and its stops.
        for file in ["VoyageFirstDay", "VoyageBelow", "VoyagePageView"] {
            #expect(!(try AppSource.read("App/Albumist/Voyage/Start/\(file).swift")).contains("ScrollView("), "\(file)")
        }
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

    /// The first screen shows one trip; albums, undo and the settings are two taps away: the globe or a pull, then a row under the earth.
    @Test func theRowsUnderTheEarthLeadToTodaysPages() throws {
        let ways = ["VoyageBelow": [".areaProposals(.trips)", ".moreAlbums(withTrips: false)", "VoyageEntry(place: .albums)", ".history",
                                    "VoyageEntry(place: .settings)", "action: onNeeds"],
                    "VoyageSettings": ["SettingsView()"],
                    "VoyageStart": ["VoyageNeedsSheet()", ".push(.world(", "VoyageEntry(place: .search"],
                    "VoyageEntry": ["AlbumsView()", "LibraryView()", "VoyageSearch()", "VoyageSettings()"], "VoyageSearch": ["SearchView(input: input)"],
                    "VoyageNeeds": ["StartTopCards(empty: EmptyLibraryCard.state(for: model)"]]
        for (file, parts) in ways {
            let code = try AppSource.read("App/Albumist/Voyage/Start/\(file).swift")
            for part in parts { #expect(code.contains(part), "\(file): \(part)") }
        }
    }
}
