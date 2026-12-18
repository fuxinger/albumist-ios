import MapKit
import QuartzCore
import SwiftUI
import UIKit
import AlbumistCore
import AlbumistMap

/// What the trip film does in each frame besides its layers (`FilmPlayer.show`): when it may start, what VoiceOver says,
/// the side places' postcards and the combined film's names, the photos it keeps and pairs, its memory, and where a
/// photo grows out of its marker.
extension FilmPlayer {
    /// Beginning A starts once the paper's line has its place on the map (`FilmTimeline.longestReady`); the combined film
    /// (film review 4.12.2026) also once its first photo has come, or is known not to come, since it opens on it.
    var mayStart: Bool {
        (flight.paperRoute == nil || map.paperRoute != nil) && (!flight.opensOnPhoto || pictures.large[0] != nil || pictures.missing.contains(0))
    }

    /// VoiceOver says the line of a time jump's veil once it shows („Zwei Tage später · 310 km“).
    func speakJump(_ line: FilmJumpLine?) {
        guard let line, line.opacity > 0.5, line.jump != announcedJump, jumpWords.indices.contains(line.jump) else { return }
        announcedJump = line.jump
        guard UIAccessibility.isVoiceOverRunning else { return }
        UIAccessibility.post(notification: .announcement, argument: jumpWords[line.jump])
    }

    /// A side place's postcard and where the map draws its place, frame by frame; VoiceOver says the place and its day as
    /// its words come, as at a landing (probe „Streiflicht“: „VoiceOver sagt den Ort an“).
    func showPostcard(_ card: FilmPostcard?) {
        if card != postcard { postcard = card }
        let origin = card.flatMap { map.point(ofStop: $0.stop) }
        if origin != postcardOrigin { postcardOrigin = origin }
        guard let card, card.caption > 0.5, card.stop != announcedPostcard, postcardWords.indices.contains(card.stop) else { return }
        announcedPostcard = card.stop
        guard UIAccessibility.isVoiceOverRunning else { return }
        UIAccessibility.post(notification: .announcement, argument: postcardWords[card.stop])
    }

    /// The combined film's name of the place it flies to, and where the map draws that place, frame by frame.
    func showApproach(_ name: FilmApproach?) {
        if name != approach { approach = name }
        let origin = name.flatMap { map.point(ofStop: $0.stop) }
        if origin != approachOrigin { approachOrigin = origin }
    }

    /// VoiceOver says the small line in a flight once it shows (Fable's idea 8: „VoiceOver spricht dieselbe Zeile“).
    func speakLeg(_ line: FilmLegLine?) {
        guard let line, line.opacity > 0.5, line.from != announcedLeg, legWords.indices.contains(line.from) else { return }
        announcedLeg = line.from
        guard UIAccessibility.isVoiceOverRunning else { return }
        UIAccessibility.post(notification: .announcement, argument: legWords[line.from])
    }

    /// The app's memory at its largest while the film plays, twice a second (Fable's test for idea 5: two large photos
    /// and the next one's at a time; „Speicherspitze im Diagnosebericht“). Only when the new film was asked for
    /// (`newFilm`, E30-42: Fuchs measures it on his iPhone); today's film measures what main does.
    func measureMemory() {
        let now = playback.time
        guard now - memoryMeasured >= 0.5 || now < memoryMeasured else { return }
        memoryMeasured = now
        if let megabytes = FilmMemory.megabytes() { measurement.memoryPeak = max(measurement.memoryPeak ?? 0, megabytes) }
    }

    /// The photos of a stop with two as they show: the second only once its photo has come (decided as it would begin
    /// to glide in, so it never pops up later); without it the first stays on the whole screen. Today's film has no
    /// pairs (E30-42), so its photo always comes alone.
    func paired(_ photo: FilmPhoto?, _ second: FilmSecondPhoto?) -> (FilmPhoto?, FilmSecondPhoto?) {
        guard var photo, let pair = flight.visits.indices.contains(photo.stop) ? flight.visits[photo.stop].pair : nil else {
            return (photo, nil)
        }
        let stop = photo.stop
        if pairShows[stop] == nil, second?.stop == stop {
            pairShows[stop] = pictures.second[stop] != nil && (pair.form == .print || pictures.whole[stop] != nil)
                && !pictures.showsOtherThanBest(stop)
        }
        guard pairShows[stop] == true else {
            photo.pair = 0
            return (photo, nil)
        }
        return (photo, second?.stop == stop ? second : nil)
    }

    /// The large photos of the stop whose photo comes next (or shows now), the one after it, and in `.journey` the next
    /// landing stop when a side place lies in between (`coveredTone` switches to that landing's hue under the current photo).
    func keepPictures() {
        let time = playback.time
        let next = flight.visits.firstIndex { time < $0.closed } ?? flight.visits.count
        guard next != nextVisit else { return }
        nextVisit = next
        pictures.keep(Self.keptStops(closedTimes: flight.visits.map(\.closed), passing: flight.passing, at: time,
                                     edition: flight.edition, lineupPhotos: flight.lineupPhotos))
    }

    /// Indices of stops whose large/print photos stay resident at `time`: active/upcoming stop, its successor, and in
    /// `.journey` the next landing stop across any passed side place; at the end, the last stop when `lineupPhotos` is on.
    static func keptStops(closedTimes: [Double], passing: Set<Int>, at time: Double, edition: FilmEdition,
                          lineupPhotos: Bool) -> [Int] {
        let count = closedTimes.count
        let next = closedTimes.firstIndex { time < $0 } ?? count
        if next == count {
            return lineupPhotos && count > 0 ? [count - 1] : []
        }
        var kept = [next]
        if next + 1 < count { kept.append(next + 1) }
        if edition == .journey,
           let nextLanding = (0..<count).dropFirst(next + 1).first(where: { !passing.contains($0) }),
           !kept.contains(nextLanding) {
            kept.append(nextLanding)
        }
        return kept
    }

    /// Advances the deterministic film-clock fade-in (`0 ... 1`) of the cold-open photo once the film is warm and its
    /// photo has arrived, avoiding wall-clock fades during map warm-up and implicit animations fighting `scaleEffect`.
    func updateColdOpenAppear() {
        let evaluated = Self.coldOpenOpacity(
            time: playback.time,
            since: coldPhotoSince,
            isWarm: isWarm,
            hasPhoto: pictures.large[0] != nil,
            opensOnPhoto: flight.opensOnPhoto,
            hasColdOpen: coldOpen != nil
        )
        coldPhotoSince = evaluated.since
        if evaluated.opacity != coldOpenAppear { coldOpenAppear = evaluated.opacity }
    }

    static func coldOpenOpacity(time: Double, since: Double?, isWarm: Bool, hasPhoto: Bool, opensOnPhoto: Bool,
                                hasColdOpen: Bool) -> (opacity: Double, since: Double?) {
        guard opensOnPhoto, hasColdOpen, isWarm, hasPhoto else { return (0, since) }
        let start = since ?? time
        let opacity = FilmColdOpenLayer.smoothstep((time - start) / FilmColdOpenLayer.arrives)
        return (opacity, start)
    }

    /// The photo grows out of its marker and goes back into it, where the map draws it. Growing, it starts at the middle,
    /// where the camera put the stop, while the map draws the marker far from it (`FilmPhoto.growthOrigin`). The report
    /// notes where each photo began and its largest step (`FilmMeasurement`).
    func follow(_ shown: FilmPhoto) {
        let marker = map.point(ofStop: shown.stop)
        let size = map.view.bounds.size
        let growing = flight.visits.indices.contains(shown.stop) && playback.time < flight.visits[shown.stop].full
        var origin = marker
        if growing {
            let start = FilmPhoto.growthOrigin(marker: marker.map { (x: Double($0.x), y: Double($0.y)) }, width: Double(size.width),
                                               height: Double(size.height))
            origin = CGPoint(x: start.x, y: start.y)
        }
        if shown.stop != landedStop {
            landedStop = shown.stop
            let offset = marker.map { hypot(Double($0.x - size.width / 2), Double($0.y - size.height / 2)) }
            if growing { measurement.landed(offset: offset, height: Double(size.height), drawing: !map.isDrawn) }
        } else if let origin, let before = photoOrigin {
            measurement.photoMoved(by: hypot(Double(origin.x - before.x), Double(origin.y - before.y)) * (1 - shown.growth))
        }
        if origin != photoOrigin { photoOrigin = origin }
    }
}
