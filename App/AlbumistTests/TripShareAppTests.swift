import Foundation
import ImageIO
import Testing
import UIKit
import AlbumistCore
import AlbumistMap
import AlbumistTestSupport
@testable import Albumist

/// The picture of a trip as the app makes it (A68): the sheet of a real trip of the fixture, and the finished file. What the picture may
/// show at all is tested on Linux (`TripPictureTests`).
@MainActor
@Suite("A trip as a picture", .serialized)
struct TripShareAppTests {
    /// The sheet says the same days and photos as the trip's page, and as many places as its line has dots.
    @Test func theSheetMakesThePictureOfATrip() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("trip-share-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        let model = try PassportFixture.modelOfTrips(in: folder)
        await model.travel.load(model, for: model.startTravelKey)
        let trip = try #require(model.proposals.first { $0.id.rawValue.contains("florenz") })
        let share = TripShare()
        await share.load(trip.id, in: model)
        guard case .ready(let page) = share.state else {
            Issue.record("no picture: \(share.state)")
            return
        }
        guard case .route(let stops, let order)? = share.picture?.way else {
            Issue.record("no route: \(String(describing: share.picture?.way))")
            return
        }
        #expect(stops.map(\.town) == ["Florenz", "Siena"] && order == [0, 1])
        let words = model.tripWords(for: trip, card: model.proposalCard(for: trip))
        let days = try #require(words.dayCount), photos = try #require(words.photoCount)
        #expect(page.numbers.map(\.number) == [days, 2, photos].map { $0.formatted() })
        #expect(page.title.lines.joined(separator: " ").contains("Florenz"))
        #expect(page.spoken.contains("Siena"))
        #expect(share.knowsHome)
        // The simulator has none of these photos: nothing is offered, and all of them stand in "Foto wählen" by day.
        #expect(share.suggestions.isEmpty && share.choice == .noPhoto && !share.isLooking)
        #expect(share.days.count == 7 && share.days.flatMap(\.ids).count == 42)
        // One that is not on the iPhone cannot be taken, and says so.
        let away = try #require(share.days.first?.ids.first)
        #expect(await share.take(away) == false)
        #expect(share.inCloud.contains(away) && share.choice == .noPhoto)
    }

    /// Lisbon and Porto have a route; a trip to Vienna alone has the outline of its country, and its picture says no places.
    @Test func aTripToOneTownShowsItsCountry() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("trip-share-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        let model = try PassportFixture.modelOfTrips(in: folder)
        await model.travel.load(model, for: model.startTravelKey)
        let trip = try #require(model.proposals.first { $0.id.rawValue.contains("wien") }), share = TripShare()
        await share.load(trip.id, in: model)
        guard case .ready(let page) = share.state, case .town(let stop, let country)? = share.picture?.way else {
            Issue.record("not one town: \(share.state)")
            return
        }
        #expect(stop.town == "Wien" && country == "AT")
        #expect(!page.underPhoto.outline.isEmpty && !page.alone.outline.isEmpty, "Austria has no outline")
        #expect(page.numbers.count == 2)
    }

    /// The finished file: its size, and nothing in it of what the photo's own file knows. The photo here says where, when and with what it was
    /// taken, as every photo of an iPhone does.
    @Test func theFileSaysNothingAboutThePhoto() async throws {
        let original = try Self.photoWithItsPlace()
        #expect(Self.tags(of: original).contains("GPS"), "the test's photo knows no place, the test would say nothing")
        let page = try await TripShareFixture.page(.route), image = try #require(UIImage(data: original))
        for photo in [await TripShareFixture.photo("own", image, on: page), nil] {
            let file = try TripShareImage(page: page, photo: photo).jpeg()
            let source = try #require(CGImageSourceCreateWithData(file as CFData, nil)), picture = try #require(CGImageSourceCreateImageAtIndex(source, 0, nil))
            #expect(CGImageSourceGetType(source) as String? == "public.jpeg")
            #expect(picture.width == 1_215 && picture.height == 1_620)
            // „ColorModel“ says RGB, no camera's model.
            let tags = Self.tags(of: file).subtracting(["ColorModel"])
            print("SCREEN_FACT trip picture \(photo == nil ? "alone" : "with a photo"): \(file.count / 1_024) KB, \(tags.sorted())")
            for tag in ["GPS", "DateTime", "Make", "Model", "Lens", "Serial", "Software", "Owner", "IPTC", "MakerApple", "Location"] {
                #expect(!tags.contains { $0.contains(tag) }, "\(tag) is in the file: \(tags.sorted())")
            }
            #expect(file.range(of: Data("Exif".utf8)) == nil || !tags.contains("GPS"))
            #expect(file.count < 3_000_000)
        }
    }

    /// The veil has the tone of the photo's lower half, not of its upper one.
    @Test func theToneIsThatOfTheLowerHalf() throws {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let photo = UIGraphicsImageRenderer(size: CGSize(width: 300, height: 400), format: format).image { context in
            UIColor.blue.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 300, height: 200))
            UIColor.red.setFill()
            context.fill(CGRect(x: 0, y: 200, width: 300, height: 200))
        }
        let ground = TripShareLook.ground(try #require(photo.cgImage))
        #expect(ground.red > ground.blue, "\(ground)")
    }

    /// A photo as a camera writes it: with its place, its time and the camera's name.
    private static func photoWithItsPlace() throws -> Data {
        let data = NSMutableData()
        let photo = try #require(AtlasRenderingTests.sampleCover().cgImage)
        let target = try #require(CGImageDestinationCreateWithData(data, "public.jpeg" as CFString, 1, nil))
        let properties: [CFString: Any] = [
            kCGImagePropertyGPSDictionary: [kCGImagePropertyGPSLatitude: 43.77, kCGImagePropertyGPSLatitudeRef: "N",
                                            kCGImagePropertyGPSLongitude: 11.26, kCGImagePropertyGPSLongitudeRef: "E"] as [CFString: Any],
            kCGImagePropertyExifDictionary: [kCGImagePropertyExifDateTimeOriginal: "2025:09:06 10:00:00"] as [CFString: Any],
            kCGImagePropertyTIFFDictionary: [kCGImagePropertyTIFFMake: "Apple", kCGImagePropertyTIFFModel: "iPhone 18 Pro"] as [CFString: Any],
        ]
        CGImageDestinationAddImage(target, photo, properties as CFDictionary)
        #expect(CGImageDestinationFinalize(target))
        return data as Data
    }

    /// The names of everything a picture's file says about itself.
    private static func tags(of file: Data) -> Set<String> {
        guard let source = CGImageSourceCreateWithData(file as CFData, nil) else { return [] }
        let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [String: Any] ?? [:]
        var tags = Set<String>()
        for (name, value) in properties {
            tags.insert(name.trimmingCharacters(in: CharacterSet(charactersIn: "{}")))
            for part in (value as? [String: Any] ?? [:]).keys { tags.insert(part) }
        }
        return tags
    }
}
