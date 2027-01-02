import Foundation
import Testing
import AlbumistTestSupport
@testable import AlbumistVoyage

/// The silk thread of „Eine Reise durch deine Reisen“ (A299) before the graphics chip draws it. The numbers called the draft's come from the
/// draft's own program (A289), whose pictures Fuchs saw: the same way and the same fibres.
struct SilkTests {
    static let knots = [SilkPoint(x: -23, y: 43), SilkPoint(x: 27, y: 31), SilkPoint(x: 63, y: 18, width: 3.4, blur: 0.5, light: 0.9, hidden: 1),
                        SilkPoint(x: 93, y: 34, width: 4.2, alpha: 0.8, hidden: 1), SilkPoint(x: 120, y: 44, width: 5, light: 1.1),
                        SilkPoint(x: 173, y: 18, width: 6)]
    /// As many points as the draft's program made.
    static let pieces = zip(knots, knots.dropFirst()).map { max(2, Int((hypot($0.x - $1.x, $0.y - $1.y) * 1.25 / 1.6).rounded(.up))) }
    static let way = SilkWay(through: knots, pieces: pieces)
    static let yarn = SilkYarn()

    private func same(_ mine: [Double], _ draft: [Double], _ off: Double = 1e-4) -> Bool {
        mine.count == draft.count && zip(mine, draft).allSatisfy { abs($0 - $1) < off }
    }

    @Test func theWayIsTheDrafts() {
        #expect(Self.way.points.count == 169)
        let draft: [Int: [Double]] = [0: [-23, 43, 2.6, 0, 1, 1, 0], 1: [-21.77791, 42.70827, 2.6, 0, 1, 1, 0], 17: [-1.821295, 38.19013, 2.6, 0, 1, 1, 0],
                                      40: [25.8836, 31.33092, 2.6, 0, 1, 1, 0],
                                      77: [69.93619, 19.81545, 3.50096, 0.4368999, 0.9747599, 0.91262, 1], 168: [173, 18, 6, 0, 1, 1, 0]]
        for (index, numbers) in draft {
            let point = Self.way.points[index]
            #expect(same([point.x, point.y, point.width, point.blur, point.alpha, point.light, point.hidden], numbers), "\(index): \(point)")
        }
    }

    /// Every thread is made of the same silk: one table, whatever the way (the draft's rules, its look is held by `SilkPictureTests` on the Mac).
    @Test func oneTableHoldsTheFibresOfEveryThread() {
        #expect(Self.yarn.table.count == SilkYarn.fibres * SilkYarn.places && Self.yarn.kinds.count == SilkYarn.fibres)
        #expect(Self.yarn.orders.map(\.count) == SilkYarn.Bundle.all.map { $0 * SilkYarn.places })
        #expect(Self.yarn == SilkYarn() && Self.yarn != SilkYarn(seed: 12))
        for lies in Self.yarn.table { #expect(abs(lies.x) < 2.6 && abs(lies.y) < 0.67 && (lies * lies).sum().isFinite) }
        for kind in Self.yarn.kinds {
            #expect((0.0179...0.0381).contains(kind.x) && (0...1).contains(kind.y) && abs(kind.z) < 3.5 && [0, 1, 2].contains((kind.w * 3).rounded()))
        }
        // Only every fifth one may stand off where the thread is thin: fine silk lies smoother.
        #expect(Self.yarn.kinds.enumerated().allSatisfy { $0.offset % 5 == 0 ? $0.element.z >= 0 : $0.element.z <= 0 })
        #expect(Self.yarn.kinds.count { abs($0.z) > 0 } > 20)
    }

    @Test(arguments: SilkYarn.Bundle.all.indices) func everyFibreLiesOnceAtEveryPlaceFromTheBackToTheFront(bundle: Int) {
        let count = SilkYarn.Bundle.all[bundle], places = SilkYarn.places, yarn = Self.yarn
        for place in stride(from: 0, to: places, by: 5) {
            let line = (0..<count).map { Int(yarn.orders[bundle][$0 * places + place]) }
            #expect(Set(line) == Set(0..<count), "place \(place)")
            let near = line.map { fibre in
                let turned = 2 * Double.pi * ((Double(place) + 0.5) / Double(SilkYarn.steps) + Double(yarn.kinds[fibre].w))
                let own = Double(yarn.table[fibre * places + place].y + yarn.table[fibre * places + (place + 1) % places].y) / 2
                return 0.27 * cos(turned) + own + (abs(yarn.kinds[fibre].z) > 1.8 ? 0.3 : 0)
            }
            #expect(zip(near, near.dropFirst()).allSatisfy { $0 <= $1 + 1e-5 }, "place \(place)")
        }
    }

    /// The table is round: where it ends it begins anew, and no fibre jumps there. How much it changes is what the chip gives the fibre its lean by.
    @Test func afterItsRoundTheSilkGoesOnWithoutASeam() {
        let places = SilkYarn.places
        for fibre in 0..<SilkYarn.fibres {
            let line = Self.yarn.table[(fibre * places)..<((fibre + 1) * places)].map { SIMD2(Double($0.x), Double($0.y)) }
            func step(_ place: Int) -> Double { let way = line[(place + 1) % places] - line[place]; return (way * way).sum().squareRoot() }
            let most = (0..<places - 1).map(step).max() ?? 0
            #expect(step(places - 1) <= most + 1e-6 && most < 0.5, "fibre \(fibre): \(step(places - 1)) after at most \(most)")
            for place in stride(from: 0, to: places, by: 41) {
                let change = (line[(place + 1) % places] - line[(place + places - 1) % places]) * (Double(SilkYarn.steps) / 2)
                let told = Self.yarn.table[fibre * places + place]
                #expect(abs(change.x - Double(told.z)) < 1e-3 && abs(change.y - Double(told.w)) < 1e-3)
            }
        }
    }

    /// A fine thread is smooth, with a long, lazy turn and few fibres; close by its three plies show.
    @Test func thickSilkIsMadeOfMoreFibresThanFineSilk() {
        #expect(SilkYarn.near(2.6) == 0 && SilkYarn.near(13) == 1 && abs(SilkYarn.near(8.25) - 0.5) < 1e-9)
        #expect(abs(SilkYarn.turns(along: 44.2, width: 2.6) - 1) < 1e-9 && abs(SilkYarn.turns(along: 260, width: 40) - 1) < 1e-9)
        #expect(SilkYarn.fibres(width: 0.5, blur: 0) == 30 && SilkYarn.fibres(width: 9, blur: 0) == 137 && SilkYarn.fibres(width: 60, blur: 0) == 300)
        #expect(SilkYarn.fibres(width: 60, blur: 9) < 50, "out of focus nobody sees so many")
        #expect([30, 48, 49, 88, 160, 161, 300, 999].map(SilkYarn.Bundle.holding) == [3, 3, 2, 2, 1, 0, 0, 0])
    }

    // MARK: Its way

    /// A thread that moves keeps its points: the same number in every pose, whatever the way.
    @Test func aMovingThreadKeepsItsPoints() {
        let moved = Self.knots.enumerated().map { SilkPoint(x: $1.x * 1.7 + 40, y: $1.y + Double($0) * 13, width: $1.width) }
        #expect(SilkWay(through: moved, pieces: Self.pieces).points.count == Self.way.points.count)
        #expect(SilkWay(through: moved).points.count > SilkWay(through: Self.knots).points.count)
    }

    /// Points as far apart as the silk is thick there, on the same way.
    @Test func itsPointsLieAsCloseAsItIsThick() {
        let even = Self.way.evened()
        #expect(even.points.first == Self.way.points.first && even.points.last == Self.way.points.last && abs(even.length - Self.way.length) < 1)
        for (one, next) in zip(even.points, even.points.dropFirst().dropLast()) {
            let long = hypot(next.x - one.x, next.y - one.y)
            #expect(long < SilkWay.step(max(one.width, next.width)) + 1e-6 && long > 1.2, "\(long) at a width of \(one.width)")
        }
        #expect(SilkWay(through: []).evened().points.isEmpty && SilkWay(through: [SilkPoint(x: 1, y: 1)]).evened().points.count == 1)
    }

    /// Two stretches of a thread made one after the other fit: the fibres go on where they were.
    @Test func itsFibresGoOnFromOneStretchToTheNext() throws {
        let whole = Self.way.spun(), half = Self.way.points.count / 2
        let first = SilkWay(points: Array(Self.way.points[...half])).spun(), seam = try #require(first.points.last).turn
        let second = SilkWay(points: Array(Self.way.points[half...])).spun(from: seam)
        #expect(whole.points.first?.turn == 0 && zip(whole.points, whole.points.dropFirst()).allSatisfy { $0.turn < $1.turn })
        #expect(zip(first.points + second.points.dropFirst(), whole.points).allSatisfy { abs($0.turn - $1.turn) < 1e-9 })
    }

    @Test func itPassesEveryKnotAndNeverBreaks() throws {
        for (index, knot) in Self.knots.enumerated() {
            let at = Self.pieces.prefix(index).reduce(0, +)
            #expect(hypot(Self.way.points[at].x - knot.x, Self.way.points[at].y - knot.y) < 1e-6)
        }
        // Two knots on one spot, a single one, none.
        let twice = SilkWay(through: [SilkPoint(x: 5, y: 5), SilkPoint(x: 5, y: 5), SilkPoint(x: 90, y: 5)])
        #expect(twice.evened().spun().shimmering().points.allSatisfy { $0.x.isFinite && $0.y.isFinite && $0.turn.isFinite && $0.light.isFinite })
        #expect(SilkWay(through: [SilkPoint(x: 1, y: 1)]).points.count == 1 && SilkWay(through: []).points.isEmpty)
        #expect(SilkWay(through: []).spun().tapered().lost(above: 0, whole: 9).fading(over: 9).shimmering().veiled(0.5).points.isEmpty)
    }

    @Test func theFreeEndGrowsThinAndNothingElse() throws {
        let made = Self.way.tapered(over: 26)
        #expect(try #require(made.points.last).width < 0.5)
        #expect(made.points.first == Self.way.points.first && made.points.count == Self.way.points.count)
        let end = made.points.suffix(12).map(\.width)
        #expect(zip(end, end.dropFirst()).allSatisfy { $0 >= $1 - 0.05 }, "\(end)")
        // So much more hangs on it: the end is not here.
        #expect(Self.way.tapered(over: 26, after: 26) == Self.way)
        let sheen = Self.way.shimmering()
        #expect(sheen.points.allSatisfy { (0.5...1.6).contains($0.light) } && Set(sheen.points.map(\.light)).count > 100)
    }

    /// Under the clock it is lost, in the distance it comes out of nothing, and where the photo has melted into the dark nothing hides it.
    @Test func itIsLostWhereThePictureEnds() throws {
        let lost = Self.way.lost(above: 20, whole: 40), far = Self.way.fading(over: 60)
        #expect(lost.points.filter { $0.y <= 20 }.allSatisfy { $0.alpha == 0 })
        #expect(zip(lost.points, Self.way.points).allSatisfy { $0.y < 40 || $0.alpha == $1.alpha })
        #expect(Self.way.lost(above: 20, whole: 40, by: 0) == Self.way)
        #expect(far.points.first?.alpha == 0 && far.points.last?.alpha == 1)
        let early = far.points.prefix(25).map(\.alpha)
        #expect(zip(early, early.dropFirst()).allSatisfy { $0 <= $1 })
        let hidden = SilkWay(through: [SilkPoint(x: 0, y: 0), SilkPoint(x: 0, y: 100)]).hidden(in: SIMD4(0, 0, 50, 100), melts: 0.8, by: 0.5)
        #expect(hidden.points.first?.hidden == 0.5 && hidden.points.last?.hidden == 0)
        #expect(hidden.points.filter { $0.y < 80 }.allSatisfy { $0.hidden == 0.5 })
        #expect(try #require(hidden.points.first { $0.y > 89 }).hidden < 0.28)
    }

    /// As many numbers as the graphics chip reads, in the same order, and every program the app asks it for.
    @Test func swiftAndTheChipAgreeOnTheNumbers() throws {
        let text = SilkShader.common + SilkShader.metal + VoyageLightShader.metal + SilkGlowShader.metal
        func names(_ group: String) throws -> [String] {
            let from = try #require(text.range(of: "struct \(group) { float4 ")), rest = text[from.upperBound...]
            return rest[..<(try #require(rest.firstIndex(of: ";")))].split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }
        }
        func own(_ values: some Any) -> [String] { Mirror(reflecting: values).children.compactMap(\.label) }
        let screen = SilkScreen(width: 100, height: 100, scale: 1), shot = VoyagePicture.Shot(photo: "a", place: SIMD4(0, 0, 100, 100))
        #expect(try names("Values") == own(SilkValues()))
        #expect(try names("Light") == own(VoyageLightValues(shot, on: screen, wide: 100)))
        #expect(try names("Dark") == own(VoyageShadeValues(VoyageShade(), on: screen)))
        #expect(try names("Haze") == own(SilkHazeValues(on: screen)))
        #expect(try names("Lamp") == own(SilkLamp(near: .zero, far: .zero)))
        let sizes: [Int] = [MemoryLayout<SilkValues>.stride, MemoryLayout<VoyageLightValues>.stride, MemoryLayout<VoyageShadeValues>.stride]
        #expect(sizes == [176, 160, 48] && MemoryLayout<SilkHazeValues>.stride == 80 && MemoryLayout<SilkLamp>.stride == 32)
        let app = try AppSource.read("App/Albumist/Voyage/Silk/SilkMachine.swift")
        for name in ["silkFibre", "silkShade", "silkGleam", "lightSpot", "darkSpot", "hazeSpot", "sparkSpot"] {
            #expect(text.contains(" \(name)(uint corner") && app.contains("\"\(name)\""), "\(name)")
        }
        for name in ["silkFibrePoint", "silkShadePoint", "silkGleamPoint", "lightPoint", "darkPoint", "fieldPoint", "hazePoint", "sparkPoint"] {
            #expect(text.contains("fragment float4 \(name)(") && app.contains("\"\(name)\""), "\(name)")
        }
    }

    /// The same three rules stand in the app and in the chip's program: a fibre is there or not in both alike.
    @Test func theChipKnowsTheSameRules() {
        for rule in ["smoothstep(3.5, 13., wide)", "clamp(20. + wide * 13., 30., 300.)", "max(44., 7. * wide / blur)", "1. / (34. - 21. * close)"] {
            #expect(SilkShader.metal.contains(rule), "\(rule)")
        }
    }
}

/// The new parts are only in Fuchs' own builds (A299), read in the app's source, as the app is not built on Linux.
struct VoyageSourceTests {
    static let files = AppSource.swiftFiles(under: "App/Albumist/Voyage")

    @Test func everyFileStandsBehindTheCondition() throws {
        #expect(Self.files.count >= 3, "\(Self.files)")
        for file in Self.files {
            let text = try AppSource.read(file).trimmingCharacters(in: .whitespacesAndNewlines)
            #expect(text.hasPrefix("#if ALBUMIST_OWNER\n") && text.hasSuffix("\n#endif"), "\(file)")
        }
    }

    /// The sums for every single picture of a movement name their numbers themselves: through key paths one picture of the passage took seven times as
    /// long (measured on 2 January 2027, 3.5 and 0.5 ms on a slow server).
    @Test func noPictureGoesThroughKeyPaths() throws {
        for file in Self.files where file.contains("/Core/") {
            let text = try AppSource.read(file)
            #expect(!text.contains("KeyPath<") && !text.contains("[keyPath:"), "\(file)")
        }
    }

    /// It only reads: no album, no photo and nothing sent from here.
    @Test func itChangesNothingAndSendsNothing() throws {
        for file in Self.files {
            let code = AppSource.code(try AppSource.read(file), keepStrings: true)
            for word in ["URLSession", "NWConnection", "PHPhotoLibrary.shared().performChanges", "PHAssetChangeRequest", "PHAssetCollectionChangeRequest",
                         "print(", "Logger(", "os_log", "UIPasteboard"] {
                #expect(!code.contains(word), "\(file): \(word)")
            }
        }
    }
}

/// What the graphics chip is told, and how the thread's pictures are counted (A299).
struct SilkLookTests {
    @Test func everythingIsToldInPixels() {
        let gold = SilkLight.Gold(place: SIMD2(10, 20), reach: 46, strength: 1.1)
        let light = SilkLight(around: 0.6, lamp: 0.7, place: SIMD2(120, 456), reach: 110, glint: 0.3, gold: gold)
        let cover = VoyagePicture.Cover(photo: "a", place: SIMD4(-2, 56, 406, 507.5), part: SIMD4(0, 0.1, 1, 0.8), other: "b", blend: 0.25)
        let values = SilkValues(light, on: SilkScreen(width: 402, height: 874, scale: 3, isWide: true), points: 300, solid: 0.9, cover: cover)
        #expect(values.screen == SIMD4(1206, 2622, 3, 300) && values.light == SIMD4(0.6, 0.7, 330, 0.3))
        #expect(values.lamp == SIMD4(360, 1368, Float(SilkRun.veil(0.9)), 1) && values.gold == SIMD4(30, 60, 138, 1.1))
        #expect(values.coverPlace == SIMD4(-6, 168, 1218, 1522.5) && values.coverPart == SIMD4(0, 0.1, 1, 0.8))
        #expect(values.shadowPart.z == 0.25 && values.table == SIMD4(24, 576, 1, 0))
        let plain = SilkValues(SilkLight(), on: SilkScreen(width: 375, height: 667, scale: 2), points: 300)
        #expect(plain.lamp.z == 1 && plain.lamp.w == 0 && plain.gold.w == 0 && plain.screen == SIMD4(750, 1334, 2, 300) && plain.table.z == 0)
        let cast = values.casting(SilkShadow(beside: SIMD2(1, 3), spread: 1.4, dark: 0.7, part: 0.5...1), of: 10...310, solid: 0.5)
        #expect(cast.shadow == SIMD4(1, 3, 1.4, 0.35) && cast.shadowPart == SIMD4(160, 310, 0.25, 0) && cast.lamp == values.lamp)
        let way = SilkWay(points: [SilkPoint(x: 1, y: 2, width: 3, blur: 4, alpha: 0.5, light: 0.6, hidden: 0.7, turn: 0.8)])
        // Its shadow lies as far beside it as it is thick; what hangs high throws a wide one.
        #expect(way.forTheChip() == [SIMD4(1, 2, 3, 4), SIMD4(0.5, 0.6, 0.7, 0.8), SIMD4(0.6, 0, 1, 0)])
        #expect(way.forTheChip(SilkGlow()).map(\.w) == [4, 0.8, Float(0.62 + 0.38 * 0.6)])
        let high = SilkPoint(x: 0, y: 0, width: 10, casts: 0.5, lifted: 2).under
        #expect(abs(high.beside - 4.8) < 1e-9 && abs(high.soft - 2.56) < 1e-9 && abs(high.much - 0.5 / 1.56) < 1e-9)
        #expect(SilkPoint(x: 0, y: 0, width: 0.1).under.beside == 0.22)
    }

    /// Tilted, the light comes from a little beside its usual place, and from nowhere else.
    @Test(arguments: [SIMD2(0.0, 0.0), SIMD2(1, 0), SIMD2(-1, 0), SIMD2(0, 0.6), SIMD2(-0.7, -0.6)]) func itsSheenGoesWithTheHand(aside: SIMD2<Double>) {
        let screen = SilkScreen(width: 402, height: 874, scale: 3), usual = SilkValues(SilkLight(), on: screen, points: 300).from
        let from = SilkValues(SilkLight(aside: aside), on: screen, points: 300).from, long = (from * from).sum()
        #expect(abs(long - 1) < 1e-3 && from.z > 0.4 && from.w == 0)
        #expect((from == usual) == (aside == .zero))
        #expect((from.x - usual.x) * Float(aside.x) >= 0 && (from.y - usual.y) * Float(aside.y) >= 0)
    }

    /// Only what can be seen is drawn, and a thick stretch with more fibres than a fine one.
    @Test func itIsDrawnInPiecesAndOnlyWhatIsSeen() {
        let screen = SilkScreen(width: 300, height: 300, scale: 3)
        let way = SilkWay(points: (0...260).map { SilkPoint(x: Double($0) * 2 - 50, y: 150, width: $0 < 100 ? 2.6 : 30) })
        let all = way.pieces(of: 0...260, on: screen)
        #expect(all.map(\.from) == Array(stride(from: 20, through: 180, by: 20)) && zip(all, all.dropFirst()).allSatisfy { $0.until == $1.from })
        #expect(all.first?.bundle == SilkYarn.Bundle.holding(53.8) && all.last?.bundle == 0)
        #expect(way.pieces(of: 50...55, on: screen) == [.init(from: 50, until: 55, bundle: 2)])
        #expect(way.pieces(of: 7...7, on: screen).isEmpty && SilkWay(points: []).pieces(of: 0...0, on: screen).isEmpty)
        #expect(way.veiled(0).pieces(of: 0...260, on: screen).isEmpty)
    }

    /// The first keyboard after a start holds the app up, on a Mac for 1.7 seconds: the line in the search had tightened unseen.
    @Test func aMovementGoesOnWhereItWasAfterAHitch() {
        var clock = SilkClock(), seen: [Double] = []
        for time in [5, 5.0167, 5.0333, 6.7, 6.7167, 6.7, 6.75] {
            clock.goes(to: time)
            seen.append(clock.seconds)
        }
        #expect(zip(seen, [0, 0.0167, 0.0333, 0.1333, 0.15, 0.15, 0.2]).allSatisfy { abs($0 - $1) < 0.001 }, "\(seen)")
        #expect(SilkClock().seconds == 0 && SilkClock.most < 0.15)
    }

    @Test func aLatePictureIsCountedAndARestIsNone() {
        var pace = SilkPace()
        for beat in [0, 1, 2, 4, 5] { pace.beats(at: Double(beat) / 60, every: 1.0 / 60) }
        #expect(pace.pictures == 5 && pace.late == 1 && abs(pace.longest - 33.3) < 0.1)
        pace.rests()
        pace.beats(at: 20, every: 1.0 / 60)
        #expect(pace.late == 1 && pace.longest < 34, "the rest counts as a wait")
        pace.worked(0.002)
        pace.worked(0.001)
        for time in [0.001, 0.003, -1, .nan] { pace.drew(time) }
        pace.drewOnce()
        for _ in 0..<3 { pace.drewOnce(tilted: true) }
        #expect(pace.chipPictures == 2 && abs(pace.chip - 4) < 1e-9 && abs(pace.mostChip - 3) < 1e-9 && pace.still == 1 && pace.tilted == 3)
        #expect(pace.line == "silk 6 pictures, late 1, longest 33.3 ms at a beat of 16.7 ms, app 0.5/2.0 ms, chip 2.0/3.0 ms, single 1, tilted 3")
    }
}
