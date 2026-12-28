import Foundation
import Testing
@testable import AlbumistEngine
import AlbumistCore
import AlbumistTestSupport

/// "Städte als eigene Alben" (finding U-15): the towns are known already for the trips, so the
/// switch needs no run. The suggestions are made again at once (`resuggest(always: true)`, as
/// for "Album fürs Zuhause vorschlagen"), and the city albums come or go while the user looks.
@Suite("Städte switch remakes the suggestions")
struct CitySwitchTests {
    /// Which setting changes make the suggestions again without a run.
    @Test func theCitySwitchAndTheHomeSwitchRemakeTheSuggestions() {
        var off = OrganizationSettings()
        off.places.includesCities = false
        var cities = off
        cities.places.includesCities = true
        var countries = off
        countries.places.includesCountries = true
        var home = off
        home.frequentPlaces.suggestHome.toggle()
        var language = off
        language.titleLanguage = language.titleLanguage == .german ? .english : .german

        #expect(AnalysisPipeline.settingsChangeRemakesSuggestions(from: off, to: cities))
        #expect(AnalysisPipeline.settingsChangeRemakesSuggestions(from: cities, to: off))
        #expect(AnalysisPipeline.settingsChangeRemakesSuggestions(from: off, to: home))
        // "Länder als eigene Alben" (E30-23): the countries are known, so no run either.
        #expect(AnalysisPipeline.settingsChangeRemakesSuggestions(from: off, to: countries))
        #expect(!AnalysisPipeline.settingsChangeNeedsRun(from: off, to: countries))
        #expect(!AnalysisPipeline.settingsChangeRemakesSuggestions(from: off, to: off))
        #expect(!AnalysisPipeline.settingsChangeRemakesSuggestions(from: off, to: language))
        // The reminders of trips (A158) change nothing about the photos: no run and no new suggestions.
        var reminders = off
        reminders.reminders.isOn = true
        reminders.reminders.mute(AlbumistID("trip-a"), days: 100...104)
        #expect(!AnalysisPipeline.settingsChangeRemakesSuggestions(from: off, to: reminders))
        #expect(!AnalysisPipeline.settingsChangeNeedsRun(from: off, to: reminders))
    }

    /// Z426: an area switched off and on again ("Reisen") brought its suggestions back only with
    /// the next analysis. The photos are known, so the suggestions are made again at once.
    @Test func anAreaSwitchedOffAndOnBringsItsSuggestionsBackWithoutARun() async throws {
        let s = try HomePipelineTests().setup(HomePipelineTests.munichAndRome)
        #expect(try await s.pipeline.run().isComplete)
        func trips() async throws -> [String] {
            (try await s.pipeline.latestProposals()?.proposals ?? []).filter { $0.kind == .trip }.map(\.title).sorted()
        }
        let before = try await trips()
        #expect(!before.isEmpty)
        let readsBefore = (await s.reader.wholeReads, await s.reader.photosRead)

        var off = s.settings
        off.enabledAreas.remove(.trips)
        var previous = await s.pipeline.update(settings: off)
        #expect(!AnalysisPipeline.settingsChangeNeedsRun(from: previous, to: off))
        #expect(AnalysisPipeline.settingsChangeRemakesSuggestions(from: previous, to: off))
        _ = try await s.pipeline.resuggest(always: true)
        #expect(try await trips().isEmpty, "an area switched off suggests nothing")

        previous = await s.pipeline.update(settings: s.settings)
        #expect(!AnalysisPipeline.settingsChangeNeedsRun(from: previous, to: s.settings), "the towns are known already")
        #expect(AnalysisPipeline.settingsChangeRemakesSuggestions(from: previous, to: s.settings))
        _ = try await s.pipeline.resuggest(always: true)
        #expect(try await trips() == before)
        let readsAfter = (await s.reader.wholeReads, await s.reader.photosRead)
        #expect(readsAfter == readsBefore, "no photo is read again")
    }

    /// The towns' own albums, not the album of the trips to a town that takes their place without towns.
    static func cityTitles(_ snapshot: ProposalSnapshot?) -> [String] {
        (snapshot?.proposals ?? []).filter { $0.kind == .placeCollection(.locality) && $0.madeOfTrips != true }.map(\.title).sorted()
    }

    /// The reported case: a run with cities off, then the switch on. No run is needed, and the
    /// suggestions made again at once hold the city albums; switched off, they go again. Rome was seen
    /// on two trips and once more with three photos of no trip (without them it has no album, E30-116).
    @Test func switchingCitiesOnBringsTheCityAlbumsWithoutARun() async throws {
        let s = try HomePipelineTests().setup { lib in
            HomePipelineTests.munichAndRome(&lib)
            lib.daily(from: "2025-12-06", to: "2025-12-06", at: Fixture.Places.rome, perDay: 3, hour: 10)
        }
        #expect(s.settings.places.includesCities, "on by default since E30-23")
        var off = s.settings
        off.places.includesCities = false
        await s.pipeline.update(settings: off)
        #expect(try await s.pipeline.run().isComplete)
        #expect(Self.cityTitles(try await s.pipeline.latestProposals()).isEmpty)
        let readsBefore = (await s.reader.wholeReads, await s.reader.photosRead)

        var on = off
        on.places.includesCities = true
        let previous = await s.pipeline.update(settings: on)
        #expect(!AnalysisPipeline.settingsChangeNeedsRun(from: previous, to: on), "the towns are known for the trips already")
        #expect(AnalysisPipeline.settingsChangeRemakesSuggestions(from: previous, to: on))
        _ = try await s.pipeline.resuggest(always: true)
        let cities = Self.cityTitles(try await s.pipeline.latestProposals())
        #expect(cities.contains { $0.contains("Rom") }, "\(cities)")
        let readsAfter = (await s.reader.wholeReads, await s.reader.photosRead)
        #expect(readsAfter == readsBefore, "no photo is read again")

        let back = await s.pipeline.update(settings: off)
        #expect(!AnalysisPipeline.settingsChangeNeedsRun(from: back, to: off))
        _ = try await s.pipeline.resuggest(always: true)
        #expect(Self.cityTitles(try await s.pipeline.latestProposals()).isEmpty)
    }
}
