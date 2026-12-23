#sourceLocation(file: "/home/user/albumist-ios/App/AlbumistTests/FilmProof/FilmProofTests+CityDay.swift", line: 1)
import SwiftUI
import UIKit
import Foundation
import AlbumistCore
import AlbumistMap
import Foundation

/// The city film's probe (`FilmProofTests.testStadtfilm`, film review 4.12.2026, probe 1 „Ein Tag in deinem Leben“).
extension FilmProofTests {
    /// The free photos of Lisbon next to this file (`FOTOS.md`), in the order of `lisbonDay`'s first six photos.
    static let lisbonPhotos = ["lissabon-morgen", "lissabon-balkon", "lissabon-bica", "lissabon-tram", "lissabon-abend", "lissabon-gasse"]

    /// Test data, not a real day (as `CityDayFilmTests.day` on Linux): a Saturday in Lisbon, 18 May 2019 on the town's own
    /// clock, 41 photos. The first six are the photos above; 35 more of the same day, worse in the showing order, are left
    /// out by the film. The places are public squares and streets of the old town; the times are made up for the test.
    static func lisbonDay() -> [CityDayFilm.Photo] {
        let zone = TimeZone(identifier: "Europe/Lisbon")
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone ?? .current
        func taken(_ minutes: Int) -> Date {
            calendar.date(from: DateComponents(year: 2019, month: 5, day: 18, hour: minutes / 60, minute: minutes % 60)) ?? .distantPast
        }
        // When (minutes after midnight), the place in the showing order, where.
        let minutes = [8 * 60 + 40, 9 * 60 + 25, 10 * 60 + 5, 13 * 60 + 5, 18 * 60 + 40, 19 * 60 + 15]
        let ranks = [2, 4, 3, 0, 1, 5]
        let spots = [GeoCoordinate(latitude: 38.7155, longitude: -9.1442), GeoCoordinate(latitude: 38.7115, longitude: -9.1300),
                     GeoCoordinate(latitude: 38.7108, longitude: -9.1458), GeoCoordinate(latitude: 38.7105, longitude: -9.1380),
                     GeoCoordinate(latitude: 38.7160, longitude: -9.1315), GeoCoordinate(latitude: 38.7128, longitude: -9.1440)]
        var photos = (0..<6).map { CityDayFilm.Photo(taken: taken(minutes[$0]), zone: zone, location: spots[$0], rank: ranks[$0]) }
        for number in 0..<35 {
            let spot = spots[number % spots.count]
            photos.append(CityDayFilm.Photo(taken: taken(8 * 60 + 50 + number * 22), zone: zone,
                                            location: GeoCoordinate(latitude: spot.latitude + 0.0012 * Double(number % 3), longitude: spot.longitude),
                                            rank: 6 + number))
        }
        return photos
    }

    /// Plays `film` in a window over everything, between two slates, with the film's clock at the top edge, until its
    /// page has stood 3 s.
    func playCityDay(_ film: CityDayFilm, town: String, images: [Int: UIImage], label: String) async throws {
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.windowLevel = .alert + 1
        window.rootViewController = UIHostingController(rootView: AnyView(FilmProofSlate(label: "start \(label)")))
        window.makeKeyAndVisible()
        Self.mark("slate start \(label)")
        try await Task.sleep(for: .seconds(1.5))
        var latest = -Double.infinity
        let strip = FilmClockStrip()
        let view = CityDayFilmView(town: town, film: film, images: images, onFrame: { time in
            strip.show(time)
            latest = time
        })
        window.rootViewController = UIHostingController(rootView: view)
        window.addSubview(strip)
        window.bringSubviewToFront(strip)
        Self.mark("film start \(label) language=\(Locale.current.identifier) clock=true speed=\(FilmPlayer.proofSpeed) type=system")
        Self.mark("FILM_CITYDAY length=\(film.length) shown=\(film.shown) points=\(film.points.count) photos=\(film.count) "
                  + "scenes=\(film.scenes.map { String(format: "%.1f", $0.start) }.joined(separator: ","))")
        let started = Date()
        while Date().timeIntervalSince(started) < 120 / Self.slowly, latest < film.length + 3 {
            try await Task.sleep(for: .seconds(1))
            Self.mark("state app=\(UIApplication.shared.applicationState.rawValue) seconds=\(Int(Date().timeIntervalSince(started)))")
        }
        Self.mark("film end \(label)")
        strip.removeFromSuperview()
        window.rootViewController = UIHostingController(rootView: AnyView(FilmProofSlate(label: "end \(label)")))
        try await Task.sleep(for: .seconds(1.5))
        Self.mark("slate end \(label)")
        window.isHidden = true
    }
}
