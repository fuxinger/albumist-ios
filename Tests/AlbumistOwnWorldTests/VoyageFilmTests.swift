import Foundation
import Testing
@testable import AlbumistVoyage

/// The first opening, moment by moment (A299): without a jump from the first word to the start page, every photo fetched by the thread.
@Suite("The first opening's film")
struct VoyageFilmTests {
    static let stage = VoyageStageTests.stages[0]
    static let stop = SIMD2(318.0, 352)

    private static func photo(_ trip: Int) -> VoyageTale.Photo {
        VoyageTale.Photo(id: "\(trip)", trip: trip, day: 16_000 + trip * 200, spot: SIMD2(Double(trip), 10), worth: 0.8, month: 5)
    }

    /// Nine trips, each in another kind of photo: three that are looked at in calm, three that hurry past; then one goes back to where the first one was.
    private static func film(isCalm: Bool, on stage: VoyageStage = stage) -> VoyageFilm {
        let all = (0..<9).map(photo), kinds: [VoyageScenes.Kind] = [.rock, .sea, .town, .nothing, .rock, .portrait, .rock, .sea, .town]
        let tale = VoyageTale(parts: [.calm(all[0]), .calm(all[7]), .calm(all[8]), .quick([all[1], all[2], all[3]]),
                                      .again(all[0], all[4], isSamePlace: true), .calm(all[5]), .arrival(all[6])])
        let photos = zip(all, kinds).reduce(into: [String: VoyageFilm.Photo]()) {
            $0[$1.0.id] = VoyageFilm.Photo(view: VoyageStageTests.view($1.1, on: stage))
        }
        // An upright photo of three to four: the page shows all its height, the stage all its width.
        let wide = stage.width / stage.height / 0.75, high = stage.photo / stage.width * 0.75
        let page = CGRect(x: 0.5 - wide / 2, y: 0, width: wide, height: 1), onStage = CGRect(x: 0, y: (1 - high) * 0.45, width: 1, height: high)
        let shown = VoyageRow.Photo(name: "6", part: SIMD4(page.minX, page.minY, page.width, page.height))
        let newest = VoyageFilm.Newest(rest: VoyageScenes.five[4].rest, photo: shown, page: SIMD2(stage.width, stage.height),
                                       growth: stage.growth(stage: onStage, page: page, pageHeight: stage.height))
        var film = VoyageFilm(VoyageTaleScore(tale), photos: photos, newest: newest, on: stage, isCalm: isCalm)
        film.since = VoyageFilm.words
        return film
    }

    static let moving = film(isCalm: false)
    static let calm = film(isCalm: true)
    /// On an iPhone SE.
    static let small = film(isCalm: false, on: VoyageStageTests.stages[1])

    func now(_ time: Double) -> VoyageFilm.Now { VoyageFilm.Now(time: time, stop: Self.stop, years: (line: Self.stage.line, gaps: [70...150, 250...330])) }

    /// How far a thread is from where it was: the furthest way of one of its points that is seen to the nearest one of the other.
    private func off(_ one: VoyagePicture.Thread, _ other: VoyagePicture.Thread) -> Double {
        func seen(_ point: SilkPoint) -> Bool { point.alpha > 0.1 && point.x > 0 && point.x < 402 && point.y > 0 && point.y < 874 }
        let all = other.way.points
        return one.way.points.filter(seen).enumerated().filter { $0.offset.isMultiple(of: 4) }.map { _, point in
            all.map { hypot($0.x - point.x, $0.y - point.y) }.min() ?? 999
        }.max() ?? 0
    }

    // MARK: In the dark

    @Test("Silk rises out of the dark and becomes the full stop of the first sentence, and crosses neither")
    func theThreadIsTheFullStop() throws {
        for stage in VoyageStageTests.stages {
            // Where the app's letters have it on an iPhone 18 Pro: at 367, 300 (picture of 2 January 2027).
            let film = VoyageFilm(on: stage), stop = SIMD2(stage.width * 0.913, stage.height * 0.343)
            func dark(_ time: Double) -> VoyagePicture { film.dark(.init(time: time, stop: stop)) }
            #expect(film.acts.isEmpty && film.picture(.init(stop: stop)) == VoyagePicture() && dark(0).threads[0].way.points.isEmpty)
            let lengths = [1.0, 2, 3, 4.6].map { dark($0).threads[0].way.length }
            #expect(zip(lengths, lengths.dropFirst()).allSatisfy { $0 < $1 } && lengths[3] > 600)
            let end = dark(VoyageFilm.words), way = end.threads[0].way.points, tip = try #require(way.last), dot = try #require(end.threads.last).way.points
            #expect(end.threads.count == 2 && hypot(tip.x - stop.x, tip.y - stop.y) < 8, "the thread ends at \(tip)")
            #expect(dot.allSatisfy { hypot($0.x - stop.x, $0.y - stop.y) < 2.2 && $0.alpha == 1 })
            // The first sentence ends at its tip. Around the second one it swings in one wide bow, at every iPhone's size.
            // (Its last line is short: there the silk may come in a little.)
            let second = 0.481 * stage.height...0.58 * stage.height, side = 40 * stage.width / 402
            let over = way.filter { second.contains($0.y) && $0.x + $0.width / 2 > side - 8 && $0.x - $0.width / 2 < stage.width - side + 8 }
            #expect(!way.contains { $0.y < stop.y - 4 } && over.isEmpty, "\(over.count) points over the second sentence, from \(over.first?.spot ?? stop)")
            #expect(way.contains { second.contains($0.y) && $0.x < side } && way.contains { $0.y > second.upperBound && $0.x > stage.width * 0.8 })
            // „Nicht so ganz gerade auf dem Punkt landen“ (Fuchs, 2 January 2027): it comes to it in a bow.
            func heads(before far: Double) -> Double {
                var (at, gone) = (way.count - 1, 0.0)
                while gone < far, at > 6 { (gone, at) = (gone + hypot(way[at].x - way[at - 1].x, way[at].y - way[at - 1].y), at - 1) }
                return atan2(way[at].y - way[at - 5].y, way[at].x - way[at - 5].x)
            }
            let turned = [150.0, 110, 70, 30, 2].map { heads(before: $0 * stage.width / 402) * 180 / .pi }
            #expect(abs(turned[0] - turned[4]) > 60 && zip(turned, turned.dropFirst()).allSatisfy { $0 > $1 }, "it lands straight: \(turned)")
        }
    }

    @Test("From the words to the first photo: the same silk goes on")
    func theWordsGoOverIntoTheFilm() throws {
        let dark = VoyageFilm(on: Self.stage).dark(now(VoyageFilm.words)), first = Self.moving.picture(now(0))
        #expect(first.shots.count == 1 && first.shots[0].light == 0, "there is a photo at once")
        let jump = max(off(dark.threads[0], first.threads[0]), off(first.threads[0], dark.threads[0]))
        #expect(jump < 4, "the silk jumps by \(jump) pt")
        #expect(first.threads.count == 2 && zip(first.threads[1].way.points, dark.threads[1].way.points).allSatisfy { hypot($0.x - $1.x, $0.y - $1.y) < 1e-9 })
    }

    // MARK: The photos

    /// „Die Fotos sollen auch nicht einfach da sein sondern vom Faden geholt werden.“ (Fuchs, 1.1.2027)
    @Test("Every photo is fetched: the thread is in the dark first, where the photo then begins to glimmer, and pulls it up")
    func theThreadFetchesEveryPhoto() throws {
        for act in Self.moving.acts.dropFirst() {
            let scene = act.scene, id = scene.photo.id
            func there(_ time: Double) throws -> (shot: VoyagePicture.Shot, thread: VoyagePicture.Thread) {
                let picture = Self.moving.picture(now(time))
                return (try #require(picture.shots.last { $0.photo == id }), try #require(picture.threads.last))
            }
            // Where it hangs beside the one before for a moment it glimmers already meanwhile.
            let isHung = scene.hangs > 0, dark = try there(scene.from + (isHung ? 0.6 : 1) * scene.runs - 0.07).shot
            let before = try there(scene.caught - 0.07), caught = try there(scene.caught + 0.12 * scene.comes), stands = try there(scene.stands)
            #expect(dark.light < 0.01 && before.shot.light < (isHung ? 0.45 : 0.01) && caught.shot.light > 0.01, "photo \(id): \(dark.light)")
            #expect(caught.shot.light < (isHung ? 0.6 : 0.5) && stands.shot.light > 1.2, "photo \(id): \(caught.shot.light), \(stands.shot.light)")
            // Its tip has arrived where the photo will begin, and holds it there.
            for moment in [before, caught] {
                let tip = try #require(moment.thread.way.points.first), place = moment.shot.place
                #expect(tip.x > place.x - 20 && tip.x < place.x + place.z + 20 && tip.y > place.y - 20 && tip.y < place.y + place.w + 20, "photo \(id): \(tip)")
            }
            #expect(before.shot.place.z < 0.61 * stands.shot.place.z && abs(stands.shot.place.z - 402) < 1, "it does not come nearer")
            #expect(moment(of: id, grows: scene), "photo \(id) goes back on its way")
        }
    }

    /// It only ever comes nearer.
    private func moment(of id: String, grows scene: VoyageTaleScore.Scene) -> Bool {
        let wide = stride(from: scene.caught, through: scene.stands, by: 0.05).compactMap { time in
            Self.moving.picture(now(time)).shots.last { $0.photo == id }?.place.z
        }
        return zip(wide, wide.dropFirst()).allSatisfy { $0 <= $1 + 1e-9 }
    }

    /// His script: „Die Spitze zieht weiter. Der Faden gleitet aus ihm heraus, während bereits das nächste aus der Dunkelheit auftaucht.“
    @Test("It is one thread: where it left the photo before it turns around, and runs on from there to the next one")
    func itRunsOnFromThePhotoBefore() throws {
        for act in Self.moving.acts.dropFirst() where act.scene.hangs == 0 {
            var seen = 0
            for time in stride(from: act.scene.from + 0.02, to: act.scene.caught, by: 0.04) {
                let threads = Self.moving.picture(now(time)).threads
                guard threads.count == 2, let left = threads[0].way.points.last, let comes = threads[1].way.points.last else { continue }
                // It turns outside the screen: no end of it is ever seen there.
                let isOutside = left.x < -20 && comes.x < -20 || left.x > 422 && comes.x > 422
                let isLine = act.number - 1 == Self.moving.score.again?.scene
                #expect(isOutside && abs(left.x - comes.x) < 30 && (!isLine || abs(left.y - comes.y) < 30),
                        "photo \(act.number), \(time) s: it left at \(left.spot) and comes from \(comes.spot)")
                seen += 1
            }
            #expect(seen > 3, "photo \(act.number): \(seen)")
            // Once it stands the silk leaves it at its own side.
            let rests = try #require(Self.moving.picture(now(act.scene.stands + 0.3)).threads.last?.way.points.last)
            #expect((rests.x > 201) == (act.lie.near.last.map { $0.x > 201 }), "photo \(act.number) stands with its silk at \(rests)")
        }
    }

    /// Fuchs' words for the film: „Das erste Foto entfernt sich ein wenig … während bereits das nächste aus der Dunkelheit auftaucht“. In the film of
    /// 2 January the old photo had gone out in the same place where the next one glimmered a moment later.
    @Test("Two photos at once: as the thread has the next one the one before is still seen, drawn back to the other side")
    func theOldPhotoIsStillThere() throws {
        for act in Self.moving.acts.dropFirst() {
            let shots = Self.moving.picture(now(act.scene.caught + 0.05)).shots
            try #require(shots.count == 2, "photo \(act.number): \(shots.count)")
            let middles = shots.map { $0.place.x + $0.place.z / 2 }, foot = try #require(Self.moving.turn(before: act)).spot.x
            #expect(shots[0].light > 0.6 && shots[1].light > 0, "photo \(act.number): \(shots.map(\.light))")
            // The silk comes from the side of the old photo and goes past it to the new one.
            #expect((middles[1] - middles[0]) * (foot < 201 ? 1 : -1) > 110, "photo \(act.number), its silk from \(foot): \(middles)")
            let seen = Self.moving.picture(now(act.scene.caught + 0.25)).shots
            #expect(seen.count == 2 && seen[0].light > 0.1, "photo \(act.number): the old one is gone already")
        }
    }

    /// After the two years the silk slides off their line to its end and runs on from there. In the film of 2 January the new thread crossed the line,
    /// which stood there until it was suddenly gone.
    @Test("The next thread never crosses the line of the years: that slides off to its end first")
    func theLineOfTheYearsSlidesOff() throws {
        let again = try #require(Self.moving.score.again), scene = Self.moving.score.scenes[again.scene], low = Self.stage.top + Self.stage.photo + 20
        var ends: [Double] = []
        for time in stride(from: scene.leaves, to: scene.gone, by: 1.0 / 60) {
            let threads = Self.moving.picture(now(time)).threads
            guard threads.count == 2 else { continue }
            // Where the line of the years is, under the photo and on the screen.
            func seen(_ thread: VoyagePicture.Thread) -> [SilkPoint] {
                thread.way.points.filter { $0.alpha > 0.1 && $0.x > 0 && $0.x < 402 && $0.y > low && $0.y < 874 }
            }
            let line = seen(threads[0]), next = seen(threads[1])
            ends.append(line.map(\.x).max() ?? 0)
            let near = next.map { one in line.map { hypot($0.x - one.x, $0.y - one.y) }.min() ?? 999 }.min() ?? 999
            #expect(near > 6, "\(time - scene.leaves) s: they touch")
        }
        // From its far end to the one where the next thread sets out.
        let isLeft = Self.moving.acts[again.scene].lie.side == .right
        #expect(ends.count > 30 && ends[0] > 380 && ends.last == 0 && isLeft)
        // Between the two years' own places, 80 points wide, there is none of it anyway.
        #expect(zip(ends, ends.dropFirst()).allSatisfy { $1 < $0 + 3 && $0 - $1 < 125 }, "it does not slide: \(ends.map(Int.init))")
        #expect((9...20).contains(ends.count { $0 > 0 && $0 < 380 }), "too quick to be seen, or too slow: \(ends.map(Int.init))")
    }

    @Test("The newest photo has no edge above or under it while it grows over the page")
    func theNewestPhotoGrowsWithoutAnEdge() throws {
        let score = Self.moving.score
        var seen = 0
        for time in stride(from: score.grows, to: score.grows + VoyageTaleScore.growing, by: 1.0 / 60) {
            let shot = try #require(Self.moving.picture(now(time)).shots.last), above = shot.place.y, under = 874 - shot.place.y - shot.place.w
            for (gap, soft) in [(above, shot.edges.y), (under, shot.edges.w)] where gap > 0.3 {
                #expect(soft >= min(2.5 * gap, 60) && shot.whole == 0, "\(time - score.grows) s: \(gap) pt of dark, and it melts over \(soft)")
                seen += 1
            }
        }
        let rests = try #require(Self.moving.picture(now(score.arrives)).shots.last)
        #expect(seen > 120 && rests.whole == 1 && rests.edges == SIMD4(repeating: 0) && rests.place == SIMD4(0, 0, 402, 874))
    }

    /// What he did not want to see: a photo as a hard box on black (Fuchs, 31.12.2026).
    @Test("A photo is never a box: as long as one sees its sides they melt into the dark, and on the stage it has none")
    func aPhotoIsNeverABox() throws {
        for act in Self.moving.acts {
            let id = act.scene.photo.id, rests = min(act.scene.leaves, act.scene.stands + 3.3) - 0.01
            var hard = 0.0, seen = 0
            for time in stride(from: act.scene.from, through: rests, by: 1.0 / 30) {
                guard let shot = Self.moving.picture(now(time)).shots.last(where: { $0.photo == id }), shot.light > 0.1 else { continue }
                for (gap, soft) in [(shot.place.x, shot.edges.x), (402 - shot.place.x - shot.place.z, shot.edges.z)] where gap > 0.5 {
                    hard = max(hard, min(2.5 * gap, 0.2 * shot.place.z) - soft)
                    seen += 1
                }
            }
            #expect(seen > 10 && hard <= 0, "photo \(id): a side is \(hard) pt too hard, seen \(seen) times")
            let shot = try #require(Self.moving.picture(now(rests)).shots.last { $0.photo == id })
            #expect(max(shot.edges.x, shot.edges.z, shot.place.x) < 0.01, "photo \(id) rests with a side: \(shot.edges), \(shot.place)")
        }
    }

    /// In short windows around every change, sixty pictures a second: the silk and the photos move, they never jump.
    @Test("Nothing jumps")
    func nothingJumpsInTheFilm() throws {
        let score = Self.moving.score
        var moments = Self.moving.acts.flatMap { act in [act.scene.caught, act.scene.caught + 0.4 * act.scene.comes, act.scene.stands, act.scene.leaves] }
        // Where a loop begins to hang, and where it is pulled.
        moments += Self.moving.acts.filter { $0.scene.hangs > 0 }.flatMap { [$0.scene.from + $0.scene.runs, $0.scene.caught - 0.24, $0.scene.caught - 0.12] }
        moments += [score.grows, score.grows + 1.5, score.arrives - 1, score.arrives] + (score.again.map { [$0.stands, $0.stands - 1.2] } ?? [])
        for moment in moments where moment < score.arrives + 1 {
            var last: VoyagePicture?
            for beat in -3...3 {
                let time = moment + Double(beat) / 60, picture = Self.moving.picture(now(time))
                #expect(picture.shots.count <= 3 && picture.threads.count <= 3, "\(time) s: \(picture.shots.count) photos at once")
                if let last {
                    for shot in picture.shots {
                        guard let was = last.shots.last(where: { $0.photo == shot.photo }) else {
                            #expect(shot.light < 0.1 || shot.solid < 0.1, "\(time) s: photo \(shot.photo) is simply there")
                            continue
                        }
                        let lit = max(abs(was.light - shot.light), abs(was.solid - shot.solid)), grown = abs(was.place.z - shot.place.z)
                        #expect(lit < 0.2 && grown < 26, "\(time) s: photo \(shot.photo) jumps by \(lit), \(grown) pt")
                    }
                    if picture.threads.count == last.threads.count {
                        // Where it runs ahead there is more of it with each picture, and where it leaves, less.
                        let jumps = zip(picture.threads, last.threads).map { min(off($0, $1), off($1, $0)) }
                        #expect(jumps.allSatisfy { $0 < 34 }, "\(time) s: the silk jumps by \(jumps) pt")
                    }
                }
                last = picture
            }
        }
    }

    // MARK: The end

    /// „Am nächsten Morgen: Sofort ist Rom da.“ The last picture is the start page's first one: same photo, same thread, same light.
    @Test("It ends exactly as the start page begins", arguments: [false, true])
    func itEndsAsTheStartPage(isCalm: Bool) throws {
        let film = isCalm ? Self.calm : Self.moving, newest = try #require(film.newest), end = film.picture(now(film.score.arrives))
        var row = VoyageRow(pages: [.init(number: 0, rest: newest.rest, photo: newest.photo)], room: VoyageScenes.pro.room, isCalm: isCalm)
        if !isCalm { row.breath = VoyageBreath(page: 0, time: VoyageBreath.told) }
        let page = row.picture(at: 0), photo = try #require(end.shots.last), first = try #require(page.shots.first)
        #expect(end.shots.count == 1 && end.threads.count == 1 && photo.whole == 1 && photo.solid == 1 && photo.light == first.light && photo.corners == 0)
        for side in 0..<4 { #expect(abs(photo.place[side] - first.place[side]) < 1e-6 && abs(photo.part[side] - first.part[side]) < 1e-9) }
        #expect(end.shade == page.shade)
        let (silk, lies) = (end.threads[0], page.threads[0])
        #expect(silk.way.points.count == newest.rest.points.count)
        for (one, other) in zip(silk.way.points, lies.way.points) {
            #expect(hypot(one.x - other.x, one.y - other.y) < 0.05 && abs(one.width - other.width) < 1e-6 && one.hidden == other.hidden)
        }
        #expect(silk.light == lies.light && silk.shadow == lies.shadow && silk.cover?.photo == lies.cover?.photo && silk.glow == lies.glow)
        let (glows, ember) = (try #require(end.sparks.last), try #require(page.sparks.first))
        #expect(end.sparks.count == 1 && abs(glows.strength - ember.strength) < 0.005 && abs(glows.reach - ember.reach) < 0.1, "\(glows), \(ember)")
        #expect(hypot(glows.place.x - ember.place.x, glows.place.y - ember.place.y) < 0.1 && ember.strength > (isCalm ? 0.12 : 0.7))
    }

    @Test("Reduce Motion: no photo and no thread moves, they only melt into each other")
    func theCalmFilm() throws {
        let film = Self.calm
        for act in film.acts.dropLast() {
            let all = [0.3, 0.6, 0.9, 1].map { film.picture(now(act.scene.caught + $0 * act.scene.comes)) }
            let places = Set(all.flatMap(\.shots).filter { $0.photo == act.scene.photo.id }.map(\.place))
            #expect(places == [Self.stage.place], "photo \(act.scene.photo.id) moves")
            let ways = all.compactMap(\.threads.last).map { $0.way.points.map { SIMD2($0.x, $0.y) } }
            #expect(ways.allSatisfy { $0 == ways[0] }, "the thread of photo \(act.scene.photo.id) moves")
            #expect(zip(all, all.dropFirst()).allSatisfy { ($0.shots.last?.solid ?? 0) <= ($1.shots.last?.solid ?? 0) })
        }
    }

    @Test("Of two photos of one place the finger shows as much of each as it asks for")
    func betweenTwoYears() throws {
        let again = try #require(Self.moving.score.again), years = Self.stage.line
        for (blend, photos) in [(0.0, ["4"]), (0.5, ["0", "4"]), (1, ["0"])] {
            var asked = now(again.stands + 0.5)
            (asked.blend, asked.hand, asked.pressed) = (blend, 200, 1)
            let picture = Self.moving.picture(asked), silk = try #require(picture.threads.last)
            let line = silk.way.points.filter { abs($0.y - years) < 32 && $0.x > 0 && $0.x < 402 }
            #expect(picture.shots.suffix(2).map(\.photo).filter(["0", "4"].contains) == photos)
            // The line gives way under the finger, and leaves the years free.
            let side = line.filter { $0.x > 335 }.map { abs($0.y - years) }.max() ?? 99
            #expect(line.contains { abs($0.x - 200) < 6 && $0.y > years + 19 } && side < 9, "beside the newer year it lies \(side) pt off the line")
            #expect(line.filter { $0.x > 80 && $0.x < 140 }.allSatisfy { $0.alpha < 0.05 })
        }
    }
}

extension VoyageFilmTests {
    /// They come and go as round lights that open and close, no boxes with soft sides: as long as a side is on the stage it is dark there. And once the eye
    /// opens, no thin dark frame is left around the screen.
    @Test("Photos open and close like an eye") func photosOpenLikeAnEye() {
        for time in stride(from: 0, through: Self.moving.score.grows, by: 1.0 / 30) {
            for shot in Self.moving.picture(now(time)).shots where shot.light > 0.1 {
                let (left, right) = (shot.place.x, 402 - shot.place.x - shot.place.z)
                #expect(max(left, right) < 3 || shot.oval > 0.9, "photo \(shot.photo) is a box at \(time): \(shot.oval), \(shot.place)")
                let dark = max(left + shot.edges.x, right + shot.edges.z, shot.place.y + shot.edges.y)
                #expect(shot.oval > 0.8 || dark < 1, "photo \(shot.photo) stands in a dark frame of \(dark) at \(time): \(shot.oval)")
            }
        }
    }
}
