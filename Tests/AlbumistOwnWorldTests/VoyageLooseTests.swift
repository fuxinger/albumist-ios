import Foundation
import Testing
import AlbumistCore
@testable import AlbumistVoyage

/// „Als ich den Finger vom Bildschirm nehme, hebt sich das lose Ende der roten Seide ganz leicht von der Erdoberfläche“ (Fuchs' script, „Das lose Ende“).
@Suite("The thread's loose end over the earth")
struct VoyageLooseTests {
    private static let room = VoyageRoom(width: 402, height: 874, top: 112, foot: 608), beat = 1 / 30.0

    /// Trips that went anywhere, and the earth in the hand turned to anything.
    private struct Case {
        let name: String
        let web: VoyageWeb
        let rests: VoyageGlobe
        let globe: VoyageGlobe

        /// `near`: two fingers brought the earth nearer by so much.
        init(_ number: Int, near: Double = 1) {
            var seed = UInt64(number) &* 7_919 &+ 13
            func any(_ range: ClosedRange<Double>) -> Double {
                seed = seed &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
                return range.lowerBound + (range.upperBound - range.lowerBound) * Double(seed >> 33) / Double(UInt64(1) << 31)
            }
            let places = (0..<3).map { _ in GeoCoordinate(latitude: any(-45...68), longitude: any(-180...180)) }
            let middle = GeoCoordinate(latitude: any(-60...70), longitude: any(-180...180))
            name = "\(number): \(places) under \(middle)"
            web = VoyageWeb(through: places)
            rests = VoyageGlobe(showing: places[2], width: 402, sky: VoyageGlobe.Sky(top: 62, height: 874))
            globe = VoyageGlobe(middle: middle, radius: 183 * near, centre: SIMD2(201, 454), wide: 0.4355)
        }

        func picture(_ loose: VoyageLoose, on globe: VoyageGlobe? = nil) -> VoyagePicture {
            let lies = VoyageScenes.all.first { $0.rest.isFree && $0.plan.height == 874 } ?? VoyageScenes.all[0]
            let row = VoyageRow(pages: [.init(number: 0, rest: lies.rest, photo: .init(name: "photo", shade: VoyageShade()))], room: room)
            let ground = VoyageGround(globe: globe ?? self.globe, web: web, foot: 934, loose: loose)
            return row.picture(at: 0, VoyageSway(), VoyageRise(height: 874, way: 874), on: ground)
        }
    }

    private static func isSeen(_ point: SilkPoint) -> Bool { point.alpha > 0.25 && point.x > 10 && point.x < 392 && point.y > 60 && point.y < 850 }

    /// Wherever one turned the earth, one calm bow hangs over it: it ends in sight, has no narrow bend, and hardly ever lies across the silk on the ground.
    @Test(arguments: [1, 1.5, 2.4]) func itHangsInOneCalmBow(near: Double) throws {
        var crossed = 0, lost = 0
        for number in 0..<100 {
            let this = Case(number, near: near), loose = VoyageLoose(of: this.web, on: this.globe, near: near, out: 1, time: 6)
            let thread = try #require(this.picture(loose).threads.last).way.points, tip = try #require(thread.last)
            #expect(thread.allSatisfy { $0.x.isFinite && $0.y.isFinite && $0.width > 0 && $0.width < 16 }, "\(this.name)")
            if !Self.isSeen(tip) { lost += 1 }
            if VoyageSinkTests.crossings(thread.filter { $0.alpha > 0.2 }) > 0 { crossed += 1 }
            // Near the eye one sees it from above: there it turns in wide rounds only.
            let close = thread.filter { $0.width > 5 }
            for index in stride(from: 8, to: close.count - 8, by: 4) {
                let (one, here, next) = (close[index - 8].spot, close[index].spot, close[index + 8].spot), (back, on) = (here - one, next - here)
                let turn = abs(atan2(back.x * on.y - back.y * on.x, (back * on).sum())), long = (hypot(back.x, back.y) + hypot(on.x, on.y)) / 2
                guard long < 40 else { continue }
                #expect(turn < 1e-3 || long / turn > 24, "\(this.name): a bend of only \(long / turn) points at \(here)")
            }
        }
        #expect(lost <= 1, "\(lost) of 100 end where nobody sees it")
        #expect(crossed <= 1, "\(crossed) of 100 cross themselves")
    }

    /// The finger leaves: it comes out. The finger comes again: it slips back at once. Never does it jump, and back at the trip nothing of it is left.
    @Test func itComesAndGoesSoftly() throws {
        for number in 0..<5 {
            let this = Case(number), middle = SIMD2(201.0, 420.0)
            var grasp = VoyageGrasp(room: VoyageGrasp.Room(width: 402, height: 874, top: 112, foot: 840)), before: SIMD2<Double>?, most = 0.0
            grasp.ends = this.web
            func runs(_ seconds: Double, _ hand: ((Double) -> SIMD2<Double>)? = nil) throws {
                for step in 1...Int(seconds / Self.beat) {
                    let was = grasp.globe(this.rests)
                    if let hand { grasp.goes(to: hand(Double(step) * Self.beat), this.rests) }
                    grasp.beats(Self.beat, this.rests)
                    // Nothing of it is there, and the silk ends at its place.
                    guard grasp.loose.aim != nil || before != nil else { continue }
                    let now = grasp.globe(this.rests), tip = try #require(this.picture(grasp.loose, on: now).threads.last?.way.points.last).spot
                    // What the earth itself does under it does not count.
                    let turned = VoyageGlobe.angle(VoyageGlobe.vector(was.middle), VoyageGlobe.vector(now.middle)) * now.radius
                    if turned + abs(was.radius - now.radius) + abs(was.centre.y - now.centre.y) < 3, let before {
                        most = max(most, hypot(tip.x - before.x, tip.y - before.y))
                    }
                    before = grasp.loose.aim == nil ? nil : tip
                }
            }
            grasp.takes(at: middle, this.rests)
            try runs(0.8) { middle + SIMD2(-130 * $0, 60 * $0) }
            #expect(grasp.loose.out == 0 && grasp.loose.aim == nil, "it comes while the finger is there")
            grasp.leaves()
            try runs(5)
            #expect(grasp.loose.out == 1 && grasp.alone > 0.99, "\(this.name): \(grasp.loose.out) of it is out")
            grasp.takes(at: middle, this.rests)
            try runs(1.3) { _ in middle }
            #expect(grasp.loose == VoyageLoose(), "\(this.name): the hand has the earth, and it still hangs there")
            grasp.leaves()
            try runs(14)
            #expect(grasp.isStill && grasp.loose == VoyageLoose() && grasp.alone == 0, "\(this.name): it did not go back")
            #expect(most < 48, "\(this.name): its tip jumps by \(most) points")
        }
    }

    /// The page goes back to its photo while it hangs there: the earth has half a second to leave the hand, and the silk is in by then, with nothing cut off.
    @Test func itIsInBeforeThePageGoes() {
        let this = Case(2)
        var grasp = VoyageGrasp(room: VoyageGrasp.Room(width: 402, height: 874, top: 112, foot: 840)), shares: [Double] = []
        grasp.ends = this.web
        grasp.takes(at: SIMD2(201, 420), this.rests)
        for _ in 0..<30 { grasp.beats(Self.beat, this.rests) }
        grasp.leaves()
        for _ in 0..<150 { grasp.beats(Self.beat, this.rests) }
        #expect(grasp.loose.out == 1)
        grasp.lets(go: 0.5)
        while !grasp.isStill, shares.count < 99 {
            shares.append(grasp.loose.out)
            grasp.beats(Self.beat, this.rests)
        }
        shares.append(grasp.loose.out)
        #expect(grasp.loose == VoyageLoose() && shares.count < 18 && zip(shares, shares.dropFirst()).allSatisfy { $0 - $1 < 0.13 }, "\(shares)")
    }

    /// The silk of an older trip goes on and has no free end, and with Reduce Motion nothing comes out by itself. Then the words are soon back.
    @Test(arguments: [false, true]) func onlyTheNewestTripHasOne(isCalm: Bool) {
        let this = Case(3), older = VoyageWeb(through: VoyageGlobeTests.places, at: 2)
        #expect(older.runsOut == nil && this.web.runsOut != nil && VoyageLoose(of: older, on: this.globe, out: 1, time: 3).aim == nil)
        // The only trip has one too, and a newest trip without a place has none.
        let (only, nowhere) = (VoyageWeb(through: [VoyageGlobeTests.places[0]]), VoyageWeb(through: [VoyageGlobeTests.places[0], nil], at: 1))
        #expect(only.runsOut != nil && VoyageLoose(of: only, on: this.globe, out: 1, time: 3).aim != nil && nowhere.runsOut == nil)
        var grasp = VoyageGrasp(room: VoyageGrasp.Room(width: 402, height: 874, top: 112, foot: 840), isCalm: isCalm)
        grasp.ends = isCalm ? this.web : nil
        grasp.takes(at: SIMD2(201, 420), this.rests)
        for _ in 0..<30 { grasp.beats(Self.beat, this.rests) }
        grasp.leaves()
        for _ in 0..<Int((VoyageGrasp.waits + 0.5) / Self.beat) {
            grasp.beats(Self.beat, this.rests)
            #expect(grasp.loose == VoyageLoose())
        }
        #expect(grasp.alone < 1 && !grasp.isStill, "it still waits")
    }

    /// „Eine kleine Welle läuft durch die Faser“: a light runs with it, from the trip's place to the tip, and there it glows up once.
    @Test func aLightRunsToItsTip() throws {
        let this = Case(5)
        var last = 0.0, brightest = (time: 0.0, light: 0.0)
        for step in 1...Int((VoyageLoose.comes + VoyageLoose.stays) / Self.beat) {
            let time = Double(step) * Self.beat, picture = this.picture(VoyageLoose(of: this.web, on: this.globe, out: 1, time: time))
            let thread = try #require(picture.threads.last), tip = try #require(thread.way.points.last).spot
            if let run = thread.glow.runs.last {
                #expect(run.at > max(last, 0.05) && run.at <= 1, "at \(time) s the light is at \(run.at) after \(last)")
                last = run.at
                // One light on its way, and not all of it lit at once.
                let points = thread.way.points, shines = thread.way.shining(thread.glow)
                let lit = points.indices.dropFirst().reduce(0.0) { much, index in
                    let (one, next) = (points[index - 1], points[index])
                    return shines[index] > 1.7 ? much + hypot(next.x - one.x, next.y - one.y) : much
                }
                #expect(lit < 200, "at \(time) s \(lit) points of it are lit")
            }
            let light = picture.sparks.filter { hypot($0.place.x - tip.x, $0.place.y - tip.y) < 0.01 }.map(\.strength).max() ?? 0
            if light > brightest.light { brightest = (time, light) }
        }
        #expect(last > 0.97 && brightest.light > 0.7, "it ends at \(last), and the tip shines with \(brightest.light)")
        #expect(brightest.time > 3.5 && brightest.time < 4.6, "it shines at \(brightest.time) s")
    }
}
