import Foundation
import Testing
import AlbumistTestSupport

/// Which photos the map for laypeople shows where it picks a few (Fuchs' iPhone 30.11.2026: the
/// film showed a station's first three photos by time, and a trip's thumbnail was its first
/// photo, a screenshot or a card as well). The order is `TripPhotos.preview` (tested in
/// `TripPhotosTests`); this checks that the map's views take it. Read as source: the app builds
/// only on a Mac.
@Suite("World map photos")
struct WorldMapPhotosSourceTests {
    @Test func theFilmAndTheListShowTheBestPhotos() throws {
        let film = AppSource.code(try AppSource.read("App/Albumist/Map/World/TripFilmOverlay.swift"))
        #expect(film.contains("photos.best(ofPlaces: station.placeIndices, limit: 3)"))
        #expect(!film.contains("photos(ofPlaces:"))

        let sheet = AppSource.code(try AppSource.read("App/Albumist/Map/World/WorldMapSheet.swift"))
        #expect(sheet.contains("data.photos(trip).preview.first"))
        #expect(!sheet.contains(".all.first"))
        #expect(sheet.contains("grid(photos.preview, all: photos.all)"))
        #expect(sheet.contains("grid(photos.shown(ofPlaces: [index]), all: own)"))

        let story = AppSource.code(try AppSource.read("App/Albumist/Map/World/PhotoStoryView.swift"))
        #expect(story.contains("let shown = Set(photos.preview)"))
        #expect(story.contains("for id in ids where shown.contains(id)"))
    }
}

/// The film after Fuchs' iPhone test (30.11.2026, draft variant B and "Ja, alles für 1.0"): the
/// camera travels with it, the route stays drawn when one station cannot be placed, and each
/// station shows its best photo large and slowly zooming. Read as source; `TripFilmCameraTests`
/// test the camera's moves.
@Suite("World map film")
struct WorldMapFilmSourceTests {
    @Test func theCameraTravelsWithTheFilm() throws {
        let view = AppSource.code(try AppSource.read("App/Albumist/Map/World/WorldMapView.swift"))
        #expect(view.contains(".task(id: playing.id) { await driveCamera(playing) }"))
        let drive = try #require(AppSource.body(of: "private func driveCamera", in: view))
        #expect(drive.contains("guard !reduceMotion else { return }"))
        #expect(drive.contains("TripFilmCamera(film: playing.film)"))
        // A pause stops the camera where the film is; going on moves for the time left.
        #expect(drive.contains("position = .region(filmRegion(camera.camera(at: now)))"))
        #expect(drive.contains("withAnimation(.easeInOut(duration: max(move.end - now, 0.1)))"))
    }

    @Test func theRouteStaysWhenAStationCannotBePlaced() throws {
        let overlay = AppSource.code(try AppSource.read("App/Albumist/Map/World/TripFilmOverlay.swift"))
        #expect(!overlay.contains("allSatisfy"))
        #expect(overlay.contains("guard let a = screen[i - 1], let b = screen[i] else { continue }"))
    }

    @Test func eachStationShowsItsBestPhotoLargeAndSlowlyZooming() throws {
        let overlay = AppSource.code(try AppSource.read("App/Albumist/Map/World/TripFilmOverlay.swift"))
        let card = try #require(AppSource.body(of: "private func stationCard", in: overlay))
        #expect(card.contains("let zoom = reduceMotion ? 1 : 1 + Self.photoZoom"))
        #expect(card.contains(".scaleEffect(zoom)"))
        #expect(card.contains("photos.best(ofPlaces: station.placeIndices, limit: 3)"))
    }
}
