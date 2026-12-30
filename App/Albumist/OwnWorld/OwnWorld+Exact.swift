#if ALBUMIST_OWNER
import Foundation
import QuartzCore
import AlbumistCore
import AlbumistMap

/// The exact ending (A272, Fuchs 30.12.2026: „Ja, so einbauen“): before the film starts the camera's way is led into every photo that was found
/// exactly, and the page gets what it takes to let it arise there. Whatever goes wrong, the film ends softly in that photo.
extension OwnWorld {
    /// The page gets the whole flight, the line on it and the photos that arise in it. Where one does not, the camera has no business in the
    /// photographer's place: then the page gets the flight once more, without that way. False: the page does not take it at all.
    func tellFlight() async -> Bool {
        let own = track, line = asked.files.drawsLine ? await Self.thread(flight) : nil
        var left: Set<Int> = []
        while true {
            track = own
            let exact = await flyIntoPhotos(without: left)
            guard let way = OwnWorldWord.flight(track, look: asked.look, below: flight.lens.below, height: flight.lens.height, lead: Self.lead),
                  let answer = await ask(OwnWorldWord.flight, ["werte": way]) else { return false }
            if asked.look == .wide {
                guard let ways = OwnWorldMessage.ways(answer), track.take(ways) else { return false }
            }
            if let line { drawsLine = await ask(OwnWorldWord.thread, ["weg": line]) as? Bool == true }
            exactStops = await arise(exact, again: !left.isEmpty)
            let missing = Set(exact.map(\.photo.stop)).subtracting(exactStops)
            guard !missing.isEmpty else { return true }
            left.formUnion(missing)
        }
    }

    /// Beside the screen's work: it goes through every moment of the film.
    @concurrent
    nonisolated private static func thread(_ flight: TripFlight) async -> String? { OwnWorldThread(flight).json }

    /// The way into every such photo, one after the other; `track` holds them then. Asked before the page gets the flight.
    private func flyIntoPhotos(without left: Set<Int>) async -> [OwnWorldExactLanding] {
        guard asked.look == .own, let reveals = asked.reveals else { return [] }
        let photos = OwnWorldExactPhoto.all(asked.landings, photos: asked.photos, stops: soft.subtracting(left)).filter { reveals.photo(of: $0.file) != nil }
        guard !photos.isEmpty, await ask(OwnWorldWord.arises, [:]) as? Bool == true, let ground = await heights(photos.map(\.place)) else { return [] }
        var measured = OwnWorldExactMeasurement(asked: photos.count + left.count), landings: [OwnWorldExactLanding] = []
        for (photo, height) in zip(photos, ground) {
            // Right after a photo the camera is still on its way out of that one.
            let before = landings.last.flatMap { $0.photo.stop == photo.stop - 1 ? $0.times.goes : nil }
            guard let times = OwnWorldApproach.Times(flight, stop: photo.stop, before: before) else {
                measured.refused[OwnWorldApproach.Problem.noTime.rawValue, default: 0] += 1
                continue
            }
            let pose = photo.pose(on: height), approach = OwnWorldApproach(pose, times: times, track: track, lens: flight.lens)
            switch approach.flown(track, heights: await heights(approach.places) ?? []) {
            case .success(let flown):
                track = flown
                landings.append(OwnWorldExactLanding(photo: photo, pose: pose, times: times))
            case .failure(let failure):
                measured.refused[failure.problem.rawValue, default: 0] += 1
            }
        }
        measured.flown = landings.count
        measured.refused["not drawn"] = left.isEmpty ? nil : left.count
        measurement.exact = measured
        ways = landings.map(\.way)
        return landings
    }

    /// The stops whose photos then arise in the landscape. Asked after the page has the flight; `again`: it may know photos of the way before.
    private func arise(_ landings: [OwnWorldExactLanding], again: Bool) async -> Set<Int> {
        guard !landings.isEmpty, let reveals = asked.reveals else {
            if again { _ = await ask(OwnWorldWord.exact, ["fotos": "[]"]) }
            return []
        }
        var ready = Dictionary(uniqueKeysWithValues: landings.compactMap { landing in
            reveals.reveal(of: landing.photo.file, key: landing.key).map { (landing.photo.stop, $0) }
        })
        measurement.exact?.known = ready.count
        let fresh = landings.filter { ready[$0.photo.stop] == nil }, start = CACurrentMediaTime()
        if !fresh.isEmpty, let words = OwnWorldExactLanding.json(fresh.map { $0.word() }) {
            let answer = await ask(OwnWorldWord.sight, ["fotos": words, "breite": OwnWorldReveal.width]), seen = CACurrentMediaTime()
            let sights = OwnWorldExactLanding.sights(answer, count: fresh.count)
            measurement.exact?.sight = Int((seen - start) * 1_000)
            for (landing, sight) in zip(fresh, sights) {
                guard let sight else { continue }
                ready[landing.photo.stop] = await Self.reckon(landing, sight, reveals)
            }
            measurement.exact?.reckoned = Int((CACurrentMediaTime() - seen) * 1_000)
        }
        let words = landings.compactMap { landing in ready[landing.photo.stop].map { landing.word($0) } }
        guard let list = OwnWorldExactLanding.json(words) else { return [] }
        let arisen = OwnWorldExactLanding.stops(await ask(OwnWorldWord.exact, ["fotos": list]), of: words.map(\.halt))
        measurement.exact?.arisen = arisen.count
        return arisen
    }

    /// Beside the screen's work, and kept for the next film.
    @concurrent
    nonisolated private static func reckon(_ landing: OwnWorldExactLanding, _ sight: OwnWorldSight, _ reveals: OwnWorldReveals) async -> OwnWorldReveal? {
        guard let photo = reveals.photo(of: landing.photo.file),
              let reveal = OwnWorldReveal(photo, over: sight, halfWidth: landing.pose.halfWidth) else { return nil }
        reveals.keep(reveal, of: landing.photo.file, key: landing.key)
        return reveal
    }

    /// Metres above the sea; nil if the page does not say every one.
    private func heights(_ places: [GeoCoordinate]) async -> [Double]? {
        let list = places.map { [$0.latitude, $0.longitude] }
        guard let words = (try? JSONEncoder().encode(list)).flatMap({ String(data: $0, encoding: .utf8) }),
              let heights = OwnWorldMessage.heights(await ask(OwnWorldWord.heights, ["orte": words])), heights.count == places.count else { return nil }
        return heights
    }
}
#endif
