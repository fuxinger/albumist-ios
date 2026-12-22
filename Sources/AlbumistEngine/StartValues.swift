import Foundation
import AlbumistCore
import AlbumistStore

/// The values of the user's that a start of the app reads (`AppModel.load`), and every run after
/// it. Each one this build cannot read (damage inside the value, or the shape of a later version
/// after going back to an earlier build) is set aside unchanged before anything reads it
/// (`AlbumistStore.setAsideIfUnreadable`): it never ends a start or every run again, and "Neu
/// aufbauen" never brings it back as it was from the copy (audit 9.12.2026, N-03, BX149). Each is
/// checked the way its reader reads it; `StartValuesTests` holds every reader to this list.
public enum StartValues {
    public enum Value: String, Sendable, CaseIterable, Hashable {
        /// `OrganizationSettings` (AppModel).
        case settings
        /// The decisions on suggestions (AppModel, the pipeline).
        case decisions
        /// The names the user typed for suggestions (AppModel, the pipeline).
        case titles
        /// Trips split or merged (`AnalysisPipeline.tripCorrections`).
        case tripCorrections
        /// The answers to "Bist du hier öfter?" (`AnalysisPipeline.recurringPlaceAnswers`).
        case recurringPlaces
        /// "Dein Zuhause" (`AnalysisPipeline.homeSettings`).
        case home
        /// The part of the library the analysis looks at (`AnalysisPipeline.storedScope`).
        case scope
        /// Which trip is which from run to run (every run reads them; second review of the audit
        /// fixes, M1: one of a later version ended every run).
        case tripIdentities
    }

    /// The key each value is stored under.
    public static func key(_ value: Value) -> String {
        switch value {
        case .settings: AlbumistStore.userSettingsKey
        case .decisions: AnalysisPipeline.Key.decisions
        case .titles: AnalysisPipeline.Key.titles
        case .tripCorrections: AnalysisPipeline.Key.tripCorrections
        case .recurringPlaces: AnalysisPipeline.Key.recurringPlaces
        case .home: AnalysisPipeline.Key.homeSettings
        case .scope: AnalysisPipeline.Key.scope
        case .tripIdentities: AnalysisPipeline.Key.tripIdentities
        }
    }

    /// Sets aside each value this build cannot read and returns which (in the order of `Value`). An
    /// error of the database is thrown: the start fails then, as it would at the first read.
    public static func setAsideUnreadable(in store: AlbumistStore, now: Date = Date()) async throws -> [Value] {
        var setAside: [Value] = []
        for value in Value.allCases {
            let unreadable = try await setAsideIfUnreadable(value, in: store, now: now)
            if unreadable { setAside.append(value) }
        }
        return setAside
    }

    private static func setAsideIfUnreadable(_ value: Value, in store: AlbumistStore, now: Date) async throws -> Bool {
        let key = key(value)
        switch value {
        case .settings:
            // The choices on privacy stay as far as they can be read, else they are the most private ones.
            return try await store.setAsideIfUnreadable(OrganizationSettings.self, forKey: key, defaults: OrganizationSettings(), now: now,
                                                        keeping: { OrganizationSettings.afterUnreadable($0) })
        case .decisions:
            return try await store.setAsideIfUnreadable(entriesOf: [AlbumistID: ProposalDecision].self, forKey: key, now: now)
        case .titles:
            return try await store.setAsideIfUnreadable(entriesOf: [AlbumistID: String].self, forKey: key, now: now)
        case .tripCorrections:
            return try await store.setAsideIfUnreadable(TripCorrections.self, forKey: key, defaults: TripCorrections(), now: now)
        case .recurringPlaces:
            return try await store.setAsideIfUnreadable(RecurringPlaceAnswers.self, forKey: key, defaults: RecurringPlaceAnswers(), now: now)
        case .home:
            return try await store.setAsideIfUnreadable(HomeSettings.self, forKey: key, defaults: HomeSettings(), now: now)
        case .scope:
            return try await store.setAsideIfUnreadable(OrganizationScope.self, forKey: key, now: now)
        case .tripIdentities:
            return try await store.setAsideIfUnreadable(elementsOf: [TripIdentity].self, forKey: key, now: now)
        }
    }
}
