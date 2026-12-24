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
        #expect(model.motion.aim.radius == frame.closest && model.landing == 0 && model.isAtEnd)
        model.mapChanged(isThere: true)
        _ = model.advance(by: 1.0 / 60)
        #expect(!model.isAtEnd, "the words still say that it does not go nearer")
        Self.pinch(model, to: frame.town)
        #expect(model.landing == 1 && abs(model.motion.aim.radius / frame.town - 1) < 0.01)
        Self.pinch(model, to: frame.street * 9)
        #expect(model.motion.aim.radius == frame.street && !model.isAtEnd && model.isOnGround)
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

    /// Near, each place of a trip has its photo: a tap on it opens the trip's card with that place chosen; a tap beside it asks for no
    /// country, for the map says itself what lies there.
    @Test func aTapOnAPlaceOpensItsPhotos() throws {
        let model = try Self.open(PassportFixture.earth(only: ["florenz", "rom"]), calm: false), frame = model.motion.frame
        let trip = try #require(model.trips.first { $0.places.count == 2 }), other = try #require(trip.places.first { !$0.isMain })
        model.mapChanged(isThere: true)
        model.select(trip.id, radius: frame.radius(across: 120_000), at: trip.place)
        Self.rest(model)
        #expect(model.landing == 1 && model.current == trip.id && model.pins.pins.count == 2)
        let pin = try #require(model.pins.pins.first { $0.place == other.index })
        #expect(model.tap(atX: 30, y: 590) == nil && model.tapped == nil && !model.isUnfolded)
        #expect(model.tap(atX: pin.x, y: pin.y - pin.lift) == trip.id && model.chosenPlace == other.index)
        model.unfold(trip.id)
        Self.rest(model)
        #expect(model.isUnfolded && model.chosenPlace == other.index)
        // All of them again on the card, then one alone: its photo is the large one and in sight.
        for place in [nil, trip.places.first { $0.isMain }?.index, other.index] {
            model.showPlace(place)
            Self.rest(model)
            let large = try #require(model.pins.pins.first { $0.isCurrent })
            #expect(large.place == place ?? trip.places.first { $0.isMain }?.index && (place == nil || model.motion.frame.shows(large)))
        }
        // Folded up nothing is chosen.
        model.fold()
        #expect(model.chosenPlace == nil)
    }

    /// What a finger taps stays in sight: the card covers the lower half, and before, of all heights a place can stand at, more than a third
    /// took it out of sight just then (critique 24.12.2026, S1). It is the large photo now; the map keeps its size, and stands still where
    /// it can. Every height, on a large and on the smallest iPhone, whether the card says where it stands or not.
    @Test(arguments: [(402.0, 874.0, 112.0, 612.0, 415.0), (375, 667, 70, 475, 330)])
    func theTappedPlaceStaysInSight(width: Double, height: Double, top: Double, bottom: Double, card: Double) throws {
        let model = try Self.open(PassportFixture.earth(only: ["florenz"]), calm: false)
        model.layout(EarthFrame(width: width, height: height, top: top, bottom: bottom), sizes: width < 390 ? .small : .large)
        model.mapChanged(isThere: true)
        let trip = try #require(model.trips.first), other = try #require(trip.places.first { !$0.isMain }), frame = model.motion.frame
        let radius = frame.radius(across: 90_000)
        var stood = 0, moved = 0
        for foot in stride(from: top + 52, to: bottom, by: 9) {
            for x in [30, width * 0.5, width - 60] {
                model.motion.jump(to: .init(middle: other.coordinate, radius: radius))
                model.motion.turn(byX: x - width / 2, y: foot - frame.middleY)
                Self.rest(model)
                guard let pin = model.pins.pins.first(where: { $0.place == other.index }) else { continue }
                #expect(hypot(pin.x - x, pin.y - foot) < 3, "\(x) \(foot): the test looks elsewhere")
                let before = model.motion.aim
                let id = try #require(model.tap(atX: pin.x, y: pin.y - pin.lift))
                model.unfold(id)
                model.cardStands(at: card)
                Self.rest(model)
                let large = try #require(model.pins.pins.first { $0.isCurrent }, "\(x) \(foot): gone")
                #expect(large.place == other.index && model.motion.frame.shows(large) && large.y < card, "\(x) \(foot): \(large)")
                #expect(model.motion.aim.radius == before.radius)
                if model.motion.aim == before { stood += 1 } else { moved += 1 }
                model.fold()
                Self.rest(model)
            }
        }
        #expect(stood > 10 && moved > 10, "\(stood) stood, \(moved) moved")
    }

    /// Two trips to one town: a tap on their photo changes the trip instead of falling into a side street half way between them; places a
    /// little apart it brings apart (critique 24.12.2026, M2). On the map another trip's photo unfolds its card with one tap (M4).
    @Test func aTapNeverFallsIntoAStreet() throws {
        var content = PassportFixture.earth(only: ["florenz", "rom"])
        let rome = try #require(content.trips.firstIndex { $0.places.count == 1 })
        var again = content.trips[rome]
        again.id = AlbumistID("again")
        again.place.latitude += 0.0027
        again.places[0].coordinate = again.place
        content.trips.append(again)
        let model = try Self.open(content, calm: false), frame = model.motion.frame, first = content.trips[rome].id
        model.mapChanged(isThere: true)
        for wide in [2_000_000.0, 90_000] {
            model.select(first, radius: frame.radius(across: wide), at: again.place)
            Self.rest(model)
            let pin = try #require(model.pins.pins.first { $0.trips.contains(first) })
            #expect(pin.count == 2 && Set(pin.trips) == [first, again.id])
            let radius = model.motion.aim.radius
            #expect(model.tap(atX: pin.x, y: pin.y - pin.lift) == nil && model.current == again.id && !model.isUnfolded)
            Self.rest(model)
            #expect(abs(model.motion.aim.radius / radius - 1) < 0.01, "\(Int(frame.meters(model.motion.aim.radius))) m wide")
        }
        let florence = try #require(content.trips.first { $0.places.count == 2 })
        model.select(again.id, radius: frame.radius(across: 700_000), at: GeoCoordinate(latitude: 42.8, longitude: 11.9))
        Self.rest(model)
        // Florence and Siena under one photo with a „2“: nearer until they stand apart.
        let both = try #require(model.pins.pins.first { $0.trip == florence.id })
        #expect(both.trips == [florence.id])
        if both.count > 1 {
            #expect(model.tap(atX: both.x, y: both.y - both.lift) == nil && model.current == florence.id && !model.isUnfolded)
            Self.rest(model)
            #expect(model.pins.pins.count { $0.trip == florence.id } == 2)
        }
        model.select(first, radius: frame.radius(across: 420_000), at: GeoCoordinate(latitude: 42.8, longitude: 11.9))
        Self.rest(model)
        let alone = try #require(model.pins.pins.first { $0.trip == florence.id })
        #expect(alone.count == 1 || frame.radius(across: 420_000) < frame.places)
        if alone.count == 1 { #expect(model.tap(atX: alone.x, y: alone.y - alone.lift) == florence.id && model.current == florence.id) }
    }

    /// Rome under two fingers that zoom a little: the card stays Rome's (critique 24.12.2026, M1).
    @Test(arguments: [1.1, 1.3, 1.6])
    func aSmallZoomKeepsTheTrip(by zoom: Double) throws {
        let model = try Self.open(PassportFixture.earth(only: ["florenz", "rom"]), calm: false), rome = try #require(model.trips.first { $0.places.count == 1 })
        model.select(rome.id)
        Self.rest(model)
        let pin = try #require(model.pins.pins.first)
        Self.pinch(model, to: model.motion.aim.radius * zoom, at: .init(x: pin.x, y: pin.y - pin.lift))
        #expect(model.current == rome.id && model.rowTarget?.trip == rome.id)
    }

    /// Two fingers tap: a step back, to the globe and on to the whole earth (critique 24.12.2026, M10).
    @Test func twoFingersTapTheWayBack() throws {
        let model = try Self.open(PassportFixture.earth(only: ["rom"]), calm: false), trip = try #require(model.trips.first), frame = model.motion.frame
        model.mapChanged(isThere: true)
        model.select(trip.id, radius: frame.town)
        Self.rest(model)
        for step in 0..<20 where model.motion.aim.radius > frame.whole {
            let before = model.motion.aim.radius
            model.step(nearer: false)
            Self.rest(model)
            #expect(model.motion.aim.radius < before && (model.landing == 0 || model.landing == 1), "\(step)")
        }
        #expect(model.motion.aim.radius == frame.whole && model.showsAll)
        model.step(nearer: true)
        Self.rest(model)
        #expect(model.motion.aim.radius > frame.whole * 1.9)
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
