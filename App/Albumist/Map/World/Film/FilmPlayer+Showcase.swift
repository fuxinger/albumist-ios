import UIKit
import AlbumistMap

/// A place's name, written large over the map at a landing that takes its time (`FilmShowcase`).
struct FilmLargeName: Hashable {
    var stop: Int
    var words: String
    var place: FilmDepthStage.Name
    var opacity: Double
}

/// How a landing that takes its time shows its photo on this screen: taken apart if that was ready in time, and where its name
/// stands. Decided once as the name comes, so nothing swaps while it shows.
struct FilmShowcaseStage {
    var depth: FilmDepthStage?
    var name: FilmDepthStage.Name?
}

extension FilmPlayer {
    /// The name's lower edge of the film's buttons, under the status bar's.
    private static let controls = 60.0

    /// The large name in this frame, and what the stop's photo looks like (`FilmShowcaseStage`).
    func showShowcase() {
        let time = playback.time
        let stop = flight.visits.firstIndex { visit in visit.nameSettles.map { time >= $0 && time < visit.closed } ?? false }
        guard let stop, captions.indices.contains(stop) else {
            if motion.largeName != nil { motion.largeName = nil }
            return
        }
        let stage = showcases[stop] ?? makeStage(stop)
        if showcases[stop] == nil { showcases[stop] = stage }
        let stays = fanShows[stop] ?? flight.fans(stop, photos: pictures.fanPhotoCount(for: stop))
        let opacity = flight.visits[stop].largeName(at: time, stays: stays)
        let name = stage.name.flatMap { opacity > 0 ? FilmLargeName(stop: stop, words: captions[stop].place, place: $0, opacity: opacity) : nil }
        if motion.largeName != name { motion.largeName = name }
    }

    /// How much of the line under the photo of `stop` shows: none while the place's name stands large over it.
    func captionShare(_ stop: Int?) -> Double {
        guard let stop, showcases[stop]?.name != nil, usesOrbitFan(for: stop) else { return 1 }
        return flight.visits[stop].captionBesideName(at: playback.time)
    }

    private func makeStage(_ stop: Int) -> FilmShowcaseStage {
        let words = captions[stop].place, screen = (width: flight.lens.width, height: flight.lens.height)
        let controls = Double(map.view.safeAreaInsets.top) + Self.controls, size = FilmLargeNameView.measured(words)
        var stage = FilmShowcaseStage(name: FilmDepthStage.nameAbove(size, screen: screen, controls: controls))
        if let cut = pictures.cutouts[stop] {
            let focus = pictures.fanAsset(0, for: stop).focus
            let depth = FilmDepthStage(cutout: cut.cutout, focus: (Double(focus.x), Double(focus.y)), screen: screen, controls: controls, words: size)
            stage.depth = depth
            stage.name = depth.name ?? stage.name
        }
        #if DEBUG
        log?(String(format: "FILM_SHOWCASE stop=%ld depth=%d pop=%.0f behind=%d size=%.0f y=%.0f shade=%.2f took=%.0f ms", stop, stage.depth == nil ? 0 : 1,
                    stage.depth?.pop ?? 0, stage.name?.behind == true ? 1 : 0, stage.name?.size ?? 0, stage.name?.frame.y ?? 0, stage.name?.shade ?? 0,
                    (pictures.cutouts[stop]?.seconds ?? 0) * 1_000))
        #endif
        return stage
    }
}
