import Foundation
import Testing
@testable import AlbumistCore
import AlbumistTestSupport

/// Z265 (Fuchs 16.12.2026: „Sortiert heißt in einem Album für Reise oder Land. Stimmt das? Es gibt ja mehr als Reise oder
/// Land“): the texts that say what "sortiert" means said "in einem Album für Reise oder Land" and "in einem dieser
/// Bereiche", while the count wants every matching album of every counted area that applies to the photo
/// (`OrganizationStatusResolver.overall`), and the place albums are towns unless "Länder als eigene Alben" is on.
/// The rule is pinned once more on a trip photo in a town with its own album; the three texts, in the words a German
/// teacher found for Fuchs (`sortly-app/design-a144/z265-sortiert/DEUTSCHLEHRER.md`), are read from the App's code,
/// which does not build on Linux. The gap: no test held the words next to the rule.
@Suite("Z265: what the app says „sortiert“ means")
struct SortedMeaningSourceTests {
    @Test("A trip photo in its trip's album but not yet in its town's album is only partly sorted")
    func everyMatchingAlbum() {
        let settings = OrganizationSettings()
        #expect(settings.primaryAreas == [.trips, .places])
        #expect(settings.places.includesCities && !settings.places.includesCountries)
        let resolver = OrganizationStatusResolver(primaryAreas: settings.primaryAreas)
        let tripOnly = resolver.state(for: "a", facts: [
            .trips: AreaFacts(organizedByAlbumist: true),
            .places: AreaFacts(proposed: true),
        ])
        #expect(resolver.overall(tripOnly) == .partiallyOrganized)
        let both = resolver.state(for: "b", facts: [
            .trips: AreaFacts(organizedByAlbumist: true),
            .places: AreaFacts(organizedByAlbumist: true),
        ])
        #expect(resolver.overall(both) == .fullyOrganized)
    }

    @Test("The explanations say „in allen Alben, in die das Foto gehört“, never „Reise oder Land“ or „in einem dieser Bereiche“")
    func explanationsSayAllItsAlbums() throws {
        let sheet = try AppSource.read("App/Albumist/Views/SortedSheet.swift")
        // The long sentence stands on several lines of code: read as the one text it is.
        let meaning = try #require(AppSource.body(of: ["struct WhatSorted"], in: sheet)).replacing(/\\\n */, with: "")
        #expect(meaning.contains("Text(\"Sortiert heißt: in allen Reisealben, in die das Foto gehört.\")"))
        #expect(meaning.contains("Text(\"Sortiert heißt: in allen Alben, in die das Foto gehört und die zählen.\")"))
        #expect(meaning.contains("Ein Foto ist sortiert, wenn es in allen Alben liegt, in die es gehört."))
        #expect(meaning.contains("Liegt es erst in einem davon, ist es teilweise sortiert."))
        #expect(!meaning.contains("Reise oder Land"))
        #expect(!meaning.contains("Album „Italien“"))
        // The travel line only while both areas count (`RingSubjectTests.travelAlbumsOnlyWhileBothCount`).
        #expect(AppSource.code(sheet).contains("WhatSorted.meaning(travel: SortedCountCard.namesTravelAlbums(settings: model.settings))"))
        let settings = try AppSource.read("App/Albumist/Views/SettingsView.swift")
        #expect(settings.contains("Text(\"Sortiert heißt: in allen Alben, in die das Foto gehört. Nur eingeschaltete Bereiche zählen.\")"))
        #expect(!settings.contains("in einem dieser Bereiche in einem Album"))
    }
}
