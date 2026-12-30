import Foundation
import Testing
import AlbumistTestSupport
@testable import AlbumistCore
@testable import AlbumistMap
@testable import AlbumistOwnWorld

/// The photos the film ends softly in over our own landscape (`OwnWorldPhotos`, A272, Fuchs 30.12.2026: „Ja, so einbauen“): what the page gets,
/// what it answers, and whether both mean the same place on the screen.
struct OwnWorldPhotosTests {
    static let height = 37.25

    static func ground(_ flight: TripFlight) throws -> FilmWorldGround {
        try #require(FilmWorldGround(flight, heights: FilmWorldGround.places(flight).map { _ in height }))
    }

    /// With the stops 1 and 3 looked at in the camera the page has there; `aside`: the page's answer planted so many points beside.
    static func answer(_ photos: OwnWorldPhotos, _ flight: TripFlight, _ track: OwnWorldTrack, aside: Double = 0) throws -> OwnWorldPhotosAnswer {
        let lens = flight.lens, rows = photos.landings.map { landing -> [Any] in
            let view = track.view(at: landing.da), stop = landing.halt
            let place = GeoCoordinate(latitude: landing.ort[0], longitude: landing.ort[1])
            let at = FilmWorldGround.onSphere(place, around: view.camera.center)
            guard let point = lens.apple.project(at, height: landing.ort[2], camera: view.camera) else { return [0, 0, false] }
            return [(point.x + (stop == 1 ? aside : 0)) / lens.width, point.y / lens.height, true]
        }
        return OwnWorldPhotosAnswer([photos.landings.count, rows] as [Any], of: photos)
    }

    @Test func thePageGetsEveryPhotoTheFilmLandsIn() throws {
        let flight = OwnWorldThreadTests.flight(), ground = try Self.ground(flight)
        // A stop without a photo ends in none; one alone is enough, also where Apple's map would go dark under it.
        #expect(OwnWorldPhotos.stops(flight, counts: [1, 0, 2, 1]) == [0, 2, 3])
        #expect(OwnWorldPhotos.stops(flight, counts: []).isEmpty && OwnWorldPhotos.stops(flight, counts: [1, 1, 1, 1, 1]) == [0, 1, 2, 3])
        let photos = OwnWorldPhotos(flight, stops: [0, 2, 3], ground: ground)
        #expect(photos.landings.map(\.halt) == [0, 2, 3])
        for landing in photos.landings {
            let visit = flight.visits[landing.halt], place = flight.landing(at: landing.halt)
            #expect(landing.art == "weich" && landing.ort.count == 3 && landing.ort[2] == Self.height)
            #expect(GeoMath.distance(GeoCoordinate(latitude: landing.ort[0], longitude: landing.ort[1]), place) < 0.05)
            // The page goes out of focus before the photo comes, and is back in focus once it is gone.
            #expect(abs(landing.da - (visit.open - 0.45)) < 1e-3 && abs(landing.weg - visit.closed) < 1e-3 && landing.weg - landing.da > 2)
        }
        let json = try #require(photos.json), read = try #require(try OwnWorldMessageTests.said(json) as? [[String: Any]])
        #expect(read.count == 3 && read.allSatisfy { Set($0.keys) == ["halt", "art", "ort", "da", "weg"] })
        #expect(OwnWorldPhotos(flight, stops: [], ground: ground).json == nil && OwnWorldPhotos(flight, stops: [9], ground: ground).json == nil)
        let word = OwnWorldWord.photos
        #expect(word.contains("await window.welt.fotos(liste)") && word.contains("window.welt.fotoOrt?.(foto.halt) ?? null"))
    }

    /// Before the next flight's photo the page is long back in focus: two photos never overlap.
    @Test func onePhotoAtATime() throws {
        for flight in [OwnWorldTrackTests.flight(), OwnWorldThreadTests.flight()] {
            let landings = OwnWorldPhotos(flight, stops: [0, 1, 2, 3], ground: try Self.ground(flight)).landings
            #expect(landings.count == 4 && zip(landings, landings.dropFirst()).allSatisfy { $1.da - $0.weg > 1 })
        }
    }

    @Test func whatThePageAnswers() throws {
        let flight = OwnWorldThreadTests.flight(), photos = OwnWorldPhotos(flight, stops: [0, 2, 3], ground: try Self.ground(flight))
        func answer(_ text: String) throws -> OwnWorldPhotosAnswer { OwnWorldPhotosAnswer(try OwnWorldMessageTests.said(text), of: photos) }
        let good = try answer("[3,[[0.5,0.6,true],null,[0.25,1.4,false]]]")
        #expect(good.taken == 3 && good.spots == [0: .init(x: 0.5, y: 0.6, isSeen: true), 3: .init(x: 0.25, y: 1.4, isSeen: false)])
        // The photo comes out of the middle only where the page says that the place is hidden.
        #expect(good.shown == [0: true, 2: true, 3: false])
        // Whatever else it says, every photo is still shown, softly and out of its place: the landscape is in sight under it already.
        for wrong in ["{}", "[]", "[3]", "[null,null]", "[3,[]]", "[3,[null,null]]", "[-2,[null,null,null]]", #"["3",[[1],["a","b",true],[null,0,1]]]"#] {
            let read = try answer(wrong)
            #expect(read.shown == [0: true, 2: true, 3: true] && read.spots.isEmpty && (0...3).contains(read.taken), "\(wrong): \(read)")
        }
        #expect(OwnWorldPhotosAnswer(nil, of: photos).shown.count == 3 && OwnWorldPhotosAnswer(nil, of: photos).taken == 0)
        #expect(try answer("[99,[null,null,null]]").taken == 3)
    }

    /// The light the page draws and the photo the app lets grow out of it lie on the same point; planted three points aside it is found.
    @Test func bothMeanTheSamePlace() throws {
        let flight = OwnWorldThreadTests.flight(), ground = try Self.ground(flight), stops: Set = [0, 1, 2, 3], track = OwnWorldTrack(flight, fans: stops)
        let photos = OwnWorldPhotos(flight, stops: stops, ground: ground)
        let right = photos.measured(try Self.answer(photos, flight, track), track: track, flight: flight, ground: ground)
        #expect(right.asked == 4 && right.taken == 4 && right.hidden == 0 && (right.apart ?? 9) < 0.5, "\(right)")
        let wrong = photos.measured(try Self.answer(photos, flight, track, aside: 3), track: track, flight: flight, ground: ground)
        #expect((2.5...3.5).contains(wrong.apart ?? 0), "\(wrong)")
        let silent = photos.measured(OwnWorldPhotosAnswer(nil, of: photos), track: track, flight: flight, ground: ground)
        #expect(silent.apart == nil && silent.taken == 0 && silent.hidden == 0)
    }

    /// The drawn ground is not made to be looked at from nearby: the flight glides at least 70 metres above the place while the photo comes and
    /// goes (`UEBERGABE-FILM.md`, soft ending).
    @Test func theCameraStaysWellAboveThePlace() throws {
        for flight in [OwnWorldTrackTests.flight(), OwnWorldThreadTests.flight()] {
            let track = OwnWorldTrack(flight, fans: [0, 1, 2, 3])
            for landing in OwnWorldPhotos(flight, stops: [0, 1, 2, 3], ground: try Self.ground(flight)).landings {
                for time in stride(from: landing.da - 1.1, through: landing.weg + 0.85, by: 1.0 / 30) {
                    let camera = track.view(at: time).camera, above = camera.distance * cos(camera.pitch * .pi / 180)
                    #expect(above > 70, "stop \(landing.halt) at \(time) s: \(above) m")
                }
            }
        }
    }

    @Test func theReportSaysIt() throws {
        var measured = OwnWorldMeasurement(look: .own)
        #expect(!measured.lines.contains { $0.contains("softly") }, "a landscape that takes none says nothing about them")
        measured.photos = .init(asked: 8, taken: 8, hidden: 1, apart: 0.44)
        #expect(measured.lines.contains(
            "own world: 8 stops end softly in their photo, 8 taken by the page, place hidden at 1, page and app at most 0.4 points apart"), "\(measured.lines)")
        #expect(try JSONDecoder().decode(OwnWorldMeasurement.self, from: JSONEncoder().encode(measured)) == measured)
        measured.photos?.apart = nil
        #expect(measured.lines.contains("own world: 8 stops end softly in their photo, 8 taken by the page, place hidden at 1"))
        // The report of a build before it is still read.
        let old = try #require(try JSONSerialization.jsonObject(with: JSONEncoder().encode(OwnWorldMeasurement(look: .own))) as? [String: Any])
        #expect(old["photos"] == nil)
        #expect(try JSONDecoder().decode(OwnWorldMeasurement.self, from: JSONSerialization.data(withJSONObject: old)).photos == nil)
    }

    /// An older landscape without it keeps the photos as over Apple's map.
    @Test func onlyAPageThatHasItTakesThem() {
        let root = URL(fileURLWithPath: "/nowhere")
        #expect(OwnWorldFiles(root: root, names: ["index.html", "foto.js"]).takesPhotos)
        #expect(!OwnWorldFiles(root: root, names: ["index.html", "faden.js", "fotos/foto.js", "fotos/halt0-1.jpg"]).takesPhotos)
        #expect(OwnWorldFiles(all: AppSource.root.appendingPathComponent(".github/film-box/insel")).takesPhotos, "the Mac proof sees it on the island")
    }

    /// The app's side, read in its source: asked once before the film starts, decided once per stop, and given up with the landscape.
    @Test func theFilmTakesItUp() throws {
        func code(_ path: String) throws -> String { try AppSource.code(AppSource.read(path), keepStrings: true) }
        let world = try code("App/Albumist/OwnWorld/OwnWorld.swift")
        let line = try #require(world.range(of: "ask(OwnWorldWord.thread")), asks = try #require(world.range(of: "ask(OwnWorldWord.photos"))
        let shows = try #require(world.range(of: "stage = .shows\n"))
        #expect(line.lowerBound < asks.lowerBound && asks.upperBound < shows.lowerBound && world.components(separatedBy: "OwnWorldWord.photos").count == 2)
        let film = try code("App/Albumist/OwnWorld/OwnWorld+Film.swift")
        #expect(film.contains("let soft = asked.files.takesPhotos ? OwnWorldPhotos.stops(flight, counts: fanCounts) : []"))
        #expect(film.contains("let fans = soft.union("), "the page's camera keeps the landscape in sight at the same stops as the film")
        let map = try code("App/Albumist/Map/World/Film/FilmMap.swift")
        #expect(map.contains("softStops = alone ? softly : [:]\n") && map.components(separatedBy: "softStops = ").count == 2)
        #expect(map.contains("private(set) var softStops: [Int: Bool] = [:]"), "over Apple's map no photo ends softly")
        let frame = try code("App/Albumist/Map/World/Film/FilmPlayer+Frame.swift")
        #expect(frame.contains("let softly = isBare ? nil : map.softStops[photo.stop]"))
        #expect(frame.contains("photos: pictures.fanPhotoCount(for: photo.stop), softly: softly != nil)"))
        let layer = try code("App/Albumist/Map/World/Film/FilmStopFanLayer.swift")
        #expect(layer.contains("softly: soft != nil,"))
        #expect(layer.contains("let anchor = soft == false ? (x: screen.width / 2, y: screen.height / 2) : (x: Double(rawAnchor.x), y: Double(rawAnchor.y))"))
        #expect(layer.components(separatedBy: "FilmCardLight(card: lead)").count == 3 && layer.contains(".overlay(shape.fill(.white.opacity(card.bright)))"))
    }
}
