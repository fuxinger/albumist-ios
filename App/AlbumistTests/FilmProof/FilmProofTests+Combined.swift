import SwiftUI
import UIKit
import Vision
import XCTest
import AlbumistCore
import AlbumistMap
@testable import Albumist

/// The film review's combined film and its beginnings (4.12.2026, probe „Gesamtfilm“ and decision 3), played as
/// `FilmProofTests` plays every probe: only in the Mac proof (`FilmProofGate`).
extension FilmProofTests {
    /// Film review 4.12.2026, probe „Gesamtfilm“ (Fuchs: „eine gesamt Idee von allem“), on Apple's drawn map: it opens on
    /// the first place's photo, which draws back into the paper; the light draws the route and the camera rides it round
    /// the route to the first place; the photos in tighter two beats, the date in each caption; San Quirico with two
    /// photos; Montalcino and San Gimignano passed with a postcard; Siena the high point with its lines; the line's tone
    /// changing only under photos; the photos fading into a row in the trip's order at the end.
    func testGesamtfilm() async throws {
        try FilmProofGate.require()
        FilmMap.drawnForProof = true
        defer { FilmMap.drawnForProof = false }
        try await playCombined(label: "gesamtfilm")
    }

    /// The same on Apple's satellite map (decision 4: „Satellit soll aber eine gleichwertige Chance erhalten“).
    func testGesamtfilmSatellit() async throws {
        try FilmProofGate.require()
        try await playCombined(label: "gesamtfilm-satellit")
    }

    /// The same between the album's covers (A185, Fuchs 23.12.2026: „Top! Mach“, „Passt!“), `short`: as a trip's film begins from the
    /// second time on.
    func testFilmMitAlbum() async throws {
        try FilmProofGate.require()
        try await playCombined(label: "film-mit-album", album: .long)
    }

    /// The same with the ground as the iPhone takes it, beside `testKurzeReise` (film package, Z550 to Z559).
    func testLangeReise() async throws {
        try FilmProofGate.require()
        try await playCombined(label: "lange-reise", album: .long, larger: 1)
    }

    func testFilmMitKurzemAlbum() async throws {
        try FilmProofGate.require()
        try await playCombined(label: "film-mit-kurzem-album", until: 6, album: .short)
    }

    /// Film review 4.12.2026, decision 3 (Fuchs: „möglichst kurze Vergleichsproben“, in one run on the iPhone 18 Pro): the
    /// beginnings up to the first place's photo standing 2 s on the whole screen. The old ride as in video 12 ...
    func testAnfangBisher() async throws {
        try FilmProofGate.require()
        FilmMap.drawnForProof = true
        defer { FilmMap.drawnForProof = false }
        let first = try XCTUnwrap(Self.photo(named: Self.photoNames[1])), second = try XCTUnwrap(Self.photo(named: "san-quirico-zypressen"))
        let pairs = [1: PhotoPair(first: Double(first.size.width / first.size.height), second: Double(second.size.width / second.size.height))]
        try await playSlowly(label: "anfang-bisher", bloom: .twoBeats, pairs: pairs, givenSeconds: [1: second], opening: .signature,
                             ending: .lightRun, story: true, ride: true, until: 8.5)
    }

    /// ... the ride without idling ...
    func testAnfangGestrafft() async throws {
        try FilmProofGate.require()
        FilmMap.drawnForProof = true
        defer { FilmMap.drawnForProof = false }
        try await playCombined(label: "anfang-gestrafft", beginning: .tightRide, until: 7)
    }

    /// ... the first place's photo first, then the paper, the camera sinking without a ride ...
    func testAnfangFotoZuerst() async throws {
        try FilmProofGate.require()
        FilmMap.drawnForProof = true
        defer { FilmMap.drawnForProof = false }
        try await playCombined(label: "anfang-foto-zuerst", beginning: .photoThenDrawing, until: 7.5)
    }

    /// ... and the combined one, the photo first and the ride round the route (the Gesamtfilm's beginning).
    func testAnfangKombiniert() async throws {
        try FilmProofGate.require()
        FilmMap.drawnForProof = true
        defer { FilmMap.drawnForProof = false }
        try await playCombined(label: "anfang-kombiniert", until: 7)
    }

    /// The six places as the film gets them from a trip whose best photos of Siena and Florence were taken at the cathedral and on the
    /// Ponte Vecchio: it lands right there. Florence is one of the towns Apple has in 3D (`TripFlight.Stop.hasDetailed3D`), Siena's
    /// photo shows a sight (`showsSight`), both set by hand here.
    static let landings = stops.indices.map { index in
        var stop = stops[index]
        if index == 3 { stop.leadCoordinate = GeoCoordinate(latitude: 43.3177, longitude: 11.3289) }
        if index == 5 { stop.leadCoordinate = GeoCoordinate(latitude: 43.7680, longitude: 11.2531) }
        stop.hasDetailed3D = index == 5
        stop.showsSight = index == 3
        return stop
    }

    private func playCombined(label: String, typeSize: DynamicTypeSize? = nil, beginning: FilmBeginning = .photoAndRide,
                              until: Double? = nil, album: TravelBookScore.Version? = nil, larger: Double = 1.5) async throws {
        // Florence begins with the photo taken at its sight, where the camera lands (`Self.landings`), not with the sunset.
        let photos = (Self.photoNames.dropLast() + ["florenz-ponte-vecchio"]).map { Self.photo(named: $0) }
        XCTAssertEqual(photos.compactMap { $0 }.count, 6, "The photos next to this file could not be read")
        let first = try XCTUnwrap(photos[1]), second = try XCTUnwrap(Self.photo(named: "san-quirico-zypressen"))
        var request = FilmRequest(title: Self.title, when: Self.when, facts: Self.magazineFacts, stops: Self.landings, home: nil,
                                  captions: Self.captions, given: photos, days: Self.days)
        request.bloom = .tightBeats
        request.pairs = [1: PhotoPair(first: Double(first.size.width / first.size.height), second: Double(second.size.width / second.size.height))]
        request.givenSeconds = [1: second]
        // The fan's further photos of the landings (film update v2, 22.12.2026): the app takes them from the trip's photos.
        request.givenMontage = [0: ["monticchiello", "pienza"], 1: ["asciano"], 3: ["siena-dom", "castellina"], 5: ["florenz"]]
            .mapValues { $0.compactMap { Self.photo(named: $0) } }
        XCTAssertEqual(request.givenMontage.values.map(\.count).reduce(0, +), 6)
        request.opening = .signature
        request.ending = .lightRun
        request.legLines = true
        request.highlight = 3 // Siena, 87 photos (`testPhotoCounts`)
        XCTAssertEqual(request.highlight, 3)
        request.lineTones = true
        request.lineupPhotos = true
        request.ride = true
        request.passing = TripFlight.sidePlaces(photos: Self.testPhotoCounts, keep: [1, 3])
        request.combined = true
        // Test data: the trip's longest day (87 photos, `magazineFacts`) was at Siena.
        request.busiestStop = 3
        request.beginning = beginning
        if let album {
            request.book = TravelBookSource(given: Self.album())
            TravelBookSeen.forget()
            // The short version is a trip's that has been seen.
            request.tripID = Self.albumTrip
            if album == .short { TravelBookSeen.insert(Self.albumTrip) }
        }
        // Along the roads (Fuchs 22.12.2026: „Kann sich die Leicht Linien nicht durch allen Straßen schlängeln?“). The recorded trip is made
        // up and has no home to keep away from; where a home is not known no road is asked for (`FilmRoadAsk.all`).
        request.homes = []
        try await loaded(larger: larger) { [request] in try await self.play(request, label: label, clock: true, typeSize: typeSize, until: until) }
    }

    /// `play` with everything as the recordings have it: at `slowly`, along the roads, loading as long as the simulator needs. `larger`: how
    /// much sharper the ground gets when it is taken larger, and how much longer that takes (`FILM_GROUND`); 1 as on the iPhone.
    func loaded(larger: Double, _ play: @MainActor () async throws -> Void) async throws {
        FilmPlayer.proofSpeed = Self.slowly
        let wait = FilmPictures.openingWait
        FilmPictures.openingWait = .seconds(12)
        // The film as it plays with everything loaded; the log tells how long the simulator took (`FILM_GROUND`).
        FilmPlayer.longestLoad = 60
        FilmSnapshotGround.larger = larger
        let patience = FilmRoads.hardTimeout
        FilmRoads.isOn = true
        FilmRoads.hardTimeout = .seconds(30)
        // The photos swing with their depth (Fuchs 22.12.2026: „Das Foto evtl ein bisschen schwenken, so das es aussieht als wäre man dort?“),
        // but only in the film box: it is built as for the iPhone (-O), without that taking a photo apart is some fifty times slower.
        FilmSwingMaker.isOn = Bundle.main.bundleIdentifier == "app.albumist.filmbox"
        defer {
            FilmRoads.isOn = false
            FilmSwingMaker.isOn = false
            FilmRoads.hardTimeout = patience
            FilmSnapshotGround.larger = 1
            FilmPlayer.longestLoad = FilmTimeline.longestLoad
            FilmPlayer.proofSpeed = 1
            FilmPictures.openingWait = wait
        }
        try await play()
    }
}
