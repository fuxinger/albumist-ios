import SwiftUI
import UIKit
import AlbumistCore
import AlbumistMap

/// The short proof of the way from the start page's photo into the album (A204, 23.12.2026): whether the album's first picture lies point for
/// point on the photo that stands there, in the same colours; how long it takes from the tap to that picture; then the whole way as it plays,
/// under a page that goes down. The film box plays it when the run names the probe `stage`.
@MainActor
enum FilmBoxStage {
    static func run() async throws {
        let (window, stage, scale) = try FilmBoxBook.window(), strip = FilmClockStrip()
        window.addSubview(strip)
        let size = TravelBookCover.Stage(width: stage.bounds.width, height: stage.bounds.height), columns = Int(stage.bounds.width * scale)
        let photo = try XCTUnwrap(FilmProofTests.photo(named: "san-quirico-zypressen"))
        guard let cut = await TravelBookCut.made(photo, columns: columns) else { throw FilmBoxMissing(line: #line) }
        let place = Place(cut: cut, size: size, scale: scale, view: stage, strip: strip)
        // The very first time after the launch the graphics chip's programs are made too.
        try await compare("photo", cut, on: place, number: 0)
        try await compare("colours", try colours(columns), on: place, number: 2)
        try await tapped("tapped at once", isPrepared: false, on: place)
        try await tapped("tapped prepared", isPrepared: true, on: place)
        try await way("long slow", .long, speed: 0.25, from: 100, on: place)
        try await way("long", .long, speed: 1, from: 115, on: place)
        try await way("short", .short, speed: 1, from: 130, on: place)
        strip.removeFromSuperview()
        try await FilmBoxStageWay.run(cut: cut, size: size, scale: scale, window: window)
        window.isHidden = true
    }

    private struct Place {
        let cut: CGImage
        let size: TravelBookCover.Stage
        let scale: Double
        let view: UIView
        let strip: FilmClockStrip
    }

    private static func player(_ cover: CGImage, _ version: TravelBookScore.Version, on place: Place) -> TravelBookPlayer {
        var request = FilmProofTests.album()
        request.cover = cover
        let player = TravelBookPlayer(request, version: version, stage: place.size)
        player.log = { FilmProofTests.mark($0) }
        player.canvas.frame = place.view.bounds
        return player
    }

    // MARK: The first picture

    /// The album's first picture beside the photo on the stage, both read point by point.
    private static func compare(_ name: String, _ cover: CGImage, on place: Place, number: Int) async throws {
        let before = FilmMemory.megabytes() ?? 0, player = player(cover, .long, on: place)
        place.view.addSubview(player.canvas)
        await player.prepare()
        FilmProofTests.mark(String(format: "FILM_STAGE %@ prepared=%.2f mem=%ld to %ld problem=%@", name, player.preparedIn ?? -1, before,
                                   FilmMemory.megabytes() ?? 0, player.problem ?? "none"))
        let still = UIImageView(frame: CGRect(x: 0, y: 0, width: place.view.bounds.width, height: Double(cover.height) / place.scale))
        place.view.addSubview(still)
        still.image = UIImage(cgImage: cover, scale: place.scale, orientation: .up)
        place.strip.show(Double(number))
        try await Task.sleep(for: .seconds(0.6))
        let wide = cover.width, tall = Int((place.size.height * place.scale).rounded())
        guard let first = player.pictureForTesting(at: 0, width: wide, height: tall) else {
            FilmBoxChecks.failures.append("stage \(name): no picture")
            return
        }
        still.frame = place.view.bounds
        still.image = UIImage(cgImage: first, scale: place.scale, orientation: .up)
        place.strip.show(Double(number + 1))
        // The photo's last row lies half on the linen.
        let found = FilmBoxPoints.compare(first, cover, rows: min(cover.height - 2, tall))
        FilmProofTests.mark("FILM_STAGE \(name) \(found.map(\.line) ?? "unreadable")")
        if found?.isSame != true { FilmBoxChecks.failures.append("stage \(name): \(found.map(\.line) ?? "unreadable")") }
        try await Task.sleep(for: .seconds(0.6))
        still.removeFromSuperview()
        player.close()
        player.canvas.removeFromSuperview()
        FilmProofTests.mark("FILM_STAGE \(name) closed mem=\(FilmMemory.megabytes() ?? 0)")
    }

    /// The strongest colours the screen has, white and black, and even ways between them: what a photo of a flower or a neon sign has.
    private static func colours(_ columns: Int) throws -> CGImage {
        let size = TravelBookCover.Photo(columns: columns), info = CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.noneSkipFirst.rawValue
        let space = try XCTUnwrap(CGColorSpace(name: CGColorSpace.displayP3))
        let context = try XCTUnwrap(CGContext(data: nil, width: size.columns, height: size.rows, bitsPerComponent: 8, bytesPerRow: size.columns * 4,
                                              space: space, bitmapInfo: info))
        let strong: [[CGFloat]] = [[1, 0, 0], [0, 1, 0], [0, 0, 1], [1, 1, 0], [0, 1, 1], [1, 0, 1], [1, 1, 1], [0, 0, 0], [0.5, 0.5, 0.5]]
        let wide = Double(size.columns) / 9, tall = Double(size.rows) / 12
        for (column, colour) in strong.enumerated() {
            for row in 0..<12 {
                let share = CGFloat(row) / 11
                let mixed = colour.map { $0 * share + 0.5 * (1 - share) }
                context.setFillColor(try XCTUnwrap(CGColor(colorSpace: space, components: mixed + [1])))
                context.fill(CGRect(x: Double(column) * wide, y: Double(row) * tall, width: wide + 1, height: tall + 1))
            }
        }
        return try XCTUnwrap(context.makeImage())
    }

    // MARK: The tap

    private static func tapped(_ name: String, isPrepared: Bool, on place: Place) async throws {
        let player = player(place.cut, .long, on: place)
        place.view.addSubview(player.canvas)
        if isPrepared { await player.prepare() }
        player.start()
        for _ in 0..<300 where player.firstPicture == nil && player.problem == nil { try await Task.sleep(for: .milliseconds(20)) }
        FilmProofTests.mark(String(format: "FILM_STAGE %@ first=%.3f", name, player.firstPicture ?? -1))
        if player.firstPicture == nil { FilmBoxChecks.failures.append("stage \(name): \(player.problem ?? "no picture")") }
        player.close()
        player.canvas.removeFromSuperview()
        try await Task.sleep(for: .seconds(0.3))
    }

    // MARK: The way

    /// The page over the photo as the start page has it, going down as the draft has it, and the album under it.
    private static func way(_ name: String, _ version: TravelBookScore.Version, speed: Double, from number: Double, on place: Place) async throws {
        FilmPlayer.proofSpeed = speed
        defer { FilmPlayer.proofSpeed = 1 }
        let view = place.view, top = place.size.photoHeight.rounded() - 32, far = place.size.height + 40 - top
        let photo = UIImageView(frame: CGRect(x: 0, y: 0, width: view.bounds.width, height: Double(place.cut.height) / place.scale))
        photo.image = UIImage(cgImage: place.cut, scale: place.scale, orientation: .up)
        let page = UIView(frame: CGRect(x: 0, y: top, width: view.bounds.width, height: view.bounds.height - top + 60))
        (page.backgroundColor, page.layer.cornerRadius) = (.systemGroupedBackground, 32)
        let words = UILabel(frame: CGRect(x: 24, y: top - 90, width: view.bounds.width - 48, height: 70))
        (words.text, words.textColor, words.font) = ("Toskana", .white, .systemFont(ofSize: 60, weight: .bold))
        let player = player(place.cut, version, on: place)
        for part in [photo, player.canvas, page, words] { view.addSubview(part) }
        defer { for part in [photo, player.canvas, page, words] { part.removeFromSuperview() } }
        await player.prepare()
        place.strip.show(number - 1)
        try await Task.sleep(for: .seconds(0.8))
        player.filmIsReady = true
        player.onFrame = { [weak player] time in
            place.strip.show(number + time)
            words.alpha = max(1 - time / 0.24, 0)
            let gone = min(time / 0.52, 1), way = gone * gone * (3 - 2 * gone)
            page.frame.origin.y = CGFloat(top + far * way)
            if time > 6 { player?.skip() }
        }
        player.start()
        var pace = TravelBookPace.Counts()
        for _ in 0..<800 where !player.isOver {
            if let now = player.renderer?.pace.counts { pace = now }
            try await Task.sleep(for: .milliseconds(50))
        }
        FilmProofTests.mark(String(format: "FILM_STAGE way %@ first=%.3f over=%d pictures=%ld slow=%ld longest=%ld mem=%ld", name, player.firstPicture ?? -1,
                                   player.isOver ? 1 : 0, pace.all, pace.slow, pace.longest, FilmMemory.megabytes() ?? 0))
        player.close()
    }
}

/// How two pictures of one size lie on each other.
enum FilmBoxPoints {
    struct Found {
        /// How far the first lies right of and under the second, in pixels.
        var right: Double, under: Double
        /// Mean brightness of both, and the mean and the largest difference of a colour, 0 to 255.
        var first: Double, second: Double
        var mean: Double, largest: Int

        /// At most one pixel beside it and no more than one step of 255 brighter or darker: the limits of the accepted draft.
        var isSame: Bool { abs(right) <= 1 && abs(under) <= 1 && abs(first - second) <= 1 && mean <= 1.5 }

        var line: String {
            String(format: "beside=%.3f,%.3f px bright=%.2f instead of %.2f differs=%.3f at most %ld", right, under, first, second, mean, largest)
        }
    }

    /// The upper `rows` of both. The offset comes from their edges: how much a small step to the right or down would explain the difference.
    static func compare(_ first: CGImage, _ second: CGImage, rows: Int) -> Found? {
        let wide = second.width
        guard first.width == wide, rows > 2, let a = points(first, rows), let b = points(second, rows) else { return nil }
        var xx = 0.0, xy = 0.0, yy = 0.0, xd = 0.0, yd = 0.0, sumA = 0, sumB = 0, much = 0, largest = 0
        a.withUnsafeBufferPointer { a in
            b.withUnsafeBufferPointer { b in
                for y in 1..<(rows - 1) {
                    for x in 1..<(wide - 1) {
                        let at = (y * wide + x) * 4
                        var difference = 0
                        for colour in 0..<3 {
                            let one = Int(a[at + colour]), other = Int(b[at + colour])
                            (sumA, sumB, difference) = (sumA + one, sumB + other, difference + one - other)
                            much += abs(one - other)
                            largest = max(largest, abs(one - other))
                        }
                        let green = at + 1
                        let across = Double(Int(b[green + 4]) - Int(b[green - 4])) / 2
                        let down = Double(Int(b[green + wide * 4]) - Int(b[green - wide * 4])) / 2, d = Double(difference) / 3
                        xx += across * across
                        xy += across * down
                        yy += down * down
                        xd += across * d
                        yd += down * d
                    }
                }
            }
        }
        let whole = xx * yy - xy * xy, count = Double((rows - 2) * (wide - 2) * 3)
        guard whole > 0 else { return nil }
        return Found(right: -(xd * yy - yd * xy) / whole, under: -(yd * xx - xd * xy) / whole, first: Double(sumA) / count, second: Double(sumB) / count,
                     mean: Double(much) / count, largest: largest)
    }

    /// The picture's upper rows, four bytes a point, in the screen's colours.
    private static func points(_ picture: CGImage, _ rows: Int) -> [UInt8]? {
        let wide = picture.width, tall = picture.height, info = CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.noneSkipFirst.rawValue
        guard rows <= tall, let space = CGColorSpace(name: CGColorSpace.displayP3),
              let context = CGContext(data: nil, width: wide, height: tall, bitsPerComponent: 8, bytesPerRow: wide * 4, space: space, bitmapInfo: info),
              let bytes = context.data else { return nil }
        context.interpolationQuality = .none
        context.draw(picture, in: CGRect(x: 0, y: 0, width: wide, height: tall))
        return Array(UnsafeRawBufferPointer(start: bytes, count: wide * rows * 4))
    }
}
