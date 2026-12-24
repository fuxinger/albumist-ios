import Foundation
import Testing
import AlbumistCore
@testable import AlbumistMap

/// The globe's one turn to a new trip (A197, E30-145).
@Suite struct TileGlobeTurnTests {
    private static let germany = GeoCoordinate(latitude: 51.2, longitude: 10.4)
    /// Trips one after the other: near and far, over the date line and to the south.
    private static let trips = [(41.9, 12.5), (46.5, 12), (64.1, -21.9), (35.0, 135.8), (-41.3, 174.8), (40.7, -74.0), (-33.9, 18.4), (47.5, 9.7)]
        .map { GeoCoordinate(latitude: $0.0, longitude: $0.1) }
    /// Each as the new one after the one before.
    private static let turns = zip(trips, trips.dropFirst()).map { before, new in
        (before: TileGlobe(home: germany, trips: [before]), new: TileGlobe(home: germany, trips: [new, before]))
    }
    private static let steps = (0...132).map { Double($0) / 132 }

    @Test func itBeginsAsBeforeAndEndsAtTheNewTrip() {
        for (before, new) in Self.turns {
            for wide in [false, true] {
                #expect(new.middle(turning: 0, from: before) == before.middle && new.middle(turning: 1, from: before) == new.middle)
                let first = new.drawing(turning: 0, from: before, wide: wide), rest = before.drawing(wide: wide)
                #expect(first.opacity == 1 && first.grown == 1 && first.way == rest.way && first.foot == rest.foot && TileGlobe.isBefore(0))
                #expect(new.drawing(turning: 1, from: before, wide: wide) == new.drawing(wide: wide) && !TileGlobe.isBefore(1))
            }
        }
    }

    /// The earth turns one way and comes to rest before the photo is up; nothing jumps from one picture to the next.
    @Test func itTurnsEvenly() throws {
        for (before, new) in Self.turns {
            var last: (away: Double, drawing: TileGlobe.Drawing)?
            for step in Self.steps {
                let middle = new.middle(turning: step, from: before), away = GlobeVector(middle).angle(to: GlobeVector(new.middle))
                let drawing = new.drawing(turning: step, from: before, wide: false)
                #expect(middle.isPlausible && (0...1).contains(drawing.opacity) && (0...1).contains(drawing.grown))
                if let last {
                    #expect(away <= last.away + 1e-9, "\(step)")
                    // The one before is gone before the new one is there.
                    if let head = drawing.head, let old = last.drawing.head {
                        #expect(head.distance(to: old) < 6 && abs(drawing.grown - last.drawing.grown) < 0.12, "\(step): \(old) to \(head)")
                    } else if (drawing.head == nil) != (last.drawing.head == nil) {
                        #expect(drawing.head == nil ? last.drawing.opacity < 0.1 : drawing.grown == 0 && drawing.opacity < 0.1, "\(step)")
                    }
                }
                last = (away, drawing)
            }
            #expect(new.middle(turning: 0.75, from: before) == new.middle)
        }
    }

    /// Once, and only to a trip that was not there before.
    @Test func onlyToANewTrip() {
        let rome = AlbumistID("rom"), iceland = AlbumistID("island")
        #expect(TileGlobe.turns(from: rome, to: iceland) { _ in false })
        #expect(!TileGlobe.turns(from: rome, to: iceland) { $0 == iceland }, "the newest was taken out, the one before is there again")
        #expect(!TileGlobe.turns(from: rome, to: rome) { _ in false } && !TileGlobe.turns(from: nil, to: rome) { _ in false }
            && !TileGlobe.turns(from: rome, to: nil) { _ in false })
    }

    /// The colour of a new country only comes with the turn.
    @Test func theColourComes() {
        let colours = Self.steps.map { TileGlobe.colour(turning: $0) }
        #expect(colours.first == 0 && colours.last == 1 && zip(colours, colours.dropFirst()).allSatisfy { $0 <= $1 })
    }

    /// The photo comes up only where it stays whole on the picture.
    @Test func thePhotoComesUpOnThePicture() {
        let size = TileTable.Picture(globe: true, wide: false).size
        for (before, new) in Self.turns {
            for step in Self.steps {
                let drawing = new.drawing(turning: step, from: before, wide: false)
                guard !TileGlobe.isBefore(step), let head = drawing.head, drawing.grown > 0 else { continue }
                let room = TileGlobe.photo * drawing.grown
                #expect(head.x >= room && head.x <= size.width - room && head.y >= room && head.y <= size.height - room, "\(step): \(head)")
            }
        }
    }
}
