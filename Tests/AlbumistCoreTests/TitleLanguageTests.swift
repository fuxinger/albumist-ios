import Foundation
import Testing
import AlbumistCore
import AlbumistTestSupport

/// The language of the album names follows the iPhone's unless the user picked another one (Z430). The settings are stored as
/// a whole: with any other setting changed, the language of that day used to stay for good.
@Suite("Language of the album names")
struct TitleLanguageTests {
    private let encoder = JSONEncoder()
    private let decoder = JSONDecoder()

    /// Stored and read again, as the next start reads it (`AlbumistStore.value`), on an iPhone in `device`.
    private func nextStart(_ settings: OrganizationSettings, device: TitleLanguage) throws -> OrganizationSettings {
        var read = try StoredDefaults.decode(OrganizationSettings.self, from: encoder.encode(settings), defaults: OrganizationSettings(),
                                             encoder: encoder, decoder: decoder)
        read.followTitleLanguage(of: device)
        return read
    }

    /// Settings at a first start on an iPhone in `device`.
    private func firstStart(device: TitleLanguage) -> OrganizationSettings {
        var settings = OrganizationSettings()
        settings.titleLanguage = device
        settings.followTitleLanguage(of: device)
        return settings
    }

    @Test(arguments: TitleLanguage.allCases, TitleLanguage.allCases)
    func anotherSettingChangedDoesNotKeepTheLanguage(first: TitleLanguage, second: TitleLanguage) throws {
        var settings = firstStart(device: first)
        settings.enabledAreas.remove(.trips)
        let next = try nextStart(settings, device: second)
        #expect(next.titleLanguage == second)
        #expect(!next.enabledAreas.contains(.trips))
        // And back again: following is not lost on the way.
        #expect(try nextStart(next, device: first).titleLanguage == first)
    }

    @Test func aPickedLanguageStaysWhateverTheIPhoneSpeaks() throws {
        var settings = firstStart(device: .german)
        settings.pickTitleLanguage(.english, device: .german)
        #expect(settings.titleLanguage == .english)
        for device in [TitleLanguage.german, .english, .german] {
            settings = try nextStart(settings, device: device)
            #expect(settings.titleLanguage == .english, "\(device)")
        }
    }

    @Test func pickingTheIPhonesLanguageFollowsItAgain() throws {
        var settings = firstStart(device: .german)
        settings.pickTitleLanguage(.english, device: .german)
        settings.pickTitleLanguage(.german, device: .german)
        #expect(try nextStart(settings, device: .english).titleLanguage == .english)
    }

    /// Settings of an earlier version do not say who set the language.
    @Test func settingsFromBeforeKeepALanguageThatMayBeTheUsersChoice() throws {
        var stored = OrganizationSettings()
        stored.titleLanguage = .english
        let json = try #require(String(bytes: encoder.encode(stored), encoding: .utf8))
        #expect(!json.contains("titleLanguageIsPicked"), "The test does not look like settings of an earlier version")
        // German iPhone, English names: picked, or the iPhone changed since. Nothing is renamed without the user.
        let other = try nextStart(stored, device: .german)
        #expect(other.titleLanguage == .english)
        #expect(try nextStart(other, device: .german).titleLanguage == .english)
        // The same language: from now on it follows the iPhone.
        let same = try nextStart(stored, device: .english)
        #expect(same.titleLanguage == .english)
        #expect(try nextStart(same, device: .german).titleLanguage == .german)
    }

    /// The wiring only the Mac compiles: read before the analysis and Apple's place names get the language, after a restore
    /// too, and the picker in the settings is a pick.
    @Test func theStartAndTheSettingsUseIt() throws {
        let model = AppSource.code(try AppSource.read("App/Albumist/Model/AppModel.swift"))
        let load = try #require(AppSource.body(of: "private func load()", in: model))
        let read = try #require(load.range(of: "store.value(OrganizationSettings.self"))
        let follow = try #require(load.range(of: "await followTitleLanguage(store)"))
        let pipeline = try #require(load.range(of: "pipeline = AnalysisPipeline("))
        #expect(read.upperBound < follow.lowerBound && follow.upperBound < pipeline.lowerBound)
        let reload = try #require(AppSource.body(of: "private func reloadRestoredState(", in: model))
        let again = try #require(reload.range(of: "settings.followTitleLanguage(of: .deviceDefault)"))
        let update = try #require(reload.range(of: "await pipeline?.update(settings: settings)"))
        #expect(again.upperBound < update.lowerBound)
        let screen = AppSource.code(try AppSource.read("App/Albumist/Views/SettingsView.swift"))
        #expect(screen.contains("selection: $model.settings.pickedTitleLanguage)"))
        #expect(!screen.contains("$model.settings.titleLanguage"))
    }
}
