import Foundation
import Testing
import AlbumistCore
import AlbumistMap
import AlbumistWorldMap
@testable import Albumist

/// The globe between the fingers and the picture (E30-111): Reduce Motion, a new analysis while it is open, and what must be there before
/// a button shows. How the earth moves is `EarthTests` on Linux, how it looks `EarthPictureTests`.
@MainActor
@Suite("The globe's earth moves and rests", .serialized)
struct EarthModelTests {
    static let frame = EarthFrame(width: 402, height: 874, top: 112, bottom: 612)

    /// A memory of its own, empty at first.
    static func seen(samples: @escaping @MainActor () -> Bool = { false }) throws -> EarthSeen {
        let name = "EarthModelTests", defaults = try #require(UserDefaults(suiteName: name))
        defaults.removePersistentDomain(forName: name)
        return EarthSeen(defaults: defaults, hasSamples: samples)
    }

    static func geography(_ content: EarthContent) throws -> EarthGeography {
        EarthGeography.make(map: try WorldMapResource.load(), story: content.story)
    }

    /// The globe over `content`, its pictures loaded and all its colours there.
    static func open(_ content: EarthContent, calm: Bool) throws -> EarthModel {
        let model = EarthModel(seen: try seen(), reducesMotion: { calm })
        model.layout(frame, sizes: .large)
        model.show(content, geography: nil)
        model.show(content, geography: try geography(content))
        model.ready(milliseconds: 1, megabytes: 1)
        rest(model)
        return model
    }

    /// Moves the earth on until nothing moves, a minute at most; whether it came to rest.
    @discardableResult
    static func rest(_ model: EarthModel) -> Bool {
        (0..<3_600).contains { _ in !model.advance(by: 1.0 / 60) }
    }

    /// The pictures in which the earth moved, until it rests and no fade runs.
    static func moves(_ model: EarthModel) async throws -> Int {
        var moves = 0
        for _ in 0..<400 {
            let aim = model.motion.aim, wasFaded = model.isFaded
            let more = model.advance(by: 1.0 / 60)
            // Behind the fade it may stand elsewhere at once, in sight never.
            if model.motion.isMoving || (aim != model.motion.aim && !wasFaded) { moves += 1 }
            if !more, !model.isFaded { break }
            try await Task.sleep(for: .milliseconds(5))
        }
        return moves
    }

    /// Reduce Motion (second check, M5): cards, a chosen trip, a year, the whole earth, two taps, a push and two fingers never make the
    /// earth fly; without it each of them does.
    @Test(arguments: [true, false])
    func withReduceMotionTheEarthNeverFlies(calm: Bool) async throws {
        let content = PassportFixture.earth(), model = try Self.open(content, calm: calm)
        let far = try #require(content.trips.first { $0.mainCountry == "JP" })
        var moved: [String: Int] = [:]
        func note(_ what: String) async throws { moved[what] = try await Self.moves(model) }
        model.select(far.id)
        try await note("trip")
        #expect(model.current == far.id && model.showsPhotos)
        model.choose(year: 2024)
        try await note("year")
        model.choose(year: nil)
        try await note("all years")
        model.showWhole()
        try await note("whole earth")
        #expect(model.showsAll)
        model.doubleTap(atX: 201, y: 362)
        try await note("two taps")
        model.letGo(x: 1_500, y: 0)
        try await note("push")
        model.gripped(at: .init(x: 201, y: 362))
        model.held(at: .init(x: 201, y: 362), scale: 0.01, rotation: 1)
        model.endGrip()
        try await note("two fingers")
        #expect(model.motion.aim.radius >= model.motion.frame.whole && model.heading < -30)
        model.north()
        try await note("compass")
        #expect(model.heading == 0)
        if calm {
            #expect(moved.values.allSatisfy { $0 == 0 }, "moved with Reduce Motion: \(moved)")
        } else {
            for what in ["trip", "whole earth", "two taps", "push", "two fingers", "compass"] { #expect(moved[what, default: 0] > 3, "\(what) stood still") }
        }
    }

    /// The card in the middle unfolds upwards and folds up again (E30-133): the earth stands above it with the trip's photo in sight, the
    /// photos on it change the trip, and a tap beside them folds the card up. With Reduce Motion the earth fades there.
    @Test(arguments: [true, false])
    func theCardUnfoldsUnderTheEarth(calm: Bool) async throws {
        let content = PassportFixture.earth(only: ["wien", "rom"]), model = try Self.open(content, calm: calm)
        let first = try #require(model.trips.first), second = try #require(model.trips.last), whole = model.motion.frame
        model.unfold(first.id)
        #expect(model.isUnfolded && model.current == first.id)
        let moves = try await Self.moves(model)
        #expect(calm ? moves == 0 : moves > 10)
        #expect(model.motion.frame == whole.unfolded() && model.pins.pins.first?.trip == first.id)
        let photo = try #require(model.pins.pins.first)
        #expect(photo.y - photo.lift - photo.side / 2 > whole.top && photo.y < whole.height / 2)
        // Pulled along, the earth leaves the card its trip; a photo on it shows the other one's.
        model.turned(byX: 0, y: 1)
        model.letGo(x: 0, y: 0)
        #expect(model.current == first.id && model.isUnfolded)
        let other = try #require(model.pins.pins.first { $0.trips.contains(second.id) })
        if other.trip == second.id {
            #expect(model.tap(atX: other.x, y: other.y - other.lift) == nil && model.current == second.id && model.isUnfolded)
            _ = try await Self.moves(model)
        }
        // A larger text while it is unfolded: its room stays above the card.
        model.layout(EarthFrame(width: 402, height: 874, top: 112, bottom: 580), sizes: .large)
        #expect(model.motion.frame.bottom == 415)
        // The card says where it really stands, once; pulled along by a finger it does not take the earth with it.
        model.cardStands(at: 90)
        model.cardStands(at: 421)
        model.cardStands(at: 380)
        _ = try await Self.moves(model)
        #expect(model.motion.frame.bottom == 421)
        #expect(model.tap(atX: 30, y: 420) == nil && !model.isUnfolded && model.tapped == nil)
        _ = try await Self.moves(model)
        #expect(model.motion.frame.bottom == 580)
        model.unfold(first.id)
        _ = try await Self.moves(model)
        #expect(model.motion.frame.bottom == 421, "the next one opens as the last one stood")
        model.fold()
        _ = try await Self.moves(model)
    }

    /// An analysis takes the trip away whose card is unfolded: the card goes with it.
    @Test func anUnfoldedCardGoesWithItsTrip() throws {
        let model = try Self.open(PassportFixture.earth(only: ["wien", "rom"]), calm: false), after = PassportFixture.earth(only: ["wien"])
        let gone = try #require(model.trips.first { trip in !after.trips.contains { $0.id == trip.id } })
        model.unfold(gone.id)
        #expect(model.isUnfolded)
        model.show(after, geography: nil)
        #expect(!model.isUnfolded && model.current == after.trips.first?.id && Self.rest(model))
        model.unfold(gone.id)
        #expect(!model.isUnfolded, "a card of a trip that is gone")
    }

    /// Two fingers turn and zoom at once (E30-133), the finger that stays pulls the earth on, and a story begins with north up.
    @Test func twoFingersHoldTheEarthUntilOneGoes() throws {
        let model = try Self.open(PassportFixture.earth(), calm: false), between = EarthView.Point(x: 170, y: 380)
        let under = try #require(model.view.place(at: between))
        model.touched()
        model.gripped(at: between)
        model.held(at: .init(x: 190, y: 360), scale: 1.5, rotation: -0.8)
        #expect(model.view.point(of: under).point.distance(to: .init(x: 190, y: 360)) < 0.5)
        // The pan of the same two fingers does not pull a second time.
        let held = model.motion.aim
        model.turned(byX: 30, y: 30)
        #expect(model.motion.aim == held && held.heading > 30)
        model.endGrip()
        model.turned(byX: 30, y: 30)
        #expect(model.motion.aim.middle != held.middle && model.motion.aim.heading == held.heading)
        // A new layout (a larger text) leaves it turned.
        model.layout(EarthFrame(width: 402, height: 874, top: 112, bottom: 580), sizes: .large)
        #expect(model.motion.aim.heading == held.heading)
        model.tellStory()
        _ = model.advance(by: 1.0 / 60)
        #expect(model.telling != nil && model.heading == 0, "a compass over the story")
        model.skip()
        Self.rest(model)
        #expect(model.motion.aim.heading == 0)
    }

    @Test func withReduceMotionTheStoryFadesFromCountryToCountry() async throws {
        let content = PassportFixture.earth(only: ["wien", "rom", "paris"]), model = try Self.open(content, calm: true)
        model.tellStory()
        #expect(model.telling != nil)
        var flew = 0
        for _ in 0..<4_000 where model.telling != nil {
            _ = model.advance(by: 1.0 / 30)
            if model.motion.isMoving { flew += 1 }
            try await Task.sleep(for: .milliseconds(1))
        }
        #expect(model.telling == nil && flew == 0 && model.colours.codes == content.coloured(year: nil))
    }

    /// An analysis ends while the globe is open (S1, K1): the new country has its colour, its shape (a tap finds it, a small one gets its
    /// dot) and its card, and the earth stays where it is.
    @Test func aNewCountryComesWhileTheGlobeIsOpen() throws {
        let before = PassportFixture.earth(only: ["wien", "rom"]), after = PassportFixture.earth(only: ["wien", "rom", "island"])
        let model = try Self.open(before, calm: false), aim = model.motion.aim
        #expect(model.halfWidths["IS"] == nil && !model.colours.codes.contains("IS"))
        model.show(after, geography: nil)
        model.show(after, geography: try Self.geography(after))
        #expect(model.halfWidths["IS"] != nil && model.reaches["IS"] != nil && model.colours.codes.contains("IS"))
        #expect(model.trips.count == 3 && model.motion.aim == aim && Self.rest(model))
        // Only its shapes came again: nothing starts anew.
        let colours = model.colours
        model.show(after, geography: try Self.geography(after))
        #expect(model.colours == colours && !model.advance(by: 1.0 / 60))
    }

    /// The first trip after an empty globe: the earth turns to it, its card is the current one.
    @Test func theFirstTripAfterAnEmptyGlobeOpensOverIt() throws {
        let content = PassportFixture.earth(only: ["kyoto"]), model = try Self.open(EarthContent(), calm: false)
        #expect(model.current == nil && model.colours.codes.isEmpty)
        model.show(content, geography: try Self.geography(content))
        let place = try #require(content.trips.first).place
        #expect(model.current == content.trips.first?.id && model.view.point(of: place).front > 0.5)
        #expect(Self.rest(model) && model.colours.codes == content.coloured(year: nil))
    }

    /// „2011 bis heute“ shows once a tap on it does something (K4): the pictures and the shapes are there.
    @Test func theStoryWaitsForTheEarth() throws {
        let content = PassportFixture.earth(), model = EarthModel(seen: try Self.seen(), reducesMotion: { false })
        model.layout(Self.frame, sizes: .large)
        model.show(content, geography: nil)
        #expect(!model.canTell)
        model.ready(milliseconds: 1, megabytes: 1)
        #expect(!model.canTell, "without the shapes")
        model.show(content, geography: try Self.geography(content))
        #expect(model.canTell)
        // Told while the first colours still run, it shows them all; they do not come by themselves again the next time.
        model.tellStory()
        model.skip()
        #expect(model.seen.codes == Set(content.story.visits.map(\.code)) && Self.rest(model))
    }

    /// Without the pictures the cards stay and nothing stands in an empty sky (K5).
    @Test func withoutThePicturesNoPhotoStandsInTheSky() throws {
        let model = try Self.open(PassportFixture.earth(only: ["wien", "rom"]), calm: false)
        model.select(try #require(model.trips.first).id)
        Self.rest(model)
        #expect(!model.pins.pins.isEmpty)
        model.failed("test")
        #expect(model.pins.pins.isEmpty && model.dots.isEmpty && !model.canTell && model.trips.count == 2)
    }

    /// The sample photos' countries are not the user's (K3).
    @Test func theSamplePhotosHaveAMemoryOfTheirOwn() throws {
        var hasSamples = true
        let seen = try Self.seen { hasSamples }
        seen.add(["IT", "FR"])
        hasSamples = false
        #expect(seen.codes.isEmpty)
        seen.add(["IS"])
        #expect(seen.codes == ["IS"])
        hasSamples = true
        #expect(seen.codes == ["FR", "IT"])
    }
}
