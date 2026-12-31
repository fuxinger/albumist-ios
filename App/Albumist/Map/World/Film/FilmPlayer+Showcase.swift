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
        // Over a photo that the ground shows itself the name stands as over one without depth.
        let isExact = map.exactStops.contains(stop)
        if !isExact { decideSwing(stop) }
        let wanted = pictures.showcases[stop], swings = isExact ? nil : swing(stop), cut = swings == nil && !isExact ? pictures.cutouts[stop] : nil
        let depth = swings == nil ? cut?.stage : swings?.stage
        let made = FilmShowcaseStage(depth: depth, name: depth?.name ?? wanted.flatMap { FilmDepthStage.nameAbove($0.words, on: $0.screen) })
        showcases[stop] = made
        // It shows no more.
        if swings != nil { pictures.cutouts[stop] = nil }
        #if DEBUG
        log?(String(format: "FILM_SHOWCASE stop=%ld depth=%d pop=%.0f behind=%d size=%.0f y=%.0f shade=%.2f took=%.0f ms", stop, made.depth == nil ? 0 : 1,
                    made.depth?.pop ?? 0, made.name?.behind == true ? 1 : 0, made.name?.size ?? 0, made.name?.frame.y ?? 0, made.name?.shade ?? 0,
                    (cut?.seconds ?? 0) * 1_000))
        #endif
        return made
    }

    /// The first photo of `stop` as it swings in the fan (`FilmSwing`); nil where it stays as it is.
    func swing(_ stop: Int) -> FilmSwingPictures? { swingShows[stop] == true ? pictures.swings[stop] : nil }

    /// Decided once, as the photo or, before it, the place's name begins to show: a photo never begins to swing in the middle of it.
    func decideSwing(_ stop: Int) {
        guard swingShows[stop] == nil else { return }
        swingShows[stop] = pictures.swings[stop] != nil
        let took = pictures.swingAnswers.values.map(\.seconds)
        measurement.swingSeconds = took.isEmpty ? nil : took.reduce(0, +) / Double(took.count)
        #if DEBUG
        let answer = pictures.swingAnswers[stop]
        log?(String(format: "FILM_SWING stop=%ld shows=%d took=%.0f ms ", stop, swingShows[stop] == true ? 1 : 0, (answer?.seconds ?? 0) * 1_000)
            + (answer?.note ?? "not ready"))
        #endif
    }
}
