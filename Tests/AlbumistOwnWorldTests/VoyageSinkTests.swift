import Foundation
import Testing
import AlbumistCore
@testable import AlbumistVoyage

/// The page is pulled up (A299): the photo hangs over the earth on its silk, grows small and sinks into the place where it was taken; pulled down, the
/// light there opens into the photo again.
@Suite("The photo sinks into its place")
struct VoyageSinkTests {
    /// A trip's page with the earth under it, as the start page has them.
    private struct Scene {
        let lies: VoyageScenes.Lies
        let row: VoyageRow
        let web: VoyageWeb
        private let still: VoyageGlobe
        private let sky: VoyageGlobe.Sky

        /// `isKnown`: one knows where the trip was. `trips`: where they went, the shown one at last, or the one after it where its silk goes on.
        init(_ lies: VoyageScenes.Lies, isCalm: Bool = false, isKnown: Bool = true, trips: [GeoCoordinate]? = nil) {
            self.lies = lies
            let plan = lies.plan, places = trips ?? VoyageGlobeTests.places
            let number = trips.map { $0.count - (lies.rest.isFree ? 1 : 2) } ?? (lies.rest.isFree ? 7 : lies.number % 7)
            sky = VoyageGlobe.Sky(top: plan.height < 740 ? 20 : 62, height: plan.height)
            still = VoyageGlobe(showing: places[number], width: plan.room.width, sky: sky)
            web = VoyageWeb(through: places.enumerated().map { isKnown || $0.offset != number ? $0.element : nil }, at: number)
            let page = VoyageRow.Page(number: lies.number, rest: lies.rest, photo: .init(name: "photo", shade: VoyageShade()))
            row = VoyageRow(pages: [page], room: plan.room, isCalm: isCalm)
        }

        var name: String { "\(lies.kind) \(lies.number), \(lies.plan.height)" }
        func rise(_ share: Double) -> VoyageRise {
            VoyageRise(height: lies.plan.height, way: lies.plan.height * share, isCalm: row.isCalm, rim: sky.rim)
        }
        func ground(_ share: Double) -> VoyageGround {
            VoyageGround(globe: row.isCalm ? still : still.risen(from: still, share, away: -16), web: web, foot: sky.foot)
        }
        /// Where the trip's place stands on the screen then.
        func spot(_ share: Double) throws -> SIMD2<Double> {
            let sight = try #require(ground(share).spot)
            return SIMD2(sight.x, rise(share).onEarth(sight.y))
        }
        func picture(_ share: Double, _ sway: VoyageSway = VoyageSway(), breath: Double? = nil) -> VoyagePicture {
            var row = row
            row.breath = breath.map { VoyageBreath(page: lies.number, time: $0) }
            return row.picture(at: Double(lies.number), sway, rise(share), on: ground(share))
        }
    }

    private static let newest = VoyageScenes.all.filter(\.rest.isFree)
    /// Under an older photo its silk goes on to the next trip.
    private static let pulled = newest + VoyageScenes.five.prefix(4)
    private static func far(_ one: SIMD2<Double>, _ other: SIMD2<Double>) -> Double { hypot(one.x - other.x, one.y - other.y) }

    @Test("At rest it is the start page, and up there only the light at the trip's place is left of the photo")
    func itArrivesAtThePlace() throws {
        for lies in Self.pulled {
            let scene = Scene(lies), spot = try scene.spot(1)
            #expect(scene.picture(0) == scene.row.picture(at: Double(lies.number)), "\(scene.name): at rest it is another picture")
            let up = scene.picture(1), thread = try #require(up.threads.last), points = thread.way.points
            #expect(up.threads.count == 1 && up.shots.isEmpty && up.shade?.much ?? 0 == 0, "\(scene.name)")
            // The silk lies through the place: where it ends, its free end stands a finger's width off at most.
            let near = points.filter { $0.alpha > 0.5 }.map { Self.far($0.spot, spot) }.min() ?? 99, end = try #require(points.last)
            #expect(near < 2, "\(scene.name): \(near) points beside its place")
            if lies.rest.isFree { #expect(Self.far(end.spot, spot) < 16 && end.alpha > 0.9, "\(scene.name): it ends at \(end.spot), \(spot)") }
            let lights = up.sparks.filter { $0.strength > 0.02 }
            #expect(lights.count == 1 && Self.far(lights[0].place, spot) < 0.01, "\(scene.name): \(up.sparks)")
        }
    }

    /// The earth in the hand may have the trip's place anywhere. Where that lay in the lower half of the screen the silk ended in the open sea above it, at the
    /// height where the photo had waited for its place.
    @Test func inTheHandItLeadsToItsPlaceToo() throws {
        for lies in Self.pulled {
            let scene = Scene(lies), width = lies.plan.room.width, height = lies.plan.height, here = try #require(scene.web.here)
            let place = GeoCoordinate(latitude: asin(here.z) * 180 / .pi, longitude: atan2(here.y, here.x) * 180 / .pi)
            for turn in [SIMD2(0.0, 0.0), SIMD2(0, 62), SIMD2(40, 30), SIMD2(-35, 45), SIMD2(55, -20), SIMD2(-20, -40)] {
                let middle = GeoCoordinate(latitude: min(max(place.latitude + turn.y, -80), 80), longitude: place.longitude + turn.x)
                let globe = VoyageGlobe(middle: middle, radius: 0.455 * width, centre: SIMD2(width / 2, 0.52 * height), wide: 0.44)
                let ground = VoyageGround(globe: globe, web: scene.web, foot: height + 60), sight = try #require(ground.spot)
                guard sight.front > 0.15 else { continue }
                let spot = SIMD2(sight.x, sight.y), up = scene.row.picture(at: Double(lies.number), VoyageSway(), scene.rise(1), on: ground)
                let points = try #require(up.threads.last).way.points, near = points.filter { $0.alpha > 0.5 }.map { Self.far($0.spot, spot) }.min() ?? 99
                // Where it goes on it turns in a round there.
                #expect(near < (lies.rest.isFree ? 2 : 8), "\(scene.name), turned by \(turn): \(near) points beside its place at \(spot)")
                guard lies.rest.isFree, let end = points.last?.spot else { continue }
                #expect(Self.far(end, spot) < 16, "\(scene.name), turned by \(turn): it ends at \(end)")
            }
        }
    }

    /// „der Punkt … ist nicht an der richtigen Stelle“ (Fuchs, 2 January 2027): the light of the place is there before the photo, on its true spot, and it
    /// shines most as that lands.
    @Test func itsLightIsWhereTheTripWas() throws {
        for lies in Self.newest {
            let scene = Scene(lies)
            func light(_ share: Double) throws -> Double {
                let spot = try scene.spot(share)
                return scene.picture(share).sparks.filter { Self.far($0.place, spot) < 0.01 }.map(\.strength).max() ?? 0
            }
            let row = try stride(from: 0.2, through: 1, by: 0.02).map { (share: $0, light: try light($0)) }
            let most = try #require(row.max { $0.light < $1.light })
            #expect(row[0].light < 0.01 && (0.82...0.96).contains(most.share) && most.light > 0.45, "\(scene.name): \(most)")
            #expect((0.15...0.4).contains(row[row.count - 1].light), "\(scene.name): \(row[row.count - 1]) stays")
            // A light that comes along the silk makes it glow up there too.
            let spot = try scene.spot(1), glows = scene.picture(1, breath: VoyageBreath.runs).sparks.filter { Self.far($0.place, spot) < 0.01 }
            #expect(glows.map(\.strength).max() ?? 0 > row[row.count - 1].light + 0.2, "\(scene.name): \(glows)")
        }
    }

    /// It is no card in the dark and has no frame: the light goes down around it while it still fills the screen, so one never sees where it ends. And it
    /// lies over the earth only once the words have gone.
    @Test func itsLightGoesDownBeforeOneSeesWhereItEnds() throws {
        for lies in Self.newest {
            let scene = Scene(lies), rest = try #require(scene.picture(0).shots.first), room = lies.plan.room
            var (before, round) = (rest.place.z, 0.0)
            #expect(rest.oval == 0 && rest.beyond == 0 && rest.whole == 1, "\(scene.name): at rest it has no edges")
            for share in stride(from: 0.01, through: 0.9, by: 0.01) {
                let now = scene.picture(share), shot = try #require(now.shots.first), small = shot.place.z / rest.place.z
                #expect(small <= before + 1e-9, "\(scene.name) at \(share)")
                before = small
                // So far its edges have come into the screen.
                let come = max(shot.place.x, shot.place.y, room.width - shot.place.x - shot.place.z, room.height - shot.place.y - shot.place.w)
                #expect(come <= shot.beyond || shot.oval > 0.999, "\(scene.name) at \(share): \(come) pt beside it are dark, it is round by \(shot.oval)")
                #expect(small > 0.9 || shot.edges.x > shot.place.z * 0.3, "\(scene.name) at \(share): its sides melt over \(shot.edges.x) pt")
                #expect(shot.oval >= round && shot.oval - round < 0.25, "\(scene.name) at \(share): the light goes down at once")
                round = shot.oval
                #expect(now.isAbove == (share > 0.2) && (!now.isAbove || (now.shade?.much ?? 0) < 0.001), "\(scene.name) at \(share)")
            }
            #expect(before < 0.06, "\(scene.name): \(before) of it is left")
        }
    }

    @Test("Pulled up evenly nothing jumps, and the silk never folds")
    func itMovesSmoothly() throws {
        for lies in Self.pulled.enumerated().filter({ $0.offset % 2 == 0 }).map(\.element) {
            let scene = Scene(lies)
            var last: [SilkPoint] = [], shot: SIMD4<Double>?
            for step in 0...100 {
                let share = Double(step) / 100, now = scene.picture(share), way = try #require(now.threads.last).way.points
                func isSeen(_ point: SilkPoint) -> Bool { point.alpha > 0.3 && point.y < lies.plan.height && point.x > 0 && point.x < lies.plan.room.width }
                if step > 1 {
                    // Every eighth point of it that one sees lies near where the silk lay before.
                    let moved = way.enumerated().filter { $0.offset % 8 == 0 && isSeen($0.element) }
                        .map { here in last.map { Self.far($0.spot, here.element.spot) }.min() ?? 0 }.max() ?? 0
                    #expect(moved < lies.plan.height * 0.03, "\(scene.name) at \(share): \(moved) pt")
                }
                if let old = shot, let new = now.shots.first?.place {
                    let off = Self.far(SIMD2(old.x + old.z / 2, old.y + old.w / 2), SIMD2(new.x + new.z / 2, new.y + new.w / 2))
                    #expect(off < lies.plan.height * 0.03 && abs(old.w - new.w) < lies.plan.height * 0.03, "\(scene.name) at \(share): the photo jumps")
                }
                (last, shot) = (way, now.shots.first?.place)
                // Over two points of it, which are four points of the screen, it turns by less than a third of a right angle, where one sees it.
                let turns = zip(way, way.dropFirst()).map { atan2($1.y - $0.y, $1.x - $0.x) }
                let sharpest = zip(turns, turns.dropFirst()).enumerated().filter { isSeen(way[$0.offset]) }
                    .map { (at: $0.offset, by: abs(remainder($0.element.0 - $0.element.1, 2 * .pi))) }.max { $0.by < $1.by }
                // A loop that is pulled shut is a point for a moment, in the small photo, whose light flares up there.
                let point = way[sharpest?.at ?? 0], isShut = try !lies.rest.isFree && share > 0.7 && Self.far(point.spot, scene.spot(share)) < 90
                #expect(sharpest?.by ?? 0 < (isShut ? 1.6 : 0.52), "\(scene.name) at \(share) has a corner: \(sharpest?.by ?? 0) at \(point)")
            }
        }
    }

    /// To Japan, over Lisbon or over New York: between the earth and the photo the silk has to turn back, and at the rim of the earth one looks along its bow
    /// over the sea. It goes round in wide bows there, never in a hairpin or a needle.
    @Test(arguments: [[(40.7, -74.0), (38.7, -9.1)], [(38.7, -9.1), (40.7, -74.0)]]) func itTurnsBackInAWideBow(over stops: [(Double, Double)]) throws {
        let trips = ([(41.9, 12.5)] + stops + [(35.5, 138.8)]).map { GeoCoordinate(latitude: $0.0, longitude: $0.1) }
        for lies in Self.newest {
            let scene = Scene(lies, trips: trips)
            for share in stride(from: 0.27, through: 0.6, by: 0.04) {
                let now = scene.picture(share), way = try #require(now.threads.last).way.points, photo = now.shots.first?.place ?? SIMD4(0, 0, 0, 0)
                let most = Self.narrowest(way) { point in
                    let isInPhoto = (photo.x...photo.x + photo.z).contains(point.x) && (photo.y...photo.y + photo.w).contains(point.y)
                    return !isInPhoto && (0...lies.plan.room.width).contains(point.x) && (0...lies.plan.height).contains(point.y)
                }
                #expect(most.turn < 1.4, "\(scene.name) at \(share): it turns by \(most.turn) at \(most.at)")
            }
        }
    }

    /// How far the silk turns at most over 30 points of the screen, where one sees it, and where that is.
    private static func narrowest(_ way: [SilkPoint], where isThere: (SilkPoint) -> Bool) -> (turn: Double, at: SIMD2<Double>) {
        var (long, turned, last, from) = ([0.0], [0.0], nil as Double?, 0), most = (turn: 0.0, at: SIMD2(0.0, 0.0))
        for (one, next) in zip(way, way.dropFirst()) {
            let heading = atan2(next.y - one.y, next.x - one.x)
            long.append(long[long.count - 1] + far(one.spot, next.spot))
            turned.append(turned[turned.count - 1] + remainder(heading - (last ?? heading), 2 * .pi))
            last = heading
        }
        for (index, point) in way.enumerated() {
            while long[index] - long[from] > 30 { from += 1 }
            guard point.alpha > 0.3, isThere(point) else { from = index + 1; continue }
            let turn = abs(turned[index] - turned[min(from, index)])
            if turn > most.turn { most = (turn, point.spot) }
        }
        return most
    }

    /// „das Durcheinander des Fadens auf der Welt“ (Fuchs, 2 January 2027), for trips from anywhere to anywhere: on its way into the photo the silk does not
    /// lie across itself, and it turns in bows. Tied to the photo as the trips follow each other, it crossed itself under 45 of 100 older photos at random.
    @Test func betweenAnyTripsItStaysInOrder() throws {
        var (crossed, sharp, state) = ([String](), [String](), UInt64(299))
        func any(_ count: Int) -> Int {
            state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            return Int(state >> 33) % count
        }
        for number in 0..<40 {
            let lies = Self.pulled[number % Self.pulled.count]
            var left = Self.cities
            let trips = (0..<(lies.rest.isFree ? 3 : 4)).map { _ in left.remove(at: any(left.count)) }
            let scene = Scene(lies, trips: trips.map { GeoCoordinate(latitude: $0.0, longitude: $0.1) }), room = lies.plan.room
            func isSeen(_ point: SilkPoint) -> Bool {
                point.alpha > 0.08 && point.hidden < 0.5 && (-6...room.width + 6).contains(point.x) && (0...lies.plan.height).contains(point.y)
            }
            let rest = Self.crossings(try #require(scene.picture(0).threads.last).way.points.filter(isSeen))
            for share in [0.3, 0.46, 0.62] {
                let now = scene.picture(share), way = try #require(now.threads.last).way.points, photo = now.shots.first?.place ?? SIMD4(0, 0, 0, 0)
                if Self.crossings(way.filter(isSeen)) > rest { crossed.append("\(scene.name) at \(share): \(trips)") }
                let bend = Self.narrowest(way) { point in
                    let isInPhoto = (photo.x...photo.x + photo.z).contains(point.x) && (photo.y...photo.y + photo.w).contains(point.y)
                    return !isInPhoto && isSeen(point)
                }
                if bend.turn > 2 { sharp.append("\(scene.name) at \(share): \(trips), \(bend)") }
            }
        }
        #expect(crossed.count <= 1 && sharp.count <= 3, "of 120 it crosses itself in \(crossed), and turns sharply in \(sharp)")
    }

    private static let cities = [(41.9, 12.5), (48.9, 2.3), (40.7, -74.0), (34.0, -118.0), (35.7, 139.7), (-33.9, 151.2), (-33.9, 18.4), (30.0, 31.2),
                                 (-22.9, -43.2), (64.1, -21.9), (55.7, 12.6), (13.8, 100.5), (21.3, -157.9), (38.7, -9.1)]

    /// How often a silk lies across itself.
    static func crossings(_ way: [SilkPoint]) -> Int {
        let ends = stride(from: 0, to: way.count, by: 3).map { way[$0].spot }, steps = zip(ends, ends.dropFirst()).filter { far($0, $1) < 24 }
        func side(_ one: SIMD2<Double>, _ other: SIMD2<Double>, _ spot: SIMD2<Double>) -> Double {
            (other.x - one.x) * (spot.y - one.y) - (other.y - one.y) * (spot.x - one.x)
        }
        var count = 0
        for (index, one) in steps.enumerated() {
            for other in steps.dropFirst(index + 3) where far(one.0, other.0) < 24 {
                let isApart = side(one.0, one.1, other.0) * side(one.0, one.1, other.1) < 0
                if isApart, side(other.0, other.1, one.0) * side(other.0, other.1, one.1) < 0 { count += 1 }
            }
        }
        return count
    }

    /// The light that runs along the silk comes from the older trips, also over the earth where that begins with the next one.
    @Test func itsLightComesFromTheOlderTrips() throws {
        let lies = try #require(Self.pulled.last), munich = (48.1, 11.6), cairo = (30.0, 31.2), newYork = (40.7, -74.0)
        for (trips, isTurned) in [([cairo, munich, newYork], true), ([newYork, munich, cairo], false)] {
            let scene = Scene(lies, trips: trips.map { GeoCoordinate(latitude: $0.0, longitude: $0.1) })
            #expect(!lies.rest.isFree && scene.web.isTurned == isTurned)
            func run(_ share: Double) throws -> SilkGlow.Run { try #require(scene.picture(share, breath: 0.9).threads.last?.glow.runs.first) }
            let photo = try run(0.1), earth = try run(1)
            #expect(photo.isForward && photo.at < 0.5, "\(photo)")
            #expect(earth.isForward != isTurned && (earth.at > 0.5) == isTurned && earth.strength > 0.5, "\(trips): \(earth)")
        }
    }

    /// Nobody knows where the trip was, or the earth is not drawn yet: the photo sinks all the same, and nothing of its silk is left.
    @Test func withoutAPlaceItOnlyGoes() throws {
        let scene = Scene(Self.newest[0], isKnown: false)
        for share in [0.1, 0.5, 0.9, 1] {
            for now in [scene.picture(share), scene.row.picture(at: Double(scene.lies.number), VoyageSway(), scene.rise(share))] {
                let points = now.threads.flatMap(\.way.points)
                #expect(points.allSatisfy { $0.x.isFinite && $0.y.isFinite && $0.alpha.isFinite } && now.shots.allSatisfy { $0.place.z > 0 })
                if share > 0.95 { #expect(points.allSatisfy { $0.alpha < 0.01 } && now.sparks.allSatisfy { $0.strength < 0.01 }) }
            }
        }
    }

    /// Reduce Motion: the photo goes as the page does, as large as it is, and the thread on the earth comes out of the dark.
    @Test func calmNothingFlies() throws {
        let scene = Scene(Self.newest[0], isCalm: true), rest = try #require(scene.picture(0).shots.first)
        for share in [0.2, 0.5, 0.8] {
            let now = scene.picture(share), shot = try #require(now.shots.first)
            #expect(shot.place == rest.place - SIMD4(0, scene.lies.plan.height * share, 0, 0) && !now.isAbove)
        }
        let up = scene.picture(1), thread = try #require(up.threads.last), spot = try scene.spot(1), end = try #require(thread.way.points.last)
        #expect(up.shots.isEmpty && thread.solid > 0.99 && Self.far(end.spot, spot) < 1 && end.alpha > 0.9, "\(end), \(spot)")
        #expect(scene.picture(0.3).threads.count == 1, "\(scene.picture(0.3).threads.map(\.solid)), \(scene.picture(0.5).threads.map(\.solid))")
        #expect(up.sparks.count == 1 && Self.far(up.sparks[0].place, spot) < 1)
    }
}
