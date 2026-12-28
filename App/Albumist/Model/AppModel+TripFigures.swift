import AlbumistCore
import AlbumistMap
import Foundation

/// What every view says about the trips, each taken on the way the view takes it (A229): laid side by side by an app test on a rebuilt
/// library, and by the self-test on the iPhone.
extension AppModel {
    /// The views of every trip that is offered; a view that does not have it is missing: without the map there is no map and no film. The
    /// map as it stands (`StartTravel.load`), with the names as a tap on its film gives them to it.
    func tripFigures() -> [AlbumistID: [TripFigures]] {
        travel.map?.name(as: tripNames)
        let counted = Dictionary(travelCount.trips.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let spoken = Dictionary(IntentData.trips(self).map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        var all: [AlbumistID: [TripFigures]] = [:]
        for proposal in proposals where proposal.kind.area == .trips {
            let card = proposalCard(for: proposal), words = tripWords(for: proposal, card: card), id = proposal.id
            var views = [TripFigures(.card, name: card.title, days: words.dayCount, places: words.placeCount, photos: words.photoCount)]
            if let trip = travel.map?.trip(id) { views.append(TripFigures(map: trip)) }
            if let film = travel.film(id, home: homes) { views.append(TripFigures(film: film.facts, title: film.title)) }
            if let trip = counted[id] {
                views.append(TripFigures(passport: trip, name: PassportTrip.make([trip], model: self).first?.fullTitle))
            }
            if let trip = spoken[id] { views.append(TripFigures(siri: trip)) }
            all[id] = views
        }
        return all
    }

    /// The trips two views of the app say different things of; empty when all agree.
    func tripFigureDifferences() -> [AlbumistID: [TripFigures.Difference]] {
        tripFigures().mapValues(TripFigures.differences).filter { !$0.value.isEmpty }
    }
}
