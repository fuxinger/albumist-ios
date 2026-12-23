import SwiftUI
import UIKit
import AlbumistMap

/// The album that opens a trip film, over everything but the buttons (A185). A tap anywhere brings up the clouds, and the film begins.
struct TravelBookOpeningLayer: View {
    let request: FilmRequest
    let book: TravelBookPlayer

    var body: some View {
        if !book.isOver {
            TravelBookCanvasView(canvas: book.canvas)
                .ignoresSafeArea()
                .contentShape(Rectangle())
                .onTapGesture { book.skip() }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(Text(verbatim: spoken))
                .accessibilityHint(Text("Überspringt das Album und zeigt den Film"))
                .accessibilityAddTraits(.isButton)
                .accessibilityAction { book.skip() }
                .accessibilityIdentifier("worldmap.film.album")
        }
    }

    private var spoken: String {
        let parts = FilmTitleText.parts(title: request.title, when: request.when)
        return FilmTexts.spokenTitle(name: parts.name, when: parts.when, facts: request.facts)
    }
}

/// The album that closes it, under the closing titles. It fades in over the last picture, which it shows itself first. A tap goes straight to
/// name, numbers and buttons.
struct TravelBookFarewellLayer: View {
    let player: FilmPlayer

    var body: some View {
        if let farewell = player.farewell, player.isInAlbum {
            TravelBookCanvasView(canvas: farewell.canvas)
                .ignoresSafeArea()
                .contentShape(Rectangle())
                .onTapGesture { player.hurry() }
                .allowsHitTesting(player.endButtons < 0.5)
                .accessibilityHidden(true)
                .transition(.opacity)
        }
    }
}

private struct TravelBookCanvasView: UIViewRepresentable {
    let canvas: TravelBookCanvas

    func makeUIView(context: Context) -> TravelBookCanvas { canvas }

    func updateUIView(_ view: TravelBookCanvas, context: Context) {}
}

extension FilmPlayer {
    /// The film goes over into the album: prepared while the last places play, its first picture taken from the map that stands still.
    func sayGoodbye() {
        guard let farewell, !hasNoFarewell, let starts = flight.farewell else { return }
        let time = playback.time - starts
        if time > -TravelBookFarewellPlayer.before {
            farewell.prepare { [weak self] stop in self.flatMap { $0.pictures.finalePrints[stop] ?? $0.pictures.gallery[stop] ?? $0.pictures.round[stop] } }
        }
        guard time >= 0 else { return }
        guard farewell.isReady || isInAlbum else {
            // No album: the map stands under the titles, which come right away.
            farewell.giveUp()
            hasNoFarewell = true
            playback.hurry()
            return
        }
        if !isInAlbum {
            farewell.take([map.view, map.atmosphere, map.light])
            farewell.show(at: time)
            withAnimation(.easeInOut(duration: 0.45)) { isInAlbum = true }
        } else {
            farewell.show(at: time)
        }
    }

    /// A tap while the album closes: straight to name, numbers and buttons.
    func hurry() { playback.hurry() }
}
