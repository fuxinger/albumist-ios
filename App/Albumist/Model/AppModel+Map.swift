import Foundation
import AlbumistCore
import AlbumistEngine
import AlbumistMap
import AlbumistStore

/// The map's summary with the count it belongs to: `AppModel.travelCount` may be another one by the time the summary is made (a new
/// analysis), and the globe never shows the new count on the places of before.
struct MadeMap: Sendable {
    let work: MapWork
    let count: TravelCount
    let milliseconds: Int
}

extension AppModel {
    /// The map summary of the user's own trips (stored trips + facts + home settings), made off
    /// the main thread, which photos it draws (`DrawnPhotos`, for the new film; only ever in memory), and how long
    /// `MapSummary.make` took. Nil when there is no store yet.
    ///
    /// For the map (`WorldMapData`): made when the map opens, not stored. The trips are those the
    /// last analysis stored; while an analysis runs the summary says so (its numbers are preliminary).
    /// Its trips, countries and towns are the one count the atlas shows (`travelCount`, A159 point 4),
    /// with the trips it was made from (`tripsOfCount`, Fable B1-W1); before the first refresh the
    /// stored trips and a count of its own.
    func mapSummary() async -> MadeMap? {
        guard let store else { return nil }
        let count = travelCount, given = tripsOfCount.map { (trips: $0, count: count) }
        var trips = given?.trips ?? []
        if given == nil { trips = (try? await AnalysisPipeline.storedTrips(in: store)) ?? [] }
        let titles = MapInput.tripTitles(shown: proposals, dismissed: snapshot?.dismissed ?? [], userTitles: userTitles,
                                         matches: snapshot?.matches ?? [:])
        let counted = MapInput.countedTrips(shown: proposals, dismissed: snapshot?.dismissed ?? [])
        let input = MapInput(facts: facts, trips: trips, tripTitles: titles, homeSettings: homeSettings, detectedHome: detectedHome,
                             analysisRunning: analysis.isRunning, countedTrips: counted, countedTransfers: settings.countedTransfers,
                             takenOut: removedFromProposals, count: given?.count)
        return await Task.detached(priority: .userInitiated) { () -> MadeMap in
            let clock = ContinuousClock()
            let started = clock.now
            let work = MapSummary.make(input)
            let elapsed = clock.now - started
            let milliseconds = Int((elapsed / .milliseconds(1)).rounded())
            return MadeMap(work: work, count: count, milliseconds: milliseconds)
        }.value
    }

    /// What the user says where the passport asks „Warst du hier?“ (E30-173, E30-174) or shows a change of planes (rule P4-R5, E30-109):
    /// yes counts the country, no takes the question away, nil asks again. Kept with the settings, so it is in their backup too; every
    /// number of the app follows with the one count (`saveSettings` refreshes it), no album and no suggestion does.
    func answer(_ code: String, wasThere: Bool?) {
        var answered = settings
        answered.answer(code, wasThere: wasThere)
        guard answered != settings else { return }
        settings = answered
        saveSettings()
    }
}
