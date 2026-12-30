import Foundation
import Testing
import AlbumistTestSupport
@testable import AlbumistCore
@testable import AlbumistMap
@testable import AlbumistOwnWorld

/// The film's line drawn by the landscape's page itself (`OwnWorldThread`, Fuchs 29.12.2026): it lies on the film's roads and comes along with the
/// film's own line, moment by moment, and never both show.
struct OwnWorldThreadTests {
    /// Winding roads, as a landscape brings them.
    static let roads = zip(OwnWorldTrip.sample.places, OwnWorldTrip.sample.places.dropFirst()).map { from, to in
        (0...240).map { step -> GeoCoordinate in
            let along = Double(step) / 240, north = to.at[0] - from.at[0], east = to.at[1] - from.at[1], aside = 0.06 * sin(along * 6 * .pi)
            return GeoCoordinate(latitude: from.at[0] + north * along - east * aside, longitude: from.at[1] + east * along + north * aside)
        }
    }

    static func flight() -> TripFlight {
        let trip = OwnWorldTrip.sample, direction = trip.direction
        return TripFlight(stops: trip.stops, home: nil, lens: OwnWorldTrackTests.lens, bloom: FilmDirection.bloom, opening: .album, ending: .album,
                          legLines: true, highlight: direction.highlight, lineupPhotos: true, ride: true, passing: direction.passing, combined: true,
                          beginning: FilmDirection.beginning, roads: roads, edition: .journey)
    }

    @Test func itLiesOnTheRoadsOfTheFilm() throws {
        let flight = Self.flight(), thread = OwnWorldThread(flight)
        #expect(thread.halte.count == flight.stops.count && thread.wege.count == flight.route.legs.count)
        #expect(flight.route.legs.contains { $0.road != nil } && flight.route.legs.contains { $0.road == nil }, "one with a road and one too short for it")
        for (leg, way) in zip(flight.route.legs, thread.wege) {
            let points = way.map { GeoCoordinate(latitude: $0[0], longitude: $0[1]) }
            for (index, point) in points.enumerated() {
                // The page takes the points as evenly spaced: the line's share of the way is a share of them.
                #expect(GeoMath.distance(point, leg.point(along: Double(index) / Double(points.count - 1))) < 0.1)
            }
            // Between two of them it cuts no bend anybody could see.
            for (index, pair) in zip(points, points.dropFirst()).enumerated() {
                let middle = GeoCoordinate(latitude: (pair.0.latitude + pair.1.latitude) / 2, longitude: (pair.0.longitude + pair.1.longitude) / 2)
                #expect(GeoMath.distance(middle, leg.point(along: (Double(index) + 0.5) / Double(points.count - 1))) < 2)
            }
        }
    }

    /// Metres from `place` to the nearest bit of `road`, reckoned here and not by the film.
    private static func away(_ place: [Double], from road: [[Double]]) -> Double {
        let north = 111_195.0, east = north * cos(place[0] * .pi / 180)
        let points = road.map { (x: ($0[1] - place[1]) * east, y: ($0[0] - place[0]) * north) }
        return zip(points, points.dropFirst()).map { a, b in
            let x = b.x - a.x, y = b.y - a.y, length = x * x + y * y
            let share = length > 0 ? min(max(-(a.x * x + a.y * y) / length, 0), 1) : 0
            return hypot(a.x + x * share, a.y + y * share)
        }.min() ?? .infinity
    }

    /// Fuchs 29.12.2026: „die Linie hat nicht gepasst“. Held against the trip as the landscape brings it, its stops and its roads, not against
    /// what the film made of them; and a line that does not fit has to be found, or this proves nothing. Whether the page then draws it there
    /// is measured in its real pictures, which never lie in this repository (`docs/TESTFLIGHT.md`).
    @Test func aLineThatDoesNotFitIsFound() throws {
        let stops = OwnWorldTrip.sample.places.map(\.at), flight = Self.flight(), thread = OwnWorldThread(flight)
        func most(_ ways: [[[Double]]]) -> [Double] {
            ways.enumerated().map { leg, way in
                let straight = flight.route.legs[leg].road == nil
                let road = [stops[leg]] + (straight ? [] : Self.roads[leg].map { [$0.latitude, $0.longitude] }) + [stops[leg + 1]]
                let ends = max(Self.away(way[0], from: [stops[leg], stops[leg]]), Self.away(way[way.count - 1], from: [stops[leg + 1], stops[leg + 1]]))
                return max(way.map { Self.away($0, from: road) }.max() ?? .infinity, ends)
            }
        }
        #expect(thread.wege.count == stops.count - 1 && most(thread.wege).allSatisfy { $0 < 1 }, "\(most(thread.wege)) metres")
        // Planted: some ten metres aside (three points of the screen near a stop), straight from stop to stop, and the way of another leg.
        let aside = thread.wege.map { $0.map { [$0[0] + 10 / 111_195, $0[1]] } }
        #expect(most(aside).allSatisfy { $0 > 9 }, "\(most(aside)) metres")
        let direct = thread.wege.indices.map { leg in
            (0...50).map { step in zip(stops[leg], stops[leg + 1]).map { $0 + ($1 - $0) * Double(step) / 50 } }
        }
        for (leg, off) in most(direct).enumerated() where flight.route.legs[leg].road != nil { #expect(off > 20, "\(off) metres") }
        #expect(most(Array(thread.wege.dropFirst()) + thread.wege.prefix(1)).allSatisfy { $0 > 100 })
    }

    @Test func itComesAlongWithTheFilmsLine() throws {
        let flight = Self.flight(), thread = OwnWorldThread(flight), legs = flight.route.legs.count
        #expect(thread.ab == flight.start && abs(thread.ab + Double(thread.werte.count - 1) / thread.takt - flight.duration) < 1 / thread.takt)
        #expect(thread.werte.allSatisfy { $0.count == 2 * legs })
        var opened = 0
        for (index, row) in thread.werte.enumerated() {
            let frame = flight.frame(at: min(thread.ab + Double(index) / thread.takt, flight.duration))
            for leg in 0..<legs {
                if frame.lineOpacities[leg] < 0.999 {
                    opened += 1
                    #expect(row[2 * leg] == 0, "the whole route under the opening album is no flight")
                } else {
                    #expect(abs(row[2 * leg] - frame.lineTips[leg]) < 1e-5 && row[2 * leg + 1] == 1)
                }
            }
        }
        #expect(opened > 30, "the album opens with the whole route on it")
        for leg in 0..<legs {
            let shares = thread.werte.map { $0[2 * leg] }
            #expect(shares.first == 0 && shares.last == 1 && zip(shares, shares.dropFirst()).allSatisfy { $0 <= $1 }, "it only ever grows")
        }
    }

    /// What the page reads (`welt.linie`), and no more than a landscape's own files are.
    @Test func thePageCanReadIt() throws {
        let json = try #require(OwnWorldThread(Self.flight()).json)
        let read = try #require(JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any])
        #expect(Set(read.keys) == ["wege", "werte", "takt", "ab", "halte"])
        #expect(json.utf8.count < 1_000_000, "\(json.utf8.count) bytes")
        #expect(OwnWorldWord.thread.contains("JSON.parse(weg)") && OwnWorldWord.thread.contains("window.welt.linie("))
    }

    /// An older landscape without the thread keeps the film's own line.
    @Test func onlyAPageThatHasItDrawsIt() throws {
        let root = URL(fileURLWithPath: "/nowhere")
        #expect(OwnWorldFiles(root: root, names: ["index.html", "faden.js"]).drawsLine)
        #expect(!OwnWorldFiles(root: root, names: ["index.html", "welt.js", "alt/faden.js"]).drawsLine)
        #expect(OwnWorldFiles(all: AppSource.root.appendingPathComponent(".github/film-box/insel")).drawsLine, "the Mac proof sees it on the island")
        var measured = OwnWorldMeasurement(look: .wide)
        #expect(!measured.lines[0].contains("line drawn"))
        measured.drawsLine = true
        #expect(measured.lines[0].hasSuffix(", line drawn by the page"))
        measured.drawsLine = false
        #expect(measured.lines[0].hasSuffix(", line drawn by the film"))
    }

    /// Never two lines, and never none: the light line rests just as long as the page that draws its own shows.
    @Test func oneLineAtATime() throws {
        let map = try AppSource.code(AppSource.read("App/Albumist/Map/World/Film/FilmMap.swift"), keepStrings: true)
        let light = try AppSource.code(AppSource.read("App/Albumist/Map/World/Film/FilmMap+Light.swift"), keepStrings: true)
        #expect(map.contains("func standsAlone(_ alone: Bool, withLine: Bool = false, softly: [Int: Bool] = [:], exactly: Set<Int> = []) {\n"
            + "        groundDrawsLine = alone && withLine\n"))
        #expect(map.components(separatedBy: "groundDrawsLine = ").count == 3, "its start and the one place that changes it")
        let rests = try #require(light.range(of: "guard !groundDrawsLine else { return light.clearIfHidden() }"))
        let sky = try #require(light.range(of: "atmosphere.update(")), line = try #require(light.range(of: "light.show("))
        #expect(sky.lowerBound < rests.lowerBound && rests.lowerBound < line.lowerBound, "the sky's light stays")
        let film = try AppSource.code(AppSource.read("App/Albumist/OwnWorld/OwnWorld+Film.swift"), keepStrings: true)
        #expect(film.contains("map.standsAlone(true, withLine: own.drawsLine, softly: own.softStops, exactly: own.exactStops)"))
        #expect(film.components(separatedBy: "map.standsAlone(false)").count == 3)
    }

    /// The film's marks lie over every mountain (Fuchs 29.12.2026: „Der Zielpunkt war auch immer Random auf der Karte“): where the ground draws the
    /// line no dot shows, and a photo only as it goes back into its place and again as the light runs along the whole trip.
    @Test func noDotWhereTheGroundDrawsTheLine() throws {
        let flight = Self.flight(), run = try #require(flight.runTime)
        for (index, visit) in flight.visits.enumerated() {
            for step in 0...Int(visit.closed * 20) where Double(step) / 20 < visit.closed {
                #expect(flight.markOnDrawnLine(index, at: Double(step) / 20) == 0, "nothing before the photo is back in its place")
            }
            #expect(flight.markOnDrawnLine(index, at: visit.closed) == 1, "the photo does not vanish at once")
            #expect(flight.markOnDrawnLine(index, at: run.lowerBound) == 1 && flight.markOnDrawnLine(index, at: flight.duration) == 1)
            let gone = visit.closed + TripFlight.markFade, back = run.lowerBound - TripFlight.markFade
            if gone < back {
                #expect(flight.markOnDrawnLine(index, at: gone) == 0 && flight.markOnDrawnLine(index, at: (gone + back) / 2) == 0)
                #expect(flight.markOnDrawnLine(index, at: back) == 0)
            }
        }
        #expect(flight.markOnDrawnLine(flight.stops.count, at: 5) == 0)
        let marks = try AppSource.code(AppSource.read("App/Albumist/Map/World/Film/FilmGroundMarks.swift"), keepStrings: true)
        #expect(marks.contains("pictures.round[index] == nil ? 0 : flight.markOnDrawnLine(index, softly: softly, at: time)\n"))
        #expect(marks.contains("let opacity = groundDrawsLine ? onLine : markers[index].opacity"))
        let map = try AppSource.code(AppSource.read("App/Albumist/Map/World/Film/FilmMap.swift"), keepStrings: true)
        #expect(map.contains("guard editorialFinale.keepsMapVisible, !groundDrawsLine,"), "no dots among the lights at the end")
        let fan = try AppSource.code(AppSource.read("App/Albumist/Map/World/Film/FilmStopFanLayer.swift"), keepStrings: true)
        #expect(fan.contains("if state.anchorOpacity > 0.01, !player.map.groundDrawsLine {"), "nor the pin under an open fan")
    }
}
