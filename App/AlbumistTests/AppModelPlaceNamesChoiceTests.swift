import Foundation
import Testing
import AlbumistCore
import AlbumistEngine
import AlbumistStore
import AlbumistTestSupport
@testable import Albumist

/// A88 (7), decision Fuchs 1.12.2026 (E30-20): the place-name choice of the access page reaches
/// the first run. The app's own end of the onboarding (`finishOnboarding`) on a temporary
/// database and a library in memory: with "Nur Länder und Regionen" the first run asks the
/// geocoder for not one place and the choice is on disk for the next start; with "Mit Städten,
/// Karte und Reise-Filmen" it asks. Second review of A88 (7), finding 3: the code was only read
/// on Linux (`PlaceNamesChoiceSourceTests`), the offline way never ran.
@Suite("AppModel: the place-name choice reaches the first run", .serialized)
@MainActor
struct AppModelPlaceNamesChoiceTests {
    func untilEnded(_ model: AppModel, seconds: Double = 30) async {
        let deadline = Date().addingTimeInterval(seconds)
        while model.analysis.isRunning && Date() < deadline {
            try? await Task.sleep(for: .milliseconds(50))
        }
    }

    @Test(arguments: [false, true])
    func theFirstRunFollowsTheChoice(online: Bool) async throws {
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
        // As a first start: the settings of a fresh install, online lookups on in the code.
        #expect(model.settings.privacy.allowOnlineGeocoding)
        let pipeline = AnalysisPipeline(store: store, reader: InMemoryLibraryReader(assets: lib.assets), analyzer: FakeContentAnalyzer(),
                                        geocoder: geocoder, map: nil, conditions: FakeConditions(), settings: model.settings,
                                        calendar: Fixture.calendar)
        model.attachForTesting(store: store, pipeline: pipeline)

        let finished = await model.finishOnboarding(scope: .all, onlineGeocoding: online)
        #expect(finished)
        #expect(model.onboardingDone)
        #expect(model.analysis.isRunning, "The onboarding's end started no run")
        await untilEnded(model)
        #expect(!model.analysis.isRunning)

        if online {
            #expect(!geocoder.calls.isEmpty, "With place names from Apple the first run asked for none")
        } else {
            #expect(geocoder.calls.isEmpty, "\"Nur Länder und Regionen\" asked Apple for \(geocoder.calls.count) places")
        }
        // On disk for the next start, not only in memory.
        let stored = try await store.value(OrganizationSettings.self, forKey: "user.settings")
        #expect(stored?.privacy.allowOnlineGeocoding == online)
        #expect(model.settings.privacy.allowOnlineGeocoding == online)
    }
}
