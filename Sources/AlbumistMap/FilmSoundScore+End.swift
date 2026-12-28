import Foundation

extension FilmSoundScore {
    // MARK: The end

    /// After the album has closed (`TravelBookFarewell`) the music's last bars begin here, so that their chord falls on the title.
    static let lastBars = 8.02

    /// The album closes, comes apart into photos that fly off, and the evening at the last place stays under the titles. A film that ends
    /// without the album has only the evening.
    static func end(_ flight: TripFlight, stops: [Stop], sounds: [FilmAtmosphere]) -> [FilmSoundCue] {
        guard let last = stops.last, let visit = flight.visits.last else { return [] }
        let evening = FilmAtmosphere.evening(last.scene)
        func bed(_ sound: FilmSound, _ group: FilmSoundCue.Group, _ from: Double, _ to: Double, _ level: Double, fades: Double = 1.6,
                 pan: Double = 0) -> FilmSoundCue {
            FilmSoundCue(source: .clip(sound), group: group, start: from, end: to, level: level, fadeIn: fades, fadeOut: fades, pan: pan)
        }
        guard let farewell = flight.farewell else {
            let from = min((visit.pass?.upperBound ?? visit.closed) + 1, flight.duration - 3.5)
            return evening.beds.map { bed($0.sound, .places, from, flight.duration, $0.level) }
        }
        func once(_ sound: FilmSound, _ at: Double, _ level: Double, _ group: FilmSoundCue.Group, pan: Double = 0) -> FilmSoundCue {
            FilmSoundCue(source: .clip(sound), group: group, start: farewell + at, level: level, pan: pan)
        }
        let shuts = TravelBookFarewell.closes
        var cues = [
            // The land is paper again.
            once(.rumble, 0.9, -30, .land), once(.creak, 1.2, -29, .land),
            bed(.garden, .places, farewell + 1.5, farewell + 11.3, -40),
            // What still stands on it lies down, the cover comes round and falls shut.
            once(.pop2, shuts.lowerBound + 0.2, -31, .land, pan: -0.3), once(.pop1, shuts.lowerBound + 0.32, -31, .land, pan: 0.3),
            once(.hand, shuts.lowerBound + 0.25, -37, .book), once(.coverCloses, shuts.lowerBound + 0.55, -23, .book, pan: -0.2),
            once(.coverShuts, shuts.upperBound - 0.18, -17, .book),
            // Sheets thrown into the air, doves, air.
            once(.papers1, 7.8, -29, .sheets, pan: 0.35), once(.papers2, 8.8, -23, .sheets, pan: -0.1), once(.papers3, 9.6, -27, .sheets, pan: 0.3),
            once(.wings, 9, -25, .sheets, pan: -0.25), once(.doves, 10.6, -29, .sheets, pan: 0.4),
            once(.flutter, 9.7, -30, .sheets, pan: -0.5), once(.flutter, 10.8, -30, .sheets, pan: 0.5)
        ]
        // With the photos the trip's places are heard once more.
        var heard: [FilmSound] = []
        for sound in sounds.reversed() where !sound.isNeutral && heard.count < 3 {
            if let bed = sound.beds.first?.sound, bed != .wind, !heard.contains(bed) { heard.append(bed) }
        }
        for (index, sound) in heard.enumerated() {
            let from = farewell + [9.2, 10, 11.1][index]
            cues.append(bed(sound, .memory, from, from + 2.4, -34, fades: 0.7, pan: [-0.35, 0.1, 0.3][index]))
        }
        cues += evening.beds.map { bed($0.sound, .places, farewell + 11.3, flight.duration, $0.level) }
        let sides = [-0.6, -0.36, -0.12, 0.12, 0.36, 0.6]
        // The favourite photos come back over the titles.
        cues += (0..<min(flight.editorialFinale.selectedStops.count, 6)).map { once(.pop2, 13.12 + Double($0) * 0.15, -33, .land, pan: sides[$0]) }
        return cues
    }

    // MARK: The music

    /// The band's first entrance: as the country's name stands up in the album, else as the first place's name comes.
    static func moments(_ flight: TripFlight, album: TravelBookScore?) -> [Moment] {
        let before = album?.cut ?? 0
        /// How long after a landing its name stands there.
        let name = 0.55, landings = flight.visits.indices.filter { flight.visits[$0].pass == nil }.map { (stop: $0, time: flight.visits[$0].arrival + name) }
        var moments: [Moment] = []
        if let album {
            moments.append(Moment(clock: .album, time: album.rises + 3.3 / album.pace, goal: .entrance))
        } else if let first = landings.first {
            moments.append(Moment(clock: .film, time: first.time, goal: .entrance))
        }
        guard let first = moments.first.map({ $0.clock == .album ? $0.time - before : $0.time }) else { return [] }
        let end = flight.farewell ?? flight.endCardTime
        let open = landings.filter { $0.time >= first + nearest && $0.time <= end - 8 }
        // The second falls on the trip's great place, where there is none a good half of the way in; a long film gets one more in every long gap.
        var chosen: [Double] = []
        if let great = open.first(where: { $0.stop == flight.highlight }) ?? open.min(by: { abs($0.time - end * 0.62) < abs($1.time - end * 0.62) }) {
            chosen = [great.time]
        }
        while true {
            let marks = [first] + chosen + [end]
            guard let gap = zip(marks, marks.dropFirst()).first(where: { pair in
                pair.1 - pair.0 > longest && open.contains { $0.time >= pair.0 + nearest && $0.time <= pair.1 - nearest }
            }) else { break }
            let middle = (gap.0 + gap.1) / 2, inside = open.filter { $0.time >= gap.0 + nearest && $0.time <= gap.1 - nearest }
            guard let one = inside.min(by: { abs($0.time - middle) < abs($1.time - middle) }) else { break }
            chosen = (chosen + [one.time]).sorted()
        }
        moments += chosen.map { Moment(clock: .film, time: $0, goal: .entrance) }
        // With the album the last bars begin by themselves after the silence (`closing`).
        if flight.farewell == nil { moments.append(Moment(clock: .film, time: min(flight.endCardTime + 0.9, flight.duration), goal: .chord)) }
        return moments
    }

    /// Two entrances are never closer than this, and where there is a place for one, not much farther apart than that (seconds).
    static let nearest = 28.0, longest = 80.0

    static func music(_ album: TravelBookScore) -> [FilmSoundCue.Point] {
        let entrance = album.rises + 3.3 / album.pace
        return points([(0, -13), (min(3, album.rises - 0.7), -15), (album.rises - 0.6, -15), (entrance - 0.15, -12), (entrance, -7),
                       (min(entrance + 2.1, album.cut - 0.5), -8), (album.cut + 0.1, -12)])
    }

    /// Full between the places, soft where a place is heard, and at its best with the band's entrance.
    static func music(_ flight: TripFlight, moments: [Double]) -> [FilmSoundCue.Point] {
        let free = -11.0
        var made: [(Double, Double)] = [(0, -12)]
        for visit in flight.visits {
            if let pass = visit.pass {
                made += [(pass.lowerBound + 0.3, free), (pass.lowerBound + 1.3, -14), (pass.upperBound, -14), (pass.upperBound + 0.8, free)]
            } else if let entrance = moments.first(where: { abs($0 - visit.arrival) < 1 }) {
                made += [(entrance - 0.1, -10), (entrance, -7), (entrance + 2, -8.5), (max(visit.full, entrance + 3), -14), (visit.fall, -14.5),
                         (visit.closed + 0.6, free)]
            } else {
                made += [(visit.arrival - 1.5, free), (visit.arrival + 0.5, -16), (visit.fall - 0.5, -16), (visit.closed + 0.2, free)]
            }
        }
        guard let farewell = flight.farewell else {
            return points(made + [(flight.endCardTime - 1, -10), (flight.endCardTime + 0.9, -7), (flight.duration, -8)])
        }
        return points(made + [(farewell + 0.7, -10), (farewell + 2.7, -13), (farewell + 6.3, -13), (farewell + 6.75, -60), (farewell + lastBars - 0.1, -60),
                              (farewell + lastBars, -10), (farewell + 10.9, -7), (farewell + 13.9, -7), (farewell + 16, -9)])
    }

    /// In time order: where two pieces of the film overlap, the later one waits its turn.
    private static func points(_ pairs: [(Double, Double)]) -> [FilmSoundCue.Point] {
        var made: [FilmSoundCue.Point] = []
        for pair in pairs where pair.0 > made.last?.time ?? -.infinity { made.append(.init(time: pair.0, level: pair.1)) }
        return made
    }
}
