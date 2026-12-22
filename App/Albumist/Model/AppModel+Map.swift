import Foundation
import AlbumistCore
import AlbumistEngine
import AlbumistMap
import AlbumistStore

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
    func mapSummary() async -> (work: MapWork, milliseconds: Int)? {
        guard let store else { return nil }
        let given = tripsOfCount.map { (trips: $0, count: travelCount) }
        var trips = given?.trips ?? []
        if given == nil { trips = (try? await AnalysisPipeline.storedTrips(in: store)) ?? [] }
        let titles = MapInput.tripTitles(shown: proposals, dismissed: snapshot?.dismissed ?? [], userTitles: userTitles,
                                         matches: snapshot?.matches ?? [:])
        let counted = MapInput.countedTrips(shown: proposals, dismissed: snapshot?.dismissed ?? [])
        let input = MapInput(facts: facts, trips: trips, tripTitles: titles, homeSettings: homeSettings, detectedHome: detectedHome,
                             analysisRunning: analysis.isRunning, countedTrips: counted, count: given?.count)
        return await Task.detached(priority: .userInitiated) { () -> (work: MapWork, milliseconds: Int) in
            let clock = ContinuousClock()
            let started = clock.now
            let work = MapSummary.make(input)
            let elapsed = clock.now - started
            let milliseconds = Int((elapsed / .milliseconds(1)).rounded())
            return (work: work, milliseconds: milliseconds)
        }.value
    }
}
