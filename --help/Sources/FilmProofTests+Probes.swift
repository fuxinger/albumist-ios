#sourceLocation(file: "/home/user/albumist-ios/App/AlbumistTests/FilmProof/FilmProofTests+Probes.swift", line: 1)
import SwiftUI
import UIKit
import Vision
import Foundation
import AlbumistCore
import AlbumistMap
import Foundation

/// The short probes before an idea was built: how alike the sample photos are to Vision (idea 5) and the time jumps
/// (idea 3), played as `FilmProofTests` plays every probe: only in the Mac proof (`FilmProofGate`).
extension FilmProofTests {
    /// Fable's idea 5 needs to know how alike two photos of a stop are („wirklich anders: mindestens 10 Minuten Abstand,
    /// andere Bildart“, ungeprüft). A short probe before building it: what Vision's classifier says about each sample photo
    /// as the analysis asks it (`VisionAnalyzer`), the keywords the app keeps of it (`LabelKeywords`), how far apart the
    /// feature prints of each pair are, and where the eye goes first (`FilmPictureCut.attention`, idea 4's open question).
    func testPhotoLooks() async throws {
        try FilmProofGate.require()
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
        try FilmProofGate.require()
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
        try FilmProofGate.require()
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
}
