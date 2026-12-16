import Foundation
import Testing
import AlbumistTestSupport

/// Fuchs 4.12.2026, E30-42 („gemessen wird mit einem Build nur für Fuchs, in dem der neue Film hinter einem versteckten
/// Schalter steckt, der bisherige Film bleibt Standard“), read in the app's source (the app is not built on Linux): today's
/// film plays exactly as main, every part of the new film sits behind its edition (`FilmEdition`), the switch is hidden in
/// the settings and kept on the iPhone only, and every film still goes through the one gate of the free films. The film
/// itself is `FilmDefaultPathTests` (today's film against main's numbers), `FilmEditionTests` and `FilmDirectionTests`.
@Suite("Trip film: today's film stays main's, the new one behind the hidden switch")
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
        let view = try Self.code(Self.film + "TripFlightView.swift")
        let stage = Self.squeezed(try #require(AppSource.body(of: ["private struct FilmStage", "var body"], in: view)))
        // main 21f0d3f, `FilmStage.body`.
        let mains = "{ZStack{FilmMapView(map:player.map).ignoresSafeArea().accessibilityHidden(true)"
            + "FilmBackdrop(image:player.photo.flatMap{player.pictures.soft[$0.stop]}).opacity(player.mapDim).ignoresSafeArea()"
            + ".allowsHitTesting(false).accessibilityHidden(true)FilmPhotoLayer(player:player).ignoresSafeArea()"
            + "FilmStyle.cover.opacity(player.cover).ignoresSafeArea().allowsHitTesting(false).accessibilityHidden(true)"
            + "FilmCaption(player:player)FilmClosingTitles(player:player,onClose:onClose,onAgain:onAgain)}}"
        #expect(Self.withoutJourney(stage) == mains, "\(Self.withoutJourney(stage))")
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
        #expect(view.contains("private var edition: FilmEdition { reduceMotion ? .today : request.edition }"))
        let prepare = try #require(AppSource.body(of: "private func prepare()", in: view))
        #expect(prepare.contains("let edition = edition, journey = edition == .journey"))
        #expect(Self.squeezed(prepare).contains("beginning:beginning,vias:vias,edition:edition)return(flight,journey?flight.lightSupports():[])"))
        #expect(prepare.contains("readsTones: journey && request.lineTones)"))
        #expect(prepare.contains("postcardWords: journey ? request.postcardWords(flight) : []"))
        #expect(prepare.contains("asked: request.edition, mapLook: journey ? request.mapLook : .satellite)"))
        #expect(prepare.contains("made.map.tonesLine = journey && request.lineTones"))
        // The buttons: the new film caps them where they are placed, today's film keeps main's.
        let body = Self.squeezed(try #require(AppSource.body(of: ["struct TripFlightView: View", "var body: some View"], in: view)))
        #expect(body.contains("if(player?.flight.edition??edition)==.journey{controls.dynamicTypeSize(...DynamicTypeSize.xxxLarge)}else{controls}"))
    }

    /// main 21f0d3f, `FilmControls.body` with its strings, without white space.
    static let mainsControls = "{HStack(spacing:Theme.Spacing.s){ifletplayer{if!player.isFinished{pause(running:player.isRunning)"
        + "{ifplayer.isRunning{player.pause()}else{player.resume()}}}}else{pause(running:!pausedEarly,action:onEarlyPause)}"
        + "Button(action:onClose){Image(systemName:\"xmark\").font(.body.weight(.semibold)).frame(width:side,height:side)"
        + ".contentShape(Circle())}.buttonStyle(.plain).background(.regularMaterial,in:Circle()).accessibilityLabel(Text(\"Schließen\"))"
        + ".accessibilityIdentifier(\"worldmap.film.close\").accessibilityShowsLargeContentViewer{Label(\"Schließen\",systemImage:\"xmark\")}}"
        + ".frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.topTrailing).padding(.horizontal,Theme.Spacing.l)"
        + ".padding(.top,Theme.Spacing.s).dynamicTypeSize(...DynamicTypeSize.xxxLarge)}"

    /// The pause button and the background (second check of #120, S2): today's film keeps main's pause button until its
    /// clock ends, and leaving the app while it is worked out pauses nothing; it starts paused only if the app is still away
    /// then (main's `prepare`). Only the new film drops the button once „Nochmal“ and „Fertig“ show (P36) and pauses at once
    /// (P44), asked of the film that plays: with Reduce Motion today's calm film, also behind the switch.
    @Test func todaysPauseIsMains() throws {
        let view = try Self.code(Self.film + "TripFlightView.swift", keepStrings: true)
        let controls = Self.squeezed(try #require(AppSource.body(of: ["private struct FilmControls", "var body"], in: view)))
        #expect(controls == Self.mainsControls.replacingOccurrences(of: "if!player.isFinished{", with: "ifSelf.pauses(player){"), "\(controls)")
        let pauses = Self.squeezed(try #require(AppSource.body(of: "static func pauses(_ player: FilmPlayer) -> Bool", in: view)))
        #expect(pauses == "{guardplayer.flight.edition==.journeyelse{return!player.isFinished}return!player.isFinished&&player.endButtons<0.5}")
        let body = try #require(AppSource.body(of: ["struct TripFlightView: View", "var body: some View"], in: view))
        let phase = Self.squeezed(try #require(AppSource.body(of: ".onChange(of: scenePhase)", in: body)))
        #expect(phase == "{ifscenePhase!=.active{player?.pause()}ifscenePhase!=.active,player==nil,pausedEarly==nil,edition==.journey{pauseEarly()}}")
        #expect(AppSource.calls(of: "pauseEarly(", in: view).count == 1, "the early pause is called elsewhere too")
        #expect(view.contains("private var edition: FilmEdition { reduceMotion ? .today : request.edition }"))
        let prepare = Self.squeezed(try #require(AppSource.body(of: "private func prepare()", in: view)))
        #expect(prepare.hasSuffix("made.start()ifletpausedEarly{made.pause(at:pausedEarly)}elseifscenePhase!=.active{made.pause()}}"))
    }

    /// The map: today's film has the line the map draws itself, with main's pen and markers, on the satellite map; the
    /// new film the light line over the map, on the map the switch chose.
    @Test func todaysMapIsMains() throws {
        let map = try Self.code(Self.film + "FilmMap.swift")
        #expect(map.contains("ground = flight.edition == .today ? FilmGroundLine(flight: flight) : nil"))
        #expect(map.contains("let drawn = flight.edition == .journey && mapLook == .drawn"))
        #expect(map.contains("let drawn = (flight.edition == .journey && mapLook == .drawn) || Self.drawnForProof"))
        let initializer = Self.squeezed(try #require(AppSource.body(of: "init(flight: TripFlight, supports: [[Double]],", in: map)))
        #expect(initializer.contains("ifletground{ground.add(to:view)}else{view.addAnnotations(self.supports.annotations.flatMap{$0})}"))
        let show = try #require(AppSource.body(of: "func show(_ frame: FilmFrame, camera: FilmCamera, time: Double)", in: map))
        #expect(show.contains("if let ground { return showToday(frame, camera: camera, ground: ground) }"))
        // main 21f0d3f, `FilmMap.show(_:camera:)`, in its order: the camera, the point it looks at, the line, the markers,
        // the pen, the house.
        let today = Self.squeezed(try #require(AppSource.body(of: "private func showToday(", in: map)))
        let order = ["show(camera)", "focus.coordinate=CLLocationCoordinate2D(latitude:center.latitude,longitude:center.longitude)",
                     "ground.showLine(frame)",
                     "for(index,marker)inframe.markers.enumerated()whereindex<markers.count&&marker!=markers[index]{markers[index]=marker"
                        + "(view.view(for:stops[index])as?FilmStopView)?.show(marker,photo:pictures.round[index])}",
                     "ground.showPen(frame,on:view)",
                     "iflethouse,frame.house!=houseOpacity{houseOpacity=frame.houseview.view(for:house)?.alpha=CGFloat(frame.house)}"]
        var after = today.startIndex
        for part in order {
            let found = try #require(today.range(of: part, range: after..<today.endIndex), "\(part)")
            after = found.upperBound
        }
        #expect(!today.contains("light") && !today.contains("supports"))
        let stop = Self.squeezed(try #require(AppSource.body(of: "private func showStop(", in: map)))
        #expect(stop.hasPrefix("{guardground==nilelse{(view.view(for:stops[index])as?FilmStopView)?.show(markers[index],photo:pictures.round[index])return}"))
        #expect(map.contains("ground?.renderer(for: overlay) ?? MKOverlayRenderer(overlay: overlay)"))
        let viewFor = Self.squeezed(try #require(AppSource.body(of: "func mapView(_ mapView: MKMapView, viewFor annotation:", in: map)))
        #expect(viewFor.contains("ifground!=nil{view.show(markers[stop.index],photo:pictures.round[stop.index])}else{"))
        #expect(viewFor.contains("caseisFilmPenAnnotation:returnmapView.dequeueReusableAnnotationView(withIdentifier:FilmPenView.reuse)"
                                 + "??FilmPenView(annotation:annotation,reuseIdentifier:FilmPenView.reuse)"))
        // Main's marker: the dot before the visit, the photo in its place after it; no stem.
        let markers = try Self.code(Self.film + "FilmMarkers.swift")
        let marker = Self.squeezed(try #require(AppSource.body(of: "func show(_ marker: FilmMarker, photo image: UIImage?)", in: markers)))
        #expect(marker == "{dot.isHidden=marker.kind!=.dotphoto.isHidden=marker.kind!=.photophoto.image=imagealpha=CGFloat(marker.opacity)}")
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
        #expect(player.contains("let frame = playback.frame(at: now, drawn: drawn, ready: flight.edition == .today || mayStart)"))
        let show = try #require(AppSource.body(of: "private func show(_ frame: FilmFrame, screenTime: Double?)", in: player))
        #expect(show.contains("if flight.edition == .journey { showJourney(frame, screenTime: screenTime) }"))
        #expect(show.contains("if newFilm { measureMemory() }"))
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
        #expect(record.contains("ifnewFilm{measurement.pairs=flight.pairs.countmeasurement.pairsShown=pairShows.values.filter{$0}.count}"))
    }

    /// The photos: today's film reads no tone and comes closer to the photo's middle, as main; the closing titles are
    /// measured only where someone asks (the new film's hidden copy).
    @Test func todaysPhotosAndTitlesAreMains() throws {
        let pictures = try Self.code(Self.film + "FilmPictures.swift")
        #expect(pictures.contains("passing: Set<Int> = [], readsTones: Bool = false) {"))
        #expect(pictures.contains("let tone = readsTones") && pictures.contains("hue: tone ? hue(large) : nil)"))
        let layers = try Self.code(Self.film + "FilmPhotoLayers.swift")
        let single = try #require(AppSource.body(of: "private func single(_ photo: FilmPhoto, screen: CGSize)", in: layers))
        #expect(single.contains("let anchor: UnitPoint = player.flight.edition == .journey ? player.pictures.focus[photo.stop] ?? .center : .center"))
        #expect(single.contains("anchor: anchor)"))
        let titles = try Self.code(Self.film + "FilmTitles.swift")
        let card = try #require(AppSource.body(of: ["struct FilmEndCard: View", "var body: some View"], in: titles))
        #expect(card.contains(".modifier(FilmBandWatch(onBand: onBand))") && !card.contains(".onGeometryChange("))
        let watch = Self.squeezed(try #require(AppSource.body(of: ["private struct FilmBandWatch", "func body(content: Content)"], in: titles)))
        #expect(watch.hasPrefix("{ifletonBand{content.onGeometryChange(") && watch.hasSuffix("}else{content}}"))
        // Today's request is main's: no second photo is chosen for it (Fable's idea 5 is the new film's).
        let request = try Self.code(Self.film + "FilmStart.swift")
        let today = try #require(AppSource.body(of: "init(trip: MapTrip, film: TripFilm, photos: TripPhotos, free: FreeFilm?)", in: request))
        #expect(!today.contains("PhotoPair.choose") && !today.contains("pairStations") && !today.contains("pairs["))
        #expect(request.contains("var edition: FilmEdition = .today"))
    }

    /// The switch: kept in the user defaults on this iPhone only, never read or kept by a UI run (which takes the launch
    /// argument instead); hidden in the settings behind the version row, and while the new film is on.
    @Test func theSwitchIsHiddenAndStaysOnTheIPhone() throws {
        let store = try Self.code("App/Albumist/Model/FilmSwitchStore.swift", keepStrings: true)
        #expect(store.contains("static let editionKey = \"film.edition\"") && store.contains("static let mapKey = \"film.map\""))
        let made = Self.squeezed(try #require(AppSource.body(of: "private init()", in: store)))
        #expect(made.hasPrefix("{ifUITestSupport.isRunning{current=UITestSupport.newFilm?FilmSwitch(edition:.journey,map:.drawn):.standardkeeps=false}"))
        let change = Self.squeezed(try #require(AppSource.body(of: "private func change(_ next: FilmSwitch)", in: store)))
        #expect(change.contains("guardkeepselse{return}UserDefaults.standard.set("))
        let support = try Self.code("App/Albumist/Platform/UITestSupport.swift", keepStrings: true)
        #expect(support.contains("static let newFilm: Bool = isRunning && ProcessInfo.processInfo.arguments.contains(\"-AlbumistUITestNewFilm\")"))
        // Only the two words are kept; that the version row was held is known to this session alone.
        let kept = store.split(separator: "\n").filter { $0.contains("forKey:") }
        #expect(store.contains("var revealed = false") && store.components(separatedBy: "forKey:").count == 5)
        #expect(!kept.isEmpty && kept.allSatisfy { !$0.contains("revealed") }, "\(kept)")
        let settings = Self.squeezed(try Self.code("App/Albumist/Views/SettingsView.swift", keepStrings: true))
        #expect(settings.contains("LabeledContent(\"Version\",value:AppInfo.version).modifier(FilmSwitchHold())"))
        #expect(settings.contains("FilmSwitchSection()"))
        let section = try Self.code("App/Albumist/Views/FilmSwitchSection.swift", keepStrings: true)
        #expect(Self.squeezed(section).contains("@Bindablevarstore=storeifstore.revealed||store.newFilm{Section(\"Reisefilm(Test)\"){"))
        #expect(section.contains("Toggle(\"Neuer Film\", isOn: $store.newFilm)"))
        #expect(section.contains("Picker(\"Karte\", selection: $store.map)") && section.contains(".disabled(!store.newFilm)"))
        #expect(section.contains(".onLongPressGesture(minimumDuration: FilmSwitchSection.holdSeconds) { FilmSwitchStore.shared.revealed = true }"))
        // Z233: five taps in a row open it too (the hold alone did not on Fuchs' iPhone), and the iPhone taps back once.
        #expect(section.contains(".simultaneousGesture(TapGesture().onEnded {"))
        #expect(section.contains(".sensoryFeedback(.success, trigger: FilmSwitchStore.shared.revealed)"))
        // No other text of the app speaks of it.
        for file in AppSource.swiftFiles(under: "App/Albumist") where !file.hasSuffix("/FilmSwitchSection.swift") {
            let source = try Self.code(file, keepStrings: true)
            for word in ["\"Reisefilm (Test)\"", "\"Neuer Film\"", "\"Gezeichnet\"", "\"Satellit\""] {
                #expect(!source.contains(word), "\(file): \(word)")
            }
        }
    }

    /// Both ways a trip's film starts choose by the switch, and both films go through the one gate (`FilmGateSourceTests`).
    @Test func everyFilmAsksTheSwitch() throws {
        for (file, data) in [("App/Albumist/Map/World/WorldMapView.swift", "data"), ("App/Albumist/Views/Start/StartTravel.swift", "map")] {
            let source = try Self.code(file)
            #expect(source.contains("let chosen = FilmSwitchStore.shared.current"), "\(file)")
            #expect(source.contains("FilmRequest(journey: trip, photos: \(data).lookedPhotos(trip), map: chosen.mapLook, free: \(data).freeFilm(trip))"),
                    "\(file)")
            #expect(source.contains("FilmRequest(trip: trip, film: film, photos: \(data).photos(trip), free: \(data).freeFilm(trip))"), "\(file)")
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
    }

    /// The UI test's short pass: the new film opens on its paper, which only it has, plays a few seconds and closes; the
    /// Mac proof plays the new film unless a proof asks for today's.
    @Test func theNewFilmIsTriedOnTheMac() throws {
        let opening = try Self.code(Self.film + "FilmOpeningCard.swift", keepStrings: true)
        #expect(opening.contains(".accessibilityIdentifier(\"worldmap.film.paper\")") && !opening.contains("\"worldmap.film.title\""))
        let test = try Self.code("App/AlbumistUITests/WorldMapUITests.swift", keepStrings: true)
        let pass = try #require(AppSource.body(of: "func newFilm()", in: test))
        #expect(pass.contains("launch(looks: [\"-AlbumistUITestNewFilm\"])"))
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
        #expect(try Self.code(Self.film + "FilmRequest+Journey.swift").contains("opening = FilmDirection.opening"))
        #expect(try Self.code("Sources/AlbumistMap/FilmDirection.swift").contains("public static let opening = FilmOpening.signature"))
        let view = Self.squeezed(try Self.code(Self.film + "TripFlightView.swift"))
        #expect(view.contains("ifrequest.opening==.signature,!reduceMotion,(player?.flight.opening??.signature)==.signature{"
                              + "FilmOpeningCard(request:request,player:player)}"))
        #expect(opening.contains("let paper = player == nil ? 1 : frame?.paper ?? 0") && opening.contains("if paper > 0 {"))
        let proof = try Self.code("App/AlbumistTests/FilmProof/FilmProofTests.swift", keepStrings: true)
        #expect(proof.contains("until: Double? = nil, edition: FilmEdition = .journey) async throws {"))
        #expect(proof.contains("request.edition = edition") && proof.contains("try await play(request, label: \"alt\", edition: .today)"))
    }
}
