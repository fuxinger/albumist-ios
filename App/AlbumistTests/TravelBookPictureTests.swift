import CoreGraphics
import Testing
import UIKit
import AlbumistCore
import AlbumistMap
@testable import Albumist

/// The album that opens a trip film, as its renderer draws it: a page with photos, its back and the country with the trip's name, as pictures in
/// the log (`PREVIEW_JPEG book-…`). With the free sample photos and a drawn ground: Apple's map never leaves the Mac.
/// Until A229 only someone who watched a recording saw these pages: the trip's month stood twice on one, a photo's edge was frayed, and
/// the white name could hardly be read on a light country.
@MainActor
@Suite("Trip film: the album's pages as pictures", .serialized)
struct TravelBookPictureTests {
    enum Ground: String, CaseIterable, CustomTestStringConvertible {
        case sand, forest
        var testDescription: String { rawValue }
        var colour: UIColor { self == .sand ? UIColor(red: 0.84, green: 0.79, blue: 0.67, alpha: 1) : UIColor(red: 0.20, green: 0.29, blue: 0.15, alpha: 1) }
        var field: UIColor { self == .sand ? UIColor(red: 0.76, green: 0.72, blue: 0.56, alpha: 1) : UIColor(red: 0.27, green: 0.36, blue: 0.19, alpha: 1) }
    }

    /// Fields in two shades, as wide and tall as the page.
    static func drawn(_ ground: Ground) -> CGImage? {
        let size = CGSize(width: 1_240, height: 900), format = UIGraphicsImageRendererFormat()
        (format.scale, format.opaque) = (1, true)
        return UIGraphicsImageRenderer(size: size, format: format).image { drawing in
            ground.colour.setFill()
            drawing.fill(CGRect(origin: .zero, size: size))
            ground.field.setFill()
            for row in 0..<15 {
                for column in 0..<20 where (row * 7 + column * 3) % 5 < 2 {
                    drawing.fill(CGRect(x: column * 62, y: row * 60, width: 58, height: 56))
                }
            }
        }.cgImage
    }

    @Test(.timeLimit(.minutes(4)), arguments: Ground.allCases)
    func pagesAndCountry(_ ground: Ground) async throws {
        let image = try #require(Self.drawn(ground))
        // The finer pictures of the first place are for the dive that follows: without them it stays with this one.
        TravelBookLand.drawnForTesting = { $0.width == TravelBookSheet.width ? image : nil }
        defer { TravelBookLand.drawnForTesting = nil }
        let request = FilmProofTests.album(of: "Toskana, September 2025"), stops = FilmProofTests.stops.map(\.coordinate)
        let player = TravelBookPlayer(request, version: .long)
        defer { player.close() }
        await player.prepare()
        #expect(player.problem == nil, "\(player.problem ?? "")")
        // Its clock stands: the pictures are asked for by their time, however long this Mac takes for the country.
        player.pause()
        player.film(TravelBookPlayer.Film(stops: stops, line: stops, camera: FilmCamera(center: stops[0], distance: 9_000, pitch: 45, heading: 0), below: 0,
                                          photos: stops.map { _ in nil }, title: "Toskana"))
        player.start()
        for _ in 0..<1_200 where !Self.isMade(player) { try await Task.sleep(for: .milliseconds(100)) }
        try #require(Self.isMade(player), "the album was not made")
        #expect(player.opening.hasPicture, "the country has no ground")

        let score = player.clock.score, middle = { (range: ClosedRange<Double>) in (range.lowerBound + range.upperBound) / 2 }
        // At 5.6 the letters of the name stand, a moment before they lie down again (`TravelBookCountry`).
        let named = score.rises + 5.6 / score.pace
        var moments = [("country-\(ground.rawValue)-402", named, 1_748), ("country-\(ground.rawValue)-375", named, 1_430)]
        if ground == .sand {
            moments += player.pages.right.indices.map { ("right\($0)-402", middle(score.rightPage($0)), 1_748) }
            moments += player.pages.left.indices.map { ("left\($0)-402", middle(score.leftPage($0)), 1_748) }
        }
        for (name, time, height) in moments {
            let picture = try #require(player.pictureForTesting(at: time, width: 804, height: height), "\(name) was not drawn")
            #expect(TravelBookStill.isBlack(picture) == false, "\(name) is black")
            AtlasRenderingTests.emit("book-\(name)", UIImage(cgImage: picture).jpegData(compressionQuality: 0.6))
        }
        print("SCREEN_OK book \(ground.rawValue): \(moments.map(\.0))")
    }

    private static func isMade(_ player: TravelBookPlayer) -> Bool {
        guard let renderer = player.renderer else { return false }
        return player.landIsReady && player.pages.right.indices.allSatisfy { renderer.pictures[.front($0)] != nil }
            && player.pages.left.indices.allSatisfy { renderer.pictures[.back($0)] != nil }
    }
}
