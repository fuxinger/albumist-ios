import Foundation
import Testing
@testable import AlbumistVoyage

/// The silk's own light (A299): „ganz leicht und mystisch leuchten“, „Das Mystische, ruhige“ (Fuchs, 2 January 2027).
@Suite("The silk's own light")
struct SilkGlowTests {
    static let size = SIMD2(402.0, 874)
    /// From far away down to the person, 800 points long.
    static let way = SilkWay(points: (0...400).map { SilkPoint(x: 200, y: 20 + Double($0) * 2, width: 1 + Double($0) * 0.05) })

    @Test("It shines faintly everywhere, and where a light runs along it much brighter, with a short head and a long tail")
    func aLightRunsAlongIt() throws {
        let calm = Self.way.shining(SilkGlow()), none = Self.way.shining(SilkGlow(much: 0))
        #expect(calm.allSatisfy { $0 == 1 } && none.allSatisfy { $0 == 0 } && SilkWay(points: []).shining(SilkGlow()).isEmpty)
        #expect(SilkGlow.calm(0) == 0.62 && SilkGlow.calm(3) == 1, "what lies in the dark shines less")
        for isForward in [true, false] {
            func bright(_ at: Double) -> [Double] { Self.way.shining(SilkGlow(runs: [.init(at: at, isForward: isForward)])) }
            let lit = bright(0.5), most = try #require(lit.indices.max { lit[$0] < lit[$1] })
            #expect(lit[most] > 3 && lit[most] < 4 && lit[isForward ? 400 : 0] < 1.01 && max(lit[0], lit[400]) < 1.35, "\(lit[most]), \(lit[0]), \(lit[400])")
            // In thicknesses of the silk the head is short and the tail is long, and the tail lies where it came from.
            let wide = lit.indices.filter { lit[$0] > 1 + SilkGlow.Run.bright / 2 }, back = most - (wide.first ?? 0), ahead = (wide.last ?? 0) - most
            #expect(isForward ? back > 2 * ahead : ahead > 2 * back, "\(back) points behind, \(ahead) ahead")
            // Fine silk is far away: the light needs longer for the same way there.
            let places = [0.25, 0.5, 0.75].compactMap { at in bright(at).indices.max { bright(at)[$0] < bright(at)[$1] } }
            #expect(places[0] < places[1] && places[1] < places[2] && places[0] - 0 < 400 - places[2], "\(places)")
        }
    }

    @Test("Its light for the photos: as much as the silk has, and none that is hidden counts as open")
    func itsLightIsAllThere() {
        let lamps = Self.way.lamps(SilkGlow(), on: Self.size), sum = lamps.reduce(0) { $0 + Double($1.near.w) }
        #expect(abs(sum - 800) < 1, "\(sum) of 800")
        #expect(lamps.count > 30 && lamps.count < 160, "\(lamps.count) lamps")
        for (one, next) in zip(lamps, lamps.dropFirst()) {
            #expect(Double(next.near.y - one.near.y) < 1.3 * Double(max(one.near.z, next.near.z)), "a gap after \(one.near.y)")
        }
        #expect(lamps.allSatisfy { $0.near.z >= 6 && $0.near.z <= 36 && $0.far.y >= 18 && $0.far.y <= 70 && $0.far.x == 0 })
        let half = SilkWay(points: Self.way.points.map { point in
            var made = point
            made.hidden = point.y < 420 ? 1 : 0
            return made
        }).lamps(SilkGlow(), on: Self.size)
        #expect(half.contains { $0.far.x == 1 && $0.far.z == 0.5 * $0.near.w } && half.contains { $0.far.x == 0 && $0.far.z == $0.near.w })
    }

    @Test("What is not there gives no light")
    func whatIsNotThereGivesNoLight() {
        let away = SilkWay(points: Self.way.points.map { SilkPoint(x: $0.x + 2_000, y: $0.y, width: $0.width) })
        let gone = SilkWay(points: Self.way.points.map { SilkPoint(x: $0.x, y: $0.y, width: $0.width, alpha: 0) })
        #expect(away.lamps(SilkGlow(), on: Self.size).isEmpty && gone.lamps(SilkGlow(), on: Self.size).isEmpty)
        #expect(Self.way.lamps(SilkGlow(much: 0), on: Self.size).isEmpty && Self.way.lamps(SilkGlow(), solid: 0, on: Self.size).isEmpty)
        #expect(SilkWay(points: [SilkPoint(x: 1, y: 1)]).lamps(SilkGlow(), on: Self.size).isEmpty)
        let part = Self.way.lamps(SilkGlow(), part: 0...100, on: Self.size).reduce(0) { $0 + Double($1.near.w) }
        #expect(abs(part - 200) < 1, "only what is drawn of it: \(part)")
    }

    @Test("A whole picture's light: the single lights first, and never more lamps than the chip is asked for")
    func aPicturesLight() {
        let silk = VoyagePicture.Thread(way: Self.way, light: SilkLight()), spark = SilkSpark(place: SIMD2(100, 200), reach: 15, strength: 0.5)
        var picture = VoyagePicture(threads: [silk], sparks: [spark, SilkSpark(place: SIMD2(0, 0), reach: 9, strength: 0)])
        let lamps = picture.lamps(on: Self.size)
        #expect(lamps.first?.near.x == 100 && lamps.count { $0.near.x == 100 } == 1 && !lamps.contains { $0.near.x == 0 })
        // Right at it its light on a photo is 2.4 times its strength, as the draft of 2 January has it.
        #expect(abs(Double(lamps[0].near.w / lamps[0].near.z) / 2 - 1.2) < 1e-4)
        picture.threads = Array(repeating: silk, count: 40)
        #expect(picture.lamps(on: Self.size).count == SilkLamp.most)
        #expect(VoyagePicture().lamps(on: Self.size).isEmpty)
    }
}

/// The light in the first opening: in the full stop, back along the silk, and in every photo from its depth to the person.
@Suite("The light in the first opening")
struct VoyageFilmGlowTests {
    private static let film = VoyageFilmTests.moving
    private static let stage = VoyageFilmTests.stage

    private static func dark(_ time: Double) -> VoyagePicture {
        VoyageFilm(on: stage).dark(.init(time: time, stop: VoyageFilmTests.stop))
    }

    /// Where the brightest place of a thread is, in points of the screen; nil: no light runs along it.
    private static func bright(_ thread: VoyagePicture.Thread) -> SilkPoint? {
        let shining = thread.way.shining(thread.glow)
        return shining.indices.max { shining[$0] < shining[$1] }.flatMap { shining[$0] > 2 ? thread.way.points[$0] : nil }
    }

    /// „Evtl kann der Punkt dann einmal hell aufleuchten“ (Fuchs, 2 January 2027).
    @Test("The full stop lights up once as the silk touches it, and glows on")
    func theFullStopLightsUp() throws {
        let strong = stride(from: 5.0, through: VoyageFilm.words, by: 0.05).map { time in Self.dark(time).sparks.first?.strength ?? 0 }
        let most = try #require(strong.max()), when = try #require(strong.firstIndex(of: most)), last = try #require(strong.last)
        #expect(strong[0] == 0 && most > 0.9 && most <= 1.001 && last > 0.1 && last < 0.25, "\(most), then \(last)")
        #expect(zip(strong[...when], strong[...when].dropFirst()).allSatisfy { $0 <= $1 }, "it flickers as it comes")
        #expect(zip(strong[when...], strong[when...].dropFirst()).allSatisfy { $0 >= $1 - 1e-9 }, "it flickers as it goes")
        let spark = try #require(Self.dark(7).sparks.first)
        #expect(spark.place == VoyageFilmTests.stop)
    }

    @Test("Then its light runs back along the silk to the person, and with the first photo out of the dark up into it")
    func theLightRunsOn() throws {
        let words = stride(from: 7.4, through: 9.9, by: 0.5).compactMap { Self.bright(Self.dark($0).threads[0]) }
        #expect(words.count == 6 && (words.first?.y ?? 0) < (words.last?.y ?? 0), "\(words.map { Int($0.y) })")
        #expect(Self.bright(Self.dark(6).threads[0]) == nil && Self.bright(Self.dark(VoyageFilm.words).threads[0]) == nil)
        let first = Self.film.acts[0].scene
        func photo(_ time: Double) throws -> SilkPoint? { Self.bright(try #require(Self.film.picture(VoyageFilmTests().now(first.from + time)).threads.first)) }
        let (under, up) = (try #require(try photo(1.3)), try #require(try photo(2.8)))
        #expect(under.y > up.y + 100, "it does not come up into the photo: \(under.spot), \(up.spot)")
    }

    @Test("In every photo that stands it runs out of the depth to the person, not in those that hurry past")
    func inEveryPhoto() throws {
        for act in Self.film.acts.dropFirst() {
            let scene = act.scene, isLast = act.number == Self.film.acts.count - 1
            let until = min(scene.leaves, scene.stands + 2.4, isLast ? Self.film.score.grows - 0.3 : .infinity)
            let times = [0.3, 0.55, 0.8].map { scene.stands + $0 * (until - scene.stands) }
            let places = try times.map { time in
                Self.bright(try #require(Self.film.picture(VoyageFilmTests().now(time)).threads.last { $0.way.points.count > 2 }))
            }
            guard scene.kind != .quick else {
                #expect(places.allSatisfy { $0 == nil }, "photo \(act.number) hurries past with a light")
                continue
            }
            let high = places.compactMap { $0?.y }
            #expect(high.count == 3 && high[0] < high[2] && (places[0]?.width ?? 9) < (places[2]?.width ?? 0), "photo \(act.number): \(high.map(Int.init))")
        }
    }

    @Test("The tip that runs ahead has a light with it, which flares as it has the next photo")
    func theTipHasALight() throws {
        for act in Self.film.acts.dropFirst() {
            let scene = act.scene, catches = scene.from + scene.runs
            func spark(_ time: Double) -> SilkSpark? { Self.film.picture(VoyageFilmTests().now(time)).sparks.last }
            let (runs, has) = (try #require(spark(scene.from + 0.6 * scene.runs)), try #require(spark(catches + 0.03)))
            #expect(has.strength > 1.4 * runs.strength, "photo \(act.number): \(runs.strength), \(has.strength)")
            // (After one that hurries past the tip is on its way to the next one already.)
            if scene.kind != .quick { #expect((spark(catches + 1)?.strength ?? 0) < 0.01, "photo \(act.number)'s light stays") }
            let tip = try #require(Self.film.picture(VoyageFilmTests().now(catches + 0.03)).threads.last?.way.points.first)
            #expect(hypot(tip.x - has.place.x, tip.y - has.place.y) < 0.01)
        }
    }

    @Test("Reduce Motion: it shines, but nothing runs and nothing flares")
    func calmLight() throws {
        for time in stride(from: 0.0, to: VoyageFilmTests.calm.score.arrives, by: 1.3) {
            let picture = VoyageFilmTests.calm.picture(VoyageFilmTests().now(time))
            #expect(picture.sparks.allSatisfy { $0.strength <= 0.13 } && picture.threads.allSatisfy { $0.glow == SilkGlow() }, "\(time) s")
        }
        let words = VoyageFilm(on: Self.stage, isCalm: true)
        func dark(_ time: Double) -> VoyagePicture { words.dark(.init(time: time, stop: VoyageFilmTests.stop)) }
        #expect(dark(5).sparks == dark(9).sparks && dark(9).threads.allSatisfy { $0.glow == SilkGlow() })
    }

    /// A photo that is not there yet was lit by the silk beside it: grey spots in the dark (drawn film of 2 January).
    @Test("The first photo is not there before the light comes to it")
    func noPhotoBeforeItsLight() throws {
        let from = Self.film.acts[0].scene.from
        for time in stride(from: from, through: from + 1.85, by: 0.05) {
            let shot = try #require(Self.film.picture(VoyageFilmTests().now(time)).shots.first)
            #expect(shot.light < 0.001 || shot.bright < 0.001, "\(time) s: \(shot.light), \(shot.bright)")
        }
    }

    @Test("Under the clock it is a little darker while a photo reaches so far, and only then")
    func underTheClock() throws {
        let first = Self.film.acts[0].scene, stands = Self.film.picture(VoyageFilmTests().now(first.leaves - 0.3))
        #expect(Self.film.picture(VoyageFilmTests().now(first.from + 2)).shade == nil)
        #expect(abs((stands.shade?.darks.x ?? 0) - 0.34) < 0.01 && stands.shade?.darks.y == 0 && stands.shade?.darks.z == 0)
    }
}
