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
