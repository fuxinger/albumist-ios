import UIKit
import AlbumistMap

/// What the photo of a landing that takes its time (`FilmShowcase`) is laid out for: the screen, and the place's name as wide as
/// the film's font sets it.
struct FilmShowcaseWanted: Hashable, Sendable {
    var screen: FilmDepthStage.Screen
    var words: FilmDepthStage.Words

    /// Per such landing of `flight`; `top`: what the iPhone keeps for itself at the screen's upper edge.
    @MainActor static func all(_ flight: TripFlight, names: [String], top: CGFloat) -> [Int: FilmShowcaseWanted] {
        let screen = FilmDepthStage.Screen(width: flight.lens.width, height: flight.lens.height, controls: Double(top) + 60)
        return Dictionary(uniqueKeysWithValues: flight.visits.indices.filter { flight.visits[$0].show != nil && names.indices.contains($0) }.map {
            ($0, FilmShowcaseWanted(screen: screen, words: FilmLargeNameView.measured(names[$0])))
        })
    }
}

/// Where such a landing shows its photo, if it was taken apart in time, and its name.
struct FilmShowcaseStage {
    var depth: FilmDepthStage?
    var name: FilmDepthStage.Name?
}

/// A place's name, written large over the map.
struct FilmLargeName: Hashable {
    var words: String
    var place: FilmDepthStage.Name
    var opacity: Double
}

extension FilmPlayer {
    /// The line under the photo and, where a landing takes its time, the place's large name instead of it; and the film's time
    /// for what moves in every frame while photos lie over the map.
    func showWords(_ photo: FilmPhoto?) {
        motion.fanTime = openFan == nil ? nil : playback.time
        let name = largeName()
        if motion.largeName != name { motion.largeName = name }
        let caption = (photo?.caption ?? 0) * captionShare(photo?.stop)
        if motion.captionOpacity != caption { motion.captionOpacity = caption }
    }

    /// How much of the line under the photo of `stop` shows: none while the place's name stands large over it.
    func captionShare(_ stop: Int?) -> Double {
        guard let stop, showcases[stop]?.name != nil, usesOrbitFan(for: stop) else { return 1 }
        return flight.visits[stop].captionBesideName(at: playback.time)
    }

    private func largeName() -> FilmLargeName? {
        let time = playback.time
        guard let stop = flight.visits.firstIndex(where: { visit in visit.nameSettles.map { time >= $0 && time < visit.closed } ?? false }),
              captions.indices.contains(stop), let place = stage(stop).name else { return nil }
        let opacity = flight.visits[stop].largeName(at: time, stays: usesOrbitFan(for: stop))
        return opacity > 0 ? FilmLargeName(words: captions[stop].place, place: place, opacity: opacity) : nil
    }

    /// Decided as the name comes: whatever is ready by then stays.
    private func stage(_ stop: Int) -> FilmShowcaseStage {
        if let known = showcases[stop] { return known }
        let wanted = pictures.showcases[stop], cut = pictures.cutouts[stop]
        let made = FilmShowcaseStage(depth: cut?.stage, name: cut?.stage.name ?? wanted.flatMap { FilmDepthStage.nameAbove($0.words, on: $0.screen) })
        showcases[stop] = made
        #if DEBUG
        log?(String(format: "FILM_SHOWCASE stop=%ld depth=%d pop=%.0f behind=%d size=%.0f y=%.0f shade=%.2f took=%.0f ms", stop, cut == nil ? 0 : 1,
                    made.depth?.pop ?? 0, made.name?.behind == true ? 1 : 0, made.name?.size ?? 0, made.name?.frame.y ?? 0, made.name?.shade ?? 0,
                    (cut?.seconds ?? 0) * 1_000))
        #endif
        return made
    }
}
