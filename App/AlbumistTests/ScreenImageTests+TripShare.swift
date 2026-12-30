import Foundation
import SwiftUI
import Testing
import UIKit
import AlbumistCore
import AlbumistMap
import AlbumistTestSupport
@testable import Albumist

/// The sheet „Als Bild teilen“ (A68, E30-135) as the other screens are drawn: with a route on a photo, with a town in its country's outline
/// and no photo, all photos of the trip, and a trip too near home. Made-up trips to well-known towns, a drawn landscape as everyone's photo.
extension ScreenImageTests {
    enum TripShareState: String, CaseIterable, Sendable {
        case route, town, photos, nearHome

        /// What stands on it, from the top to the bottom: the order VoiceOver reads it in.
        var order: [String] {
            switch self {
            case .route: ["tripShare.close", "tripShare.preview", "tripShare.noPhoto", "tripShare.photo", "tripShare.all", "tripShare.note", "tripShare.go"]
            case .town: ["tripShare.close", "tripShare.preview", "tripShare.noPhoto", "tripShare.note", "tripShare.go"]
            case .photos: ["tripShare.pick", "tripShare.cloudNote"]
            case .nearHome: ["tripShare.close", "tripShare.none"]
            }
        }
    }

    @Test(arguments: ScreenVariant.forThisRun + [.pro])
    func tripShare(_ variant: ScreenVariant) async throws {
        let model = PassportFixture.model(PassportFixture.count())
        for state in TripShareState.allCases {
            let name = "trip-share-\(state.rawValue)", view = try await TripShareFixture.view(state, model: model)
            let shown = try await ScreenRendering.render(view, variant, model: model, expecting: [state.order.last ?? ""])
            defer { shown.close() }
            ScreenRendering.emit("screen-\(name)-\(variant.name)", shown)
            let elements = shown.elements()
            var read: [String] = []
            for element in elements where element.identifier.hasPrefix("tripShare.") && read.last != element.identifier { read.append(element.identifier) }
            print("SCREEN_TREE \(name) \(variant.name): \(elements.map { "'\($0.label)' #\($0.identifier) \($0.frame)" })")
            // The bar's own buttons come last in the list, as on every screen drawn here. At the largest sizes „Teilen“ stays at the bottom while
            // the rest scrolls: only that everything is there.
            let bar = "tripShare.close", words = state.order.filter { $0 != bar }
            #expect(read.contains(bar) == state.order.contains(bar), "\(name) \(variant.name): \(read)")
            #expect(variant.largest ? Set(read).isSuperset(of: words.filter { $0 != "tripShare.note" }) : read.filter { $0 != bar } == words,
                    "\(name) \(variant.name): \(read)")
            if state == .route || state == .town {
                let preview = try #require(elements.first { $0.identifier == "tripShare.preview" }).frame
                #expect(abs(preview.width / preview.height - 0.75) < 0.02, "\(name) \(variant.name): the picture's shape, \(preview)")
                #expect(preview.width > (variant.largest ? 250 : 180), "\(name) \(variant.name): the picture is small, \(preview)")
                let go = try #require(elements.first { $0.identifier == "tripShare.go" }).frame
                #expect(go.maxY <= shown.bounds.height - variant.bottom + 1, "\(name) \(variant.name): „Teilen“ is off the screen, \(go)")
            }
            Self.check(name, variant, elements: elements, in: shown, fonts: ScreenRendering.lineFonts(variant))
        }
    }

    /// The finished pictures as they are sent, for the pull request: with a photo and without, a route, a long name, one town.
    @Test func theFinishedTripPictures() async throws {
        for kind in TripShareFixture.Kind.allCases {
            let page = try await TripShareFixture.page(kind), landscape = AtlasRenderingTests.sampleCover()
            for photo in [await TripShareFixture.photo("a", landscape, on: page), nil] {
                let file = try TripShareImage(page: page, photo: photo).jpeg(), picture = try #require(UIImage(data: file))
                let small = picture.preparingThumbnail(of: CGSize(width: 405, height: 540))
                AtlasRenderingTests.emit("trip-picture-\(kind.rawValue)-\(photo == nil ? "alone" : "photo")", small?.jpegData(compressionQuality: 0.7))
                #expect(picture.size.width * picture.scale == 1_215)
            }
        }
    }
}

/// Made-up trips for the pictures to share.
@MainActor
enum TripShareFixture {
    enum Kind: String, CaseIterable { case route, town, longName }

    static func view(_ state: ScreenImageTests.TripShareState, model: AppModel) async throws -> AnyView {
        switch state {
        case .route:
            let page = try await page(.route), landscape = AtlasRenderingTests.sampleCover()
            var photos: [TripSharePhoto] = []
            for name in ["a", "b", "c", "d"] { if let photo = await photo(name, landscape, on: page) { photos.append(photo) } }
            return sheet(TripShare(page: page, picture: picture(.route), photos: photos, days: days(model)))
        case .town: return sheet(TripShare(page: try await page(.town), picture: picture(.town), photos: []))
        case .nearHome: return sheet(TripShare(refused: .nearHome))
        case .photos:
            let days = days(model), ids = days.flatMap(\.ids)
            let share = TripShare(page: try await page(.route), picture: picture(.route), photos: [], days: days, inCloud: Set(ids.dropFirst(2).prefix(2)),
                                  choice: ids.first.map { .photo($0) })
            return AnyView(NavigationRoot { TripSharePhotosView(share: share) })
        }
    }

    private static func sheet(_ share: TripShare) -> AnyView { AnyView(TripShareSheet(trip: AlbumistID("trip-share"), share: share)) }

    /// The photos of the made-up trip to Rome.
    private static func days(_ model: AppModel) -> [PhotoDay] {
        let photos = model.facts.filter { $0.id.rawValue.hasPrefix("passport-rom-") }.map(\.id)
        return PhotoDays.group(photos, facts: model.factsByID, fallback: .gmt, words: model.proposalWords)
    }

    static func picture(_ kind: Kind) -> TripPicture {
        func stop(_ town: String, _ latitude: Double, _ longitude: Double) -> TripPicture.Stop {
            TripPicture.Stop(town: town, coordinate: GeoCoordinate(latitude: latitude, longitude: longitude))
        }
        let isGerman = ScreenVariant.runLanguage == "de"
        return switch kind {
        case .route:
            TripPicture(countries: ["IT"], way: .route(stops: [
                stop("Arezzo", 43.463, 11.880), stop("San Gimignano", 43.467, 11.043), stop("Siena", 43.318, 11.331),
                stop("Montalcino", 43.058, 11.489), stop("Pienza", 43.077, 11.679), stop("Montepulciano", 43.099, 11.787),
            ], order: [0, 1, 2, 3, 4, 5]), photos: [])
        case .town: TripPicture(countries: ["PT"], way: .town(stop(isGerman ? "Lissabon" : "Lisbon", 38.714, -9.139), country: "PT"), photos: [])
        case .longName:
            TripPicture(countries: ["ES", "FR", "IT"], way: .route(stops: [
                stop("Madrid", 40.417, -3.704), stop("Barcelona", 41.387, 2.170), stop("Marseille", 43.296, 5.370), stop("Bologna", 44.494, 11.343),
            ], order: [0, 1, 2, 3, 1, 0]), photos: [])
        }
    }

    static func page(_ kind: Kind) async throws -> TripSharePage {
        let picture = picture(kind), isGerman = ScreenVariant.runLanguage == "de"
        let name = switch kind {
        case .route: isGerman ? "Toskana" : "Tuscany"
        case .town: isGerman ? "Lissabon" : "Lisbon"
        case .longName: isGerman ? "Mit dem Zug quer durch Südeuropa" : "By Train across Southern Europe"
        }
        let start = LocalDay(year: 2025, month: 9, day: 6), end = LocalDay(year: 2025, month: 9, day: 14)
        let from = Date(timeIntervalSince1970: 1_757_152_800)
        let geometry = TripGeometry(id: AlbumistID("trip-share"), start: from, end: from.addingTimeInterval(8 * 86_400), timeZoneIdentifier: nil,
                                    firstDay: start, lastDay: end, photoCount: 312, dayPlaces: [], places: [], route: [], legs: [], destinationIndex: nil,
                                    destination: GeoCoordinate(latitude: 43.318, longitude: 11.331), countryPhotos: [:],
                                    mainCountryKey: picture.countries.first, airborneCount: 0)
        var land: [[TripPictureDrawing.Point]] = []
        if case .town(let stop, let country) = picture.way { land = await PassportGeography.shared.land(of: country, around: stop.coordinate) }
        let title = "\(name), \(WorldMapText.when(geometry))"
        return TripShareWords(title: title, geometry: geometry, days: 9, photos: 312).page(picture, land: land)
    }

    static func photo(_ id: String, _ image: UIImage, on page: TripSharePage) async -> TripSharePhoto? {
        guard let look = await TripShareLook.look(at: image) else { return nil }
        let crop = TripPicturePhoto(aspect: image.size.width / image.size.height, faces: look.faces, focus: look.focus,
                                    frame: TripPictureLayout.photoHeight(hasDrawing: page.hasDrawing), title: page.title.height)
        return TripSharePhoto(id: AssetID("trip-share-\(id)"), image: image, ground: look.ground, crop: crop)
    }
}
