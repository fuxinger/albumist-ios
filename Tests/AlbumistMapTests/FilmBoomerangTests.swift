import Foundation
import Testing
@testable import AlbumistCore
@testable import AlbumistMap

/// Film package v2 (22.12.2026): the side place's print flies out of its place, hovers beside it and flies back into it. As
/// delivered it shrank beside the place and faded there half transparent, and the round photo sprang up after it (Fuchs: „Das
/// muss noch geiler werden. Besonders … die Übergänge“).
@Suite("Trip film: the side place's print hovers clear of its place, comes out of it and goes back into it, and never jumps")
struct FilmBoomerangTests {
    /// The shortest distance from `origin` to the rectangle's edges, negative inside.
    private func gap(_ origin: (x: Double, y: Double), _ rect: PhotoPair.Rect) -> Double {
        max(max(rect.x - origin.x, origin.x - rect.maxX), max(rect.y - origin.y, origin.y - rect.maxY))
    }

    @Test("Wherever the place lies on the screen and whichever side is free, the hovering print keeps clear of it",
          arguments: [(375.0, 667.0, 56.0), (390.0, 844.0, 90.0), (402.0, 874.0, 90.0), (440.0, 956.0, 90.0)])
    func clearsItsPlaceEverywhere(width: Double, height: Double, bottom: Double) {
        var least = Double.infinity
        var outside = 0
        for x in stride(from: 0.0, through: width, by: width / 12) {
            for y in stride(from: 0.0, through: height, by: height / 40) {
                for turn in stride(from: 0.0, to: 360, by: 30) {
                    let normal = (dx: cos(turn * .pi / 180), dy: sin(turn * .pi / 180))
                    for step in 11...50 {
                        let pose = FilmStopFanLayout.boomerangPose(progress: Double(step) / 50, origin: (x, y), freeNormal: normal,
                                                                   screen: (width, height), clear: (top: 112, bottom: bottom))
                        least = min(least, gap((x, y), pose.rect))
                        if pose.rect.x < 5 || pose.rect.maxX > width - 5 { outside += 1 }
                    }
                }
            }
        }
        #expect(least >= FilmStopFanLayout.routeClearancePoints - 1e-6, "closest \(least) points")
        #expect(outside == 0, "\(outside) hovering prints over the screen's edge")
    }

    @Test("While the place sinks on the screen the print stays on its side, also where it had no room above at first")
    func staysOnItsSide() {
        let screen = (width: 375.0, height: 667.0), clear = (top: 112.0, bottom: 56.0)
        #expect(!FilmStopFanLayout.hoversAbove(285, width: screen.width, top: clear.top))
        #expect(FilmStopFanLayout.hoversAbove(400, width: screen.width, top: clear.top))
        for start in [240.0, 285, 330, 400] {
            let above = FilmStopFanLayout.hoversAbove(start, width: screen.width, top: clear.top)
            var last: PhotoPair.Rect?, worst = 0.0, least = Double.infinity
            for step in 0...60 {
                let origin = (x: 190.0, y: start + Double(step) * 1.5)
                let rect = FilmStopFanLayout.boomerangPose(progress: 0.3 + Double(step) * 0.01, origin: origin, freeNormal: (dx: 0.8, dy: -0.6),
                                                           above: above, screen: screen, clear: clear).rect
                if let last { worst = max(worst, hypot(rect.midX - last.midX, rect.midY - last.midY)) }
                last = rect
                least = min(least, gap(origin, rect))
            }
            #expect(worst < 3 && least >= FilmStopFanLayout.routeClearancePoints - 1e-6, "from \(start): \(worst) points, closest \(least)")
        }
    }

    @Test("It comes out of its place and goes back into it as the round photo there, opaque and straight, smaller step by step")
    func comesAndGoesInItsPlace() {
        let origin = (x: 210.0, y: 430.0), normal = (dx: 0.8, dy: -0.6)
        func pose(_ u: Double, into: Double = 0) -> FilmBoomerangPose {
            FilmStopFanLayout.boomerangPose(progress: u, into: into, origin: origin, freeNormal: normal, screen: (390, 844), clear: (top: 112, bottom: 90))
        }
        for there in [pose(0), pose(1, into: 1), pose(0.6, into: 1)] {
            #expect(hypot(there.rect.midX - origin.x, there.rect.midY - origin.y) < 1e-6)
            #expect(there.rect.width == FilmStopFanCard.roundSide && there.rect.height == FilmStopFanCard.roundSide)
            #expect(there.round == 1 && there.cornerRadius == FilmStopFanCard.roundSide / 2 && there.bankDegrees == 0 && there.mapTiltDegrees == 0)
            #expect(there.tetherOpacity == 0)
        }
        var last = pose(0.9)
        #expect(last.round == 0 && last.rect.width == last.wholeWidth && last.rect.height == last.wholeHeight)
        for step in 1...20 {
            let now = pose(0.9 + Double(step) * 0.005, into: Double(step) / 20)
            #expect(now.opacity == 1 && now.rect.width < last.rect.width && now.round >= last.round && now.tetherOpacity <= last.tetherOpacity)
            last = now
        }
        // Hardly larger than the place's dot it is there wholly.
        #expect(pose(0.07).opacity == 1 && pose(0.07).rect.width < 75)
    }

    @Test("Along a real film the print moves smoothly from frame to frame, clear of its place while it hovers, and ends as the round photo in it",
          arguments: [FilmLens(width: 375, height: 667), FilmLens.phone, FilmLens(width: 402, height: 874)])
    func movesSmoothlyAlongAFilm(lens: FilmLens) {
        let flight = TripFlight(stops: FilmSprintBMapTests.tuscanyTenStops, home: nil, lens: lens, calm: false, bloom: .tightBeats,
                                opening: .signature, ending: .lightRun, legLines: true, highlight: 3, lineupPhotos: true, ride: true,
                                passing: [2, 4, 6, 8], postcardLengths: [2: 27, 4: 14, 6: 25, 8: 19], combined: true,
                                beginning: .photoAndRide, edition: .journey)
        var normals: [Int: (dx: Double, dy: Double)] = [:], above: [Int: Bool] = [:]
        var last: (stop: Int, way: [Double])?
        var cards: Set<Int> = [], worst = 0.0, least = Double.infinity, ends = 0
        var t = flight.start
        while t <= flight.duration {
            defer { t += 1.0 / 30 }
            let frame = flight.frame(at: t)
            guard let card = frame.postcard,
                  let origin = lens.project(flight.stops[card.stop].coordinate, camera: frame.camera) else { last = nil; continue }
            let screen = (width: lens.width, height: lens.height)
            if normals[card.stop] == nil {
                normals[card.stop] = FilmStopFanLayout.convexFreeNormal(
                    origin: origin,
                    incomingFrom: lens.project(flight.route.legs[card.stop - 1].point(along: 0.78), camera: frame.camera),
                    outgoingTo: lens.project(flight.route.legs[card.stop].point(along: 0.22), camera: frame.camera),
                    preferLeft: card.left, screen: screen)
                above[card.stop] = FilmStopFanLayout.hoversAbove(origin.y, width: lens.width, top: 112)
            }
            guard let normal = normals[card.stop] else { continue }
            let pose = FilmStopFanLayout.boomerangPose(progress: card.progress, into: card.into, origin: origin, freeNormal: normal,
                                                       above: above[card.stop], screen: screen, clear: (top: 112, bottom: 90))
            if cards.insert(card.stop).inserted { #expect(pose.rect.width < 60, "it springs up \(pose.rect.width) points wide") }
            let hovers = card.progress > FilmStopFanLayout.swingsOut && card.into == 0
            if hovers, origin.y <= lens.height, origin.y >= 0, origin.x >= 0, origin.x <= lens.width { least = min(least, gap(origin, pose.rect)) }
            // In the next frame the map's round photo stands there.
            if flight.frame(at: t + 1.0 / 30).postcard == nil {
                #expect(card.into > 0.98 && hypot(pose.rect.midX - origin.x, pose.rect.midY - origin.y) < 4 && pose.rect.width < 40)
                #expect(flight.frame(at: t + 1.0 / 30).markers[card.stop].kind == .photo)
                ends += 1
            }
            let way = [pose.rect.midX, pose.rect.midY, origin.x, origin.y]
            if let last, last.stop == card.stop {
                let step = hypot(way[0] - last.way[0], way[1] - last.way[1])
                worst = max(worst, step - hypot(way[2] - last.way[2], way[3] - last.way[3]))
            }
            last = (card.stop, way)
        }
        #expect(cards.count == 4 && ends == 4)
        #expect(least >= FilmStopFanLayout.routeClearancePoints - 1e-6, "closest \(least) points")
        #expect(worst < 30, "\(worst) points from one frame to the next beyond the place's own way")
    }
}
