import Foundation
import Testing
@testable import AlbumistCore
@testable import AlbumistMap

/// The stage's living seconds (`TravelStageShow`, A204): what is seen when, that nothing jumps, and that no photo's border shows.
@Suite("The start page's stage: its photos pass by once a day")
struct TravelStageShowTests {
    private static let step = 1.0 / 60

    @Test("Two photos pass by, then the title photo comes to rest as it was taken")
    func order() {
        let show = TravelStageShow(photos: 3)
        #expect(abs(show.length - 7.4) < 1e-9)
        #expect(show.first == 1 && show.moment(at: 0).main == 1)
        #expect(show.moment(at: 1.8).main == 1)
        #expect(show.moment(at: 2.9).main == 2 && show.moment(at: 2.9).over == nil)
        #expect(show.moment(at: 4.8).main == 0)
        #expect(!show.moment(at: 7.3).under.isAtRest)
        #expect(show.moment(at: 7.4) == .rest && show.moment(at: 90) == .rest && show.moment(at: .nan) == .rest)
        // One photo alone only glides to rest, two take 5.5 s, more than three are not shown.
        #expect(TravelStageShow(photos: 1).length == 3.6 && TravelStageShow(photos: 1).moment(at: 0).main == 0)
        #expect(TravelStageShow(photos: 2).length == 5.5 && TravelStageShow(photos: 9) == show && TravelStageShow(photos: 0).photos == 1)
    }

    /// How much of a photo is seen, and where its camera stands.
    private struct Seen {
        var share = 0.0, x = 0.0, strength = 0.0

        init(_ share: Double, _ shot: TravelStageShow.Shot) { (self.share, x, strength) = (share, shot.side * shot.strength, shot.strength) }
    }

    private static func seen(_ moment: TravelStageShow.Moment) -> [Int: Seen] {
        var out: [Int: Seen] = [:]
        let over = moment.over == nil ? 0 : moment.share, rest = 1 - moment.title
        out[moment.under.photo] = Seen((1 - over) * rest, moment.under)
        if let shot = moment.over { out[shot.photo] = Seen(over * rest, shot) }
        if moment.title > 0 { out[0] = Seen(moment.title, .rest) }
        return out
    }

    private static func jump(_ a: TravelStageShow.Moment, _ b: TravelStageShow.Moment) -> Double {
        let before = seen(a), after = seen(b)
        return Set(before.keys).union(after.keys).map { photo -> Double in
            guard let x = before[photo], let y = after[photo] else { return (before[photo] ?? after[photo])?.share ?? 1 }
            return max(abs(x.share - y.share), abs(x.x - y.x) * min(x.share, y.share), abs(x.strength - y.strength) * min(x.share, y.share))
        }.max() ?? 0
    }

    @Test("From one picture to the next nothing jumps, whether the show runs or a touch lets it settle", arguments: 1...3)
    func nothingJumps(photos: Int) {
        let show = TravelStageShow(photos: photos)
        for picture in 0...Int(show.length / Self.step) + 2 {
            let time = Double(picture) * Self.step, now = show.moment(at: time)
            #expect(Self.jump(now, show.moment(at: time + Self.step)) < 0.05, "\(photos) photos at \(time)")
        }
        for touch in stride(from: 0.0, through: show.length, by: 0.13) {
            let from = show.moment(at: touch)
            #expect(TravelStageShow.settled(from: from, share: 0) == from, "\(touch)")
            #expect(TravelStageShow.settled(from: from, share: 1) == .rest)
            var before = from
            for picture in 1...26 {
                let now = TravelStageShow.settled(from: from, share: Double(picture) * Self.step / TravelStageShow.settling)
                #expect(Self.jump(before, now) < 0.09, "\(photos) photos, touched at \(touch), picture \(picture)")
                before = now
            }
            // A touch while it settles already changes nothing for the worse either.
            let half = TravelStageShow.settled(from: from, share: 0.5)
            #expect(TravelStageShow.settled(from: half, share: 0) == half && TravelStageShow.settled(from: half, share: 1) == .rest)
        }
    }

    /// The part of an upright 3:4 photo and of one on its side that the stage shows (402 × 502).
    private static let cuts = [
        Cut(width: 675, height: 900, window: PhotoPair.Rect(x: 0, y: 0.03, width: 1, height: 0.75 * 502 / 402)),
        Cut(width: 675, height: 900, window: PhotoPair.Rect(x: 0, y: 1 - 0.75 * 502 / 402, width: 1, height: 0.75 * 502 / 402)),
        Cut(width: 900, height: 675, window: PhotoPair.Rect(x: 0.1, y: 0, width: 0.75 * 402 / 502, height: 1)),
    ]

    private struct Cut {
        var width: Int, height: Int
        var window: PhotoPair.Rect
    }

    @Test("No border of a photo shows while it swings, whatever lies how near")
    func noBorder() throws {
        let show = TravelStageShow(photos: 3)
        for cut in Self.cuts {
            for depth in [[Float](repeating: 0.2, count: 700), (0..<700).map { Float($0) / 700 }, (0..<700).map { $0 < 350 ? 0 : 1 }] {
                let swing = FilmSwing(width: cut.width, height: cut.height, depth: depth)
                for time in stride(from: 0.0, through: 7.5, by: 0.1) {
                    let moment = show.moment(at: time)
                    for shot in [moment.under, moment.over].compactMap(\.self) {
                        let photo = swing.lies(on: (402, 502), window: cut.window, shot: shot)
                        #expect(photo.x <= 0.001 && photo.y <= 0.001 && photo.x + photo.width >= 401.999 && photo.y + photo.height >= 501.999)
                        let lines = swing.lines(swing.pose(shot), photo: photo, size: (402, 502))
                        for near in stride(from: 0.0, through: 1, by: 0.25) {
                            for (u, v) in [(0.0, 0.0), (1, 0), (0, 1), (1, 1), (0, 0.5), (1, 0.5)] {
                                let place = lines.place(u, v, near: near)
                                // 0.4 % of the photo: under two points of the screen, which the photo's last line fills.
                                #expect((-0.004...1.004).contains(place.x) && (-0.004...1.004).contains(place.y),
                                        "\(cut.width)×\(cut.height) at \(time), \(near) near: \(place)")
                            }
                        }
                    }
                }
            }
        }
    }

    @Test("At rest the stage shows exactly its cut of the photo")
    func atRest() {
        for cut in Self.cuts {
            let swing = FilmSwing(width: cut.width, height: cut.height, depth: (0..<700).map { Float($0) / 700 })
            let photo = swing.lies(on: (402, 502), window: cut.window, shot: .rest)
            #expect(abs(photo.width * cut.window.width - 402) < 0.01 && abs(photo.x + cut.window.x * photo.width) < 0.01)
            #expect(abs(photo.y + cut.window.y * photo.height) < 0.01)
            let lines = swing.lines(swing.pose(.rest), photo: photo, size: (402, 502)), place = lines.place(0, 0, near: 0.7)
            #expect(abs(place.x - cut.window.x) < 1e-4 && abs(place.y - cut.window.y) < 1e-4)
        }
        #expect(TravelStageShow.Shot.rest.flat.aside == 0 && TravelStageShow.Shot.rest.flat.larger == 1)
        // Flat it goes less far aside than it is larger.
        for time in stride(from: 0.0, through: 7.4, by: 0.05) {
            let flat = TravelStageShow(photos: 3).moment(at: time).under.flat
            #expect(abs(flat.aside) <= (flat.larger - 1) / 2 + 1e-9, "\(time)")
        }
    }

    @Test("The depth under a large photo never jumps, and near things keep their whole outline")
    func softDepth() throws {
        let width = 300, height = 240
        var depth = [Float](repeating: 0.1, count: width * height)
        for y in 60..<180 { for x in 100..<200 { depth[y * width + x] = 0.9 } }
        let photo = try #require(FilmPixels(width: width, height: height, bytes: [UInt8](repeating: 120, count: width * height * 4)))
        let layers = try #require(FilmSwingLayers(whole: photo, depth: depth, point: 1.5))
        func near(_ x: Int, _ y: Int) -> Double { Double(layers.depths[(y * width + x) * 2]) / 65_535 }
        #expect(near(150, 120) > 0.899 && near(20, 20) < 0.101)
        #expect(near(101, 120) > 0.6, "the thing's own edge lies nearer than what is behind it")
        var steepest = 0.0
        for y in 0..<height - 1 { for x in 0..<width - 1 { steepest = max(steepest, abs(near(x + 1, y) - near(x, y)), abs(near(x, y + 1) - near(x, y))) } }
        #expect(steepest < Double(FilmSwingLayers.jump), "\(steepest)")
        #expect(layers.own == layers.ground && stride(from: 3, to: layers.own.count, by: 4).allSatisfy { layers.own[$0] == 255 })
        #expect(FilmSwingLayers(whole: photo, depth: [1], point: 1) == nil && FilmSwingLayers(whole: photo, depth: depth, point: .nan) == nil)
        // A photo that lies on its side has fewer points for each of the screen: its edges are steeper than the film's step between two
        // things. The shader may not take them for one, or it shows the soft small copy there, without the photo's own light (A220).
        let coarse = try #require(FilmSwingLayers(whole: photo, depth: depth, point: 1)), swing = try #require(FilmSwing(stage: coarse, depth: depth))
        let row = (0..<width - 1).map { abs(Int(coarse.depths[(120 * width + $0 + 1) * 2]) - Int(coarse.depths[(120 * width + $0) * 2])) }
        #expect(Float(row.max() ?? 0) / 65_535 > FilmSwingLayers.jump)
        let card = PhotoPair.Rect(x: 0, y: 0, width: 300, height: 240)
        func step(_ swing: FilmSwing) -> Float { swing.lines(.rest, photo: card, size: (300, 240)).search.x }
        #expect(step(swing) > 1 && step(FilmSwing(width: width, height: height, depth: depth)) == FilmSwingLayers.jump)
        // As slow and plain as it can be written.
        let line = (0..<40).map { Float(($0 * 7) % 11) / 11 }
        let soft = FilmSwingLayers.soft(line, width: 40, height: 1, near: 3, band: 2)
        var plain = line.indices.map { place in line[max(place - 3, 0)...min(place + 3, 39)].max() ?? 0 }
        for _ in 0..<3 { plain = plain.indices.map { place in (-2...2).reduce(Float(0)) { $0 + plain[min(max(place + $1, 0), 39)] } / 5 } }
        #expect(zip(soft, plain).allSatisfy { abs($0 - $1) < 1e-5 })
    }
}
