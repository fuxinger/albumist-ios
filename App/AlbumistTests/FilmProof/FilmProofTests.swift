import SwiftUI
import UIKit
import Vision
import XCTest
import AlbumistCore
import AlbumistMap
@testable import Albumist

// Film demo after Fable's original (Fuchs 3.12.2026, 00:16–00:41: "mindestens 6 Stationen mit Anfang und Ende",
// "Er soll's möglichst genau machen"; 00:53: "Nein mach bitte keine Berge"): the app's own film (`TripFlightView`,
// `FilmPlayer`, `FilmMap`) plays a sample trip of six public places in Tuscany, a week like Fable's scripts, with free
// photos next to this file (CC0, `FOTOS.md`), while the workflow records the simulator's screen. A demo only: the
// recording is encrypted and never leaves the thread's branch unencrypted; this file is never merged.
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
        let photos = Self.photoNames.map { Self.photo(named: $0) }
        XCTAssertEqual(photos.compactMap { $0 }.count, 6, "The photos next to this file could not be read")
        let request = FilmRequest(title: Self.title, when: Self.when, facts: Self.facts, stops: Self.stops, home: Self.demoHome,
                                  captions: Self.captions, given: photos)
        try await play(request, label: "alt")
    }

    /// Fable's idea 2 „Reiseflug: Strecke machen, dann näher“ (Fuchs 3.12.2026: one idea finished at a time): the same
    /// trip, starting at the first stop without the way home (decided 2.12. 22:36), low over each leg, landing at 2 km.
    func testCruise() async throws {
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
        try await playSlowly(label: "lichtlinie-ende", opening: .signature, ending: .lightRun)
    }

    /// The same on Apple's drawn map (Fable, Schritt 8: „im selben Zug der Vergleich mit der gezeichneten Karte“).
    func testLightLineDrawn() async throws {
        FilmMap.drawnForProof = true
        defer { FilmMap.drawnForProof = false }
        try await playSlowly(label: "lichtlinie-karte-ende", opening: .signature, ending: .lightRun)
    }

    /// Fable's idea 4 „Das Foto blüht in zwei Takten auf“ (Fuchs 3.12.2026, 09:56: „Gleich Idee 4 bauen“): the same
    /// trip three times, one version each, for Fuchs to pick (Fable: „drei Fassungen als Aufnahme nebeneinander (1,0 s;
    /// 1,6 s; zwei Takte); der Besitzer wählt“).
    func testBloomOneSecond() async throws {
        try await playSlowly(label: "bluete-10", bloom: .grows(seconds: 1.0))
    }

    func testBloomSlow() async throws {
        try await playSlowly(label: "bluete-16", bloom: .grows(seconds: 1.6))
    }

    func testBloomTwoBeats() async throws {
        try await playSlowly(label: "bluete-zwei-takte-ende", bloom: .twoBeats, opening: .signature, ending: .lightRun)
    }

    /// Fable's idea 5 „Zwei Fotos versetzt“ on top of two beats (Fuchs 3.12.2026, 15:48 picked two beats, 15:51 „Bau 5,6,7“).
    /// The pairs are set by hand here: the simulator's Vision gives every photo the same labels and feature print (probe
    /// `testPhotoLooks`, run 47134733827), so the rule (`PhotoPair.choose`) can only decide on the iPhone. Three of six stops,
    /// both forms: San Quirico and Florenz two landscape photos one above the other, Siena a landscape print over the
    /// portrait front of the cathedral (Fable's „Totale und Nahaufnahme“).
    func testTwoPhotos() async throws {
        try await playTwoPhotos(label: "zwei-fotos-ende")
    }

    /// The same film at the largest text size: Fable's risk for idea 5, „bei größter Schrift nur ein Bildtext“ (blind check
    /// 3.12.2026: the place and its day would run over the lower photo); the caption keeps under it (`FilmCaption`).
    func testTwoPhotosLargestText() async throws {
        try await playTwoPhotos(label: "zwei-fotos-groesste-schrift", typeSize: .accessibility5)
    }

    /// Fable's version 2 „Reisemagazin“ (Schritt 6; Fuchs 3.12.2026, 18:24: „Ja“) as its own film, built step by step:
    /// Apple's drawn map, muted and light; beginning B „Mitten hinein“; the photos in two beats; at San Quirico two
    /// landscape photos one above the other („Ort 2: zwei Querformat-Fotos übereinander, versetzt“); a small line in each
    /// flight from the trip's days and way („Tag 3 · 10 km“), the line in the tone of the photo it goes to; Siena as the
    /// high point („Ruhe, großes Foto, 6 s, eine Zeile „Hier hast du die meisten Fotos gemacht““); the light run at the end
    /// (`reisemagazin/PLAN.md` in the film demo's folder says what comes next).
    func testMagazine() async throws {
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

    /// Film review 4.12.2026, probe „Gesamtfilm“ (Fuchs: „eine gesamt Idee von allem“), on Apple's drawn map: it opens on
    /// the first place's photo, which draws back into the paper; the light draws the route and the camera rides it round
    /// the route to the first place; the photos in tighter two beats, the date in each caption; San Quirico with two
    /// photos; Montalcino and San Gimignano passed with a postcard; Siena the high point with its lines; the line's tone
    /// changing only under photos; the photos fading into a row in the trip's order at the end.
    func testGesamtfilm() async throws {
        FilmMap.drawnForProof = true
        defer { FilmMap.drawnForProof = false }
        try await playCombined(label: "gesamtfilm")
    }

    /// The same on Apple's satellite map (decision 4: „Satellit soll aber eine gleichwertige Chance erhalten“).
    func testGesamtfilmSatellit() async throws {
        try await playCombined(label: "gesamtfilm-satellit")
    }

    /// Film review 4.12.2026, decision 3 (Fuchs: „möglichst kurze Vergleichsproben“, in one run on the iPhone 18 Pro): the
    /// beginnings up to the first place's photo standing 2 s on the whole screen. The old ride as in video 12 ...
    func testAnfangBisher() async throws {
        FilmMap.drawnForProof = true
        defer { FilmMap.drawnForProof = false }
        let first = try XCTUnwrap(Self.photo(named: Self.photoNames[1])), second = try XCTUnwrap(Self.photo(named: "san-quirico-zypressen"))
        let pairs = [1: PhotoPair(first: Double(first.size.width / first.size.height), second: Double(second.size.width / second.size.height))]
        try await playSlowly(label: "anfang-bisher", bloom: .twoBeats, pairs: pairs, givenSeconds: [1: second], opening: .signature,
                             ending: .lightRun, story: true, ride: true, until: 8.5)
    }

    /// ... the ride without idling ...
    func testAnfangGestrafft() async throws {
        FilmMap.drawnForProof = true
        defer { FilmMap.drawnForProof = false }
        try await playCombined(label: "anfang-gestrafft", beginning: .tightRide, until: 7)
    }

    /// ... the first place's photo first, then the paper, the camera sinking without a ride ...
    func testAnfangFotoZuerst() async throws {
        FilmMap.drawnForProof = true
        defer { FilmMap.drawnForProof = false }
        try await playCombined(label: "anfang-foto-zuerst", beginning: .photoThenDrawing, until: 7.5)
    }

    /// ... and the combined one, the photo first and the ride round the route (the Gesamtfilm's beginning).
    func testAnfangKombiniert() async throws {
        FilmMap.drawnForProof = true
        defer { FilmMap.drawnForProof = false }
        try await playCombined(label: "anfang-kombiniert", until: 7)
    }

    /// Film review 4.12.2026, probe 1 „Ein Tag in deinem Leben“ (A91; decision 8: no forced camera flights): a day in one
    /// town, about 30 s along its time (`CityDayFilm`), with test data (`lisbonDay`) and six free photos of Lisbon.
    func testStadtfilm() async throws {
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

    private func playCombined(label: String, typeSize: DynamicTypeSize? = nil, beginning: FilmBeginning = .photoAndRide,
                              until: Double? = nil) async throws {
        let photos = Self.photoNames.map { Self.photo(named: $0) }
        XCTAssertEqual(photos.compactMap { $0 }.count, 6, "The photos next to this file could not be read")
        let first = try XCTUnwrap(photos[1]), second = try XCTUnwrap(Self.photo(named: "san-quirico-zypressen"))
        var request = FilmRequest(title: Self.title, when: Self.when, facts: Self.magazineFacts, stops: Self.stops, home: nil,
                                  captions: Self.captions, given: photos, days: Self.days)
        request.bloom = .tightBeats
        request.pairs = [1: PhotoPair(first: Double(first.size.width / first.size.height), second: Double(second.size.width / second.size.height))]
        request.givenSeconds = [1: second]
        request.opening = .signature
        request.ending = .lightRun
        request.legLines = true
        request.highlight = TripFlight.highPoint(photos: Self.testPhotoCounts)
        XCTAssertEqual(request.highlight, 3)
        request.lineTones = true
        request.lineupPhotos = true
        request.ride = true
        request.passing = TripFlight.sidePlaces(photos: Self.testPhotoCounts, keep: [1, 3])
        request.combined = true
        // Test data: the trip's longest day (87 photos, `magazineFacts`) was at Siena.
        request.busiestStop = 3
        request.beginning = beginning
        FilmPlayer.proofSpeed = Self.slowly
        defer { FilmPlayer.proofSpeed = 1 }
        try await play(request, label: label, clock: true, typeSize: typeSize, until: until)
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

    /// Fable's test for idea 9 („Aufnahmen mit 4, 8 und 14 Stationen: Kein Foto verdeckt ein anderes zu mehr als einem
    /// Drittel“; risk „Größe nach Anzahl, alles in höchstens 2 s“): trips through Tuscany and Umbria with 4, 8 and 14
    /// public places, no mountains. Only the end counts: places without a photo of their own show one of the ten next
    /// to this file again.
    func testFinaleFourStops() async throws {
        try await playFinaleProbe(["Florenz", "San Gimignano", "Siena", "Montepulciano"])
    }

    func testFinaleEightStops() async throws {
        try await playFinaleProbe(Array(Self.roundTrip.prefix(8)))
    }

    func testFinaleFourteenStops() async throws {
        try await playFinaleProbe(Self.roundTrip)
    }

    /// The magazine's photo row at its end (`lineupPhotos`) with 4, 8 and 14 places on its drawn map, held to the same
    /// test as idea 9: no photo hides another, all in at most 2 s; from 8 places on the row has two rows.
    func testLineupFourStops() async throws {
        try await playFinaleProbe(["Florenz", "San Gimignano", "Siena", "Montepulciano"], lineup: true)
    }

    func testLineupEightStops() async throws {
        try await playFinaleProbe(Array(Self.roundTrip.prefix(8)), lineup: true)
    }

    func testLineupFourteenStops() async throws {
        try await playFinaleProbe(Self.roundTrip, lineup: true)
    }

    /// The app makes one station of places closer than its station radius (`TripFilm.stationRadius`, 25 km on a trip this
    /// wide): the 14 lie 25 to 48 km apart (483 km in all), the first 8 26 to 47 km (260 km), the 4 29 to 44 km (110 km).
    static let roundTrip = ["Florenz", "Pistoia", "Lucca", "Livorno", "Volterra", "Siena", "Montepulciano", "Cortona", "Perugia",
                            "Todi", "Orvieto", "Viterbo", "Pitigliano", "Grosseto"]
    /// Each probe place and the photo it shows.
    static let probePlaces: [String: (stop: TripFlight.Stop, photo: String)] = [
        "Florenz": (stop(43.7687, 11.2531, 50), "florenz"),
        "Pistoia": (stop(43.9335, 10.9170, 67), "florenz-ponte-vecchio"),
        "Lucca": (stop(43.8429, 10.5027, 19), "san-quirico-zypressen"),
        "Livorno": (stop(43.5485, 10.3106, 3), "siena-dom"),
        "Volterra": (stop(43.4020, 10.8607, 531), "montalcino-strasse"),
        "Siena": (stop(43.3183, 11.3314, 322), "siena"),
        "Montepulciano": (stop(43.0925, 11.7808, 605), "montepulciano"),
        "Cortona": (stop(43.2757, 11.9881, 494), "san-gimignano"),
        "Perugia": (stop(43.1107, 12.3908, 493), "montalcino"),
        "Todi": (stop(42.7810, 12.4067, 410), "san-quirico"),
        "Orvieto": (stop(42.7185, 12.1107, 325), "siena-dom"),
        "Viterbo": (stop(42.4207, 12.1077, 326), "florenz-ponte-vecchio"),
        "Pitigliano": (stop(42.6355, 11.6705, 313), "montalcino-strasse"),
        "Grosseto": (stop(42.7635, 11.1124, 10), "san-quirico-zypressen"),
        "San Gimignano": (stop(43.4677, 11.0432, 324), "san-gimignano"),
    ]

    private func playFinaleProbe(_ names: [String], lineup: Bool = false) async throws {
        let places = try names.map { name in try XCTUnwrap(Self.probePlaces[name], name) }
        let photos = places.map { Self.photo(named: $0.photo) }
        XCTAssertEqual(photos.compactMap { $0 }.count, places.count, "The photos next to this file could not be read")
        let captions = names.indices.map { FilmPlayer.Caption(place: names[$0], detail: "Tag \($0 + 1) · \($0 + 6). Oktober") }
        var request = FilmRequest(title: names.count > 8 ? "Mittelitalien" : "Toskana", when: "Oktober 2025",
                                  facts: FilmFacts(days: places.count + 1, places: places.count, photos: 35 * places.count, busiestDay: 64),
                                  stops: places.map(\.stop), home: nil, captions: captions, given: photos)
        request.opening = .signature
        request.ending = .lightRun
        request.lineupPhotos = lineup
        FilmMap.drawnForProof = lineup
        FilmPlayer.proofSpeed = Self.slowly
        defer {
            FilmPlayer.proofSpeed = 1
            FilmMap.drawnForProof = false
        }
        try await play(request, label: "\(lineup ? "reihe" : "probe")-\(places.count)-orte", clock: true)
    }

    /// Fable's idea 5 needs to know how alike two photos of a stop are („wirklich anders: mindestens 10 Minuten Abstand,
    /// andere Bildart“, ungeprüft). A short probe before building it: what Vision's classifier says about each sample photo
    /// as the analysis asks it (`VisionAnalyzer`), the keywords the app keeps of it (`LabelKeywords`), how far apart the
    /// feature prints of each pair are, and where the eye goes first (`FilmPictureCut.attention`, idea 4's open question).
    func testPhotoLooks() async throws {
        let names = ["montepulciano", "san-quirico", "san-quirico-zypressen", "montalcino", "montalcino-strasse", "siena", "siena-dom",
                     "san-gimignano", "florenz", "florenz-ponte-vecchio", "kopenhagen", "paris"]
        var prints: [String: VNFeaturePrintObservation] = [:]
        for name in names {
            guard let image = Self.photo(named: name), let cgImage = image.cgImage else {
                Self.mark("LOOK \(name) unreadable")
                continue
            }
            let started = Date()
            do {
                let observations = try await ClassifyImageRequest().perform(on: cgImage, orientation: .up)
                let labels = observations.compactMap { observation -> LabelScore? in
                    let precise = observation.hasMinimumRecall(0.01, forPrecision: LabelScore.preciseAt)
                    guard observation.confidence >= 0.1 || precise else { return nil }
                    return LabelScore(observation.identifier, Double(observation.confidence), isPrecise: precise)
                }
                let keywords = LabelKeywords.keywords(of: labels).sorted()
                let top = labels.sorted { $0.confidence > $1.confidence }.prefix(16)
                    .map { "\($0.identifier)=\(String(format: "%.2f", $0.confidence))\($0.isPrecise == true ? "!" : "")" }
                Self.mark("LOOK \(name) size=\(cgImage.width)x\(cgImage.height) labels=\(labels.count) ms=\(Int(Date().timeIntervalSince(started) * 1000)) "
                          + "keywords=\(keywords.joined(separator: ",")) top=\(top.joined(separator: ","))")
            } catch {
                Self.mark("LOOK \(name) classify failed: \(error)")
            }
            do {
                let request = VNGenerateImageFeaturePrintRequest()
                try VNImageRequestHandler(cgImage: cgImage, orientation: .up).perform([request])
                prints[name] = request.results?.first
            } catch {
                Self.mark("LOOK \(name) featureprint failed: \(error)")
            }
            let focus = await FilmPictureCut.attention(image)
            Self.mark("LOOK \(name) focus=\(focus.map { String(format: "%.2f,%.2f", $0.x, $0.y) } ?? "none")")
        }
        for (index, first) in names.enumerated() {
            for second in names[(index + 1)...] {
                guard let a = prints[first], let b = prints[second] else { continue }
                var distance: Float = 0
                do {
                    try a.computeDistance(&distance, to: b)
                    Self.mark("LOOK_DISTANCE \(first) \(second) \(String(format: "%.3f", distance))")
                } catch {
                    Self.mark("LOOK_DISTANCE \(first) \(second) failed: \(error)")
                }
            }
        }
    }

    /// Fable's idea 3 „Zeitsprung für lange Etappen“ on his probe „mit einer Fernreise“ (Fuchs 3.12.2026, 01:08: the
    /// Tuscany trip has no leg that long): Copenhagen (Nyhavn) to Paris (the Seine), about 1,030 km, two days later.
    func testTimeJump() async throws {
        let photos = ["kopenhagen", "paris"].map { Self.photo(named: $0) }
        XCTAssertEqual(photos.compactMap { $0 }.count, 2, "The photos next to this file could not be read")
        var request = FilmRequest(title: "Kopenhagen und Paris", when: "Mai 2025",
                                  facts: FilmFacts(days: 5, places: 2, photos: 146, busiestDay: 48), stops: Self.farTrip, home: nil,
                                  captions: [FilmPlayer.Caption(place: "Kopenhagen", detail: "Tag 1 · 9. Mai"),
                                             FilmPlayer.Caption(place: "Paris", detail: "Tag 3 · 11. Mai")],
                                  given: photos, days: [1, 3])
        request.opening = .signature
        request.ending = .lightRun
        FilmPlayer.proofSpeed = Self.slowly
        defer { FilmPlayer.proofSpeed = 1 }
        try await play(request, label: "zeitsprung-ende", clock: true)
    }

    static let farTrip = [
        TripFlight.Stop(coordinate: GeoCoordinate(latitude: 55.6798, longitude: 12.5914), height: 2),
        TripFlight.Stop(coordinate: GeoCoordinate(latitude: 48.8566, longitude: 2.3522), height: 35),
    ]

    /// Fable's test for idea 3 („Nach 0,6 s Deckung ist die Karte in 9 von 10 Läufen fertig gezeichnet“): ten jumps, to
    /// ten places the map has not drawn before in this run, at the film's own pace (half pace would give the map twice
    /// the time). Each film has two legs of 390 to 580 km; the log notes each jump (FILM_JUMP) and each wait (FILM_WAIT).
    func testTimeJumpLoads() async throws {
        let trips: [(String, [TripFlight.Stop])] = [
            ("Lissabon, Madrid, Barcelona", [Self.stop(38.7223, -9.1393, 50), Self.stop(40.4168, -3.7038, 650), Self.stop(41.3874, 2.1686, 12)]),
            ("Amsterdam, Berlin, Wien", [Self.stop(52.3676, 4.9041, 0), Self.stop(52.5200, 13.4050, 34), Self.stop(48.2082, 16.3738, 190)]),
            ("Edinburgh, London, Dublin", [Self.stop(55.9533, -3.1883, 50), Self.stop(51.5072, -0.1276, 11), Self.stop(53.3498, -6.2603, 20)]),
            ("Rom, Venedig, Budapest", [Self.stop(41.9028, 12.4964, 20), Self.stop(45.4408, 12.3155, 1), Self.stop(47.4979, 19.0402, 100)]),
            ("Stockholm, Oslo, Aarhus", [Self.stop(59.3293, 18.0686, 20), Self.stop(59.9139, 10.7522, 20), Self.stop(56.1629, 10.2039, 10)]),
        ]
        let photos = Self.photoNames.map { Self.photo(named: $0) }
        for (index, (title, stops)) in trips.enumerated() {
            let names = title.components(separatedBy: ", ")
            let request = FilmRequest(title: title, when: "Juni 2025", facts: FilmFacts(days: 7, places: 3, photos: 210), stops: stops,
                                      home: nil, captions: names.map { FilmPlayer.Caption(place: $0, detail: "") },
                                      given: Array(photos.prefix(3)), days: [1, 3, 6])
            try await play(request, label: "sprungprobe-\(index + 1)")
        }
    }

    static func stop(_ latitude: Double, _ longitude: Double, _ height: Double) -> TripFlight.Stop {
        TripFlight.Stop(coordinate: GeoCoordinate(latitude: latitude, longitude: longitude), height: height)
    }

    /// The film at this share of its pace: the simulator's recording left out whole stretches at full pace (recording 2
    /// of 3.12.2026). A film clock at the top edge (`FilmClockStrip`) sets the recording back to the film's own pace.
    static let slowly = 0.5

    private func playSlowly(label: String, bloom: PhotoBloom = .build58, pairs: [Int: PhotoPair] = [:],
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
    /// only up to the film's time `until` if given (a beginning alone).
    private func play(_ request: FilmRequest, label: String, clock: Bool = false, typeSize: DynamicTypeSize? = nil,
                      until: Double? = nil) async throws {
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

/// The film's clock in the recording (the film played `FilmProofTests.slowly`): its time in hundredths of a second, with
/// 100 s added, as 16 white or black squares at the top edge, from the highest bit; before them a white and a black one
/// to read them by, after them a check square (white when the count of white ones is odd) and a white one. Read back by
/// the thread's script, which sets the recording to the film's own pace and counts what the recording left out.
@MainActor
final class FilmClockStrip: UIView {
    static let side: CGFloat = 6
    static let left: CGFloat = 30
    private var squares: [CALayer] = []

    init() {
        super.init(frame: CGRect(x: Self.left, y: 0, width: Self.side * 20, height: Self.side))
        isUserInteractionEnabled = false
        isAccessibilityElement = false
        for index in 0..<20 {
            let square = CALayer()
            square.frame = CGRect(x: CGFloat(index) * Self.side, y: 0, width: Self.side, height: Self.side)
            square.actions = ["backgroundColor": NSNull()]
            layer.addSublayer(square)
            squares.append(square)
        }
        show(-100)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    func show(_ time: Double) {
        let value = min(max(Int(((time + 100) * 100).rounded()), 0), 0xFFFF)
        let data = (0..<16).map { (value >> (15 - $0)) & 1 == 1 }
        let bits = [true, false] + data + [data.filter { $0 }.count % 2 == 1, true]
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for (square, white) in zip(squares, bits) { square.backgroundColor = (white ? UIColor.white : UIColor.black).cgColor }
        CATransaction.commit()
    }
}

/// Black with a small ticking counter: the cut of the recording, and the simulator keeps drawing.
struct FilmProofSlate: View {
    let label: String

    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.1)) { context in
            Text(verbatim: "\(label)  \(String(format: "%.1f", context.date.timeIntervalSince1970.truncatingRemainder(dividingBy: 100)))")
                .font(.system(size: 15, weight: .medium).monospacedDigit())
                .foregroundStyle(.white)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.black)
        .ignoresSafeArea()
    }
}
