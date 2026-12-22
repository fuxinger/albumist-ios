import Foundation
import Testing
import AlbumistCore
import AlbumistEngine
import AlbumistStore
import AlbumistTestSupport
@testable import Albumist

/// Place names from Apple from the start (decision Fuchs 21.12.2026, E30-98; it replaces the question of E30-20): the app's
/// own end of the onboarding (`finishOnboarding`) on a temporary database and a library in memory. A new installation asks
/// the geocoder in its first run; with "Orte online genauer bestimmen" turned off before (the choice of an earlier version,
/// a restored copy) the first run asks for not one place, and the switch stays off.
@Suite("AppModel: place names from the first run on", .serialized)
@MainActor
struct AppModelPlaceNamesTests {
    func untilEnded(_ model: AppModel, seconds: Double = 30) async {
        let deadline = Date().addingTimeInterval(seconds)
        while model.analysis.isRunning && Date() < deadline {
            try? await Task.sleep(for: .milliseconds(50))
        }
    }

    @Test(arguments: [true, false])
    func theFirstRunFollowsTheSwitch(online: Bool) async throws {
        AnalysisMarker.reset()
        defer { AnalysisMarker.reset() }
        // The test host's own onboarding flag comes back as it was.
        let onboardingBefore = UserDefaults.standard.object(forKey: "onboarding.done")
        defer { UserDefaults.standard.set(onboardingBefore, forKey: "onboarding.done") }
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("albumist-app-places-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = try AlbumistStore(url: dir.appendingPathComponent("albumist.sqlite"))
        var lib = LibraryBuilder()
        _ = lib.daily(from: "2026-03-01", to: "2026-03-04", at: Fixture.Places.munichHome, perDay: 2)
        _ = lib.daily(from: "2026-05-10", to: "2026-05-13", at: Fixture.Places.rome, perDay: 3)
        let geocoder = FakeGeocoder()
        let model = AppModel()
        // As a first start: the settings of a new installation, place names from Apple on.
        #expect(model.settings.privacy.allowOnlineGeocoding)
        if !online {
            model.settings.privacy.allowOnlineGeocoding = false
            try await store.setValue(model.settings, forKey: "user.settings")
        }
        let pipeline = AnalysisPipeline(store: store, reader: InMemoryLibraryReader(assets: lib.assets), analyzer: FakeContentAnalyzer(),
                                        geocoder: geocoder, map: nil, conditions: FakeConditions(), settings: model.settings,
                                        calendar: Fixture.calendar)
        model.attachForTesting(store: store, pipeline: pipeline)

        model.finishOnboarding(scope: .all)
        #expect(model.onboardingDone)
        #expect(model.analysis.isRunning, "The onboarding's end started no run")
        await untilEnded(model)
        #expect(!model.analysis.isRunning)

        if online {
            #expect(!geocoder.calls.isEmpty, "The first run of a new installation asked Apple for no place name")
        } else {
            #expect(geocoder.calls.isEmpty, "With the switch off the first run asked Apple for \(geocoder.calls.count) places")
            // On disk for the next start too, not only in memory.
            let stored = try await store.value(OrganizationSettings.self, forKey: "user.settings")
            #expect(stored?.privacy.allowOnlineGeocoding == false)
        }
        #expect(model.settings.privacy.allowOnlineGeocoding == online, "The end of the onboarding turned the switch")
    }
}
