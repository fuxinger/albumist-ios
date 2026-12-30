import Foundation
import Testing
import AlbumistTestSupport

/// Our own landscape under today's film is only in Fuchs' own builds (E30-186), read in the app's source, as the app is not built on
/// Linux: every line of it stands behind `ALBUMIST_OWNER`, the app without it has Apple's map in every film, and it neither sends
/// anything nor asks for a photo of the library. That the gate big refuses a build with it is `test_hidden_switches.py`.
struct OwnWorldSourceTests {
    static let files = AppSource.swiftFiles(under: "App/Albumist/OwnWorld")

    static func code(_ path: String) throws -> String { AppSource.code(try AppSource.read(path), keepStrings: true) }

    @Test func everyFileStandsBehindTheCondition() throws {
        #expect(Self.files.count >= 14, "\(Self.files)")
        for file in Self.files {
            let text = try AppSource.read(file).trimmingCharacters(in: .whitespacesAndNewlines)
            #expect(text.hasPrefix("#if ALBUMIST_OWNER\n") && text.hasSuffix("\n#endif"), "\(file)")
        }
    }

    /// The film, its report and the settings name it, always inside the same condition.
    @Test func theRestOfTheAppNamesItOnlyBehindTheCondition() throws {
        let names = ["OwnWorld", ".ownWorld", "player.own", "ownSample", "ownPage", "OwnPage", "ownLand"]
        var places: Set<String> = []
        for file in AppSource.swiftFiles(under: "App/Albumist") where !Self.files.contains(file) {
            var conditions: [Bool] = []
            for (index, line) in try Self.code(file).components(separatedBy: "\n").enumerated() {
                let word = line.trimmingCharacters(in: .whitespaces)
                if word.hasPrefix("#if") { conditions.append(word == "#if ALBUMIST_OWNER") }
                if word.hasPrefix("#else"), !conditions.isEmpty { conditions[conditions.count - 1] = false }
                if word.hasPrefix("#endif") { _ = conditions.popLast() }
                guard names.contains(where: line.contains) else { continue }
                places.insert(String(file.split(separator: "/").last ?? ""))
                #expect(conditions.contains(true), "\(file):\(index + 1): \(word)")
            }
        }
        #expect(places == ["SettingsView.swift", "FilmPlayer.swift", "FilmStage.swift", "FilmStart.swift", "TripFlightView.swift",
                           "WorldMapDiagnostics.swift", "OwnerMemory+iPhone.swift", "OwnerFilmWatch.swift", "TravelBookRequest.swift",
                           "TravelBookPlayer+Country.swift", "TravelBookFarewellPlayer.swift"], "\(places)")
    }

    /// What turns Apple's map off in a film is called by the own world alone: without it `isOwn` is false for good.
    @Test func onlyTheOwnWorldTurnsApplesMapOff() throws {
        let film = try Self.code("App/Albumist/Map/World/Film/FilmMap.swift")
        #expect(film.contains("private(set) var isOwn = false"))
        #expect(film.components(separatedBy: "isOwn = ").count == 3, "its start and the one place that changes it")
        let callers = try AppSource.swiftFiles(under: "App/Albumist").filter { try Self.code($0).contains("map.standsAlone(") }
        #expect(!callers.isEmpty && callers.allSatisfy(Self.files.contains), "\(callers)")
    }

    /// The album has the landscape from above only together with the landscape's last picture: a film that went back to Apple's map also ends
    /// on Apple's. The opening keeps Apple's picture, whose finer ones the camera dives into.
    @Test func theAlbumEndsInTheWorldTheFilmFlewOver() throws {
        let book = "App/Albumist/Map/World/Film/Book/", farewell = try Self.code(book + "TravelBookFarewellPlayer.swift")
        let take = try #require(farewell.range(of: "if laid.isOwn, let ownLand {"))
        let forget = try #require(farewell.range(of: "(ground, lastPicture, self.laid, taken) = (nil, nil, nil,"))
        #expect(take.lowerBound < forget.lowerBound, "it is asked for before it is forgotten")
        #expect(farewell.contains("let isOwn = lastPicture != nil"))
        #expect(farewell.contains("laid = Laid(picture: picture, draft: draft, isOwn: lastPicture != nil)"))
        // Apple's still is not drawn ahead while the page still makes its picture, and the film waits for both.
        #expect(farewell.contains("!map.isOwn || lastPicture != nil, let ground = lastPicture ?? ground"))
        #expect(try Self.code("App/Albumist/OwnWorld/OwnWorld+Film.swift").contains("farewell.awaitsPicture = own.awaitsPicture && own.state == .shows"))
        // Busy with that picture for more than `silence`, the page was taken for dead, and the film ended on Apple's map (run 52703416585).
        let world = try Self.code("App/Albumist/OwnWorld/OwnWorld.swift")
        let listens = try #require(world.range(of: "if awaitsPicture || now - led > 1 { heard = now }"))
        let fails = try #require(world.range(of: "if isRunning, now - heard > Self.silence { return fail(.silent) }"))
        #expect(listens.upperBound < fails.lowerBound)
        let country = try Self.code(book + "TravelBookPlayer+Country.swift")
        #expect(country.contains("async let picture = TravelBookLand.picture(sheet, .init(width: TravelBookSheet.width"))
        let store = try Self.code("App/Albumist/OwnWorld/OwnWorldStore.swift")
        #expect(store.contains("guard look != .apple, let package else { return .ownSample(trip, title: title, photos: photos) }"))
    }

    /// Every other film asks Apple's map for its roads (`FilmRoads.between`): only the sample film brings its own.
    @Test func onlyTheSampleFilmBringsItsRoads() throws {
        let setters = try AppSource.swiftFiles(under: "App/Albumist").filter { try Self.code($0).contains("ownRoads = ") }
        #expect(setters == ["App/Albumist/OwnWorld/OwnWorldRequest.swift"], "\(setters)")
    }

    /// The wide view's lens never stays on Apple's map: only the own world sets it, and going back onto the map takes it away.
    @Test func appleKeepsItsLens() throws {
        let film = try Self.code("App/Albumist/Map/World/Film/FilmMap.swift")
        #expect(film.contains("var field: Double?\n") && film.contains("(field, shownCamera, lastAttributionBounds) = (nil, nil, .null)"))
        let setters = try AppSource.swiftFiles(under: "App/Albumist").filter { try Self.code($0).contains("map.field = ") }
        #expect(setters == ["App/Albumist/OwnWorld/OwnWorld+Film.swift"], "\(setters)")
    }

    /// Nothing leaves the iPhone and nothing of the library is asked for: the page may load its own scheme only.
    @Test func itSendsNothingAndAsksForNoPhoto() throws {
        let never = ["PHPhotoLibrary", "PHAsset", "PHImageManager", "performChanges", "PhotoLibraryService", "SQLite", "AppModel",
                     "URLSession", "NWConnection", "CFNetwork", "http://", "https://", "ShareLink", "UIActivityViewController", "UIPasteboard"]
        for file in Self.files {
            let code = try Self.code(file)
            for word in never { #expect(!code.contains(word), "\(file): \(word)") }
        }
    }

    /// The repository is public: it holds the invented island, never a map of the real place.
    @Test func noLandscapeLiesInTheRepository() throws {
        let island = AppSource.root.appendingPathComponent(".github/film-box/insel")
        let files = try FileManager.default.contentsOfDirectory(atPath: island.path).sorted()
        #expect(files == ["faden.js", "foto.js", "index.html", "insel.js", "kamera.js"])
        let bytes = try files.reduce(0) { try $0 + Data(contentsOf: island.appendingPathComponent($1)).count }
        #expect(bytes < 100_000, "\(bytes)")
        let project = try AppSource.read("App/project.yml")
        #expect(!project.contains("film-box") && !project.contains("insel"), "the app brings no landscape")
    }

    /// Neither a UI run nor the unit tests' host shows it.
    @Test func noTestSeesIt() throws {
        let store = try Self.code("App/Albumist/OwnWorld/OwnWorldStore.swift"), page = try Self.code("App/Albumist/OwnWorld/OwnWorldPage.swift")
        #expect(store.contains("static var isOffered: Bool { !(UITestSupport.isRunning || Purchases.hostsUnitTests) }"))
        #expect(page.contains("if OwnWorldStore.isOffered"))
    }
}
