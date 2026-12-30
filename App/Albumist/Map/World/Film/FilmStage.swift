import MapKit
import SwiftUI
import UIKit
import AlbumistMap

/// The map and the layers over it: the map hidden under a photo by a soft wash of the photo's colours, the photo, the
/// cover, then (inside the safe area) the photo's words and the closing titles with their buttons.
struct FilmStage: View {
    let player: FilmPlayer
    /// The trip as a picture (A68); nil where there is no trip to share.
    var onShare: (() -> Void)?
    let onClose: () -> Void
    let onAgain: () -> Void
    /// The start page's stage, if the film began there (A204).
    var stage: TravelBookStage?
    /// The last picture goes over onto it: only that and the closing titles are left here.
    private var isLeaving: Bool { stage?.isLeaving ?? false }

    var body: some View {
        ZStack {
            FilmMapView(map: player.map)
                .opacity(isLeaving ? 0 : 1)
                .ignoresSafeArea()
                .accessibilityHidden(true)
            #if ALBUMIST_OWNER
            if let own = player.own, !isLeaving { OwnWorldLayer(world: own).ignoresSafeArea().accessibilityHidden(true) }
            #endif
            // The new film's layers (E30-42) only: today's film shows main's layers alone.
            let journey = player.flight.edition == .journey && !isLeaving
            if journey {
                FilmAtmosphereLayer(map: player.map)
                    .ignoresSafeArea()
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
                FilmLightLayer(map: player.map)
                    .ignoresSafeArea()
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
                FilmVeil(player: player)
            }
            FilmBackdropLayer(player: player)
            if journey {
                FilmFinalPhotoLayer(player: player)
                FilmNameScrim(player: player)
                    .ignoresSafeArea()
            }
            FilmPhotoLayer(player: player)
                .ignoresSafeArea()
            if journey {
                FilmStopFanLayer(player: player)
                    .ignoresSafeArea()
                FilmSecondLayer(player: player)
                    .ignoresSafeArea()
                FilmPostcardLayer(player: player)
                    .ignoresSafeArea()
                FilmLineupLayer(player: player)
            }
            TravelBookFarewellLayer(player: player)
            FilmCoverLayer(motion: player.motion)
            FilmCaption(player: player)
            if journey {
                FilmLegLineView(player: player)
                FilmApproachLayer(player: player)
            }
            FilmClosingTitles(player: player, onShare: onShare, onClose: onClose, onAgain: onAgain)
                .modifier(TravelBookStageTitles(stage: stage))
        }
        .environment(\.filmIsLeaving, isLeaving)
    }
}

private struct FilmMapView: UIViewRepresentable {
    let map: FilmMap

    func makeUIView(context: Context) -> MKMapView { map.view }

    func updateUIView(_ view: MKMapView, context: Context) {}
}

/// The Metal EDR light line over the map (`FilmLightView`), under the photo and the titles.
private struct FilmLightLayer: UIViewRepresentable {
    let map: FilmMap

    func makeUIView(context: Context) -> FilmLightView { map.light }

    func updateUIView(_ view: FilmLightView, context: Context) {}
}

/// What hides the map while a photo fills the screen, faded in before the photo reaches Apple's logo and out after it
/// left it (`FilmFrame.mapDim`, blind check 6, M5): the photo's own colours, soft (`FilmPictures.soft`), so the photo
/// seems to flow out over the map; black only while its photo has not come. The fifth recording (M3): black, the map
/// went dark around the growing photo like a flash, five times a film.
/// Leaf backdrop view (`H3`): observes only `activePhotoStop` + `motion.mapDim` so `FilmStage.body` never re-evaluates
/// on 60-Hz `photo.scale` ticks.
private struct FilmBackdropLayer: View {
    let player: FilmPlayer
    @Environment(\.filmIsLeaving) private var isLeaving

    var body: some View {
        let usesOrbitFan = player.activePhotoStop.map { player.usesOrbitFan(for: $0) } ?? false
        let dim = usesOrbitFan ? 0 : player.motion.mapDim
        if dim > 0, !isLeaving {
            let image = player.activePhotoStop.flatMap { player.pictures.soft[$0] }
            Color.black
                .overlay {
                    if let image {
                        Image(uiImage: image)
                            .resizable()
                            .interpolation(.high)
                            .accessibilityIgnoresInvertColors()
                            .scaledToFill()
                    }
                }
                .clipped()
                .opacity(dim)
                .ignoresSafeArea()
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
    }
}

private struct FilmCoverLayer: View {
    let motion: FilmMotion

    var body: some View {
        if motion.cover > 0 {
            FilmStyle.cover.opacity(motion.cover)
                .ignoresSafeArea()
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
    }
}
