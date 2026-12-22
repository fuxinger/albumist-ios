import Foundation
import Testing
@testable import AlbumistCore
@testable import AlbumistMap

/// What lies over the pictures of a flight's ground (`FilmGroundLook`), and when it shows (`FilmGroundVeil.lifted`).
@Suite("Trip film: the veil goes and comes back softly, in all the pictures alike")
struct FilmGroundLookTests {
    static let shots = FilmGroundToneTests.shots, flights = FilmGroundTone.flights(shots)

    /// Every picture's right half under a veil.
    static let veil = FilmGroundVeil.Layer(columns: 2, rows: 1, values: [255, 255, 255, 255, 204, 204, 204, 255])
    static func small(_ index: Int) -> FilmGroundTone.Small {
        var small = FilmGroundToneTests.small(index, by: .zero)
        for tile in small.colors.indices where tile % 24 >= 12 { small.colors[tile] = 1 - (1 - small.colors[tile]) * 0.8 }
        return small
    }

    @Test("At both ends of a flight the pictures look like Apple's own map, in the middle the veil is gone, and it never jumps")
    func lifted() throws {
        var cover = FilmGroundCover(shots: Self.shots, lens: AppleMap.pro)
        for flight in Self.flights {
            let first = Self.shots[flight.lowerBound], last = Self.shots[flight.upperBound - 1]
            func lifted(_ time: Double) -> Double { FilmGroundVeil.lifted(Self.shots, flight: flight, at: time) }
            #expect(lifted(first.fadesFrom) == 0 && lifted(first.fadesFrom + FilmGroundCover.fade) < 1e-9 && lifted(last.flies) == 0)
            #expect(lifted(last.until + 1) == 0)
            if last.flies - first.fadesFrom > 3 { #expect(lifted((first.fadesFrom + last.flies) / 2) > 0.99) }
            var before = 0.0
            for time in stride(from: first.fadesFrom, through: last.flies + 0.5, by: 1.0 / 60) {
                let now = lifted(time)
                #expect(abs(now - before) < 0.025, "\(flight) \(time)")
                #expect(cover.lifted(at: time) == now || time < first.from)
                before = now
            }
        }
        #expect(cover.layers(at: -1, camera: Self.shots[0].camera, drawn: true, ready: []).isEmpty && cover.lifted(at: -1) == 0)
        #expect(FilmGroundCover(shots: [], lens: AppleMap.pro).lifted(at: 3) == 0)
    }

    @Test("Without its veil a picture is burnt where it had one, and its neighbours are still of one tone")
    func looks() throws {
        let flight = try #require(Self.flights.first { flight in flight.allSatisfy { Self.shots[$0].camera.distance < 60_000 } })
        let small = Dictionary(uniqueKeysWithValues: flight.map { ($0, Self.small($0)) })
        let veils = Dictionary(uniqueKeysWithValues: flight.map { ($0, Self.veil) })
        let looks = FilmGroundLook.looks(Self.shots, flight: flight, small: small, veils: veils)
        #expect(looks.count == flight.count)
        for (index, look) in zip(flight, looks) {
            #expect(look.veiled != look.clear)
            let burn = try #require(look.clear.burn), dodge = max(look.clear.dodge.x, look.clear.dodge.y, look.clear.dodge.z)
            #expect(burn.burn(x: 0.75, y: 0.5).max() < 0.86 && dodge < 0.1, "\(index) \(look.clear)")
        }
        // The first and the last go over into Apple's own map.
        #expect(looks.first?.veiled == FilmGroundLook.none)
        #expect(looks.first?.clear == FilmGroundLook(burn: Self.veil))
    }

    @Test("A picture that comes only after its flight is worked out loses its veil like the others; worked out anew, all are as if it had come in time")
    func late() throws {
        let flight = try #require(Self.flights.first { flight in flight.count > 4 && flight.allSatisfy { Self.shots[$0].camera.distance < 60_000 } })
        let small = Dictionary(uniqueKeysWithValues: flight.map { ($0, Self.small($0)) }), late = flight.lowerBound + 2
        let veils = Dictionary(uniqueKeysWithValues: flight.map { ($0, Self.veil) })
        var looks = FilmGroundLooks()
        let first = looks.look(flight.lowerBound, of: Self.shots, small: small.filter { $0.key != late }, veils: veils.filter { $0.key != late })
        #expect(first.veiled.isNone && first.clear == FilmGroundLook(burn: Self.veil))
        for _ in 0..<2 {
            let came = looks.look(late, of: Self.shots, small: small, veils: veils)
            #expect(came.veiled.isNone && came.clear == FilmGroundLook(burn: Self.veil))
        }
        var anew = FilmGroundLooks()
        for (index, look) in zip(flight, FilmGroundLook.looks(Self.shots, flight: flight, small: small, veils: veils)) {
            #expect(anew.look(index, of: Self.shots, small: small, veils: veils) == look, "\(index)")
        }
        #expect(anew.look(Self.shots.count, of: Self.shots, small: small, veils: veils) == (.none, .none))
    }

    @Test("Without a veil, or from very far away, both kinds are the same, and nothing is kept twice")
    func alike() throws {
        let flight = try #require(Self.flights.first), small = Dictionary(uniqueKeysWithValues: flight.map { ($0, Self.small($0)) })
        for look in FilmGroundLook.looks(Self.shots, flight: flight, small: small, veils: [:]) { #expect(look.veiled == look.clear) }
        #expect(FilmGroundVeil.strength(at: 5_000) == 1 && FilmGroundVeil.strength(at: 60_000) == 1)
        #expect(FilmGroundVeil.strength(at: 150_000) == 0 && FilmGroundVeil.strength(at: 9_000_000) == 0)
        #expect((0.3...0.7).contains(FilmGroundVeil.strength(at: 95_000)))
        #expect(Self.veil.laid(0) == nil && Self.veil.laid(1) == Self.veil && Self.veil.laid(0.5)?.values == [255, 255, 255, 255, 230, 230, 230, 255])
        let half = Self.veil.burnt(SIMD3(1, 0.5, 1))
        #expect(half.values == [255, 128, 255, 255, 204, 102, 204, 255])
        // Pictures that never came leave the others as Apple took them.
        #expect(FilmGroundLook.looks(Self.shots, flight: flight, small: [:], veils: [:]).allSatisfy { $0.veiled.isNone && $0.clear.isNone })
    }
}
