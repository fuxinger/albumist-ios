import Foundation
import Testing
import AlbumistTestSupport

/// A43 (Fuchs approved the draft "Deine Welt" on 29.11.2026): the map for laypeople is in every
/// build, the App Store build included, and the measuring page of wave 0 is gone. App Review runs
/// its builds in the sandbox like TestFlight, so a test page left behind a TestFlight check would
/// be seen by the reviewer. Read as source: the app builds only on a Mac.
@Suite("World map in the release build")
struct WorldMapReleaseSourceTests {
    static let appFolder = "App/Albumist"

    /// No gate, no measuring page, no camera probe and no "Messwerte" anywhere in the app.
    @Test func theAppHasNoTestPageOfTheMap() throws {
        let files = AppSource.swiftFiles(under: Self.appFolder)
        #expect(files.count > 50)
        for path in files {
            let code = AppSource.code(try AppSource.read(path), keepStrings: true)
            for gone in ["MapPrototypeGate", "MapPrototypeView", "mapPrototypeEntry", "CameraProbe", "worldmap.measure",
                         "\"Messwerte\"", "-AlbumistUITestMapPrototype", "AppTransaction"] {
                #expect(!code.contains(gone), "\(path): \(gone)")
            }
        }
    }

    /// The start page's tile opens the globe with one tap (E30-111), the globe Apple's map with one more, and the list of countries stays
    /// one tap away on the map: the passport opens with it (E30-109). The globe is a page of the start page's stack, not a cover the
    /// tile presents: the tile goes away for a moment during a run and would take it along.
    @Test func deineWeltOpensTheGlobeAndTheGlobeTheMap() throws {
        let tile = AppSource.code(try AppSource.read("App/Albumist/Views/Start/StartWorldTile.swift"), keepStrings: true)
        #expect(tile.contains("Text(\"Deine Welt\")"))
        #expect(tile.contains("WorldTile(title: Text(\"Weltkugel\"), hint: Text(\"Öffnet die Weltkugel\")"))
        // Out of the tile, or as iOS opens a page: both push the globe onto the page's stack (`TileOpening`).
        #expect(tile.contains("open({ .world(WorldEntry(zoom: zoom, still: $0)) }"))
        let opens = try #require(AppSource.body(of: "private func open(", in: tile))
        #expect(opens.contains("return Navigator.push(screen(nil), on: navigator)"))
        #expect(opens.contains("navigator.still { $0.push(screen(still)) } } else { navigator.push(screen(nil)) }"))
        // With the switch off only the passport stands there, whose map is on the iPhone.
        let map = try #require(AppSource.body(of: "if model.settings.privacy.allowOnlineGeocoding", in: tile))
        #expect(map.contains("\"startPage.map\"") && !map.contains("\"startPage.passport\"") && tile.contains("\"startPage.passport\""))
        #expect(!tile.contains("fullScreenCover"))

        let screen = try AppSource.read("App/Albumist/Map/Earth/EarthScreen.swift"), code = AppSource.code(screen, keepStrings: true)
        #expect(code.contains(".fullScreenCover(item: $map, onDismiss: mapClosed)") && code.contains("WorldMapView(onCountryList:"))
        let closed = try #require(AppSource.body(of: "private func mapClosed", in: screen))
        #expect(closed.contains("Navigator.push(.passport(PassportEntry(listsCountries: true)), on: navigator)"))

        let sheet = AppSource.code(try AppSource.read("App/Albumist/Map/World/WorldMapSheet.swift"), keepStrings: true)
        #expect(sheet.contains("\"worldmap.countryList\""))
        #expect(sheet.contains("Alle Länder als Liste"))
    }

    /// The map loads its map images from Apple: it follows the switch "Orte online genauer bestimmen" (docs/PRIVACY.md). With it off the
    /// globe, the one way to it, has no tile (above), and no other screen shows the map. A globe that stood open under another page while
    /// the switch went off has no map button, and whatever asks for the map gets the passport (second check of the globe, 22.12.2026, S2).
    @Test func theMapFollowsTheSwitchForOnlinePlaces() throws {
        let opened = try AppSource.swiftFiles(under: Self.appFolder).filter {
            AppSource.code(try AppSource.read($0), keepStrings: true).contains("WorldMapView(")
        }
        #expect(opened == ["App/Albumist/Map/Earth/EarthScreen.swift"])
        let pushed = try AppSource.swiftFiles(under: Self.appFolder).filter {
            AppSource.code(try AppSource.read($0), keepStrings: true).contains(".world(WorldEntry(")
        }
        // The self-test of Fuchs' own builds and his new start page (A299) open the globe too, which keeps the same guard.
        #expect(pushed == ["App/Albumist/OwnerCheck/Screens/OwnerPages.swift", "App/Albumist/Views/Start/StartWorldTile.swift",
                           "App/Albumist/Voyage/Start/VoyageStart.swift"])

        let source = try AppSource.read("App/Albumist/Map/Earth/EarthScreen.swift"), code = AppSource.code(source, keepStrings: true)
        let show = try #require(AppSource.body(of: "private func show(_ start: WorldMapView.Start)", in: source))
        #expect(show.contains("guard model.settings.privacy.allowOnlineGeocoding else {"))
        // The map stands in one function only, after its guard, and the cover shows nothing else.
        #expect(code.components(separatedBy: "MapRequest(").count == 2 && show.contains("map = MapRequest(start: start)"))
        #expect(code.components(separatedBy: "map = ").count == 2 + code.components(separatedBy: "let map = ").count - 1)
        #expect(code.components(separatedBy: "$map").count == 2)
        // A film shows it too: with the switch off its data goes at once, before anything that could keep the load from running.
        let travel = try AppSource.read("App/Albumist/Views/Start/StartTravel.swift")
        let load = AppSource.code(try #require(AppSource.body(of: "func load(_ model: AppModel, for key: Key) async", in: travel)))
        let off = try #require(load.range(of: "if !key.online { dropMap() }")), first = try #require(load.range(of: "guard key.analysedOnce"))
        #expect(off.lowerBound < first.lowerBound)
        let drop = AppSource.code(try #require(AppSource.body(of: "private func dropMap()", in: travel)))
        #expect(drop.contains("running?.task.cancel()") && drop.contains("(map, places, loadedFor) = (nil, [:], nil)"))
        #expect(drop.contains("playsAsFilm: false)") && drop.contains("if running?.key.online == true {"))
        // The globe asks for it itself, for a key that knows the switch, and with it off no map is made.
        #expect(code.contains(".task(id: model.startTravelKey) { await model.travel.load(model, for: model.startTravelKey) }"))
        #expect(code.components(separatedBy: "WorldMapView(").count == 2)
        let key = AppSource.code(try AppSource.read("App/Albumist/Model/AppModel+Start.swift"))
        #expect(key.contains("online: settings.privacy.allowOnlineGeocoding,"))
        let work = AppSource.code(try #require(AppSource.body(of: "private func work(_ model: AppModel, for key: Key) async", in: travel)))
        let online = try #require(work.range(of: "if key.online {")), made = try #require(work.range(of: "WorldMapData()"))
        #expect(online.upperBound < made.lowerBound && work.components(separatedBy: "WorldMapData()").count == 2)
        // One asked for before the switch went off and let play after it closes before the map is there.
        let film = AppSource.code(try #require(AppSource.body(of: ["struct StartFilm", "var body: some View"], in: travel)))
        #expect(film.contains("let isAllowed = model.settings.privacy.allowOnlineGeocoding"))
        #expect(film.contains(".task(id: isAllowed) { if !isAllowed { onClose() } }"))
        let shown = try #require(film.range(of: "if isAllowed {")), flight = try #require(film.range(of: "TripFlightView("))
        #expect(shown.upperBound < flight.lowerBound && film.components(separatedBy: "TripFlightView(").count == 2)
        let bar = try #require(AppSource.body(of: "private var bar: some ToolbarContent", in: source))
        #expect(bar.contains("if !earth.content.isEmpty, earth.telling == nil, earth.opening == nil, model.settings.privacy.allowOnlineGeocoding {"))
        #expect(AppSource.code(bar, keepStrings: true).contains("\"world.map\"") && code.components(separatedBy: "\"world.map\"").count == 2)

        let privacy = try AppSource.read("docs/PRIVACY.md")
        #expect(privacy.contains("Apples Karte („Deine Welt“)"))
        #expect(privacy.contains("Die Karte folgt demselben Schalter"))
        // Honest about what the map images tell (second review of A43): the part shown is mostly
        // around the user's trips.
        #expect(privacy.contains("meist um deine Reiseziele"))
    }

    /// The globe's countries and trips are those of one moment (S1): the map the start page made counts only with today's count, else a
    /// summary of its own with the count it was made with. What a mixture says is `EarthContentTests.countAndPlacesOfOneMomentAgree`.
    @Test func theGlobeNeverShowsANewCountOnTheMapOfBefore() throws {
        let screen = try AppSource.read("App/Albumist/Map/Earth/EarthScreen.swift")
        let content = try #require(AppSource.body(of: "private func content() async", in: screen))
        #expect(content.contains("let count = map.count, count == model.travelCount {"))
        #expect(content.contains("return await model.mapSummary().map { (EarthContent(count: $0.count, summary: $0.work.summary), $0.count.trips) }"))
        #expect(AppSource.code(screen).components(separatedBy: "EarthContent(count:").count == 3)
        let load = try #require(AppSource.body(of: "private func load() async", in: screen))
        #expect(!load.contains("travelCount") && load.contains("PassportTrip.make(trips.reversed(), model: model)"))
        // Again for every new count, and what an earlier one still loads is dropped wherever it waited.
        #expect(AppSource.code(screen).contains(
            ".task(id: Moment(count: model.travelCount, map: model.travel.map.map(ObjectIdentifier.init), notToShow: notToShow)) { await load() }"))
        #expect(load.contains("guard let (counted, trips) = await content(), !Task.isCancelled else { return }"))
        #expect(load.contains("guard !Task.isCancelled, let geography else { return }"))
        #expect(load.components(separatedBy: "await ").count == 3, "a new wait needs its own look at the cancellation")
        // The count is read once, together with its trips, before anything waits.
        let made = try #require(AppSource.body(of: "func mapSummary() async -> MadeMap?", in: try AppSource.read("App/Albumist/Model/AppModel+Map.swift")))
        let code = AppSource.code(made)
        #expect(code.contains("let count = travelCount, given = tripsOfCount.map { (trips: $0, count: count) }"))
        #expect(code.components(separatedBy: "travelCount").count == 2 && code.contains("return MadeMap(work: work, count: count,"))
        let before = code.components(separatedBy: "let count = travelCount")[0]
        #expect(!before.contains("await"))
        let data = try #require(AppSource.body(of: "func load(_ model: AppModel) async", in: try AppSource.read("App/Albumist/Map/World/WorldMapData.swift")))
        #expect(data.contains("count = made?.count") && data.contains("summary = made?.work.summary") && !data.contains("travelCount"))
    }
}
