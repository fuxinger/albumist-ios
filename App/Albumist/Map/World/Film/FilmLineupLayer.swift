import SwiftUI
import UIKit
import AlbumistMap

/// Fable's version 2 „Reisemagazin“, its finale („die Fotos springen auf, lösen sich und reihen sich über dem Abspann …;
/// das Schlussfoto liegt hell dahinter“): where each photo that left its stem is on its way into the row above the
/// closing titles, from where its stem held it (`FilmMap.standingPhoto`) to its place (`TripFlight.lineupSlot`), and how
/// strongly the last photo shows behind them (`FilmFrame.lineup`, `FilmFrame.finalPhoto`).
@MainActor @Observable
final class FilmLineup {
    /// Each photo on its way or in the row, by stop: its middle and side in the screen's points.
    private(set) var photos: [Int: FilmStand] = [:]
    /// How strongly each shows: the combined film fades each one out on its stem and in at its place
    /// (`TripFlight.lineupFades`); else 1.
    private(set) var opacities: [Int: Double] = [:]
    private(set) var finalPhoto = 0.0
    /// Where each photo left its stem.
    @ObservationIgnored private var from: [Int: FilmStand] = [:]

    /// After the map showed `frame` (its stops' photos leave their stems there).
    func update(_ frame: FilmFrame, flight: TripFlight, map: FilmMap) {
        if finalPhoto != frame.finalPhoto { finalPhoto = frame.finalPhoto }
        var shown: [Int: FilmStand] = [:]
        var strengths: [Int: Double] = [:]
        for (stop, share) in frame.lineup.enumerated() where share > 0 {
            if from[stop] == nil { from[stop] = map.standingPhoto(stop) ?? flight.lineupSlot(stop) }
            guard let start = from[stop] else { continue }
            let slot = flight.lineupSlot(stop)
            if flight.lineupFades {
                // Out where its stem held it, in at its place: never on the way, so it crosses no other photo.
                let look = TripFlight.fadeLook(share)
                shown[stop] = share < 0.5 ? start : slot
                strengths[stop] = share < 0.5 ? look.stem : look.row
                continue
            }
            shown[stop] = FilmStand(side: start.side + (slot.side - start.side) * share, x: start.x + (slot.x - start.x) * share,
                                    y: start.y + (slot.y - start.y) * share, lean: 0)
        }
        if shown != photos { photos = shown }
        if strengths != opacities { opacities = strengths }
    }
}

/// The photos on their way into the row and in it (`FilmLineup`), round and framed as on the map.
struct FilmLineupLayer: View {
    let player: FilmPlayer

    var body: some View {
        let photos = player.lineup.photos
        if !photos.isEmpty {
            GeometryReader { _ in
                ForEach(photos.keys.sorted(), id: \.self) { stop in
                    if let place = photos[stop], let image = player.pictures.round[stop] {
                        Image(uiImage: image)
                            .resizable()
                            .interpolation(.high)
                            .accessibilityIgnoresInvertColors()
                            .scaledToFill()
                            .frame(width: place.side, height: place.side)
                            .clipShape(Circle())
                            .overlay(Circle().strokeBorder(FilmStyle.warmWhite, lineWidth: 2))
                            .shadow(color: .black.opacity(0.4), radius: 3, y: 1)
                            .opacity(player.lineup.opacities[stop] ?? 1)
                            .position(x: place.x, y: place.y)
                    }
                }
            }
            .ignoresSafeArea()
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
    }
}

/// The last stop's photo behind the row, bright („das Schlussfoto liegt hell dahinter“): the photo under a veil of the
/// film's warm paper, over the map.
struct FilmFinalPhotoLayer: View {
    let player: FilmPlayer
    /// How much of the paper lies over the photo.
    static let veil = 0.35

    var body: some View {
        if player.lineup.finalPhoto > 0, let last = player.flight.visits.indices.last, let image = player.pictures.large[last] {
            FilmStyle.paper
                .overlay {
                    Image(uiImage: image)
                        .resizable()
                        .interpolation(.high)
                        .accessibilityIgnoresInvertColors()
                        .scaledToFill()
                }
                .overlay { FilmStyle.paper.opacity(Self.veil) }
                .clipped()
                .opacity(player.lineup.finalPhoto)
                .ignoresSafeArea()
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
    }
}
