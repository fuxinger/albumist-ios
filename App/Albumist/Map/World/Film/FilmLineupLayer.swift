import SwiftUI
import UIKit
import AlbumistMap

/// Finale photo row above the closing titles (`Sprint B`, `Decision 10`):
/// - In the combined `.journey` film (`editorialFinale.keepsMapVisible`), renders up to 5 chronological portrait editorial
///   prints (`aspect = 0.78`, `cornerRadius: 6`, warm paper border) while leaving `finalPhoto == 0` so the twilight
///   constellation map stays visible above the gallery.
/// - In non-combined legacy `lineupPhotos` probes, preserves the round lineup animation.
@MainActor @Observable
final class FilmLineup {
    private(set) var photos: [Int: FilmStand] = [:]
    private(set) var opacities: [Int: Double] = [:]
    private(set) var editorialPrints: [FilmEditorialPrintSlot] = []
    private(set) var editorialOpacities: [Int: Double] = [:]
    private(set) var finalPhoto = 0.0
    @ObservationIgnored var liveTitlesTop: Double?
    @ObservationIgnored private var from: [Int: FilmStand] = [:]

    func update(_ frame: FilmFrame, flight: TripFlight, map: FilmMap, time: Double? = nil) {
        let editorial = map.editorialFinale
        if editorial.keepsMapVisible {
            if finalPhoto != 0 { finalPhoto = 0 }
            if !photos.isEmpty { photos = [:] }
            if !opacities.isEmpty { opacities = [:] }

            let resolvedSlots = liveTitlesTop.map {
                FilmEditorialFinale.layoutPrints(selectedStops: editorial.selectedStops, lens: flight.lens, titlesTop: $0)
            } ?? editorial.prints
            var activePrints: [FilmEditorialPrintSlot] = []
            var strengths: [Int: Double] = [:]
            let filmTime = time ?? flight.duration
            for slot in resolvedSlots {
                let alpha = editorial.printOpacity(slot: slot.order, at: filmTime, lineupStart: flight.lineupStart)
                guard alpha > 0.001 else { continue }
                activePrints.append(slot)
                strengths[slot.order] = alpha
            }
            if activePrints != editorialPrints { editorialPrints = activePrints }
            if strengths != editorialOpacities { editorialOpacities = strengths }
            return
        }

        if !editorialPrints.isEmpty { editorialPrints = [] }
        if !editorialOpacities.isEmpty { editorialOpacities = [:] }
        if finalPhoto != frame.finalPhoto { finalPhoto = frame.finalPhoto }

        var shown: [Int: FilmStand] = [:]
        var strengths: [Int: Double] = [:]
        for (stop, share) in frame.lineup.enumerated() where share > 0 {
            if from[stop] == nil { from[stop] = map.standingPhoto(stop) ?? flight.lineupSlot(stop) }
            guard let start = from[stop] else { continue }
            let slot = flight.lineupSlot(stop)
            if flight.lineupFades {
                let look = TripFlight.fadeLook(share)
                shown[stop] = share < 0.5 ? start : slot
                strengths[stop] = share < 0.5 ? look.stem : look.row
                continue
            }
            shown[stop] = FilmStand(side: start.side + (slot.side - start.side) * share,
                                    x: start.x + (slot.x - start.x) * share,
                                    y: start.y + (slot.y - start.y) * share, lean: 0)
        }
        if shown != photos { photos = shown }
        if strengths != opacities { opacities = strengths }
    }
}

struct FilmLineupLayer: View {
    let player: FilmPlayer

    var body: some View {
        let prints = player.lineup.editorialPrints
        let photos = player.lineup.photos
        if !prints.isEmpty {
            GeometryReader { _ in
                ForEach(prints, id: \.order) { slot in
                    let alpha = player.lineup.editorialOpacities[slot.order] ?? 0
                    if alpha > 0.02,
                       let image = player.pictures.finalePrints[slot.stop]
                        ?? player.pictures.gallery[slot.stop]
                        ?? player.pictures.round[slot.stop] {
                        let shape = RoundedRectangle(cornerRadius: 6, style: .continuous)
                        Image(uiImage: image)
                            .resizable()
                            .interpolation(.high)
                            .accessibilityIgnoresInvertColors()
                            .scaledToFill()
                            .frame(width: CGFloat(slot.width), height: CGFloat(slot.height))
                            .clipShape(shape)
                            .overlay(shape.strokeBorder(FilmStyle.paper.opacity(alpha), lineWidth: 1.75))
                            .shadow(color: .black.opacity(0.42 * alpha * alpha), radius: 8, y: 3)
                            .opacity(alpha)
                            .offset(y: CGFloat(6 * (1 - alpha)))
                            .position(x: slot.x, y: slot.y)
                    }
                }
            }
            .ignoresSafeArea()
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        } else if !photos.isEmpty {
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

struct FilmFinalPhotoLayer: View {
    let player: FilmPlayer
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
