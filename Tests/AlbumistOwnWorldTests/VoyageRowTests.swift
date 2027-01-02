import Foundation
import Testing
@testable import AlbumistVoyage

/// Which way a thread goes at its first point, in radians, whatever its bend there.
private func sets(out points: [SilkPoint]) -> Double {
    let ways = (0..<2).map { atan2(points[$0 + 1].y - points[$0].y, points[$0 + 1].x - points[$0].x) }
    return ways[0] - remainder(ways[1] - ways[0], 2 * .pi) / 2
}

/// How the one thread lies in the photos of „Eine Reise durch deine Reisen“ (A299): a way of its own for every photo („Überall gleich“ was what Fuchs
/// said of the first ones, 1.1.2027).
struct VoyageRestTests {
    private func far(_ one: SilkPoint, _ other: SilkPoint) -> Double { hypot(one.x - other.x, one.y - other.y) }

    @Test(arguments: VoyageScenes.Kind.allCases) func itStaysInItsRoomOnEveryScreen(kind: VoyageScenes.Kind) throws {
        for lies in VoyageScenes.all where lies.kind == kind {
            let rest = lies.rest, room = lies.plan.room, first = try #require(rest.points.first), last = try #require(rest.points.last)
            // Round a face in the middle of the newest photo there is little room.
            #expect(rest.cost < (rest.isFree && kind == .portrait ? 1.3 : 0.9), "no good way: \(rest.cost)")
            #expect(rest.points.allSatisfy { $0.y > room.top - 8 && $0.y < room.foot + 8 && $0.width > 0 && $0.alpha == 1 && $0.light > 0.3 })
            #expect(abs(first.x + VoyageRoom.gap / 2) < 1e-6 && rest.turns > 3, "\(first.x) \(rest.turns)")
            if rest.isFree {
                #expect(last.x > 10 && last.x < room.width - 10 && last.width < 0.5, "the one free end is not seen")
                #expect(rest.points.allSatisfy { $0.x < room.width })
            } else {
                // So many whole turns: the next photo's thread goes on without a break.
                #expect(abs(last.x - room.width - VoyageRoom.gap / 2) < 1e-6 && abs(rest.turns - rest.turns.rounded()) < 1e-9, "\(last.x)")
            }
            let steps = zip(rest.points, rest.points.dropFirst()).map { far($0, $1) }, mean = steps.reduce(0, +) / Double(steps.count)
            #expect(abs(mean - 2) < 0.02 && steps.allSatisfy { $0 > mean * 0.6 && $0 < mean * 1.02 })
        }
    }

    /// It bends like silk, not like wire: only where it turns round far away in the photo, as fine as it is there, the bow is a small one.
    @Test func itBendsSoftly() {
        for lies in VoyageScenes.all {
            let points = lies.rest.points
            for index in 5..<(points.count - 5) {
                let one = SIMD2(points[index].x - points[index - 5].x, points[index].y - points[index - 5].y)
                let two = SIMD2(points[index + 5].x - points[index].x, points[index + 5].y - points[index].y)
                let bow = 10 / max(abs(atan2(one.x * two.y - one.y * two.x, one.x * two.x + one.y * two.y)), 1e-6)
                #expect(bow > (lies.rest.isFree && points[index].width < 3.2 ? 4 : 18), "\(lies.kind) \(lies.number): a bow of \(bow) pt at \(index)")
            }
        }
    }

    /// Where a photo ends the next one goes on: in the same place, as wide, in the same direction.
    @Test func itGoesFromPhotoToPhotoWithoutACorner() throws {
        for (one, next) in zip(VoyageScenes.five, VoyageScenes.five.dropFirst()) {
            let end = try #require(one.rest.points.last), start = next.rest.points[0], lean = try #require(one.lies.until).lean
            #expect(abs(end.x - start.x - VoyageScenes.pro.room.step) < 1e-9 && abs(end.y - start.y) < 1e-9 && abs(end.width - start.width) < 1e-9)
            let arrives = sets(out: one.rest.points.reversed()) + .pi, leaves = sets(out: next.rest.points)
            #expect(abs(remainder(arrives - lean, 2 * .pi)) < 0.03 && abs(leaves - lean) < 0.03, "after photo \(one.number): \(arrives) \(leaves), not \(lean)")
        }
        // Each seam is the same from both sides, and in turns near and far away: near just before the newest photo, however many there are.
        for count in [6, 7] {
            let trips = (0..<count).map(VoyageScenes.trip), lies = trips.indices.map { VoyageLies($0, of: trips, in: VoyageScenes.pro.room) }
            #expect(zip(lies, lies.dropFirst()).allSatisfy { $0.until == $1.from } && lies.map(\.until).count { $0 == nil } == 1 && lies.last?.until == nil)
            #expect(lies.dropLast(2).compactMap(\.until).map { $0.width < 4 } == [false, true, false, true, false].suffix(count - 2))
        }
    }

    /// The same view eleven times: eleven different threads, and two that follow each other lie nowhere near each other. In the mean at every place.
    @Test func everyTripsThreadLiesDifferently() {
        func apart(_ one: VoyageRest, _ other: VoyageRest) -> Double {
            (0..<60).reduce(0) { sum, place in
                func at(_ rest: VoyageRest) -> SilkPoint { rest.points[place * (rest.points.count - 1) / 59] }
                return sum + far(at(one), at(other)) / 60
            }
        }
        for isFree in [false, true] {
            let all = (isFree ? VoyageScenes.alike : VoyageScenes.swings).map(\.rest).filter { $0.isFree == isFree }
            #expect(all.count == (isFree ? 2 : 11))
            for (number, one) in all.enumerated() {
                for (later, other) in all.enumerated().dropFirst(number + 1) {
                    #expect(apart(one, other) > (isFree ? 40 : later == number + 1 ? 60 : 30), "two threads only \(apart(one, other)) pt apart")
                }
            }
        }
    }

    /// The draft's thread swings over 38 to 60 % of the page's height, and the newest one right across the photo. The app's lay over a quarter of it at
    /// most, and the newest often small at the left side (measured in 75 photos, 2.1.2027).
    @Test func itSwingsOutWide() throws {
        func extent(_ lies: VoyageScenes.Lies) -> SIMD2<Double> {
            let inside = lies.rest.points.filter { $0.x > 0 && $0.x < lies.plan.room.width }, high = inside.map(\.y)
            return SIMD2((inside.map(\.x).max() ?? 0) / lies.plan.room.width, ((high.max() ?? 0) - (high.min() ?? 0)) / lies.plan.height)
        }
        let tall = VoyageScenes.swings.filter { !$0.rest.isFree }.map { extent($0).y }.sorted()
        #expect(tall[0] > 0.2 && tall[tall.count / 2] > 0.29, "\(tall)")
        // Round a face in the middle there is no room for that.
        for lies in VoyageScenes.all + VoyageScenes.swings where lies.rest.isFree && lies.kind != .portrait {
            #expect(extent(lies).x > 0.6 && extent(lies).y > 0.25, "\(lies.kind): \(extent(lies))")
        }
    }

    /// Behind what stands there, but seen; never over a face.
    @Test func itGoesBehindWhatStandsInFront() throws {
        for lies in VoyageScenes.all where lies.view.front != nil {
            let front = try #require(lies.view.front), plan = lies.plan
            let page = VoyageRoom(width: plan.room.width, height: plan.height, top: 0, foot: plan.height)
            let gone = lies.rest.points.count { $0.hidden > 0 && front.covers($0.x, $0.y, in: page) > 0.5 }
            let share = Double(gone) / Double(lies.rest.points.count)
            #expect(share < 0.62, "\(lies.kind) \(lies.number): nearly nothing of it is seen, \(share) is gone")
            #expect(lies.rest.isBehind == lies.rest.points.contains { $0.hidden > 0 })
            for person in lies.view.people {
                #expect(!lies.rest.points.contains { point in
                    person.head.holds(point.x, point.y, air: 0) && (point.hidden == 0 || front.covers(point.x, point.y, in: page) < 0.5)
                }, "\(lies.kind) \(lies.number): over the face")
            }
        }
        #expect(VoyageScenes.all.count { $0.rest.isBehind } > 7)
    }

    @Test func theSameTripHasTheSameThreadEachTime() {
        let one = VoyageScenes.five[1]
        #expect(VoyageScenes.rest(one.kind, one.lies, in: one.plan) == one.rest)
        // The seam between two trips does not depend on the others, only on how many come after it: in turns it is near and far away.
        let longer = (0..<9).map(VoyageScenes.trip)
        #expect(VoyageLies(1, of: longer, in: VoyageScenes.pro.room) == VoyageLies(1, of: Array(longer.prefix(5)), in: VoyageScenes.pro.room))
    }

    @Test func aRoomTooSmallIsNone() {
        #expect(!VoyageRoom(width: 402, height: 874, top: 130, foot: 160).isSound && !VoyageRoom(width: 0, height: 0, top: 0, foot: 0).isSound)
        #expect(!VoyageRoom(width: .nan, height: 874, top: 130, foot: 500).isSound)
        for plan in [VoyageScenes.pro, VoyageScenes.small, VoyageScenes.largest] { #expect(plan.room.isSound) }
    }
}

/// The start page as it is drawn, at rest and while a finger pulls it (A299).
struct VoyageRowTests {
    static let row = VoyageScenes.pages
    static var calm: VoyageRow {
        var made = row
        made.isCalm = true
        return made
    }

    private func far(_ one: SilkPoint, _ other: SilkPoint) -> Double { hypot(one.x - other.x, one.y - other.y) }

    private func most(_ one: SIMD4<Double>, _ other: SIMD4<Double>) -> Double { (0..<4).map { abs(one[$0] - other[$0]) }.max() ?? 0 }

    /// Where the whole photo would stand, whichever part of it is shown.
    private func whole(_ shot: VoyagePicture.Shot) -> SIMD4<Double> {
        let (wide, high) = (shot.place.z / shot.part.z, shot.place.w / shot.part.w)
        return SIMD4(shot.place.x - shot.part.x * wide, shot.place.y - shot.part.y * high, wide, high)
    }

    private func seen(_ thread: VoyagePicture.Thread) -> ArraySlice<SilkPoint> { thread.way.points[thread.part ?? 0...thread.way.points.count - 1] }

    @Test func atRestThePhotoFillsTheScreenAndTheThreadLiesInIt() throws {
        for lies in VoyageScenes.five {
            let picture = Self.row.picture(at: Double(lies.number)), photo = try #require(picture.shots.first), thread = try #require(picture.threads.first)
            #expect(picture.shots.count == 1 && picture.threads.count == 1)
            #expect(photo.place == SIMD4(0, 0, 402, 874) && photo.part == SIMD4(0.2, 0, 0.5, 1) && photo.light == 1.25 && photo.whole == 1 && photo.soft == 0)
            #expect(picture.shade == Self.row.pages[lies.number].photo?.shade && picture.shade?.up == 0)
            #expect(zip(seen(thread), lies.rest.points).allSatisfy { far($0, $1) < 1e-9 && $0.hidden == $1.hidden })
            let cover = lies.rest.isBehind ? "\(lies.number)" : nil
            #expect(thread.cover?.photo == cover && thread.solid == 1)
        }
        #expect(VoyageRow(pages: [], room: VoyageScenes.pro.room).picture(at: 0) == VoyagePicture())
    }

    /// Tilted, the thread moves a little before its photo, what is near the most, and nothing tears. The photo stays where it is.
    @Test(arguments: [SIMD2(1.0, 0.0), SIMD2(-1, 0.6), SIMD2(0.2, -0.3)]) func itAnswersATilt(eye: SIMD2<Double>) throws {
        for lies in VoyageScenes.five {
            let still = Self.row.picture(at: Double(lies.number)), tilted = still.leaning(eye), way = (eye * eye).sum().squareRoot()
            #expect(tilted.shots == still.shots && tilted.shade == still.shade && still.leaning(.zero) == still)
            let (before, after) = (try #require(still.threads.first), try #require(tilted.threads.first))
            #expect(after.light.aside == eye && after.cover == before.cover && after.way.points.count == before.way.points.count)
            let moves = zip(before.way.points, after.way.points).map { SIMD2($1.x - $0.x, $1.y - $0.y) }
            #expect(moves.allSatisfy { ($0 * eye).sum() < 0 && ($0 * $0).sum().squareRoot() <= 6 * way + 1e-9 }, "it goes the wrong way, or too far")
            let near = before.way.points.enumerated().max { $0.element.width < $1.element.width }?.offset ?? 0
            #expect(moves.allSatisfy { ($0 * $0).sum() <= (moves[near] * moves[near]).sum() + 1e-9 }, "what is far moves more than what is near")
            let steps = zip(moves, moves.dropFirst()).map { one, next in ((next - one) * (next - one)).sum().squareRoot() }
            #expect((steps.max() ?? 1) < 0.5 * way, "it tears: \(steps.max() ?? 0)")
        }
    }

    /// „Die Fotos sollen auch nicht einfach da sein sondern vom Faden geholt werden.“ (Fuchs, 1.1.2027): the thread is there first, whole and taut, and
    /// runs into the dark; the photo it brings shows only its lights, and comes out of the dark as it is pulled in.
    @Test func theThreadFetchesTheNextPhoto() throws {
        var lights: [Double] = []
        for pulled in [0.12, 0.3, 0.5, 0.7, 0.88] {
            let picture = Self.row.picture(at: 3 - pulled, VoyageSway(pull: 0.6))
            let next = try #require(picture.shots.first), old = try #require(picture.shots.last)
            #expect(picture.shots.map(\.photo) == ["2", "3"] && picture.threads.count == 2)
            let inTheDark = seen(picture.threads[0])
            #expect(inTheDark.allSatisfy { $0.alpha == 1 && $0.hidden == 0 }, "the thread lies over both photos and is seen all along")
            // Photo beside photo, both as high as the screen, and between them the draft's narrow dark gap (`s1.jpg`). There one's thread ends.
            let held = try #require(inTheDark.last), edge = next.place.x + next.place.z
            #expect(abs(held.x - edge) < 20 && abs(old.place.x - edge - VoyageRoom.gap) < 1e-6, "\(held.x - edge)")
            for shot in [next, old] {
                #expect(shot.place.y == 0 && shot.place.w == 874 && shot.whole == 1)
                #expect(shot.edges == .zero && shot.part == SIMD4(0.2, 0, 0.5, 1))
            }
            #expect(old.light > next.light || pulled >= 0.5)
            lights.append(next.light)
        }
        #expect(lights[0] < 0.55 && lights[1] < 0.8 && zip(lights, lights.dropFirst()).allSatisfy { $0 < $1 }, "\(lights)")
        // And there it fills the screen again.
        #expect(Self.row.picture(at: 2).shots.first?.light == 1.25)
    }

    /// One thread through both photos, pulled or not.
    @Test(arguments: [0, 0.3, 0.62, -0.1]) func betweenTwoPhotosItIsOneThread(pull: Double) throws {
        for place in [0.5, 1.2, 2.9, 3.5] {
            let threads = Self.row.picture(at: place, VoyageSway(pull: pull)).threads
            try #require(threads.count == 2)
            let (one, next) = (Array(seen(threads[0])), Array(seen(threads[1])))
            let end = try #require(one.last), start = next[0]
            #expect(far(end, start) < 1e-9 && end.width == start.width && end.turn == start.turn)
            let corner = remainder(sets(out: one.reversed()) + .pi - sets(out: next), 2 * .pi)
            #expect(abs(corner) < 0.05, "a corner of \(corner) between the photos at \(place)")
            #expect(zip(threads[0].way.points, threads[1].way.points).allSatisfy { far($0, $1) < 1e-9 })
        }
    }

    /// Pulled it comes off the photo and lies straighter; nothing hides it any more.
    @Test func pulledItTightens() {
        func beside(_ pull: Double) -> Double {
            let way = Self.row.picture(at: 2.5, VoyageSway(pull: pull)).threads[0].way.points.filter { $0.x > 0 && $0.x < 402 }
            let first = way[0], last = way[way.count - 1]
            return way.map { abs($0.y - first.y - (last.y - first.y) * ($0.x - first.x) / (last.x - first.x)) }.max() ?? 0
        }
        let swings = [0, 0.2, 0.4, 0.62].map(beside)
        #expect(zip(swings, swings.dropFirst()).allSatisfy { $0 > $1 } && swings[3] < swings[0] * 0.68, "\(swings)")
        let tight = Self.row.picture(at: 2.5, VoyageSway(pull: 0.62)).threads, loose = Self.row.picture(at: 2.5).threads
        #expect(tight.allSatisfy { $0.cover == nil && seen($0).allSatisfy { $0.hidden == 0 } } && loose.contains { $0.cover != nil })
    }

    /// From one photo to the next in a second under a finger that lets go halfway, with the thread's own swing: nothing jumps, neither the photos nor
    /// the silk nor the light.
    @Test(arguments: [false, true]) func nothingJumpsOnTheWay(isCalm: Bool) throws {
        let row = isCalm ? Self.calm : Self.row
        var sway = VoyageSway(), last: VoyagePicture?, lastPlace = 4.0
        for beat in 0...150 {
            let place = 4 - VoyageGlobe.smooth(Double(beat), 5, 65), way = (lastPlace - place) * row.room.step
            // The photos follow the finger.
            let touch = beat < 30 ? SIMD2(110 + (4 - place) * row.room.step, 480) : nil
            if !isCalm { sway.goesOn(by: 1.0 / 60, place: place, speed: (place - lastPlace) * 60, way: way, touch: touch) }
            let now = row.picture(at: place, sway)
            if let last {
                for shot in now.shots {
                    guard let old = last.shots.first(where: { $0.photo == shot.photo }) else {
                        // A photo that was not there begins beside the screen, or under the one that is there.
                        let isUnder = shot.photo != now.shots.last?.photo && now.shots.last.map { $0.solid > 0.95 } == true
                        #expect(isCalm ? isUnder || shot.solid < 0.05 : shot.place.x + shot.place.z < 60 || shot.place.x > 342, "picture \(beat)")
                        continue
                    }
                    let lit = max(abs(old.light - shot.light), abs(old.solid - shot.solid), abs(old.whole - shot.whole) / 3, abs(old.soft - shot.soft))
                    let moved = most(whole(old), whole(shot)), edges = most(old.edges, shot.edges)
                    #expect(moved < 22 && lit < 0.16 && edges < 12, "picture \(beat): \(moved) pt, edges \(edges) pt, light \(lit)")
                }
                if let one = last.threads.last, let other = now.threads.last, one.part == other.part, one.way.points.count == other.way.points.count {
                    #expect(zip(one.way.points, other.way.points).allSatisfy { far($0, $1) < 30 && abs($0.hidden - $1.hidden) < 0.2 }, "picture \(beat)")
                    #expect(hypot(one.light.place.x - other.light.place.x, one.light.place.y - other.light.place.y) < 60, "picture \(beat): the lamp jumps")
                }
            }
            (last, lastPlace) = (now, place)
        }
        // In the end it is the page at rest.
        let end = row.picture(at: 3, sway), rest = row.picture(at: 3)
        #expect(sway.rests && end.shots == rest.shots)
        #expect(zip(end.threads[0].way.points, rest.threads[0].way.points).allSatisfy { far($0, $1) < 0.3 })
    }

    /// Reduce Motion: the photos melt into each other where they are, and no thread moves.
    @Test func calmTheyMeltWhereTheyAre() throws {
        for place in [3.9, 3.5, 3.1] {
            let picture = Self.calm.picture(at: place, VoyageSway(pull: 0.6, lag: 12))
            #expect(picture.shots.allSatisfy { $0.place == SIMD4(0, 0, 402, 874) && $0.light == 1.25 })
            #expect(picture.shots.first?.solid == 1 && picture.shots.last.map { (0...1).contains($0.solid) } == true)
            for thread in picture.threads {
                #expect(VoyageScenes.five[3...4].contains { lies in zip(lies.rest.points, thread.way.points).allSatisfy { far($0, $1) < 1e-9 } })
            }
            #expect(abs(picture.threads.reduce(0) { $0 + $1.solid } - 1) < 0.02)
        }
    }

    /// Beyond the oldest and the newest trip there is no photo: as long as there is more of the one that is seen, it fills the screen.
    @Test func beyondTheLastPhotoItGoesOn() throws {
        let after = try #require(Self.row.picture(at: 4.08).shots.last), before = try #require(Self.row.picture(at: -0.08).shots.first)
        #expect(after.place.x + after.place.z > 402 && after.part.z > 0.5 && after.part.x == 0.2)
        #expect(before.place.x < 0 && before.part.x < 0.2 && abs(before.part.x + before.part.z - 0.7) < 1e-9)
    }

    /// Wherever the finger takes the thread, it comes over as a whole and never in one leap. Once it slid on under a finger that had let go, and what
    /// lay beside that place changed at once, by 76 points from one picture to the next (1.1.2027).
    @Test func itNeverLeapsToTheFinger() {
        for (from, to) in [(4.0, 3.0), (1.0, 0.0), (0.0, 1.0), (2.0, 3.0)] {
            for high in [300.0, 480, 640] {
                var sway = VoyageSway(), last: [SilkPoint] = [], lastPlace = from, most = 0.0
                for beat in 0...70 {
                    let place = from + (to - from) * VoyageGlobe.smooth(Double(beat), 5, 65), way = (lastPlace - place) * Self.row.room.step
                    let touch = beat < 30 ? SIMD2((from > to ? 110 : 300) + (from - place) * Self.row.room.step, high) : nil
                    sway.goesOn(by: 1.0 / 60, place: place, speed: (place - lastPlace) * 60, way: way, touch: touch)
                    let now = Self.row.picture(at: place, sway).threads.last?.way.points ?? []
                    // Beside the photos' own way.
                    if now.count == last.count { most = max(most, zip(last, now).map { hypot($1.x - $0.x - way, $1.y - $0.y) }.max() ?? 0) }
                    (last, lastPlace) = (now, place)
                }
                #expect(most > 1 && most < 26, "from \(from) to \(to), finger at \(high): \(most) pt")
            }
        }
    }

    /// Pulled down beyond its top everything grows: no gap above the photo, and the thread stays where it lies in it.
    @Test func pulledDownItStretches() throws {
        let picture = Self.row.picture(at: 1, VoyageSway(), VoyageRise(height: 874, way: -60)), photo = try #require(picture.shots.first)
        let place = photo.place
        #expect(place.x <= 0 && place.x + place.z >= 402 && abs(place.y) < 60.01 && abs(place.y + place.w - 934) < 0.01)
        let own = VoyageScenes.five[1].rest.points[150], now = Array(seen(picture.threads[0]))[150]
        func share(_ point: SilkPoint, _ place: SIMD4<Double>) -> SIMD2<Double> { SIMD2((point.x - place.x) / place.z, (point.y - place.y) / place.w) }
        let before = share(own, SIMD4(0, 0, 402, 874)), after = share(now, photo.place)
        #expect(abs(before.x - after.x) < 1e-9 && abs(before.y - after.y) < 1e-9)
    }
}

/// How the thread answers the finger (A299).
struct VoyageSwayTests {
    /// A straight thread, so far over the finger at (200, 500).
    private func held(_ over: Double, pull: Double = 0.62, hold: Double = 1) -> (held: Double, points: [SilkPoint]) {
        var points = (0...400).map { SilkPoint(x: Double($0), y: 500 - over, width: 2, blur: 0.5) }
        let sway = VoyageSway(pull: pull, finger: SIMD2(200, 500), hold: hold), held = sway.takes(&points)
        return (held, points)
    }

    /// The draft's page s1: the finger draws the thread, and it runs right through the fingertip. From far away it only leans over.
    @Test func itRunsThroughTheFingertip() {
        for over in [0.0, 40, -90] {
            let (well, points) = held(over)
            #expect(abs(points[200].y - 500) < 0.5 && well > 0.99, "\(over): it lies at \(points[200].y)")
            #expect(abs(points[0].y - (500 - over)) < 12 && abs(points[400].y - (500 - over)) < 12, "its ends stay")
        }
        let far = held(420)
        #expect(far.points[200].y > 80 + 150 && far.points[200].y < 80 + 181 && far.held < 0.01, "\(far.points[200].y)")
        // What is pulled comes nearer, most where the finger is; the slopes stay gentle.
        #expect(far.points[200].width > 4.9 && far.points[0].width > 2.5 && far.points[0].width < 3.5 && far.points[200].blur < 0.02)
        #expect(zip(far.points, far.points.dropFirst()).allSatisfy { abs($0.y - $1.y) < 1.4 })
        // Let go and at rest it is as it was.
        let rest = held(40, pull: 0, hold: 0)
        #expect(rest.held == 0 && rest.points.allSatisfy { $0.y == 460 && $0.width == 2 && $0.blur == 0.5 })
        // No thread beside the finger: nothing to hold.
        var short = (0...50).map { SilkPoint(x: Double($0), y: 100, width: 2) }
        #expect(VoyageSway(pull: 0.3, finger: SIMD2(300, 500), hold: 1).takes(&short) == 0 && short.allSatisfy { $0.y == 100 })
    }

    @Test func itsLightIsThereOnlyWhereItIsHeld() throws {
        let row = VoyageScenes.pages
        /// How much light comes from the silk in all, and where it is brightest.
        func light(_ hold: Double, _ y: Double) throws -> (much: Double, x: Double) {
            let thread = try #require(row.picture(at: 2.5, VoyageSway(pull: 0.6, finger: SIMD2(200, y), hold: hold)).threads.first { thread in
                (thread.part ?? 0...0).contains { abs(thread.way.points[$0].x - 200) < 3 }
            })
            let part = try #require(thread.part), shines = thread.way.shining(thread.glow), best = try #require(part.max { shines[$0] < shines[$1] })
            return (shines[best], thread.way.points[best].x)
        }
        // Beside the finger the thread lies here.
        let way = row.picture(at: 2.5, VoyageSway(pull: 0.6)).threads.flatMap(\.way.points)
        let high = try #require(way.min { abs($0.x - 200) < abs($1.x - 200) }).y
        let (off, on, far) = (try light(0, high), try light(1, high), try light(1, high + 450))
        #expect(on.much > 1.8 * off.much && abs(on.x - 200) < 12 && far.much < 1.1 * off.much, "\(off), \(on), \(far)")
        #expect(row.picture(at: 2).threads.allSatisfy { $0.glow.runs.isEmpty })
    }

    @Test(arguments: [1.0 / 60, 1.0 / 120]) func itTightensUnderTheFingerAndComesToRest(beat: Double) {
        var sway = VoyageSway(), time = 0.0
        #expect(sway.rests)
        while time < 0.4 {
            sway.goesOn(by: beat, place: time / 0.8, speed: 1.25, way: -beat * 300, touch: SIMD2(200 - time * 300, 500))
            time += beat
        }
        #expect(sway.pull > 0.4 && sway.hold > 0.9 && !sway.rests)
        var after = 0.0
        while !sway.rests, after < 5 {
            sway.goesOn(by: beat, place: 1, speed: 0, way: 0, touch: nil)
            after += beat
        }
        #expect(after > 0.5 && after < 2.5, "it rests after \(after) s")
        // A picture that came late moves it on, not away.
        sway.goesOn(by: 3, place: 1.5, speed: 40, way: 0, touch: SIMD2(0, 0))
        #expect(abs(sway.pull) < 2 && abs(sway.lag) < 60)
    }
}
