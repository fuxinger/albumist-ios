import Foundation
import Testing
import AlbumistTestSupport

/// The big self-test is only in Fuchs' own builds (promised to him on 27.12.2026, E30-162, E30-164), read in the app's source, as the app
/// is not built on Linux: every line of it stands behind `ALBUMIST_OWNER`, nothing of it changes the library or Albumist's database, one file
/// of it sends, and only encrypted reports, and one loads free photos of strangers (E30-185), which stay apart from everything of the app's.
/// That the gate big refuses a build with it is `test_hidden_switches.py`.
struct OwnerCheckSourceTests {
    static let files = AppSource.swiftFiles(under: "App/Albumist/OwnerCheck")

    static func code(_ path: String) throws -> String { AppSource.code(try AppSource.read(path), keepStrings: true) }

    @Test func everyFileStandsBehindTheCondition() throws {
        #expect(Self.files.count >= 9, "\(Self.files)")
        for file in Self.files {
            let text = try AppSource.read(file).trimmingCharacters(in: .whitespacesAndNewlines)
            #expect(text.hasPrefix("#if ALBUMIST_OWNER\n") && text.hasSuffix("\n#endif"), "\(file)")
        }
    }

    /// The lines of the other part only Fuchs' own builds have, our own landscape under the film (`OwnWorldSourceTests` looks at them).
    static let ownWorld: Set<String> = [
        "TravelBookRequest.swift: init(sample: TravelBookRequest) { make = { sample } }",
        "FilmPlayer+Frame.swift: own?.state", "FilmPlayer+Frame.swift: own?.state == nil ? nil : own?.progress",
        "FilmPlayer.swift: @ObservationIgnored var own: OwnWorld?", "FilmPlayer.swift: holdOwnWorld(now: now)",
        "FilmPlayer.swift: closeOwnWorld()", "FilmPlayer.swift: leadOwnWorld(now: now)",
        "FilmPlayer.swift: let frame = standingOnOwnWorld(frame, at: playback.time)",
        "FilmStage.swift: if let own = player.own, !isLeaving { OwnWorldLayer(world: own).ignoresSafeArea().accessibilityHidden(true) }",
        "FilmStart.swift: var ownWorld: OwnWorld.Asked?", "FilmStart.swift: var asksForOwnGround: Bool { ownWorld != nil }",
        "FilmStart.swift: var ownRoads: [[GeoCoordinate]]?", "TripFlightView.swift: made.goOnOwnWorld(request, fanCounts: fanCounts)",
        "WorldMapDiagnostics.swift: private static let ownWorldKey = \"map.film.ownWorld\"",
        "WorldMapDiagnostics.swift: static func store(ownWorld: OwnWorldMeasurement) { save(ownWorld, ownWorldKey) }",
        "WorldMapDiagnostics.swift: private static var ownWorld: [String] { load(OwnWorldMeasurement.self, ownWorldKey)?.lines ?? [] }",
        "SettingsView.swift: OwnWorldSection()",
        // The album's double page at the film's end, printed from the landscape's own picture from above.
        "TravelBookFarewellPlayer.swift: private var ownLand: TravelBookPlayer.Land?", "TravelBookFarewellPlayer.swift: private(set) var hasOwnPage = false",
        "TravelBookFarewellPlayer.swift: ownLand = await book.ownLand()", "TravelBookFarewellPlayer.swift: guard !Task.isCancelled else { return }",
        "TravelBookFarewellPlayer.swift: if laid.isOwn, let ownLand {",
        "TravelBookFarewellPlayer.swift: (renderer.relief, renderer.way, renderer.ground) = (ownLand.relief, ownLand.way, ownLand.ground)",
        "TravelBookFarewellPlayer.swift: farewell?.country = ownLand.country", "TravelBookFarewellPlayer.swift: hasOwnPage = true",
        "TravelBookFarewellPlayer.swift: }", "TravelBookFarewellPlayer.swift: ownLand = nil", "TravelBookPlayer.swift: @ObservationIgnored var parts: Parts?",
        "TravelBookPlayer+Country.swift: if request.ownPage != nil { self.parts = parts }", "TravelBookPlayer+Country.swift: func ownLand() async -> Land? {",
        "TravelBookPlayer+Country.swift: guard let page = request.ownPage, let parts, let land, let image = await page(parts.sheet),",
        "TravelBookPlayer+Country.swift: let colours = await TravelBookLand.colours(image, press: land.machine.press) else { return nil }",
        "TravelBookPlayer+Country.swift: let made = await TravelBookLand.withLakes(parts.shape, colours.ground)",
        "TravelBookPlayer+Country.swift: guard let field = await TravelBookLand.field(made, press: land.machine.press) else { return nil }",
        "TravelBookPlayer+Country.swift: let country = await Self.country(made, ground: colours.ground, words: nil, photos: parts.photos?.photos ?? [])",
        "TravelBookPlayer+Country.swift: return Land(machine: land.machine, sheet: parts.sheet, country: country, "
            + "relief: field.relief, way: field.way, ground: colours.texture,",
        "TravelBookPlayer+Country.swift: prints: land.prints, cover: land.cover)", "TravelBookPlayer+Country.swift: }",
        "TravelBookRequest.swift: var ownPage: OwnPage?", "TravelBookRequest.swift: typealias OwnPage = @Sendable (TravelBookSheet) async -> CGImage?",
    ]
    /// The lines of the sun widget (`SunWidgetSourceTests`).
    static let sunWidget: Set<String> = [
        "AlbumistApp.swift: .modifier(SunWidgetKeeper())", "SettingsView.swift: SunWidgetSection()",
        "AppModel.swift: lines += await SunWidgetMaker.shared.lines()", "AppModel.swift: await SunWidgetMaker.shared.forget()",
    ]

    /// The lines of „Neue Startseite (Test)“ (A299).
    static let newStart: Set<String> = [
        "Navigation.swift: case voyage(VoyageEntry)", "Navigation.swift: case .voyage(let entry): entry.destination",
        "RootView.swift: case .loading where VoyageSwitch.shared.isOn:", "RootView.swift: VoyageWaits()",
        "RootView.swift: case .ready where VoyageSwitch.shared.isOn:", "RootView.swift: VoyageRoot()", "RootView.swift: .modifier(JourneyOverTheApp())",
        "SettingsView.swift: VoyageSection()",
        "AppModel.swift: lines.append(VoyageSwitch.reportLine)", "AppModel.swift: VoyageKeptStore.forget()",
        "SearchView.swift: if input.hasOwnField { found = await model.voyageSearch(found, for: text, in: input) }",
        "SearchView.swift: if input.hasOwnField { VoyageNothing(state: result.emptyState, text: answer.text) } else { emptyState }",
        "SearchView.swift: if input.hasOwnField { VoyageHits(found: result, hits: input.hits) }", "SearchView.swift: var ask: VoyageAsk?",
        "SearchView.swift: var hits: [VoyageHit] = []", "SearchView.swift: var finds: Int?"
    ]

    /// The rest of the app names it only behind the same condition: its row in the settings, the end of the night's work, and
    /// where the trip's film tells how it went, and the title in a bar that may end in "…".
    @Test func theAppNamesItOnlyBehindTheCondition() throws {
        var named: [String] = []
        let words = ["OwnerCheck", "OwnerReport", "OwnerEnvelope", "OwnerFilm", "OwnerScreen", "OwnerCover", "OwnerAlbum", "OwnerBar", "OwnerStrangers",
                     "OwnerMemory", "OwnerCrash", "request.check?", "keptFilm", "SunWidget"]
        // The sun widget and what prepares it have tests of their own (SunWidgetSourceTests), the new start page too (VoyageRootSourceTests).
        for file in AppSource.swiftFiles(under: "App/Albumist") where !Self.files.contains(file) && !SunWidgetSourceTests.files.contains(file)
            && !file.hasPrefix("App/Albumist/OwnWorld/") && !file.hasPrefix("App/Albumist/Voyage/") {
            var isInside = false
            for (index, line) in try Self.code(file).components(separatedBy: "\n").enumerated() {
                let word = line.trimmingCharacters(in: .whitespaces)
                if word.hasPrefix("#if") { isInside = word == "#if ALBUMIST_OWNER" } else if ["#else", "#endif"].contains(word) { isInside = false }
                if isInside, !word.hasPrefix("#"), !word.isEmpty { named.append("\(file.components(separatedBy: "/").last ?? file): \(word)") }
                #expect(isInside || !words.contains { line.contains($0) }, "\(file):\(index + 1)")
            }
        }
        #expect(Set(named).subtracting(Self.ownWorld).subtracting(Self.sunWidget).subtracting(Self.newStart)
                           == ["SettingsView.swift: OwnerCheckSection()", "AppModel+RegularPlaces.swift: true",
                               "ProposalViews.swift: .textRenderer(OwnerBarTitle())",
                               "AppModel.swift: if succeeded, next == .nothing, !refinementHeldByPause { await OwnerCheckStore.shared.night(self) }",
                               "AppModel.swift: func changingPhotos(_ work: () async -> Void) async {",
                               "AppModel.swift: guard await changesHaveFullAccess(), claimExecution() else { return }",
                               "AppModel.swift: defer { releaseExecution() }", "AppModel.swift: await work()", "AppModel.swift: }",
                               "AppModel.swift: lines += OwnerMemoryWatch.shared.lines", "EnergyMetricsSubscriber.swift: OwnerCrashes.told(payload)",
                               "LibraryChangeWatcher.swift: if OwnerAlbums.shared.state != .resting { return false }",
                               "CoverPhoto.swift: let heard = OwnerCoverWatch.current?.asks()", "CoverPhoto.swift: defer { heard?.ends(nil) }",
                               "CoverPhoto.swift: heard?.ends(outcome)",
                               "AlbumistApp.swift: OwnerStrangersStore.removeWhatIsOver()",
                               "FilmStart.swift: var check: OwnerFilmWatch?", "FilmStart.swift: var isCheck: Bool { check != nil }",
                               "TripFlightView.swift: request.check?.plays(made)",
                               "TripFlightView.swift: if let player { request.check?.ended(player.measurement) }",
                               "TripFlightView.swift: .onChange(of: player?.isFinished) { "
                                   + "if let player, player.isFinished { request.check?.ended(player.measurement) } }",
                               "WorldMapDiagnostics.swift: static var keptFilm: Data? {",
                               "WorldMapDiagnostics.swift: get { UserDefaults.standard.data(forKey: filmKey) }",
                               "WorldMapDiagnostics.swift: set { UserDefaults.standard.set(newValue, forKey: filmKey) }",
                               "WorldMapDiagnostics.swift: }"], "\(named)")
    }

    /// A film the self-test plays is none the user watched: no free film goes, and what the app keeps of films watched stays as it is.
    @Test func itsFilmsAreNotWatched() throws {
        let films = try Self.code("App/Albumist/OwnerCheck/Films/OwnerFilms.swift"), view = try Self.code("App/Albumist/Map/World/Film/TripFlightView.swift")
        #expect(films.contains("map: .satellite, free: nil, homes:") && films.contains("film.check = watch"))
        #expect(films.contains("WorldMapDiagnostics.keptFilm = watched"))
        #expect(view.components(separatedBy: "FilmOfferStore").count == 2 && view.contains("if !request.isCheck { FilmOfferStore.shared.filmPlayed() }"))
        #expect(view.components(separatedBy: "TravelBookSeen.insert(").count == 2)
        #expect(view.contains("if begins, !closing, !request.isCheck, let trip = request.tripID { TravelBookSeen.insert(trip) }"))
        #expect(view.contains("guard let free = request.free, !watched else { return }"))
    }

    /// The pages it opens cannot be tapped, and what the app shows a user once still waits for him: the start page's stack is not on the
    /// screen, its stage moves again that day, the passport opens where he left it, and the time journey's line stays his.
    @Test func itsPagesAreNotSeen() throws {
        let pages = try Self.code("App/Albumist/OwnerCheck/Screens/OwnerPages.swift"), run = try Self.code("App/Albumist/OwnerCheck/Screens/OwnerScreens.swift")
        let window = try Self.code("App/Albumist/OwnerCheck/Screens/OwnerScreensWindow.swift")
        #expect(window.components(separatedBy: ".isUserInteractionEnabled = ").count == 2 && window.contains("new.view.isUserInteractionEnabled = false"))
        #expect(!window.contains("makeKey"))
        #expect(pages.contains("OverviewView().environment(Navigator())") && !pages.contains("keepJourneyLine") && !pages.contains("TimeJourneyStore"))
        #expect(pages.contains("UserDefaults.standard.set(stage, forKey: TravelStageDay.key)") && pages.contains("PassportVisit.lastPage) = passport"))
        #expect(run.contains("let seen = OwnerPages.Seen()") && run.contains("seen.forget()"))
        // No preview, receipt or removal among them: those pages exist only for a plan.
        for screen in [".plan(", ".starterPlan(", ".prebuiltPlan(", ".receipt(", ".managedAlbums:", ".route("] { #expect(!pages.contains(screen), "\(screen)") }
    }

    /// Its tests on the Mac are built with the condition too: without it they are empty files, and their run is green without one test
    /// (proof 52189543838, 28.12.2026).
    @Test(arguments: ["Albumist", "AlbumistTests", "AlbumistUITests"])
    func whateverHasItIsBuiltWithIt(_ target: String) throws {
        let project = try AppSource.read("App/project.yml").components(separatedBy: "\n")
        let start = try #require(project.firstIndex(of: "  \(target):"))
        let section = project[(start + 1)...].prefix { $0.isEmpty || $0.hasPrefix("   ") }
        let isBuiltWithIt = section.contains("        SWIFT_ACTIVE_COMPILATION_CONDITIONS: $(inherited) $(ALBUMIST_OWN_BUILD)")
            && section.contains("          ALBUMIST_OWN_BUILD: ALBUMIST_OWNER")
        let has = try AppSource.swiftFiles(under: "App/\(target)").filter { try AppSource.read($0).contains("#if ALBUMIST_OWNER") }
        #expect(isBuiltWithIt == !has.isEmpty, "\(target): \(has)")
        #expect(has.isEmpty == (target == "AlbumistUITests"))
    }

    /// It only looks: no call that changes Photos, and none that writes into Albumist's database. Only the hand that edits the copy
    /// writes, and it knows no other database than the copy's (`onlyTheCopyIsEdited`); only the trial he taps for makes albums
    /// (`onlyHisTapMakesAlbums`), and the strangers' photos lie in a database in memory (`strangersStayApart`).
    @Test func itOnlyLooks() throws {
        let never = ["PHPhotoLibrary", "PHAssetChangeRequest", "PHAssetCollectionChangeRequest", "performChanges", "InMemoryPhotoLibrary",
                     "OrganizationPlanner"]
        for file in Self.files {
            let code = try Self.code(file)
            let mayWrite = file.hasSuffix("/OwnerEditor.swift") ? Self.writing : file.hasSuffix("/OwnerAlbumTrial.swift") ? ["OrganizationPlanner"]
                : file.hasSuffix("/OwnerStrangersWork.swift") ? [".addOverride("] : []
            for word in never + Self.writing where !mayWrite.contains(word) { #expect(!code.contains(word), "\(file): \(word)") }
        }
    }

    /// Real albums (E30-164): two files know Photos' writing side, the way to them starts at one button and its question, nothing else in the
    /// whole app has them in hand, and they run in the turn of the app's own changes. What is carried out was looked at before: a plan that
    /// only makes, or one that only removes what this trial made.
    @Test func onlyHisTapMakesAlbums() throws {
        let words = ["PhotoLibraryWriting", "ChangeExecutor", "UndoPlanner", "OwnerAlbumTrial("]
        let writing = try Self.files.filter { file in
            let code = try Self.code(file)
            return words.contains { code.contains($0) }
        }
        #expect(writing == ["App/Albumist/OwnerCheck/Core/OwnerAlbumTrial.swift", "App/Albumist/OwnerCheck/OwnerAlbums.swift"], "\(writing)")
        let starts = try Self.files.flatMap { file in
            try Self.code(file).components(separatedBy: "\n").filter { $0.contains("albums.run(") || $0.contains("albums.tidyUp(") }
                .map { "\(file.components(separatedBy: "/").last ?? file): \($0.trimmingCharacters(in: .whitespaces))" }
        }
        #expect(starts.count == 2 && starts.allSatisfy { $0.hasPrefix("OwnerCheckView+Asks.swift: ") }, "\(starts)")
        let known = try AppSource.swiftFiles(under: "App/Albumist").filter { !$0.hasSuffix("/OwnerAlbums.swift") }.flatMap { file in
            try Self.code(file).replacingOccurrences(of: "OwnerAlbumsSection", with: "").components(separatedBy: "\n").filter { $0.contains("OwnerAlbums") }
                .map { "\(file.components(separatedBy: "/").last ?? file): \($0.trimmingCharacters(in: .whitespaces))" }
        }
        #expect(Set(known) == ["LibraryChangeWatcher.swift: if OwnerAlbums.shared.state != .resting { return false }",
                               "OwnerCheckStore.swift: let albums = OwnerAlbums.shared", "OwnerCheckView+Asks.swift: var albums: OwnerAlbums",
                               "OwnerCheckView.swift: var albums = OwnerAlbums.shared",
                               "OwnerStrangersState.swift: let isChecked = OwnerCheckStore.shared.isRunning || OwnerFilms.shared.isOpen || "
                                   + "OwnerScreens.shared.isOpen || OwnerAlbums.shared.state != .resting"], "\(known)")
        let page = try Self.code("App/Albumist/OwnerCheck/OwnerAlbums.swift")
        #expect(page.components(separatedBy: "await trial.run(").count == 2 && page.components(separatedBy: "await trial.tidyUp(").count == 2)
        #expect(page.components(separatedBy: "await alone(").count == 3 && page.contains("await model.changingPhotos {"))
        let trial = try Self.code("App/Albumist/OwnerCheck/Core/OwnerAlbumTrial.swift")
        for wrong in ["deleteAssets", "PHAsset", "model."] { #expect(!trial.contains(wrong), "\(wrong)") }
    }

    static let writing = [".setValue(", ".saveResult(", ".addOverride(", ".removeOverride(", ".changeOverrides(", ".ignoreAssets(", ".unignoreAssets(",
                          ".setHome", ".saveManagedAlbum", ".setTripCorrections(", ".putBack(", ".rematch(", ".resuggest(", ".resetAnalysis("]

    /// `OwnerEditor` gets an `OwnerCopy` and opens its files; `OwnerCopy` does one thing with the app's database: copy it.
    @Test func onlyTheCopyIsEdited() throws {
        let editor = try Self.code("App/Albumist/OwnerCheck/Core/OwnerEditor.swift"), copy = try Self.code("App/Albumist/OwnerCheck/Core/OwnerCopy.swift")
        let edits = try Self.code("App/Albumist/OwnerCheck/Core/OwnerEdits.swift")
        #expect(editor.contains("init(_ copy: OwnerCopy, part: Set<AssetID>? = nil, stoppingWhen stop:"))
        for word in ["AlbumistStore(", "AnalysisPipeline(", ": AlbumistStore", ": AnalysisPipeline", "OwnerCopy(", "AppModel"] {
            #expect(!editor.contains(word) && !edits.contains(word), "\(word)")
        }
        #expect(copy.components(separatedBy: "AlbumistStore(url:").count == 2 && copy.contains("AlbumistStore(url: edited)"))
        #expect(copy.contains("init(of store: AlbumistStore, in folder:") && copy.contains("try await store.copy(to: original)"))
        for file in Self.files where !file.hasSuffix("/OwnerCopy.swift") {
            #expect(!(try Self.code(file)).contains("OwnerCopy.Opened("), "\(file)")
        }
    }

    /// One file sends, and what it sends began with the envelope's mark: `send` is the only way to its carrier. The strangers' two only ask for
    /// pieces of the archive his list names: no body, no name, no cookie, nothing of the iPhone's.
    @Test func onlyTheInboxSends() throws {
        let network = ["URLSession", "NWConnection", "CFNetwork", "URLRequest", "http"]
        let speaking = try Self.files.filter { file in
            let code = try Self.code(file)
            return network.contains { code.contains($0) }
        }
        #expect(speaking == ["OwnerInbox", "OwnerStrangers", "OwnerStrangersAsk"].map { "App/Albumist/OwnerCheck/Core/\($0).swift" }, "\(speaking)")
        let asks = try speaking.dropFirst().map(Self.code).joined()
        for word in ["httpBody", "httpMethod", "upload", "addValue", "URLCredential", "http://", "https://", "HTTPCookieStorage.shared", "URLSession.shared"] {
            #expect(!asks.contains(word), "\(word)")
        }
        #expect(asks.components(separatedBy: "URLRequest(").count == 2 && asks.components(separatedBy: "allHTTPHeaderFields").count == 2)
        let inbox = try Self.code("App/Albumist/OwnerCheck/Core/OwnerInbox.swift")
        #expect(inbox.components(separatedBy: "carry(").count == 2)
        #expect(inbox.contains("starts(with: Data(OwnerEnvelope.mark.utf8)) else { throw .notEncrypted }"))
        // The address is never in the public code.
        for file in Self.files { #expect(try !Self.code(file).contains("/p/"), "\(file)") }
    }

    /// The strangers' photos (A243, E30-185) never come near his library: their database is in memory and their settings are their own, everything
    /// of them lies in one folder, and the app gives them only the map of the countries and whether his own photos are being analysed.
    @Test func strangersStayApart() throws {
        let files = Self.files.filter { $0.contains("/OwnerStrangers") }
        #expect(files.count == 12, "\(files)")
        let work = try Self.code("App/Albumist/OwnerCheck/Core/OwnerStrangersWork.swift")
        #expect(work.components(separatedBy: "AlbumistStore(").count == 2 && work.contains("AlbumistStore(url: nil)"))
        let never = ["import Photos", "PHAsset", "PhotoKitLibrary", "AlbumistStore.shared", ".pipeline", "UserNotifications", "WidgetCenter", "AppIntent",
                     "PassportStore", "Navigator", "ImageLoader", "Image(uiImage", "UIImage("]
        var given: Set<String> = []
        for file in files {
            let code = try Self.code(file)
            for word in never { #expect(!code.contains(word), "\(file): \(word)") }
            for part in code.replacingOccurrences(of: "DeviceInfo.model", with: "").components(separatedBy: "model.").dropFirst() {
                given.insert(String(part.prefix { $0.isLetter || $0 == "." }))
            }
        }
        #expect(given == ["worldMap", "analysis.isRunning"], "\(given)")
        // And nothing else of the app has them in hand: the page shows them, the night goes on with them.
        let known = try AppSource.swiftFiles(under: "App/Albumist").filter { !files.contains($0) }.flatMap { file in
            try Self.code(file).components(separatedBy: "\n").filter { $0.contains("OwnerStrangers") }
                .map { "\(file.components(separatedBy: "/").last ?? file): \($0.trimmingCharacters(in: .whitespaces))" }
        }
        #expect(Set(known) == ["AlbumistApp.swift: OwnerStrangersStore.removeWhatIsOver()",
                               "OwnerCheckStore.swift: await OwnerStrangersStore.shared.night(model)",
                               "OwnerCheckView.swift: var strangers = OwnerStrangersStore.shared",
                               "OwnerCheckView.swift: OwnerStrangersSection(store: strangers)"], "\(known)")
    }

    /// Neither a UI run nor the unit tests' host shows it.
    @Test func noTestSeesIt() throws {
        let store = try Self.code("App/Albumist/OwnerCheck/OwnerCheckStore.swift"), view = try Self.code("App/Albumist/OwnerCheck/OwnerCheckView.swift")
        #expect(store.contains("static var isOffered: Bool { !(UITestSupport.isRunning || Purchases.hostsUnitTests) }"))
        #expect(view.contains("if OwnerCheckStore.isOffered {"))
    }
}
