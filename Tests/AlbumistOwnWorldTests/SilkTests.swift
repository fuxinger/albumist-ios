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
    static let way = SilkWay(through: knots)
    static let yarn = SilkYarn(along: way, spin: .init(fibres: 40, thickness: 1.7, loose: 0.14, seed: 3))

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

    @Test func theFibresAreTheDrafts() {
        #expect((Self.yarn.points, Self.yarn.fibres) == (169, 40))
        // The place in the table: fibre times 169 and the point.
        let draft: [Int: [Double]] = [0: [-0.3323444, 0.6089345, -0.03624442, -0.09139801], 50: [-0.2695839, -0.5935408, 0.04102245, -0.04415828],
                                      7 * 169 + 13: [0.2369555, -0.2053249, -0.01878475, 0.07470188],
                                      21 * 169 + 99: [-0.1046524, -0.5387769, -0.01617223, -0.0180507],
                                      39 * 169 + 120: [-0.117452, 0.7881918, -0.1219945, 0.02975831],
                                      39 * 169 + 168: [0.312959, -0.8200233, -0.009069815, 0.03514248]]
        for (place, numbers) in draft {
            let lies = Self.yarn.table[place]
            #expect(same([lies.x, lies.y, lies.z, lies.w].map(Double.init), numbers), "\(place): \(lies)")
        }
        for (fibre, numbers) in [0: [0.0564671, 0.643878, 0], 7: [0.05276289, 0.6255659, 0], 21: [0.05585541, 0.9143354, 0], 39: [0.04540325, 0.3021733, 0]] {
            let kind = Self.yarn.kinds[fibre]
            #expect(same([kind.x, kind.y, kind.z].map(Double.init), numbers), "\(fibre): \(kind)")
        }
        func order(_ index: Int) -> [Int] { (0..<40).map { Int(Self.yarn.order[$0 * 169 + index]) } }
        #expect(order(0) == [14, 5, 13, 8, 4, 39, 12, 32, 29, 37, 1, 7, 26, 33, 18, 38, 9, 22, 19, 20, 21, 27, 36, 31, 28, 35, 25, 24, 17, 34, 2, 23,
                             11, 16, 10, 6, 30, 3, 0, 15])
        #expect(order(130) == [17, 35, 16, 10, 2, 11, 25, 34, 30, 28, 6, 23, 3, 19, 15, 26, 38, 20, 18, 29, 36, 27, 22, 0, 21, 31, 37, 9, 13, 7,
                               14, 1, 32, 8, 5, 12, 24, 4, 39, 33])
    }

    @Test(arguments: [1.0, 2.6, 6, 12, 40]) func everyFibreLiesOnceAtEveryPointFromTheBackToTheFront(width: Double) {
        let way = SilkWay(through: Self.knots.map { SilkPoint(x: $0.x, y: $0.y, width: width) }), yarn = SilkYarn(along: way, spin: .init(width: width))
        #expect((30...300).contains(yarn.fibres) && yarn.table.allSatisfy { ($0 * $0).sum().isFinite })
        for index in 0..<(yarn.points - 1) {
            let line = (0..<yarn.fibres).map { Int(yarn.order[$0 * yarn.points + index]) }
            #expect(Set(line).count == yarn.fibres)
            let near = line.map { fibre in
                (yarn.table[fibre * yarn.points + index].y + yarn.table[fibre * yarn.points + index + 1].y) / 2 + (yarn.kinds[fibre].z > 1.8 ? 0.3 : 0)
            }
            #expect(zip(near, near.dropFirst()).allSatisfy { $0 <= $1 + 1e-5 })
        }
    }

    /// A thread that moves keeps its fibres: the same number of points in every pose, whatever the way.
    @Test func aMovingThreadKeepsItsPoints() {
        let pieces = SilkWay.pieces(through: Self.knots)
        let moved = Self.knots.enumerated().map { SilkPoint(x: $1.x * 1.7 + 40, y: $1.y + Double($0) * 13, width: $1.width) }
        #expect(SilkWay(through: moved, pieces: pieces).points.count == Self.way.points.count)
        #expect(SilkWay(through: moved).points.count != Self.way.points.count)
    }

    @Test func itPassesEveryKnotAndNeverBreaks() throws {
        for (index, knot) in Self.knots.enumerated() {
            let at = SilkWay.pieces(through: Self.knots).prefix(index).reduce(0, +)
            #expect(hypot(Self.way.points[at].x - knot.x, Self.way.points[at].y - knot.y) < 1e-6)
        }
        // Two knots on one spot, a single one, none.
        let twice = SilkWay(through: [SilkPoint(x: 5, y: 5), SilkPoint(x: 5, y: 5), SilkPoint(x: 90, y: 5)])
        #expect(twice.points.allSatisfy { $0.x.isFinite && $0.y.isFinite })
        #expect(SilkYarn(along: twice, spin: .init(width: 3)).table.allSatisfy { ($0 * $0).sum().isFinite })
        #expect(SilkWay(through: [SilkPoint(x: 1, y: 1)]).points.count == 1 && SilkWay(through: []).points.isEmpty)
        let none = SilkYarn(along: SilkWay(through: []), spin: .init(width: 3))
        #expect(none.table.isEmpty && none.order.isEmpty)
    }

    @Test func theFreeEndGrowsThinAndNothingElse() throws {
        let made = Self.way.tapered(over: 26)
        #expect(try #require(made.points.last).width < 0.5)
        #expect(made.points.first == Self.way.points.first && made.points.count == Self.way.points.count)
        let end = made.points.suffix(12).map(\.width)
        #expect(zip(end, end.dropFirst()).allSatisfy { $0 >= $1 - 0.05 }, "\(end)")
        let sheen = Self.way.shimmering(from: 3)
        #expect(sheen.points.allSatisfy { (0.4...1.6).contains($0.light) } && Set(sheen.points.map(\.light)).count > 100)
    }

    /// As many numbers as the graphics chip reads, in the same order.
    @Test func swiftAndTheChipAgreeOnTheNumbers() throws {
        let text = SilkShader.metal, from = try #require(text.range(of: "struct Values { float4 ")), rest = text[from.upperBound...]
        let names = rest[..<(try #require(rest.firstIndex(of: ";")))].split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }
        #expect(names == Mirror(reflecting: SilkValues()).children.compactMap(\.label))
        #expect(MemoryLayout<SilkValues>.stride == names.count * 16)
        for function in ["vertex Fibre silkFibre(", "fragment float4 silkFibrePoint(", "vertex Shade silkShade(", "fragment float4 silkShadePoint("] {
            #expect(text.contains(function))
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
        let light = SilkLight(around: 0.6, lamp: 0.7, place: SIMD2(120, 456), reach: 110, gold: .init(place: SIMD2(10, 20), reach: 46, strength: 1.1))
        let cover = SilkCoverPlace(place: SIMD4(-2, 56, 406, 507.5), part: SIMD4(0, 0.1, 1, 0.8))
        let values = SilkValues(light, on: SilkScreen(width: 402, height: 874, scale: 3), points: 300, solid: 0.9, cover: cover)
        #expect(values.screen == SIMD4(1206, 2622, 3, 300) && values.light == SIMD4(0.6, 0.7, 330, 0))
        #expect(values.lamp == SIMD4(360, 1368, 0.9, 1) && values.gold == SIMD4(30, 60, 138, 1.1))
        #expect(values.coverPlace == SIMD4(-6, 168, 1218, 1522.5) && values.coverPart == SIMD4(0, 0.1, 1, 0.8))
        let plain = SilkValues(SilkLight(), on: SilkScreen(width: 375, height: 667, scale: 2), points: 300)
        #expect(plain.lamp.w == 0 && plain.gold.w == 0 && plain.screen == SIMD4(750, 1334, 2, 300))
        let cast = values.casting(SilkShadow(beside: SIMD2(1, 3), spread: 1.4, dark: 0.7, part: 0.5...1), points: 301)
        #expect(cast.shadow == SIMD4(1, 3, 1.4, 0.7) && cast.shadowPart == SIMD4(150, 300, 0, 0) && cast.lamp == values.lamp)
        #expect(values.casting(SilkShadow(beside: .zero), points: 0).shadowPart == .zero)
        let way = SilkWay(points: [SilkPoint(x: 1, y: 2, width: 3, blur: 4, alpha: 0.5, light: 0.6, hidden: 0.7)])
        #expect(way.forTheChip == [SIMD4(1, 2, 3, 4), SIMD4(0.5, 0.6, 0.7, 0)])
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
        #expect(pace.chipPictures == 2 && abs(pace.chip - 4) < 1e-9 && abs(pace.mostChip - 3) < 1e-9 && pace.still == 1)
        #expect(pace.line == "silk 6 pictures, late 1, longest 33.3 ms at a beat of 16.7 ms, app 0.5/2.0 ms, chip 2.0/3.0 ms, single 1")
    }
}
