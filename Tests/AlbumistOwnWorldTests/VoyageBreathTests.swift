import Foundation
import Testing
@testable import AlbumistVoyage

/// The light that runs through the silk while nobody touches the start page (A299).
@Suite("The light at rest")
struct VoyageBreathTests {
    private static let row = VoyageScenes.pages
    private static let beats = Array(stride(from: 0, through: VoyageBreath.takes, by: 1.0 / 60))

    private func picture(_ page: Int, at time: Double, much: Double = 1) -> VoyagePicture {
        var row = Self.row
        row.breath = VoyageBreath(page: page, time: time, much: much)
        return row.picture(at: Double(page))
    }

    /// Where the silk shines brightest, and how much; behind something one does not see it (`VoyageLightTests.noLightThroughAFace`).
    private struct Shine {
        var along: Int
        var much: Double
    }

    private func brightest(_ picture: VoyagePicture) throws -> Shine {
        let thread = try #require(picture.threads.first), part = try #require(thread.part)
        let open = SilkWay(points: thread.way.points.map { point in
            var made = point
            made.hidden = 0
            return made
        })
        let shines = open.shining(thread.glow)
        let best = try #require(part.max { shines[$0] < shines[$1] })
        return Shine(along: best - part.lowerBound, much: shines[best])
    }

    @Test("It comes in with the silk, runs along it and lights up its free end, once, warm and soft")
    func toTheFreeEnd() throws {
        let newest = Self.row.pages.count - 1, rest = Self.row.pages[newest].rest, end = try #require(rest.points.last?.spot)
        let ways = try [0.1, 0.25, 0.4, 0.55, 0.7, 0.85].map { try brightest(picture(newest, at: $0 * VoyageBreath.runs)) }
        #expect(zip(ways, ways.dropFirst()).allSatisfy { $0.along < $1.along } && ways.allSatisfy { $0.much > 2 }, "\(ways)")
        #expect(ways[0].along < rest.points.count / 4 && ways[5].along > rest.points.count * 6 / 10)
        let glows = Self.beats.map { picture(newest, at: $0).sparks.first }, strong = glows.map { $0?.strength ?? 0 }
        #expect(glows.allSatisfy { $0.map { hypot($0.place.x - end.x, $0.place.y - end.y) < 1e-9 } == true })
        let best = try #require(strong.indices.max { strong[$0] < strong[$1] })
        #expect(strong[0] == 0.13 && strong[best] > 0.8 && abs(Self.beats[best] - VoyageBreath.runs) < 0.15)
        #expect(zip(strong, strong.dropFirst()).allSatisfy { abs($0 - $1) < 0.09 }, "it flickers")
        // In the end everything is as it was before.
        let (last, still) = (picture(newest, at: VoyageBreath.takes), Self.row.picture(at: Double(newest)))
        #expect(last.threads == still.threads && last.shots == still.shots && abs((last.sparks.first?.strength ?? 0) - 0.13) < 0.01)
    }

    @Test("In an older trip it goes on into the next one, and nothing glows there")
    func throughAnOlderTrip() throws {
        let rest = Self.row.pages[2].rest
        let ways = try [0.1, 0.5, 0.97].map { try brightest(picture(2, at: $0 * VoyageBreath.runs)) }
        #expect(ways[0].along < ways[1].along && ways[2].along > rest.points.count * 9 / 10 && ways[2].much > 2)
        #expect(Self.beats.allSatisfy { picture(2, at: $0).sparks.isEmpty })
        // Only in the page it set out for.
        var row = Self.row
        row.breath = VoyageBreath(page: 1, time: 2)
        #expect(row.picture(at: 2).threads.allSatisfy { $0.glow.runs.isEmpty })
    }

    @Test("It is calm: from picture to picture it moves a little, far away less than close by")
    func itIsCalm() throws {
        for page in [2, Self.row.pages.count - 1] {
            let thread = try #require(picture(page, at: 1).threads.first), gone = thread.way.depths, whole = try #require(gone.last)
            let spots = try stride(from: 0.2, to: VoyageBreath.runs - 0.1, by: 1.0 / 60).map { time in
                let at = try #require(picture(page, at: time).threads[0].glow.runs.first).at * whole
                return thread.way.points[try #require(gone.firstIndex { $0 >= at })]
            }
            let steps = zip(spots, spots.dropFirst()).map { (hypot($0.x - $1.x, $0.y - $1.y), $0.width) }
            let (near, far) = (steps.filter { $0.1 > 6 }.map(\.0), steps.filter { $0.1 < 3 }.map(\.0))
            #expect(steps.allSatisfy { $0.0 < 9 }, "\(steps.map(\.0).max() ?? 0) points in one picture")
            if let quick = near.max(), let slow = far.max() { #expect(slow < quick, "\(slow), \(quick)") }
        }
    }

    @Test("Under a finger it goes out, and Reduce Motion has none")
    func itGoesOut() throws {
        let newest = Self.row.pages.count - 1
        let much = try stride(from: 1.0, through: 0, by: -0.1).map { try brightest(picture(newest, at: 2, much: $0)).much }
        #expect(zip(much, much.dropFirst()).allSatisfy { $0 >= $1 } && VoyageBreath(page: 0, time: 1, much: 0).isOver)
        #expect(!VoyageBreath(page: 0, time: 1).isOver && VoyageBreath(page: 0, time: VoyageBreath.takes).isOver)
        var calm = Self.row
        calm.isCalm = true
        let picture = calm.picture(at: Double(newest))
        #expect(picture.threads.allSatisfy { $0.glow == SilkGlow() } && picture.sparks.count == 1 && picture.sparks[0].strength == 0.13)
    }

    @Test("The tip that runs in has a light; as it has the photo that flares up, and in the end only the free end glows", arguments: [2, 4])
    func itComesWithALight(number: Int) throws {
        let lights = Self.beats.prefix { $0 < VoyageArrival.takes }.map { Self.row.arriving(number, VoyageArrival(time: $0)).sparks.first }
        let strong = lights.map { $0?.strength ?? 0 }, best = try #require(strong.indices.max { strong[$0] < strong[$1] })
        #expect(strong[0] < 0.02 && strong[best] > 0.6 && abs(Self.beats[best] - VoyageArrival.caught) < 0.12)
        #expect(zip(strong, strong.dropFirst()).allSatisfy { abs($0 - $1) < 0.16 }, "it flickers: \(strong)")
        #expect(abs(strong[strong.count - 1] - (number == 4 ? 0.13 : 0)) < 0.01)
        // The one that waited in the dark goes over into the page at rest as well.
        let waits = Self.row.arriving(number, VoyageArrival(time: VoyageArrival.caught, kind: .runsAhead)).sparks.first?.strength ?? 0
        #expect(abs(waits - (number == 4 ? 0.13 : 0)) < 0.01)
    }
}
