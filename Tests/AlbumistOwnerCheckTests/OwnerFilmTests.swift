import Foundation
import Testing
import AlbumistCore
import AlbumistMap
@testable import AlbumistEngine
@testable import AlbumistOwnerCheck
import AlbumistTestSupport

/// What the big self-test says about a film that played on the iPhone (`OwnerFilm`): nothing about one that played as it should, and the
/// right thing about each one that did not.
struct OwnerFilmTests {
    /// A film as it should play: 80 s at 60 pictures a second, every photo there, the map drawn.
    static func good() -> FilmMeasurement {
        var film = FilmMeasurement(stops: 5, length: 80)
        for frame in 0...4_800 { film.frame(at: Double(frame) / 60, part: frame < 600 ? .intro : .flight, period: 1 / 60) }
        (film.finished, film.photosAsked, film.photosSharp) = (true, 14, 14)
        (film.lowPowerAtStart, film.lowPowerAtEnd, film.warmthAtStart, film.warmthAtEnd) = (false, false, "nominal", "fair")
        for _ in 0..<5 { film.landed(offset: 3, height: 800, drawing: false) }
        film.edition = .journey
        var memory = FilmMemoryMeasurement(), bare = FilmBareWatch(), line = FilmLineWatch()
        memory.opened(.init(whole: 210, graphics: 60, left: 4_100))
        memory.note(.init(whole: 1_400, graphics: 700, left: 2_900), at: .title) { [.photos: 300] }
        // A thin undrawn rim for a moment, and a line that moves evenly.
        for frame in 0..<300 {
            let at = Double(frame) / 60, moment = FilmMoment(second: at, scene: .map, stop: 1)
            bare.frame(at: at, moment: moment, .init(pictures: 0, covered: 0.97, isDrawn: frame > 40, isLate: false))
            line.frame(at: at, moment: moment, pictures: 0, spots: [.init(leg: 0, along: 0.5): .init(x: Double(frame) * 0.4, y: 10)])
        }
        bare.has([], askedAgain: 0)
        film.take(memory, FilmWorkMeasurement(), line.measured, bare.measured)
        film.cards = .init()
        return film
    }

    static func film(_ measured: FilmMeasurement?, end: OwnerFilm.End = .whole, trip: String = "trip-a") -> OwnerFilm {
        OwnerFilm(trip: trip, played: OwnerCheckWorld.made, build: "131", end: end, seconds: 96, measured: measured)
    }

    static func rules(_ change: (inout FilmMeasurement) -> Void) -> [OwnerFilm.Rule] {
        var measured = good()
        change(&measured)
        return film(measured).faults.map(\.rule)
    }

    @Test func aGoodFilmHasNoFault() {
        let film = Self.film(Self.good())
        #expect(film.faults.isEmpty, "\(film.faults)")
        #expect(OwnerFilm.lost(Self.good()).map { $0 < 1 } == true)
    }

    /// One thing goes wrong, and exactly that is said.
    @Test func eachFaultIsFound() {
        #expect(Self.rules { $0.finished = false } == [.end])
        // One picture in twenty is missing, evenly: no hitch, yet it stutters.
        #expect(Self.rules { $0.intervals -= 240 } == [.frames])
        #expect(Self.rules { $0.longestFrame = 400 } == [.frames])
        #expect(Self.rules { $0.bare?.blanks([.init(second: 12, share: 9)], askedAgain: 1) } == [.grey])
        #expect(Self.rules { $0.line?.jumps = 2 } == [.line])
        #expect(Self.rules { $0.photosMissing = 1 } == [.photos])
        #expect(Self.rules { $0.cards?.nothing = 1 } == [.photos])
        #expect(Self.rules { $0.memory?.leastLeft = 120 } == [.memory])
        #expect(Self.rules { $0.waitsTimedOut = 1 } == [.waits])
        #expect(Self.rules { ($0.waits, $0.waited) = (2, 3.5) } == [.waits])
        #expect(Self.rules { ($0.waits, $0.waited, $0.waitedHidden) = (2, 3.5, 3.4) }.isEmpty, "nobody sees a wait under the album")
        #expect(Self.rules { $0.landingsOff = 1 } == [.landing])
        #expect(Self.film(nil, end: .stuck).faults.map(\.rule) == [.end] && Self.film(nil, end: .unmade).faults.map(\.words) == ["no film was made"])
        #expect(Self.film(Self.good(), end: .stuck).faults.map(\.words) == ["not over after 96 s"])
    }

    /// A map that is not drawn on half of the screen for two seconds.
    @Test func anUndrawnMapIsWorthALook() {
        var watch = FilmBareWatch()
        for frame in 0..<240 {
            let at = Double(frame) / 60
            watch.frame(at: at, moment: .init(second: at, scene: .map, stop: 2), .init(pictures: 0, covered: 0.5, isDrawn: frame >= 120, isLate: false))
        }
        #expect(Self.rules { $0.bare = watch.measured } == [.undrawn])
        #expect(!OwnerFilm.Rule.undrawn.isFault)
    }

    /// In Low Power Mode and on a hot iPhone fewer pictures are right: that is no stutter.
    @Test func theIPhoneMayAllowFewerPictures() {
        #expect(Self.rules { ($0.intervals, $0.lowPowerAtEnd) = (2_400, true) }.isEmpty)
        #expect(Self.rules { ($0.intervals, $0.warmthAtEnd) = (2_400, "serious") } == [.warmth])
    }

    /// The report names the trips by number and says what each film measured; a trip that is gone has no number.
    @Test func theReportHasTheFilms() async throws {
        let world = try await OwnerReportTests.decided.value
        let trips = try #require(try await world.pipeline.latestProposals()).proposals.filter { $0.kind == .trip }
        let first = try #require(trips.first)
        var bad = Self.good()
        bad.line?.jumps = 3
        var surroundings = world.surroundings()
        surroundings.films = [Self.film(Self.good(), trip: first.id.rawValue), Self.film(bad, trip: "trip-gone"), Self.film(nil, end: .stuck, trip: "z")]
        let report = try await world.work.run(surroundings, made: OwnerCheckWorld.made)
        let films = try #require(report.films), json = try #require(String(bytes: try report.encoded(), encoding: .utf8))
        #expect(films.count == 3 && films.compactMap(\.suggestion).count == 1 && films.first?.suggestion != nil)
        #expect(films.first?.lines.first?.hasPrefix("map film last: stops 5") == true)
        for secret in OwnerCheckWorld.secrets + [first.id.rawValue, "trip-gone"] { #expect(!json.localizedCaseInsensitiveContains(secret), "\(secret)") }
        let checks = report.checks.filter { $0.code.hasPrefix("F") }
        #expect(checks.count == OwnerFilm.Rule.allCases.count && checks.allSatisfy { $0.tried == "3 films" })
        #expect(checks.filter { ($0.count ?? 0) > 0 }.map(\.code) == [OwnerFilm.Rule.end.rawValue, OwnerFilm.Rule.line.rawValue])
        // What is read back on the Mac or Linux is what was written, the parts and the memory's owners with their own names.
        let back = try #require(OwnerReport.decoded(try report.encoded()).films?.first)
        #expect(back.lines == films.first?.lines && back.measured?.lines == back.lines && back.measured?.parts.keys.contains("intro") == true)
        try Self.onlyKnownWords(json)
    }

    /// Every text in what a film measured is one of the film's own fixed words.
    static func onlyKnownWords(_ json: String) throws {
        let report = try #require(JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any])
        var words = Set<String>()
        func walk(_ value: Any) {
            if let object = value as? [String: Any] { object.values.forEach(walk) }
            else if let list = value as? [Any] { list.forEach(walk) }
            else if let text = value as? String { words.insert(text) }
        }
        for film in try #require(report["films"] as? [[String: Any]]) { film["measured"].map(walk) }
        let known: Set<String> = ["journey", "map", "nominal", "fair", "the title card"]
        #expect(words.isSubset(of: known), "\(words.subtracting(known).sorted())")
    }

    @Test func withoutAFilmTheReportSaysNothing() async throws {
        let report = try await OwnerReportTests.report.value
        #expect(report.films == nil && !report.checks.contains { $0.code.hasPrefix("F") })
    }

    // MARK: What stays after it

    /// The film was gone, and its map and two of its layers still there: worth a look, with what they take. Nothing there is nothing to say.
    @Test func whatStaysAfterAFilmIsSaid() async throws {
        var film = Self.film(Self.good()), left = OwnerFilm.Left(graphics: 135, whole: 900, globe: 12)
        left.things = [.init(name: "album", had: 1, stays: 0), .init(name: "layer in MTKView", had: 5, stays: 2, megabytes: 232),
                       .init(name: "map of Apple", had: 1, stays: 1)]
        film.left = left
        #expect(film.faults.map(\.rule) == [.stays] && !OwnerFilm.Rule.stays.isFault)
        #expect(film.faults.first?.words == "2 of 5 layer in MTKView (232 MB), 1 of 1 map of Apple")
        #expect(left.line == "after it: graphics 135 MB, in all 900 MB, globe 12 MB; still there: 2 of 5 layer in MTKView (232 MB), 1 of 1 map of Apple")
        (left.things, left.warned) = ([.init(name: "album", had: 1, stays: 0), .init(name: "layer", had: 3, stays: 0)], 40)
        film.left = left
        #expect(film.faults.isEmpty)
        #expect(left.line.hasSuffix("still there: nothing of 4; graphics after a memory warning of the self-test's own: 40 MB"), "\(left.line)")

        // In the report, and in what the iPhone keeps until then.
        let world = try await OwnerReportTests.decided.value
        var surroundings = world.surroundings()
        surroundings.films = [film]
        let report = try await world.work.run(surroundings, made: OwnerCheckWorld.made)
        let back = try OwnerReport.decoded(report.encoded()).films?.first
        #expect(back?.left == left && back?.lines.last == left.line && back?.lines.count == Self.good().lines.count + 1)
        #expect(try JSONDecoder().decode(OwnerFilm.self, from: JSONEncoder().encode(film)).left == left)
    }

    /// A film the build before kept, which knew nothing of what stays.
    @Test func aFilmKeptBeforeIsStillRead() throws {
        var kept = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(Self.film(Self.good()))) as? [String: Any])
        #expect(kept["left"] == nil)
        kept["played"] = 0
        let film = try JSONDecoder().decode(OwnerFilm.self, from: JSONSerialization.data(withJSONObject: kept))
        #expect(film.left == nil && film.faults.isEmpty)
    }

    // MARK: Which films are left

    @Test func aStoppedTimeGoesOnWithWhatIsLeft() throws {
        let trips = ["c", "b", "a"]
        var kept = OwnerKept<OwnerFilm>(build: "131")
        #expect(kept.left(of: trips) == trips && kept.seconds(for: 3, usual: 110, between: 6) == 3 * 110)
        kept.keep(Self.film(Self.good(), trip: "c"))
        kept.keep(Self.film(nil, end: .stuck, trip: "gone"))
        #expect(kept.left(of: trips) == trips.suffix(2) && kept.counts(of: trips) == (1, 0))
        #expect(kept.seconds(for: 2, usual: 110, between: 6) == 2 * (96 + 6), "as long as the ones that played to their end")
        // It played again, and this time its line jumped: only that counts.
        var bad = Self.good()
        bad.line?.jumps = 1
        kept.keep(Self.film(bad, trip: "c"))
        #expect(kept.items.count == 2 && kept.counts(of: trips) == (1, 1))

        // The next start of the app goes on, the next build begins anew, and what cannot be read is nothing.
        let data = try JSONEncoder().encode(kept)
        #expect(OwnerKept<OwnerFilm>(data, build: "131").left(of: trips) == trips.suffix(2))
        #expect(OwnerKept<OwnerFilm>(data, build: "132").items.isEmpty && OwnerKept<OwnerFilm>(Data("x".utf8), build: "131").items.isEmpty)
        #expect(OwnerKept<OwnerFilm>(nil, build: "131") == .init(build: "131"))
    }

    /// The app away goes before everything: then nothing is on the screen that could ask for the charger.
    @Test func whatTheNextFilmWaitsFor() {
        #expect(OwnerWait(.init()) == nil && OwnerWait(.init(isOnPower: true)) == nil)
        #expect(OwnerWait(.init(isActive: false, isOnPower: false)) == .away)
        #expect(OwnerWait(.init(isOnPower: false, savesPower: true)) == .power)
        #expect(OwnerWait(.init(isOnPower: true, savesPower: true, isHot: true)) == .lowPowerMode)
        #expect(OwnerWait(.init(isOnPower: true, isHot: true)) == .warmth && OwnerWait(.init(isOnPower: true, isShort: true)) == .memory)
    }
}
