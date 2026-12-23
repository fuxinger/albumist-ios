import Foundation
import Testing
import AlbumistCore
import AlbumistMap
@testable import Albumist

/// Apple's map over the globe (E30-133, Fuchs 23.12.2026: „Mann muss viel weiter rein zoomen können“), without the map itself: when the
/// earth goes over into it, what a tap means there, and that it is gone with its switch. Whether both pictures lie on each other is
/// `EarthLandingTests` on Linux and, with Apple's real map, `EarthMapProofTests`.
extension EarthModelTests {
    /// Zooms with two fingers at `point` until the earth is `radius` large, in small steps as fingers do.
    static func pinch(_ model: EarthModel, to radius: Double, at point: EarthView.Point = .init(x: 201, y: 362)) {
        let from = model.motion.aim.radius
        model.touched()
        model.gripped(at: point)
        for step in 1...30 {
            model.held(at: point, scale: pow(radius / from, Double(step) / 30), rotation: 0)
            _ = model.advance(by: 1.0 / 60)
        }
        model.endGrip()
        rest(model)
    }

    /// Only with the map drawn it goes nearer than before; then down to a street and back, and the switch takes the map away at once.
    @Test(arguments: [true, false])
    func theMapComesOverTheEarthOnlyOnceItIsThere(calm: Bool) throws {
        let model = try Self.open(PassportFixture.earth(only: ["florenz"]), calm: calm), frame = model.motion.frame
        model.select(try #require(model.trips.first).id)
        Self.rest(model)
        Self.pinch(model, to: frame.town)
        #expect(model.motion.aim.radius == frame.closest && model.landing == 0 && model.isClosest)
        model.mapChanged(isThere: true)
        _ = model.advance(by: 1.0 / 60)
        #expect(!model.isClosest, "the button still asks to open the map")
        Self.pinch(model, to: frame.town)
        #expect(model.landing == 1 && abs(model.motion.aim.radius / frame.town - 1) < 0.01)
        Self.pinch(model, to: frame.street * 9)
        #expect(model.motion.aim.radius == frame.street && model.isClosest == false && model.isOnGround)
        // Offline on the way the map stays until the earth is back, and does not come again.
        model.mapChanged(isThere: false)
        _ = model.advance(by: 1.0 / 60)
        #expect(model.landing == 1)
        Self.pinch(model, to: frame.near)
        #expect(model.landing == 0 && model.motion.nearest == frame.closest)
        // „Orte online genauer bestimmen“ off: the earth stands there in the same moment.
        model.mapChanged(isThere: true)
        Self.pinch(model, to: frame.town)
        #expect(model.landing == 1)
        model.mapChanged(isThere: false, atOnce: true)
        _ = model.advance(by: 1.0 / 60)
        #expect(model.landing == 0)
        Self.rest(model)
        #expect(model.motion.aim.radius <= frame.closest)
    }

    /// Near, each place of a trip has its photo: a tap on it opens the trip's card with that place chosen and leaves the map where it is;
    /// a tap beside it asks for no country, for the map says itself what lies there.
    @Test func aTapOnAPlaceOpensItsPhotos() throws {
        let model = try Self.open(PassportFixture.earth(only: ["florenz", "rom"]), calm: false), frame = model.motion.frame
        let trip = try #require(model.trips.first { $0.places.count == 2 }), other = try #require(trip.places.first { !$0.isMain })
        model.mapChanged(isThere: true)
        model.select(trip.id, radius: frame.radius(across: 120_000), at: trip.place)
        Self.rest(model)
        #expect(model.landing == 1 && model.current == trip.id && model.pins.pins.count == 2)
        let pin = try #require(model.pins.pins.first { $0.place == other.index }), before = model.motion.aim
        #expect(model.tap(atX: 30, y: 590) == nil && model.tapped == nil && !model.isUnfolded)
        #expect(model.tap(atX: pin.x, y: pin.y - pin.lift) == trip.id && model.chosenPlace == other.index)
        model.unfold(trip.id)
        Self.rest(model)
        #expect(model.isUnfolded && model.chosenPlace == other.index && model.motion.aim.radius == before.radius)
        #expect(GeoMath.distance(model.motion.aim.middle, before.middle) < 1)
        // Another trip's photo changes the card, and folded up nothing is chosen.
        model.fold()
        #expect(model.chosenPlace == nil)
    }

    /// The map gets ready under an earth that was just turned: it stays as the fingers left it.
    @Test func aTurnedEarthDoesNotTurnBackByItself() throws {
        let model = try Self.open(PassportFixture.earth(only: ["rom"]), calm: false), point = EarthView.Point(x: 201, y: 362)
        model.select(try #require(model.trips.first).id)
        Self.rest(model)
        model.gripped(at: point)
        model.held(at: point, scale: 1, rotation: -1)
        model.endGrip()
        Self.rest(model)
        let heading = model.motion.aim.heading
        #expect(heading > 30)
        model.mapChanged(isThere: true)
        Self.rest(model)
        #expect(model.motion.aim.heading == heading && model.heading == heading)
        Self.pinch(model, to: model.motion.frame.landed * 1.2)
        #expect(model.landing == 1 && model.motion.aim.heading == 0)
    }

    /// The story, the whole earth and a year lead back out of the map.
    @Test func everythingLargeLeadsBackToTheEarth() throws {
        let model = try Self.open(PassportFixture.earth(), calm: false), frame = model.motion.frame
        model.mapChanged(isThere: true)
        for way in 0..<3 {
            model.select(try #require(model.trips.first).id, radius: frame.town)
            Self.rest(model)
            #expect(model.landing == 1, "\(way)")
            switch way {
            case 0: model.showWhole()
            case 1: model.choose(year: 2024)
            default: model.tellStory()
            }
            if way == 2 {
                for _ in 0..<240 where model.landing > 0 { _ = model.advance(by: 1.0 / 60) }
                #expect(model.telling != nil)
                model.skip()
            }
            Self.rest(model)
            #expect(model.landing == 0, "\(way)")
            model.choose(year: nil)
            Self.rest(model)
        }
    }
}
