import Foundation
import Testing
@testable import AlbumistMap

/// The report's lines about the trip film's memory (`FilmMemoryMeasurement`).
struct FilmMemoryTests {
    private static func reading(_ whole: Int, _ graphics: Int? = nil, left: Int? = nil) -> FilmMemoryMeasurement.Reading {
        .init(whole: whole, graphics: graphics, left: left)
    }

    @Test("The report tells the film's memory from before it until its end, stop by stop, and what the app held at the most")
    func lines() throws {
        var memory = FilmMemoryMeasurement()
        memory.opened(Self.reading(610, 240, left: 5_400))
        memory.note(Self.reading(900, 300, left: 5_100), at: .album) { [.waiting: 20] }
        memory.note(Self.reading(950, 320, left: 5_050), at: .film(.intro, stop: 0)) { [.waiting: 44] }
        memory.note(Self.reading(1_200, 500, left: 4_800), at: .film(.flight, stop: 0)) {
            [.waiting: 60, .unpacked: 120, .photos: 90, .layers: 30, .globe: 174]
        }
        memory.note(Self.reading(1_100, 480, left: 4_900), at: .film(.photo, stop: 0)) { [:] }
        memory.note(Self.reading(1_050, 470), at: .film(.flight, stop: 1)) { [:] }
        memory.note(Self.reading(1_080, 470), at: .film(.ending, stop: 2)) { [:] }
        memory.note(Self.reading(1_010, 400, left: 5_000), at: .goodbye) { [:] }
        #expect(memory.lines == [
            "map film memory: before 610 MB, as it set off 950, after its stops 1050 1080, at the end 1010; at most 1200 (flight 1); "
                + "iOS left at least 4800; graphics before 240, at most 500",
            "map film memory at its most: ground pictures waiting 60, unpacked 120, photos 90, photo layers 30, globe 174, the rest 726 MB",
        ])
        #expect(try JSONDecoder().decode(FilmMemoryMeasurement.self, from: JSONEncoder().encode(memory)) == memory)
    }

    @Test("What is held is summed up only at a new most")
    func asksOnlyAtTheMost() {
        var memory = FilmMemoryMeasurement(), asked = 0
        for whole in [500, 480, 500, 501, 300] {
            memory.note(Self.reading(whole), at: .film(.flight, stop: 0)) {
                asked += 1
                return [.photos: asked]
            }
        }
        #expect(asked == 2 && memory.most == 501 && memory.owners == ["photos": 2])
    }

    @Test("An iPhone that says nothing, a film without a frame and damaged numbers give lines all the same")
    func nothing() throws {
        #expect(FilmMemoryMeasurement().lines == [
            "map film memory: before - MB, as it set off -, after its stops -, at the end -; at most 0 (-); iOS left at least -; graphics before -, "
                + "at most -",
            "map film memory at its most: ground pictures waiting -, unpacked -, photos -, photo layers -, globe -, the rest 0 MB",
        ])
        var memory = FilmMemoryMeasurement()
        memory.most = .min
        memory.owners = ["photos": .max, "globe": .max, "layers": .min]
        #expect(memory.lines.last?.hasSuffix("the rest 0 MB") == true)
        memory.most = .max
        #expect(memory.lines.last?.hasSuffix("the rest 0 MB") == true)
    }

    @Test("A film of very many stops keeps its line short, and a stop the film skipped does not shift the others")
    func manyStops() {
        var memory = FilmMemoryMeasurement()
        for stop in 0..<60 { memory.note(Self.reading(1_000 + stop), at: .film(.flight, stop: stop)) { [:] } }
        #expect(memory.stops.count == FilmMemoryMeasurement.mostStops && memory.stops.first == 1_001)
        var skipped = FilmMemoryMeasurement()
        skipped.note(Self.reading(700), at: .film(.photo, stop: 0)) { [:] }
        skipped.note(Self.reading(900), at: .film(.photo, stop: 2)) { [:] }
        #expect(skipped.stops == [900, 900])
    }

    /// Findings Z549: the album's line was missing in every report since build 110, as the field was not saved with the film.
    @Test("Every number the film measures is saved with it, but the ones it only counts with")
    func everyFieldIsStored() {
        let fields = Set(Mirror(reflecting: FilmMeasurement(stops: 3, calm: false, length: 60)).children.compactMap(\.label))
        let saved = Set(FilmMeasurement.CodingKeys.allCases.map(\.rawValue))
        #expect(fields.subtracting(saved) == ["lastFrame", "lastMapFrame", "loadingStretch", "drawingStretch", "lastBridge"])
        #expect(saved.isSubset(of: fields))
    }

    @Test("The waits under the album have their own number")
    func waitsUnderTheAlbum() {
        var film = FilmMeasurement(stops: 3, calm: false, length: 60)
        film.take([.init(seconds: 12, mapDrawn: true, hidden: 9.5), .init(seconds: 1, mapDrawn: true)])
        #expect(film.lines[3].contains("waits for the map 2 (13.0 s, 9.5 s under the album), shown undrawn 0"))
    }
}

/// Fuchs' iPhone, 24.12.2026: 1,187 MB with three places and 2,109 with nine, where iOS ends the app at 2,098 on an iPhone with 4 GB. What
/// the film holds itself has a firm limit now, however long the trip: the ground waits on the storage (`BytesAside`), and only so many of
/// its pictures and so many stops' photos lie in memory (40 random trips: `FilmAnywhereTests.showsItsGround`).
struct FilmMemoryLimitTests {
    @Test("With more of them near than may lie in memory, the ones that show come first, then the next ones")
    func nearestFirst() throws {
        let flight = FilmRandomTrip(seed: 4).film(), some = try #require(flight.groundShots().first)
        // Twelve that begin 0.1 s after each other and show for half a second.
        let shots = (0..<12).map { index in
            var shot = some
            (shot.fadesFrom, shot.from, shot.until, shot.flies) = (10 + Double(index) * 0.1, 10 + Double(index) * 0.1, 10.5 + Double(index) * 0.1, 40)
            return shot
        }
        for time in stride(from: 9.0, through: 13, by: 0.05) {
            let needed = FilmGroundCover.needed(shots, at: time)
            #expect(needed.count <= FilmGroundCover.mostUnpacked)
            let shown = Set(shots.indices.filter { shots[$0].from <= time && time <= shots[$0].until })
            #expect(shown.isSubset(of: needed), "at \(time)")
        }
    }
}
