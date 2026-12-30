import Foundation
import Testing
import AlbumistTestSupport

/// Fuchs 18.12.2026, E30-94 („Neuer Film wird Standard“; before E30-42: the new film behind a hidden switch), read in the
/// app's source (the app is not built on Linux): every trip plays the new film on the satellite map, through the one gate
/// of the free films; the switch „Reisefilm (Test)“ is gone. Today's film stays only as the calm version with Reduce
/// Motion (`FilmProfile.resolved`), and every part of the new film sits behind its edition (`FilmEdition`). The film itself
/// is `FilmDefaultPathTests` (the calm film's numbers), `FilmEditionTests` and `FilmDirectionTests`.
@Suite("Trip film: the new film for everyone, today's only as the calm version")
struct FilmSwitchSourceTests {
    static let film = "App/Albumist/Map/World/Film/"

    static func code(_ path: String, keepStrings: Bool = false) throws -> String {
        AppSource.code(try AppSource.read(path), keepStrings: keepStrings)
    }

    static func squeezed(_ text: String) -> String { text.filter { !$0.isWhitespace } }

    /// `squeezed` without every `if journey { … }` block and the `let journey` it reads: what today's film shows.
    static func withoutJourney(_ squeezed: String) -> String {
        var text = squeezed.replacingOccurrences(of: "letjourney=player.flight.edition==.journey", with: "")
        while let start = text.range(of: "ifjourney{") {
            var depth = 0
            var end = start.upperBound
            for index in text[start.lowerBound...].indices where text[index] == "{" || text[index] == "}" {
                depth += text[index] == "{" ? 1 : -1
                if depth == 0 {
                    end = text.index(after: index)
                    break
                }
            }
            text.removeSubrange(start.lowerBound..<end)
        }
        return text
    }

    /// The film's stage: today's film shows main's layers alone, in main's order; the new film's layers only in it.
    @Test func todaysStageIsMains() throws {
        let view = try Self.code(Self.film + "FilmStage.swift")
        let stage = Self.squeezed(try #require(AppSource.body(of: ["struct FilmStage", "var body"], in: view)))
        // main 21f0d3f, `FilmStage.body`.
        // E30-94: today's stage is no longer pinned to main's (it is only the calm version); the new film's layers stay its.
        #expect(stage.contains("letjourney=player.flight.edition==.journey"))
        for layer in ["FilmLightLayer(map:player.map)", "FilmVeil(player:player)", "FilmFinalPhotoLayer(player:player)",
                      "FilmNameScrim(player:player)", "FilmSecondLayer(player:player)", "FilmPostcardLayer(player:player)",
                      "FilmLineupLayer(player:player)", "FilmLegLineView(player:player)", "FilmApproachLayer(player:player)"] {
            #expect(stage.contains(layer) && !Self.withoutJourney(stage).contains(layer), "\(layer)")
        }
    }

    /// Which film is worked out: the request's, but with Reduce Motion always today's calm version (the new film has none
    /// of its own); the light line's markers, the photos' tones and the postcards only in the new film; where the switch
    /// asked for the new film, the report names the film that played and its map (`todaysFramesAndReportAreMains`).
    @Test func theFilmIsWorkedOutAsItsEdition() throws {
        let view = try Self.code(Self.film + "TripFlightView.swift")
        #expect(view.contains("private var edition: FilmEdition { request.resolvedProfile(reduceMotion: reduceMotion).edition }"))
        let profile = try Self.code(Self.film + "FilmProfile.swift")
        #expect(Self.squeezed(profile).contains("funcresolved(reduceMotion:Bool)->FilmProfile{reduceMotion?.today:self}"))
        let prepare = try #require(AppSource.body(of: "private func prepare()", in: view))
        #expect(prepare.contains("let resolved = request.resolvedProfile(reduceMotion: reduceMotion)"))
        #expect(prepare.contains("let journey = resolved.edition == .journey"))
        #expect(prepare.contains("return (flight, journey ? flight.lightSupports() : [], flight.groundShots(fans: fans))"))
        #expect(prepare.contains("let tonesLine = plan?.lineTones == true") && prepare.contains("readsTones: tonesLine,"))
        #expect(prepare.contains("postcardWords: journey ? request.postcardWords(flight) : []"))
        #expect(prepare.contains("asked: request.edition, mapLook: plan?.mapLook ?? .satellite)"))
        #expect(prepare.contains("made.map.tonesLine = tonesLine"))
        // The buttons: the new film caps them where they are placed, the calm film keeps its own.
        let body = Self.squeezed(try #require(AppSource.body(of: ["struct TripFlightView: View", "var body: some View"], in: view)))
        #expect(body.contains("if(player?.flight.edition??edition)==.journey{controls.opacity(holdingInspect?0.18:1.0)"))
        #expect(body.contains(".dynamicTypeSize(...DynamicTypeSize.xxxLarge)}else{controls}"))
    }

    /// The pause button and the background (second check of #120, S2): today's film keeps main's pause button until its
    /// clock ends, and leaving the app while it is worked out pauses nothing; it starts paused only if the app is still away
    /// then (main's `prepare`). Only the new film drops the button once „Nochmal“ and „Fertig“ show (P36) and pauses at once
    /// (P44), asked of the film that plays: with Reduce Motion today's calm film, also behind the switch.
    @Test func todaysPauseIsMains() throws {
        let view = try Self.code(Self.film + "TripFlightView.swift", keepStrings: true)
        let file = try Self.code(Self.film + "FilmControlsView.swift", keepStrings: true)
        let controls = Self.squeezed(try #require(AppSource.body(of: ["struct FilmControls", "var body"], in: file)))
        #expect(controls.contains("ifletplayer{ifSelf.pauses(player){pause(running:player.isRunning)"), "\(controls)")
        #expect(controls.contains("}else{pause(running:!pausedEarly,action:onEarlyPause)}"), "\(controls)")
        let pauses = Self.squeezed(try #require(AppSource.body(of: "static func pauses(_ player: FilmPlayer) -> Bool", in: file)))
        #expect(pauses == "{guardplayer.flight.edition==.journeyelse{return!player.isFinished}return!player.isFinished&&player.endButtons<0.5}")
        let body = try #require(AppSource.body(of: ["struct TripFlightView: View", "var body: some View"], in: view))
        let phase = Self.squeezed(try #require(AppSource.body(of: ".onChange(of: scenePhase)", in: body)))
        #expect(phase == "{ifscenePhase!=.active{player?.pause()}ifscenePhase!=.active,player==nil,pausedEarly==nil,edition==.journey{pauseEarly()}}")
        // The two other calls: a call or headphones pulled out while the album plays (E30-146), and the app not in front as it comes (Z513).
        #expect(AppSource.calls(of: "pauseEarly(", in: view).count == 3, "the early pause is called elsewhere too")
        let standStill = Self.squeezed(try #require(AppSource.body(of: "private func standStill()", in: view)))
        #expect(standStill == "{ifletplayer{player.pause()}elseifpausedEarly==nil{pauseEarly()}}")
        #expect(view.contains("private var edition: FilmEdition { request.resolvedProfile(reduceMotion: reduceMotion).edition }"))
        #expect(Self.squeezed(try #require(AppSource.body(of: "private func prepare()", in: view))).hasSuffix("player=madebegin(made)}"))
        let begin = Self.squeezed(try #require(AppSource.body(of: "private func begin(_ made: FilmPlayer)", in: view)))
        #expect(begin.hasSuffix("made.start()ifletpausedEarly{made.pause(at:pausedEarly)}elseifscenePhase!=.active{made.pause()}}"))
    }

    /// The map: today's film has the line the map draws itself, with main's pen and markers, on the satellite map; the
    /// new film the light line over the map, on the map the switch chose.
    @Test func todaysMapIsMains() throws {
        let map = try Self.code(Self.film + "FilmMap.swift")
        #expect(map.contains("ground = flight.edition == .today ? FilmGroundLine(flight: flight) : nil"))
        #expect(map.contains("let drawn = flight.edition == .journey && mapLook == .drawn"))
        #expect(map.contains("let drawn = (flight.edition == .journey && mapLook == .drawn) || Self.drawnForProof"))
        let initializer = Self.squeezed(try #require(AppSource.body(of: "init(flight: TripFlight, supports: [[Double]],", in: map)))
        #expect(initializer.contains("ifletground{ground.add(to:view)}"))
        let show = try #require(AppSource.body(of: "func show(_ frame: FilmFrame, camera: FilmCamera, time: Double)", in: map))
        #expect(show.contains("if let ground { return showToday(frame, camera: camera, ground: ground) }"))
        // main 21f0d3f, `FilmMap.show(_:camera:)`, in its order: the camera, the point it looks at, the line, the markers,
        // the pen, the house.
        let today = Self.squeezed(try #require(AppSource.body(of: "private func showToday(", in: map)))
        let order = ["show(camera)", "focus.coordinate=CLLocationCoordinate2D(latitude:center.latitude,longitude:center.longitude)",
                     "ground.showLine(frame)",
                     "for(index,marker)inframe.markers.enumerated()whereindex<markers.count&&marker!=markers[index]{markers[index]=marker"
                        + "(view.view(for:stops[index])as?FilmStopView)?.mark.show(marker,photo:pictures.round[index])}",
                     "ground.showPen(frame,on:view)",
                     "iflethouse,frame.house!=houseOpacity{houseOpacity=frame.houseview.view(for:house)?.alpha=CGFloat(frame.house)}"]
        var after = today.startIndex
        for part in order {
            let found = try #require(today.range(of: part, range: after..<today.endIndex), "\(part)")
            after = found.upperBound
        }
        #expect(!today.contains("light") && !today.contains("supports"))
        let stop = Self.squeezed(try #require(AppSource.body(of: "func dress(_ mark: FilmStopMark, as index: Int)", in: map)))
        #expect(stop.hasPrefix("{guardground==nilelse{returnmark.show(markers[index],photo:pictures.round[index])}"))
        #expect(map.contains("ground?.renderer(for: overlay) ?? MKOverlayRenderer(overlay: overlay)"))
        let viewFor = Self.squeezed(try #require(AppSource.body(of: "func mapView(_ mapView: MKMapView, viewFor annotation:", in: map)))
        #expect(viewFor.contains("view.annotation=stopdress(view.mark,as:stop.index)view.mark.isHidden=isHeld"))
        // Only the new film has pictures of the ground that hold its markers.
        #expect(try Self.code(Self.film + "FilmPlayer.swift").contains("if flight.edition == .journey { syncMapDrawBridge(frame) }"))
        #expect(viewFor.contains("caseisFilmPenAnnotation:returnmapView.dequeueReusableAnnotationView(withIdentifier:FilmPenView.reuse)"
                                 + "??FilmPenView(annotation:annotation,reuseIdentifier:FilmPenView.reuse)"))
        // The calm film's marker: the dot before the visit, the photo in its place after it; no stem.
        let markers = try Self.code(Self.film + "FilmMarkers.swift")
        let marker = Self.squeezed(try #require(AppSource.body(of: "func show(_ marker: FilmMarker, photo image: UIImage?)", in: markers)))
        #expect(marker.contains("dot.isHidden=marker.kind!=.dot") && marker.contains("photo.isHidden=marker.kind!=.photo"))
        #expect(marker.contains("photo.image=image") && marker.contains("stem.isHidden=true"))
    }

    /// Today's line is main's: two polylines a leg, drawn up to the film's share, only the piece it grew by drawn again
    /// (second check 2.12.2026, M2), a dark edge under the warm line.
    @Test func todaysLineIsMains() throws {
        let ground = try Self.code(Self.film + "FilmMap+Ground.swift")
        let show = Self.squeezed(try #require(AppSource.body(of: "func showLine(_ frame: FilmFrame)", in: ground)))
        // main 21f0d3f, the line's part of `FilmMap.show(_:camera:)`.
        #expect(show == "{forindexintips.indiceswhereindex<frame.lineTips.count{lettip=frame.lineTips[index],opacity=frame.lineOpacities[index]"
                + "guardtip!=tips[index]||opacity!=opacities[index]else{continue}letleg=flight.route.legs[index]"
                + "letchanged=opacity==opacities[index]?Self.grown(leg,from:tips[index],to:tip,distance:frame.camera.distance):nil"
                + "tips[index]=tipopacities[index]=opacityletshare=leg.drawnShare(along:tip)"
                + "for(id,role)inroleswhererole.leg==index{guardletrenderer=renderers[id]else{continue}"
                + "renderer.strokeEnd=CGFloat(share)renderer.alpha=CGFloat(opacity)"
                + "ifletchanged{renderer.setNeedsDisplay(changed)}else{renderer.setNeedsDisplay()}}}}")
        let grown = try #require(AppSource.body(of: "static func grown(", in: ground))
        #expect(grown.contains("leg.stretch(from: from, to: to)") && !grown.contains("point(along:"))
        let renderer = try #require(AppSource.body(of: "func renderer(for overlay: any MKOverlay)", in: ground))
        #expect(renderer.contains("renderer.strokeColor = UIColor.black.withAlphaComponent(0.35)") && renderer.contains("renderer.lineWidth = 7"))
        #expect(renderer.contains("renderer.strokeColor = FilmStyle.warmLine") && renderer.contains("renderer.lineWidth = 4"))
        let add = try #require(AppSource.body(of: "func add(to view: MKMapView)", in: ground))
        #expect(add.contains("view.addOverlay(polyline, level: .aboveLabels)"))
    }

    /// Each frame: today's film starts at once and shows none of the new film's parts; its report stays main's.
    @Test func todaysFramesAndReportAreMains() throws {
        let player = try Self.code(Self.film + "FilmPlayer.swift")
        #expect(player.contains("let frame = playback.frame(at: now, drawn: drawn, ready: flight.edition == .today || mayStart, openAt: openFan,"))
        #expect(player.contains("grounds: flight.edition == .today || FilmSnapshotGround.shared.isComplete,"))
        let show = try #require(AppSource.body(of: "private func show(_ frame: FilmFrame, screenTime: Double?)", in: player))
        #expect(show.contains("if flight.edition == .journey { showJourney(frame, screenTime: screenTime) }"))
        let gauge = try Self.code(Self.film + "FilmGauge.swift")
        let note = try #require(AppSource.body(of: "func noteForReport(_ frame: FilmFrame, at screen: Double)", in: gauge))
        #expect(player.contains("noteForReport(frame, at: screen)") && note.contains("guard newFilm else { return }"))
        for part in ["lineup.update(", "showLines(", "paperGlide.route(", "speakJump(", "speakLeg(", "showPostcard(", "showApproach("] {
            #expect(!show.contains(part), "\(part)")
        }
        let journey = try #require(AppSource.body(of: "private func showJourney(_ frame: FilmFrame, screenTime: Double?)", in: player))
        for part in ["lineup.update(", "showLines(", "paperGlide.route(", "speakJump(", "speakLeg(", "showPostcard(", "showApproach("] {
            #expect(journey.contains(part), "\(part)")
        }
        // The diagnostic report: the new film's fields only when it was asked for (`FilmMeasurement`, counts only), naming
        // the film that plays: with Reduce Motion today's calm version (second check of #120, K4).
        let made = Self.squeezed(try #require(AppSource.body(of: "init(title: String, when: String, facts: FilmFacts", in: player)))
        #expect(made.contains("newFilm=asked==.journeyifasked==.journey{measurement.edition=flight.editionmeasurement.mapLook=mapLook}"))
        #expect(!made.contains("measurement.edition=asked"))
        let record = Self.squeezed(player)
        #expect(record.contains("ifnewFilm{measurement.pairs=flight.pairs.count"
            + "measurement.pairsShown=pairShows.values.filter{$0}.count"
            + "measurement.take(gauge.memory,gauge.work.measured,gauge.line.measured,gauge.bare.measured)}"))
    }

    /// The pictures of a flight's ground are made to fit beside each other once the whole flight is there, and the film sets off
    /// when its first ones are unpacked; a replay makes them anew. In recording 51087547003 the first picture had them made,
    /// without the others, and the first flight kept its veil.
    @Test func aFlightsPicturesWaitForEachOther() throws {
        let ground = try Self.code(Self.film + "FilmSnapshotGround.swift")
        #expect(ground.contains("var isComplete: Bool { running.isEmpty && unpacking.isEmpty && !shots.indices.contains(where: isOpen) }"))
        let unpack = try #require(AppSource.body(of: "private func unpack()", in: ground))
        #expect(unpack.contains("time > 0 || isWhole(index) else { continue }") && unpack.contains("failed[index, default: 0] < 2"))
        let take = try #require(AppSource.body(of: "func take(_ shots: [FilmGroundShot], scale: Double, drawn: Bool)", in: ground))
        #expect(take.contains("forget()"))
    }

    /// The photos: today's film reads no tone and comes closer to the photo's middle, as main; the closing titles are
    /// measured only where someone asks (the new film's hidden copy).
    @Test func todaysPhotosAndTitlesAreMains() throws {
        let pictures = try Self.code(Self.film + "FilmPictures.swift")
        #expect(pictures.contains("passing: Set<Int> = [], readsTones: Bool = false, coldOpenID: AssetID? = nil,"))
        #expect(pictures.contains("tone: readsTones,"))
        #expect(try Self.code(Self.film + "FilmPictureCut.swift").contains("let readHue = tone ? hue(large) : nil"))
        let titles = try Self.code(Self.film + "FilmTitles.swift")
        let card = try #require(AppSource.body(of: ["struct FilmEndCard: View", "var body: some View"], in: titles))
        #expect(card.contains(".modifier(FilmBandWatch(onBand: onBand))") && !card.contains(".onGeometryChange("))
        let watch = Self.squeezed(try #require(AppSource.body(of: ["private struct FilmBandWatch", "func body(content: Content)"], in: titles)))
        #expect(watch.hasPrefix("{ifletonBand{content.onGeometryChange(") && watch.hasSuffix("}else{content}}"))
        #expect(try Self.code(Self.film + "FilmStart.swift").contains("var edition: FilmEdition = .today"))
    }

    /// E30-94: the switch „Reisefilm (Test)“ is gone, with its store and its words; the version row opens only the hidden
    /// section that remains (`HiddenSettingsHold`, test unlock E30-86), known to this session alone.
    @Test func theFilmHasNoSwitchAnyMore() throws {
        for gone in ["App/Albumist/Model/FilmSwitchStore.swift", "App/Albumist/Views/FilmSwitchSection.swift"] {
            #expect(!FileManager.default.fileExists(atPath: AppSource.root.appendingPathComponent(gone).path), "\(gone)")
        }
        let store = try Self.code("App/Albumist/Model/HiddenSettingsStore.swift", keepStrings: true)
        #expect(store.contains("var revealed = false") && !store.contains("forKey:") && !store.contains("UserDefaults"))
        let settings = Self.squeezed(try Self.code("App/Albumist/Views/SettingsView.swift", keepStrings: true))
        #expect(settings.contains("LabeledContent(\"Version\",value:AppInfo.version).modifier(HiddenSettingsHold())"))
        #expect(settings.contains("TestUnlockSection()") && !settings.contains("FilmSwitch"))
        let hold = try Self.code("App/Albumist/Views/HiddenSettingsHold.swift", keepStrings: true)
        #expect(hold.contains(".onLongPressGesture(minimumDuration: Self.holdSeconds) { HiddenSettingsStore.shared.revealed = true }"))
        // Z233: five taps in a row open it too (the hold alone did not on Fuchs' iPhone), and the iPhone taps back once.
        #expect(hold.contains(".simultaneousGesture(TapGesture().onEnded {"))
        #expect(hold.contains(".sensoryFeedback(.success, trigger: HiddenSettingsStore.shared.revealed)"))
        // The UI tests do both on the real row: test 4 taps in every full run, test 5 holds at night (A176).
        let about = try Self.uiTest("test4_SettingsAboutShowsTheAppsIconAndItsTapsOpenTheHiddenSettings", in: "Handwriting")
        #expect(about.contains("\"settings.about.version\").tap(withNumberOfTaps: 5, numberOfTouches: 1)") && about.contains("expectHiddenSettings("))
        let held = try Self.uiTest("test5_HoldingTheVersionRowOpensTheHiddenSettings", in: "HiddenSettings")
        #expect(held.contains("row.press(forDuration: 3.5)") && held.contains("expectHiddenSettings("))
        let support = try Self.code("App/Albumist/Platform/UITestSupport.swift", keepStrings: true)
        #expect(!support.contains("-AlbumistUITestNewFilm"))
        // No text of the app speaks of the film's switch any more.
        for file in AppSource.swiftFiles(under: "App/Albumist") {
            let source = try Self.code(file, keepStrings: true)
            for word in ["\"Reisefilm (Test)\"", "\"Neuer Film\"", "\"Gezeichnet\"", "\"Satellit\"", "FilmSwitchStore", "film.edition"] {
                #expect(!source.contains(word), "\(file): \(word)")
            }
        }
    }

    /// The new film places no photo again at the tap (second check of #120, round 2, M1): it takes the photos as the trip's
    /// sheet placed them and adds their looks in one pass (`TripPhotos.looks(of:)`, the same as `collect` with looks,
    /// `FilmJourneyWorkTests`), kept per trip.
    @Test func theNewFilmPlacesNoPhotoAgain() throws {
        let data = try Self.code("App/Albumist/Map/World/WorldMapData.swift")
        let looked = Self.squeezed(try #require(AppSource.body(of: "func lookedPhotos(_ trip: MapTrip) -> TripPhotos", in: data)))
        #expect(looked.contains("ifletmade=looked[trip.id]{returnmade}varmade=photos(trip)"))
        #expect(looked.contains("made.looks=TripPhotos.looks(of:factsByTrip[trip.id]??[])looked[trip.id]=made"))
        #expect(!looked.contains("collect("))
        // Where they were taken comes only from the map's own work: no photo near today's home or out of a plane window
        // (second check of the film update, 22.12.2026, S1); without it the film lands at its stops' places.
        #expect(looked.contains("ifletdrawn{made.locations=TripPhotos.locations(of:factsByTrip[trip.id]??[],drawn:drawn)}"))
        #expect(looked.components(separatedBy: "locations").count == 3)
        let load = Self.squeezed(try #require(AppSource.body(of: "func load(_ model: AppModel) async", in: data)))
        #expect(load.contains("letmade=awaitmodel.mapSummary()") && load.contains("summary=made?.work.summary.showing(covers)drawn=made?.work.drawn"))
        // Each photo in the one state the map draws, should the facts list it twice (R2-K2).
        #expect(load.contains("MapSummary.factsByTrip(MapSummary.uniqueFacts(facts),takenOut:takenOut)"))
    }

    /// Right after the home is changed the map still draws the photos near the new one: no film starts before the map is
    /// made anew for it (Z377, second check of 221f45a), also where none is set and an analysis finds another one; a tap
    /// meanwhile waits for that map instead of doing nothing (second check of 91e068d).
    @Test func noFilmStartsFromAMapMadeForAnotherHome() throws {
        let travel = try Self.code("App/Albumist/Views/Start/StartTravel.swift")
        let film = Self.squeezed(try #require(AppSource.body(of: "func film(_ id: AlbumistID, home: Homes) -> FilmRequest?", in: travel)))
        #expect(film.contains("guardletmap,loadedFor?.home==home,lettrip=map.trip(id)else{returnnil}"))
        let tapped = Self.squeezed(try #require(AppSource.body(of: "func film(_ id: AlbumistID, in model: AppModel) async -> FilmRequest?", in: travel)))
        // Nor one that leaves out a country just answered with yes (Z789).
        #expect(tapped.hasPrefix("{letkey=model.startTravelKeyifloadedFor?.home!=key.home||loadedFor?.takenOut!=key.takenOut"
            + "||loadedFor?.answered!=key.answered{awaitload(model,for:key)}") && tapped.hasSuffix("film(id,home:model.homes)}"))
        #expect(Self.squeezed(travel).contains("init(set:HomeSettings,found:DetectedHome?){self.set=setself.found=found?.centersince=found?.since}"))
        // Nor one with a photo just taken out of the trip, and its favourites do not count one (Z350).
        #expect(Self.squeezed(travel).contains("iflettrip=MapSummary.trip(of:fact,takenOut:key.takenOut),wanted.contains(trip){favourites"))
        #expect(!travel.contains("fact.tripID"))
        let start = try Self.code("App/Albumist/Model/AppModel+Start.swift")
        #expect(Self.squeezed(try #require(AppSource.body(of: "var startTravelKey: StartTravel.Key", in: start)))
            .contains("home:homes,takenOut:removedFromProposals,countedWithout:countedWithout,answered:countedAnswers)"))
        #expect(Self.squeezed(start).contains("varhomes:StartTravel.Homes{StartTravel.Homes(set:homeSettings,found:detectedHome)}"))
    }

    /// The UI test's short pass: the new film opens on its paper, which only it has, plays a few seconds and closes; the
    /// Mac proof plays the new film unless a proof asks for today's.
    @Test func theNewFilmIsTriedOnTheMac() throws {
        let opening = try Self.code(Self.film + "FilmOpeningCard.swift", keepStrings: true)
        #expect(opening.contains(".accessibilityIdentifier(\"worldmap.film.paper\")") && !opening.contains("\"worldmap.film.title\""))
        let test = try Self.code("App/AlbumistUITests/WorldMapUITests.swift", keepStrings: true)
        let pass = try #require(AppSource.body(of: "func newFilm()", in: test))
        #expect(pass.contains("launch()"))
        #expect(pass.contains("UITestWait.appears(page(\"worldmap.film.paper\"), \"the new film's paper\", timeout: 15)"))
        #expect(pass.contains("shot(\"w10-new-film\", since: film)") && pass.contains("tapOffTheSymbol(page(\"worldmap.film.close\")"))
        let run = try #require(AppSource.body(of: "func testWorldMapFromTheStartPage()", in: test))
        #expect(run.contains("newFilm()"))
        // Mac proof 49000049938: the first trip of the list had only its photo story, and the pass played nothing without
        // failing. It plays the first trip that is a film from the list (A69), fails without one, and closing it brings
        // the list back.
        #expect(pass.contains("tap(page(\"worldmap.trip.play\"), \"play the new film from the trip list\")"))
        #expect(!pass.contains("tap(page(\"worldmap.trip\"),") && !pass.contains("page(\"worldmap.play\")"))
        let missing = try #require(pass.range(of: "guard page(\"worldmap.trip.play\").waitUntilExists(timeout: 5) else {"))
        #expect(pass[missing.upperBound...].prefix(300).contains("XCTFail("), "a list without \"Abspielen\" passes")
        #expect(pass.hasSuffix("UITestWait.appears(page(\"worldmap.trip\"), \"trip list after the new film\", timeout: 15)\n    }"))
        // The way from "Abspielen" to the paper: the row's button plays its trip, the switch makes the new film, which begins
        // with beginning A, whose paper shows from the tap on.
        let buttons = try Self.code("App/Albumist/Map/World/WorldMapSheet+Play.swift", keepStrings: true)
        let row = try #require(AppSource.body(of: "func rowPlayButton(", in: buttons))
        #expect(row.contains("onPlay(trip)") && row.contains(".accessibilityIdentifier(\"worldmap.trip.play\")"))
        let map = try Self.code("App/Albumist/Map/World/WorldMapView.swift")
        #expect(map.contains("onPlay: { play($0, through: films) }"))
        let stop = Self.squeezed(try #require(AppSource.body(of: "private func stopFilm()", in: map)))
        #expect(stop.contains("playing=nil") && stop.contains("}elseifselection==.home{showAll(animated:true)}"))
        #expect(try Self.code(Self.film + "FilmProfile.swift").contains("opening: FilmDirection.opening,"))
        #expect(try Self.code("Sources/AlbumistMap/FilmDirection.swift").contains("public static let opening = FilmOpening.signature"))
        let view = Self.squeezed(try Self.code(Self.film + "TripFlightView.swift"))
        #expect(view.contains("letactivePlan=request.resolvedProfile(reduceMotion:reduceMotion).journeyPlan"))
        #expect(view.contains("ifactivePlan?.opening==.signature,(player?.flight.opening??.signature)==.signature{"
                              + "FilmOpeningCard(request:request,player:player)}"))
        #expect(opening.contains("let paper = player == nil ? 1 : frame?.paper ?? 0") && opening.contains("if paper > 0 {"))
        let proof = try Self.code("App/AlbumistTests/FilmProof/FilmProofTests.swift", keepStrings: true)
        #expect(proof.contains("until: Double? = nil, edition: FilmEdition = .journey) async throws {"))
        #expect(proof.contains("request.edition = edition") && proof.contains("try await play(request, label: \"alt\", edition: .today)"))
    }
}

private extension FilmSwitchSourceTests {
    /// The body of a UI test in ShowAndHandwritingUITests' file for `part`.
    static func uiTest(_ name: String, in part: String) throws -> String {
        try #require(AppSource.body(of: "func \(name)(", in: AppSource.read("App/AlbumistUITests/ShowAndHandwritingUITests+\(part).swift")))
    }
}

extension FilmSwitchSourceTests {
    /// The app not in front as the film comes is a pause with a button to go on, not an album that stands for good (Z513).
    @Test func aFilmThatComesBehindSomethingWaitsWithAButton() throws {
        let view = try Self.code(Self.film + "TripFlightView.swift", keepStrings: true)
        let open = try #require(AppSource.body(of: "private func openAlbum()", in: view))
        let pause = try #require(open.range(of: "if scenePhase != .active, pausedEarly == nil, edition == .journey { pauseEarly() }"))
        let opened = try #require(open.range(of: "album.open(request, calm: reduceMotion, isPaused: pausedEarly != nil)"))
        #expect(pause.upperBound <= opened.lowerBound)
    }

    /// The version row takes a hold of three seconds or five taps, on the whole row and not only on its words. The UI test
    /// that holds it (3.5 s) runs at night and before a build for testers only; in the second check of package 4
    /// (22.12.2026) 30 seconds and a row without its shape stayed unseen before a merge.
    @Test func theVersionRowIsHeldForThreeSecondsAnywhere() throws {
        let hold = try Self.code("App/Albumist/Views/HiddenSettingsHold.swift", keepStrings: true)
        #expect(hold.contains("static let holdSeconds = 3.0\n") && hold.contains("static let taps = 5\n"))
        #expect(Self.squeezed(hold).contains("content.contentShape(Rectangle()).onLongPressGesture("))
    }

    /// The open map plays no film from before the home changed or photos were taken out of a trip (Z387, Z489): it is made anew first,
    /// as on the start page, and compares what its data was made with, not what it is now.
    @Test func theMapsFilmKnowsTodaysHomeAndPhotos() throws {
        let map = try Self.code("App/Albumist/Map/World/WorldMapView.swift")
        let film = Self.squeezed(try #require(AppSource.body(of: "private func film(_ id: AlbumistID) async -> FilmRequest?", in: map)))
        #expect(film.hasPrefix("{data=awaitdata.upToDate(model)"
                               + "guardlettrip=data.trip(id),data.film(trip).kind==.filmelse{selection=.homestopFilm()returnnil}"))
        #expect(AppSource.calls(of: "FilmRequest(", in: map).count == 1)
        let data = Self.squeezed(try Self.code("App/Albumist/Map/World/WorldMapData.swift"))
        #expect(data.contains("letfacts=model.facts,takenOut=model.removedFromProposals,now=MadeWith(model)asyncletgrouped"))
        #expect(data.contains("madeWith=nowloaded=true}"))
        #expect(data.contains("(homes,takenOut,counted,answered)=(model.homes,model.removedFromProposals,model.countedWithout,model.countedAnswers)"))
        #expect(data.contains("ifmadeWith==MadeWith(model){name(as:model.tripNames)returnself}letanew=WorldMapData()awaitanew.load(model)returnanew}"))
    }

    /// Both ways a trip's film starts play the new film on the satellite map (E30-94; Fuchs 18.12.2026: Satellit), and
    /// both go through the one gate (`FilmGateSourceTests`).
    @Test func everyFilmIsTheNewFilmOnTheSatelliteMap() throws {
        for (file, data) in [("App/Albumist/Map/World/WorldMapView.swift", "data"), ("App/Albumist/Views/Start/StartTravel.swift", "map")] {
            let source = try Self.code(file)
            // With the album around it (A185).
            #expect(Self.squeezed(source).contains("FilmRequest(journey:trip,photos:\(data).lookedPhotos(trip),map:.satellite,free:\(data).freeFilm(trip),"
                                                   + "homes:\(data).summary?.homes(of:trip),book:\(data).book(trip))"), "\(file)")
        }
    }
}
