import Foundation
import Testing
@testable import AlbumistCore
@testable import AlbumistMap

/// Film package v2 (22.12.2026): the side place's print flies out, hovers and comes back beside its place. As delivered it
/// lay on the place while it came back (u = 0.8 ... 0.9), because it changed from below the place to beside it.
@Suite("Trip film: the side place's print never covers its place and never jumps")
struct FilmBoomerangTests {
    /// The shortest distance from `origin` to the rectangle's edges, negative inside.
    private func gap(_ origin: (x: Double, y: Double), _ rect: PhotoPair.Rect) -> Double {
        max(max(rect.x - origin.x, origin.x - rect.maxX), max(rect.y - origin.y, origin.y - rect.maxY))
    }

    @Test("Wherever the place lies on the screen and whichever side is free, the print keeps clear of it in every phase",
          arguments: [(375.0, 667.0, 56.0), (390.0, 844.0, 90.0), (402.0, 874.0, 90.0), (440.0, 956.0, 90.0)])
    func clearsItsPlaceEverywhere(width: Double, height: Double, bottom: Double) {
        var least = Double.infinity
        var outside = 0
        for x in stride(from: 0.0, through: width, by: width / 12) {
            for y in stride(from: 0.0, through: height, by: height / 40) {
                for turn in stride(from: 0.0, to: 360, by: 30) {
                    let normal = (dx: cos(turn * .pi / 180), dy: sin(turn * .pi / 180))
                    for step in 0...50 {
                        let pose = FilmStopFanLayout.boomerangPose(progress: Double(step) / 50, origin: (x, y), freeNormal: normal,
                                                                   screen: (width, height), topClearance: 112, bottomClearance: bottom)
                        least = min(least, gap((x, y), pose.rect))
                        if step >= 11, step <= 36, pose.rect.x < 5 || pose.rect.maxX > width - 5 { outside += 1 }
                    }
                }
            }
        }
        #expect(least >= FilmStopFanLayout.routeClearancePoints - 1e-6, "closest \(least) points")
        #expect(outside == 0, "\(outside) hovering prints over the screen's edge")
    }

    @Test("Along a real film the print moves smoothly from frame to frame and keeps clear of its place",
          arguments: [FilmLens(width: 375, height: 667), FilmLens.phone, FilmLens(width: 402, height: 874)])
    func movesSmoothlyAlongAFilm(lens: FilmLens) {
        let flight = TripFlight(stops: FilmSprintBMapTests.tuscanyTenStops, home: nil, lens: lens, calm: false, bloom: .tightBeats,
                                opening: .signature, ending: .lightRun, legLines: true, highlight: 3, lineupPhotos: true, ride: true,
                                passing: [2, 4, 6, 8], postcardLengths: [2: 27, 4: 14, 6: 25, 8: 19], combined: true,
                                beginning: .photoAndRide, edition: .journey)
        var normals: [Int: (dx: Double, dy: Double)] = [:]
        var last: (stop: Int, origin: (x: Double, y: Double), rect: PhotoPair.Rect)?
        var cards: Set<Int> = [], worst = 0.0, least = Double.infinity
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
            }
            guard let normal = normals[card.stop] else { continue }
            let pose = FilmStopFanLayout.boomerangPose(progress: card.progress, origin: origin, freeNormal: normal, screen: screen,
                                                       topClearance: 112, bottomClearance: 90)
            cards.insert(card.stop)
            if origin.y <= lens.height, origin.y >= 0, origin.x >= 0, origin.x <= lens.width { least = min(least, gap(origin, pose.rect)) }
            if let last, last.stop == card.stop {
                let step = hypot(pose.rect.midX - last.rect.midX, pose.rect.midY - last.rect.midY)
                let moved = hypot(origin.x - last.origin.x, origin.y - last.origin.y)
                worst = max(worst, step - moved)
                if ProcessInfo.processInfo.environment["BOOMERANG_LOG"] != nil {
                    print(String(format: "BOOM %.0f stop %d u %.2f origin %.0f %.0f rect %.0f %.0f %.0f %.0f step %.1f moved %.1f", lens.width,
                                 card.stop, card.progress, origin.x, origin.y, pose.rect.x, pose.rect.y, pose.rect.width, pose.rect.height,
                                 step, moved))
                }
            }
            last = (card.stop, origin, pose.rect)
        }
        #expect(cards.count == 4)
        #expect(least >= FilmStopFanLayout.routeClearancePoints - 1e-6, "closest \(least) points")
        #expect(worst < 30, "\(worst) points from one frame to the next beyond the place's own way")
    }
}
