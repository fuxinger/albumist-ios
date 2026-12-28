import SwiftUI
import AlbumistCore

/// A film asked for outside of Albumist ("Spiel meinen Film aus Italien", A217): its trip's page opened for it (`ArrivalGate`) and plays it as
/// if "Film abspielen" was tapped, through the same gate.
struct FilmAtArrival: ViewModifier {
    /// The page's trip.
    let trip: AlbumistID
    @Binding var playing: AlbumistID?
    @Environment(AppModel.self) private var model

    func body(content: Content) -> some View {
        content.task(id: model.filmAtArrival) {
            guard let asked = model.filmAtArrival, asked.trip == trip else { return }
            // A page that comes back into view much later plays nothing any more.
            guard asked.since.duration(to: .now) < .seconds(30) else { return model.filmAtArrival = nil }
            // The page is still sliding in: a full screen begun during it would come without its own movement, or not at all.
            try? await Task.sleep(for: .milliseconds(600))
            var key: StartTravel.Key
            repeat {
                key = model.startTravelKey
                await model.travel.load(model, for: key)
            } while !Task.isCancelled && key != model.startTravelKey
            guard !Task.isCancelled, model.filmAtArrival == asked else { return }
            model.filmAtArrival = nil
            if model.travel.plays(trip) { playing = trip } else { model.message = .noFilm }
        }
    }
}

extension AppMessage {
    /// Siri asked for the film before it was known that there is none.
    static var noFilm: AppMessage {
        AppMessage(title: String(localized: "Kein Film zu dieser Reise"),
                   text: String(localized: "Für einen Film braucht eine Reise mehrere Fotos von mindestens zwei Orten."))
    }
}
