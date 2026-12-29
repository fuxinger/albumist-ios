import SwiftUI
import UIKit
import AlbumistCore
import AlbumistMap

/// The closing album's page on a ground of its own (A244): an invented island from exactly above, handed over as a landscape brings it, a
/// picture in a file and its corners (`OwnWorldAbove`). A magenta spot marks each place of the trip; read back from the page the app makes of
/// it, every spot has to lie where the page has that place. That the picture is neither turned over nor pushed aside can only be seen here:
/// how iOS reads a picture file is not to be had on Linux.
@MainActor
enum FilmBoxWeltAlbum {
    private static let north = -16.4174, south = -16.5801, west = -151.8256, east = -151.6559
    private static let side = 1_024, spot = 6.0
    private static let above = OwnWorldAbove(file: "oben.png", corners: [[north, west], [north, east], [south, east], [south, west]])

    /// For `FilmRequest.ownSample`.
    static func page(_ trip: OwnWorldTrip) throws -> TravelBookRequest.OwnPage {
        let files = try files(trip), above = above
        return { sheet in await files.page(above, on: sheet) }
    }

    /// The largest distance of a spot from its place, in the book's points: at most one, and a picture three points aside is found.
    static func check(_ trip: OwnWorldTrip) async throws -> String {
        let places = trip.stops.map(\.coordinate), files = try files(trip)
        XCTAssertEqual(above.isRight && above.shows(places), true, "the corners of the picture from above are refused")
        let sheet = try XCTUnwrap(TravelBookSheet(places: places), "no page"), began = CACurrentMediaTime()
        let right = try farthest(try XCTUnwrap(await files.page(above, on: sheet), "no page from the picture from above"), sheet, places)
        let took = CACurrentMediaTime() - began
        var aside = above
        // Three points of the page to the east.
        let from = sheet.place(x: 0, z: 0).longitude, to = sheet.place(x: 3, z: 0).longitude
        aside.corners = above.corners.map { [$0[0], $0[1] + to - from] }
        let wrong = try farthest(try XCTUnwrap(await files.page(aside, on: sheet), "no page from the picture put aside"), sheet, places)
        XCTAssertEqual(right <= 1, true, "the picture from above lies \(right) points aside")
        XCTAssertEqual((2...4).contains(wrong), true, "the mistake of three points was measured as \(wrong)")
        return String(format: "album page: %ld places, most %.2f points off, 3 planted measured %.2f, made in %.1f s", places.count, right, wrong, took)
    }

    private static func files(_ trip: OwnWorldTrip) throws -> OwnWorldFiles {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("oben", isDirectory: true), format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let all = CGFloat(side)
        let image = UIGraphicsImageRenderer(size: CGSize(width: all, height: all), format: format).image { context in
            UIColor(red: 0.02, green: 0.42, blue: 0.52, alpha: 1).setFill()
            context.fill(CGRect(x: 0, y: 0, width: all, height: all))
            UIColor(red: 0.25, green: 0.36, blue: 0.16, alpha: 1).setFill()
            // Higher than wide, and not in the middle: turned over it would lie elsewhere.
            context.cgContext.fillEllipse(in: CGRect(x: all * 0.34, y: all * 0.24, width: all * 0.34, height: all * 0.56))
            UIColor(red: 1, green: 0, blue: 1, alpha: 1).setFill()
            for place in trip.stops.map(\.coordinate) {
                let x = (place.longitude - west) / (east - west) * Double(side), y = (north - place.latitude) / (north - south) * Double(side)
                context.cgContext.fillEllipse(in: CGRect(x: x - spot, y: y - spot, width: 2 * spot, height: 2 * spot))
            }
        }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try XCTUnwrap(image.pngData(), "no picture").write(to: folder.appendingPathComponent(above.file))
        return OwnWorldFiles(root: folder, names: [above.file])
    }

    private static func farthest(_ page: CGImage, _ sheet: TravelBookSheet, _ places: [GeoCoordinate]) throws -> Double {
        let wide = page.width, tall = page.height, space = try XCTUnwrap(CGColorSpace(name: CGColorSpace.sRGB))
        let context = try XCTUnwrap(CGContext(data: nil, width: wide, height: tall, bitsPerComponent: 8, bytesPerRow: wide * 4, space: space,
                                              bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
        context.draw(page, in: CGRect(x: 0, y: 0, width: wide, height: tall))
        let bytes = try XCTUnwrap(context.data).assumingMemoryBound(to: UInt8.self), step = TravelBookSheet.width / Double(wide)
        var most = 0.0
        for place in places {
            let at = sheet.point(place), column = Int((at.x + TravelBookSheet.width / 2) / step), row = Int((at.z + TravelBookSheet.height / 2) / step)
            let reach = Int(14 / step)
            var sum = (x: 0.0, z: 0.0, all: 0.0)
            for y in max(row - reach, 0)..<min(row + reach, tall) {
                for x in max(column - reach, 0)..<min(column + reach, wide) {
                    let point = bytes + 4 * (y * wide + x), magenta = Double(min(point[0], point[2])) - Double(point[1])
                    guard magenta > 60 else { continue }
                    sum = (sum.x + Double(x) * magenta, sum.z + Double(y) * magenta, sum.all + magenta)
                }
            }
            guard sum.all > 0 else { return 99 }
            let x = (sum.x / sum.all + 0.5) * step - TravelBookSheet.width / 2, z = (sum.z / sum.all + 0.5) * step - TravelBookSheet.height / 2
            most = max(most, hypot(x - at.x, z - at.z))
        }
        return most
    }
}
