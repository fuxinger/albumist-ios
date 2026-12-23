#sourceLocation(file: "/home/user/albumist-ios/App/AlbumistTests/FilmProof/FilmProofTests.swift", line: 1)
import SwiftUI
import UIKit
import Vision
import Foundation
import AlbumistCore
import AlbumistMap
import Foundation

// Film demo after Fable's original (Fuchs 3.12.2026, 00:16–00:41: "mindestens 6 Stationen mit Anfang und Ende",
// "Er soll's möglichst genau machen"; 00:53: "Nein mach bitte keine Berge"): the app's own film (`TripFlightView`,
// `FilmPlayer`, `FilmMap`) plays a sample trip of six public places in Tuscany, a week like Fable's scripts, with free
// photos next to this file (CC0, `FOTOS.md`), while the workflow records the simulator's screen (mac-proof.yml, mode
// film). A probe only: the recording leaves the Mac only encrypted, and every test here skips itself outside the Mac
// proof (`FilmProofGate`).
@MainActor
final class FilmProofTests: XCTestCase {
    /// A stand-in home for the old film (Build 58 starts and ends at home 60 to 3,000 km away): a public city south of
    /// the trip, no mountains on the way. Never the owner's home.
    static let demoHome = GeoCoordinate(latitude: 41.9028, longitude: 12.4964)
    static let title = "Toskana"
    static let when = "September 2025"
    /// Fable's own numbers for beginning A („SEPTEMBER 2026 · 9 TAGE“, „Orte“ 1 to 6, „312 Fotos“, „Dein längster Tag: 87
    /// Fotos“); the title card shows no longest day.
    static let facts = FilmFacts(days: 9, places: 6, photos: 312, busiestDay: 87)

    /// The six places, in the order of the trip (about 120 km in all, no mountains): Montepulciano, San Quirico d'Orcia
    /// (14 km), Montalcino (10 km), Siena (32 km), San Gimignano (29 km), Florenz (38 km).
    static let stops = [
        TripFlight.Stop(coordinate: GeoCoordinate(latitude: 43.0925, longitude: 11.7808), height: 605),
        TripFlight.Stop(coordinate: GeoCoordinate(latitude: 43.0642, longitude: 11.6108), height: 410),
        TripFlight.Stop(coordinate: GeoCoordinate(latitude: 43.0580, longitude: 11.4890), height: 564),
        TripFlight.Stop(coordinate: GeoCoordinate(latitude: 43.3183, longitude: 11.3314), height: 322),
        TripFlight.Stop(coordinate: GeoCoordinate(latitude: 43.4677, longitude: 11.0432), height: 324),
        TripFlight.Stop(coordinate: GeoCoordinate(latitude: 43.7687, longitude: 11.2531), height: 50),
    ]
    static let photoNames = ["montepulciano", "san-quirico", "montalcino", "siena", "san-gimignano", "florenz"]
    static let captions = [
        FilmPlayer.Caption(place: "Montepulciano", detail: "Tag 1 · 12. September"),
        FilmPlayer.Caption(place: "San Quirico d'Orcia", detail: "Tag 2 · 13. September"),
        FilmPlayer.Caption(place: "Montalcino", detail: "Tag 3 · 14. September"),
        FilmPlayer.Caption(place: "Siena", detail: "Tag 5 · 16. September"),
        FilmPlayer.Caption(place: "San Gimignano", detail: "Tag 6 · 17. September"),
        FilmPlayer.Caption(place: "Florenz", detail: "Tag 8 · 19. September"),
    ]
    /// Each place's day of the trip, as in its caption.
    static let days: [Int?] = [1, 2, 3, 5, 6, 8]
    /// Fable's version 2, its closing titles („9 Tage · 6 Orte · 312 Fotos · 1.240 km“): the numbers with the way from
    /// the first place to the last, from the places themselves (about 120 km).
    static let magazineFacts = FilmFacts(days: 9, places: 6, photos: 312, busiestDay: 87, kilometers: Int((zip(stops, stops.dropFirst())
        .map { GeoMath.distance($0.coordinate, $1.coordinate) }.reduce(0, +) / 1_000).rounded()))
    /// Fable's version 2 „Reisemagazin“: the captions in a magazine's tone („Bildtext „Tag 1 · Freitagabend““; 12 September
    /// 2025 was a Friday), set by hand here. Siena, the high point, shows the line about its photos instead
    /// (`FilmRequest.shownCaptions`).
    static let magazineCaptions = [
        FilmPlayer.Caption(place: "Montepulciano", detail: "Tag 1 · Freitagabend"),
        FilmPlayer.Caption(place: "San Quirico d'Orcia", detail: "Tag 2 · Samstagmorgen"),
        FilmPlayer.Caption(place: "Montalcino", detail: "Tag 3 · Sonntagmorgen"),
        FilmPlayer.Caption(place: "Siena", detail: "Tag 5 · Dienstagnachmittag"),
        FilmPlayer.Caption(place: "San Gimignano", detail: "Tag 6 · Mittwochabend"),
        FilmPlayer.Caption(place: "Florenz", detail: "Tag 8 · Freitagmorgen"),
    ]

    /// The first film after the app starts loses about ten seconds of the recording soon after its start (runs 47075694637
    /// and 47149867768: the simulator's screen stood still while the film went on, the first time it drew the 3D map near
    /// the ground). This short film runs first, at its own pace and without the film clock, so the recording's cut leaves
    /// it out (`retime.py`) and the films after it show whole.
    func testAAWarmUp() async throws {
        try FilmProofGate.require()
        let photos = ["kopenhagen", "paris"].map { Self.photo(named: $0) }
        let request = FilmRequest(title: "Kopenhagen und Paris", when: "Mai 2025",
                                  facts: FilmFacts(days: 5, places: 2, photos: 146, busiestDay: 48), stops: Self.farTrip, home: nil,
                                  captions: [FilmPlayer.Caption(place: "Kopenhagen", detail: "Tag 1 · 9. Mai"),
                                             FilmPlayer.Caption(place: "Paris", detail: "Tag 3 · 11. Mai")],
                                  given: photos, days: [1, 3])
        try await play(request, label: "aufwaermen")
    }

    /// Build 58 as Fuchs saw it (main 0007a20 with the camera fix #92): the comparison "alt gegen neu" of Fable's
    /// point 3.
    func testOldFilm() async throws {
        try FilmProofGate.require()
        let photos = Self.photoNames.map { Self.photo(named: $0) }
        XCTAssertEqual(photos.compactMap { $0 }.count, 6, "The photos next to this file could not be read")
        let request = FilmRequest(title: Self.title, when: Self.when, facts: Self.facts, stops: Self.stops, home: Self.demoHome,
                                  captions: Self.captions, given: photos)
        try await play(request, label: "alt", edition: .today)
    }

    /// Fable's idea 2 „Reiseflug: Strecke machen, dann näher“ (Fuchs 3.12.2026: one idea finished at a time): the same
    /// trip, starting at the first stop without the way home (decided 2.12. 22:36), low over each leg, landing at 2 km.
    func testCruise() async throws {
        try FilmProofGate.require()
        let photos = Self.photoNames.map { Self.photo(named: $0) }
        XCTAssertEqual(photos.compactMap { $0 }.count, 6, "The photos next to this file could not be read")
        let request = FilmRequest(title: Self.title, when: Self.when, facts: Self.facts, stops: Self.stops, home: nil,
                                  captions: Self.captions, given: photos)
        try await play(request, label: "reiseflug")
    }

    /// Fable's idea 1 „Lichtlinie über der Karte“ with idea 2 (Fuchs 3.12.2026: one idea finished at a time): the same
    /// trip, the line now a layer of its own over the map, held on it by invisible markers along the way.
    /// Since Fuchs 3.12.2026, 16:31 („Erst den Anfang für alle. Dann das Ende für alle. Also für die bereits erstellten“)
    /// the four delivered films begin with Fable's beginning A (idea 7, `FilmOpening.signature`) and end with Fable's idea
    /// 9 (`FilmEnding.lightRun`).
    func testLightLine() async throws {
        try FilmProofGate.require()
        try await playSlowly(label: "lichtlinie-ende", opening: .signature, ending: .lightRun)
    }

    /// The same on Apple's drawn map (Fable, Schritt 8: „im selben Zug der Vergleich mit der gezeichneten Karte“).
    func testLightLineDrawn() async throws {
        try FilmProofGate.require()
        FilmMap.drawnForProof = true
        defer { FilmMap.drawnForProof = false }
        try await playSlowly(label: "lichtlinie-karte-ende", opening: .signature, ending: .lightRun)
    }

    /// Fable's idea 4 „Das Foto blüht in zwei Takten auf“ (Fuchs 3.12.2026, 09:56: „Gleich Idee 4 bauen“): the same
    /// trip three times, one version each, for Fuchs to pick (Fable: „drei Fassungen als Aufnahme nebeneinander (1,0 s;
    /// 1,6 s; zwei Takte); der Besitzer wählt“).
    func testBloomOneSecond() async throws {
        try FilmProofGate.require()
        try await playSlowly(label: "bluete-10", bloom: .grows(seconds: 1.0))
    }

    func testBloomSlow() async throws {
        try FilmProofGate.require()
        try await playSlowly(label: "bluete-16", bloom: .grows(seconds: 1.6))
    }

    func testBloomTwoBeats() async throws {
        try FilmProofGate.require()
        try await playSlowly(label: "bluete-zwei-takte-ende", bloom: .twoBeats, opening: .signature, ending: .lightRun)
    }

    /// Fable's idea 5 „Zwei Fotos versetzt“ on top of two beats (Fuchs 3.12.2026, 15:48 picked two beats, 15:51 „Bau 5,6,7“).
    /// The pairs are set by hand here: the simulator's Vision gives every photo the same labels and feature print (probe
    /// `testPhotoLooks`, run 47134733827), so the rule (`PhotoPair.choose`) can only decide on the iPhone. Three of six stops,
    /// both forms: San Quirico and Florenz two landscape photos one above the other, Siena a landscape print over the
    /// portrait front of the cathedral (Fable's „Totale und Nahaufnahme“).
    func testTwoPhotos() async throws {
        try FilmProofGate.require()
        try await playTwoPhotos(label: "zwei-fotos-ende")
    }

    /// The same film at the largest text size: Fable's risk for idea 5, „bei größter Schrift nur ein Bildtext“ (blind check
    /// 3.12.2026: the place and its day would run over the lower photo); the caption keeps under it (`FilmCaption`).
    func testTwoPhotosLargestText() async throws {
        try FilmProofGate.require()
        try await playTwoPhotos(label: "zwei-fotos-groesste-schrift", typeSize: .accessibility5)
    }

    /// Fable's version 2 „Reisemagazin“ (Schritt 6; Fuchs 3.12.2026, 18:24: „Ja“) as its own film, built step by step:
    /// Apple's drawn map, muted and light; beginning B „Mitten hinein“; the photos in two beats; at San Quirico two
    /// landscape photos one above the other („Ort 2: zwei Querformat-Fotos übereinander, versetzt“); a small line in each
    /// flight from the trip's days and way („Tag 3 · 10 km“), the line in the tone of the photo it goes to; Siena as the
    /// high point („Ruhe, großes Foto, 6 s, eine Zeile „Hier hast du die meisten Fotos gemacht““); the light run at the end
    /// (`reisemagazin/PLAN.md` in the film demo's folder says what comes next).
    func testMagazine() async throws {
        try FilmProofGate.require()
        FilmMap.drawnForProof = true
        defer { FilmMap.drawnForProof = false }
        let first = try XCTUnwrap(Self.photo(named: Self.photoNames[1])), second = try XCTUnwrap(Self.photo(named: "san-quirico-zypressen"))
        let pairs = [1: PhotoPair(first: Double(first.size.width / first.size.height), second: Double(second.size.width / second.size.height))]
        try await playSlowly(label: "reisemagazin", bloom: .twoBeats, pairs: pairs, givenSeconds: [1: second], opening: .midst,
                             ending: .lightRun, story: true)
    }

    /// Fuchs 4.12.2026, 12:43–12:44: the Reisemagazin with a new beginning, only the beginning as an example („Es reicht
    /// erstmal nur der Anfang als Beispiel“): beginning A's paper drawing slower and more spectacularly, then the camera
    /// rides a light from the trip's name down to the first stop („Quasi auf dem Lichtblitz hin zur ersten Station“,
    /// `TripFlight.ride`), up to the first photo standing whole.
    func testRideOpening() async throws {
        try FilmProofGate.require()
        FilmMap.drawnForProof = true
        defer { FilmMap.drawnForProof = false }
        let first = try XCTUnwrap(Self.photo(named: Self.photoNames[1])), second = try XCTUnwrap(Self.photo(named: "san-quirico-zypressen"))
        let pairs = [1: PhotoPair(first: Double(first.size.width / first.size.height), second: Double(second.size.width / second.size.height))]
        try await playSlowly(label: "lichtritt-anfang", bloom: .twoBeats, pairs: pairs, givenSeconds: [1: second], opening: .signature,
                             ending: .lightRun, story: true, ride: true, until: 10)
    }

    /// Film review 4.12.2026, probe „Streiflicht“: the Reisemagazin with exactly one change, so the idea shows alone: the
    /// side places pass without landing, each with a postcard beside the line („Ort · Tag“ under it). Which places: the
    /// rule (`TripFlight.sidePlaces`) on test numbers of photos per place (312 in all, as on the title; Siena the most),
    /// San Quirico (two photos) and Siena (the high point) landing in any case: Montalcino and San Gimignano.
    func testStreiflicht() async throws {
        try FilmProofGate.require()
        FilmMap.drawnForProof = true
        defer { FilmMap.drawnForProof = false }
        let first = try XCTUnwrap(Self.photo(named: Self.photoNames[1])), second = try XCTUnwrap(Self.photo(named: "san-quirico-zypressen"))
        let pairs = [1: PhotoPair(first: Double(first.size.width / first.size.height), second: Double(second.size.width / second.size.height))]
        let passing = TripFlight.sidePlaces(photos: Self.testPhotoCounts, keep: [1, 3])
        XCTAssertEqual(passing, [2, 4])
        try await playSlowly(label: "streiflicht", bloom: .twoBeats, pairs: pairs, givenSeconds: [1: second], opening: .midst,
                             ending: .lightRun, story: true, passing: passing)
    }

    /// Test data, not a real trip: photos per place for the side places' rule (312 in all, as `facts` says).
    static let testPhotoCounts = [58, 61, 24, 87, 31, 51]

    /// Film review 4.12.2026, probe 1 „Ein Tag in deinem Leben“ (A91; decision 8: no forced camera flights): a day in one
    /// town, about 30 s along its time (`CityDayFilm`), with test data (`lisbonDay`) and six free photos of Lisbon.
    func testStadtfilm() async throws {
        try FilmProofGate.require()
        let images = Self.lisbonPhotos.map { Self.photo(named: $0) }
        XCTAssertEqual(images.compactMap { $0 }.count, 6, "The photos next to this file could not be read")
        let film = try XCTUnwrap(CityDayFilm(photos: Self.lisbonDay()))
        XCTAssertEqual(film.shown, [0, 1, 2, 3, 4, 5], "The film shows other photos than the six next to this file")
        var given: [Int: UIImage] = [:]
        for (number, image) in images.enumerated() { given[number] = image }
        FilmPlayer.proofSpeed = Self.slowly
        defer { FilmPlayer.proofSpeed = 1 }
        try await playCityDay(film, town: "Lissabon", images: given, label: "stadtfilm")
    }

    private func playTwoPhotos(label: String, typeSize: DynamicTypeSize? = nil) async throws {
        let seconds = [1: "san-quirico-zypressen", 3: "siena-dom", 5: "florenz-ponte-vecchio"]
        var givenSeconds: [Int: UIImage] = [:]
        var pairs: [Int: PhotoPair] = [:]
        for (stop, name) in seconds {
            let first = try XCTUnwrap(Self.photo(named: Self.photoNames[stop])), second = try XCTUnwrap(Self.photo(named: name))
            givenSeconds[stop] = second
            pairs[stop] = PhotoPair(first: Double(first.size.width / first.size.height), second: Double(second.size.width / second.size.height))
        }
        try await playSlowly(label: label, bloom: .twoBeats, pairs: pairs, givenSeconds: givenSeconds, opening: .signature,
                             ending: .lightRun, typeSize: typeSize)
    }

    /// The film at this share of its pace: the simulator's recording left out whole stretches at full pace (recording 2
    /// of 3.12.2026). A film clock at the top edge (`FilmClockStrip`) sets the recording back to the film's own pace.
    static let slowly = 0.5

    func playSlowly(label: String, bloom: PhotoBloom = .build58, pairs: [Int: PhotoPair] = [:],
                    givenSeconds: [Int: UIImage] = [:], opening: FilmOpening = .titleCard,
                    ending: FilmEnding = .closingTitles, typeSize: DynamicTypeSize? = nil, story: Bool = false,
                    ride: Bool = false, until: Double? = nil, passing: Set<Int> = []) async throws {
        let photos = Self.photoNames.map { Self.photo(named: $0) }
        XCTAssertEqual(photos.compactMap { $0 }.count, 6, "The photos next to this file could not be read")
        var request = FilmRequest(title: Self.title, when: Self.when, facts: story ? Self.magazineFacts : Self.facts, stops: Self.stops,
                                  home: nil, captions: story ? Self.magazineCaptions : Self.captions, given: photos,
                                  days: story ? Self.days : [])
        request.bloom = bloom
        request.pairs = pairs
        request.givenSeconds = givenSeconds
        request.opening = opening
        request.ending = ending
        // Fable's version 2 beyond its beginning: the lines in the flights and the high point at Siena (`story`).
        request.legLines = story
        request.highlight = story ? 3 : nil
        request.lineTones = story
        request.lineupPhotos = story
        request.wholeFirst = story ? 0 : nil
        request.ride = ride
        request.passing = passing
        FilmPlayer.proofSpeed = Self.slowly
        defer { FilmPlayer.proofSpeed = 1 }
        try await play(request, label: label, clock: true, typeSize: typeSize, until: until)
    }

    /// Plays `request` in a window over everything, between two slates, until its closing titles stood 4 s (with
    /// `clock`, the film's clock at the top edge, and as long again as it may take at `slowly`); at `typeSize` if given;
    /// only up to the film's time `until` if given (a beginning alone). As `edition` (E30-42): the new film, whose options
    /// the proofs try, unless a proof asks for today's film (`testOldFilm`), which takes none of them (`FilmAsk.asToday`).
    func play(_ given: FilmRequest, label: String, clock: Bool = false, typeSize: DynamicTypeSize? = nil,
              until: Double? = nil, edition: FilmEdition = .journey) async throws {
        var request = given
        request.edition = edition
        if edition == .journey, FilmMap.drawnForProof { request.mapLook = .drawn }
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.windowLevel = .alert + 1
        window.rootViewController = UIHostingController(rootView: AnyView(FilmProofSlate(label: "start \(label)")))
        window.makeKeyAndVisible()
        Self.mark("slate start \(label)")
        try await Task.sleep(for: .seconds(1.5))
        var closed = false
        var finished: Date?
        var latest = -Double.infinity
        let strip = clock ? FilmClockStrip() : nil
        let film = TripFlightView(request: request, onClose: { closed = true }, onAgain: {}, log: { line in
            Self.mark(line)
            if line.hasPrefix("FILM_REPORT"), finished == nil { finished = Date() }
        }, onFrame: { time in
            strip?.show(time)
            latest = time
        })
        // The film pauses while its scene is not active; a window of its own has no scene phase from SwiftUI.
        let active = film.environment(\.scenePhase, .active)
        window.rootViewController = UIHostingController(rootView: typeSize.map { AnyView(active.environment(\.dynamicTypeSize, $0)) } ?? AnyView(active))
        if let strip {
            window.addSubview(strip)
            window.bringSubviewToFront(strip)
        }
        Self.mark("film start \(label) language=\(Locale.current.identifier) clock=\(clock) speed=\(FilmPlayer.proofSpeed) "
                  + "type=\(typeSize.map { "\($0)" } ?? "system")")
        let started = Date()
        let longest = clock ? 240 / Self.slowly : 240
        while Date().timeIntervalSince(started) < longest, !closed, finished.map({ Date().timeIntervalSince($0) < 4 }) ?? true,
              until.map({ latest < $0 }) ?? true {
            try await Task.sleep(for: .seconds(1))
            Self.mark("state app=\(UIApplication.shared.applicationState.rawValue) seconds=\(Int(Date().timeIntervalSince(started)))")
        }
        Self.mark("film end \(label)")
        strip?.removeFromSuperview()
        window.rootViewController = UIHostingController(rootView: AnyView(FilmProofSlate(label: "end \(label)")))
        try await Task.sleep(for: .seconds(1.5))
        Self.mark("slate end \(label)")
        window.isHidden = true
    }

    nonisolated static func mark(_ what: String) {
        let milliseconds = Int((Date().timeIntervalSince1970 * 1000).rounded())
        print("STATION_PROOF \(what) unix_ms=\(milliseconds)")
    }

    static func photo(named name: String) -> UIImage? {
        let here = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        if let image = UIImage(contentsOfFile: here.appendingPathComponent("\(name).jpg").path) { return image }
        let bundled = Bundle(for: FilmProofTests.self).url(forResource: name, withExtension: "jpg")
        return bundled.flatMap { UIImage(contentsOfFile: $0.path) }
    }
}
