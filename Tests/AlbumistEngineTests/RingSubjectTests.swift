import Foundation
import Testing
import AlbumistCore
import AlbumistEngine

/// The ring's second line on the start page (overview draft B, 19.11.): "Reisefotos sortiert"
/// while only "Reisen" and "Länder und Orte" count, "Fotos sortiert" as soon as another area
/// counts too, with the year of "Nur 2026"; the word "Hauptbereiche" leaves the page.
@Suite("Ring subject")
struct RingSubjectTests {
    @Test func theStandardCountsTravelPhotos() {
        let settings = OrganizationSettings()
        #expect(SortedCountCard.countedAreas(settings) == [.places, .trips])
        #expect(SortedCountCard.subject(settings: settings, scope: .all) == .travelPhotos(year: nil))
        #expect(SortedCountCard.subject(settings: settings, scope: .year(2026)) == .travelPhotos(year: 2026))
        #expect(SortedCountCard.subject(settings: settings, scope: .all).isTravel)
    }

    /// One of the two alone is still travel photos.
    @Test func oneOfTheTwoAloneIsStillTravel() {
        var settings = OrganizationSettings()
        settings.enabledAreas.remove(.places)
        #expect(SortedCountCard.subject(settings: settings, scope: .all) == .travelPhotos(year: nil))
        settings = OrganizationSettings()
        settings.primaryAreas = [.places]
        #expect(SortedCountCard.subject(settings: settings, scope: .all) == .travelPhotos(year: nil))
    }

    /// Another area that counts (and is on) makes it "Fotos"; one that is off does not.
    @Test func anotherAreaThatCountsSaysPhotos() {
        var settings = OrganizationSettings()
        settings.primaryAreas.insert(.imageCategories)
        settings.enabledAreas.insert(.imageCategories)
        #expect(SortedCountCard.subject(settings: settings, scope: .all) == .photos(year: nil))
        #expect(SortedCountCard.subject(settings: settings, scope: .year(2025)) == .photos(year: 2025))
        #expect(!SortedCountCard.subject(settings: settings, scope: .all).isTravel)
        settings.enabledAreas.remove(.imageCategories)
        #expect(SortedCountCard.subject(settings: settings, scope: .all) == .travelPhotos(year: nil))
    }

    /// Z265 (Fuchs 16.12.2026): the "i" says "in allen Reisealben, in die das Foto gehört" only while both "Reisen" and
    /// "Länder und Orte" count. With one of them alone the subject stays "Reisefotos", but a trip photo then needs no
    /// town album, so the "i" says the general line; also when another area counts.
    @Test func travelAlbumsOnlyWhileBothCount() {
        var settings = OrganizationSettings()
        #expect(SortedCountCard.namesTravelAlbums(settings: settings))
        settings.enabledAreas.remove(.places)
        #expect(SortedCountCard.subject(settings: settings, scope: .all).isTravel)
        #expect(!SortedCountCard.namesTravelAlbums(settings: settings))
        settings = OrganizationSettings()
        settings.primaryAreas = [.trips]
        #expect(!SortedCountCard.namesTravelAlbums(settings: settings))
        settings = OrganizationSettings()
        settings.primaryAreas.insert(.screenshots)
        #expect(!SortedCountCard.namesTravelAlbums(settings: settings))
        settings.primaryAreas = []
        #expect(!SortedCountCard.namesTravelAlbums(settings: settings))
    }
}
