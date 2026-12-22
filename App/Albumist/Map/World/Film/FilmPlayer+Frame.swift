import MapKit
import QuartzCore
import SwiftUI
import UIKit
import AlbumistCore
import AlbumistMap

struct FilmMontageBeatAsset: @unchecked Sendable {
    let large: UIImage
    let focus: UnitPoint
    let depth: FilmDepthMap?
}

extension FilmPictures {
    func montageCount(for stop: Int) -> Int {
        (large[stop] == nil ? 0 : 1) + (montage[stop]?.count ?? 0)
    }

    func montageBeat(_ beat: Int, for stop: Int) -> (image: UIImage?, focus: UnitPoint, depth: FilmDepthMap?) {
        if beat > 0, let extras = montage[stop], extras.indices.contains(beat - 1) {
            let item = extras[beat - 1]
            return (item.large, item.focus, item.depth)
        }
        return (large[stop], focus[stop] ?? .center, depthLarge[stop])
    }

    static func buildMontageAssets(givenImages: [UIImage], assetIDs: [AssetID],
                                   pixels: CGSize, wantsDepth: Bool) async -> [FilmMontageBeatAsset] {
        var built: [FilmMontageBeatAsset] = []
        if !givenImages.isEmpty {
            for img in givenImages {
                guard !Task.isCancelled else { return [] }
                if let cut = await FilmImagePipeline.shared.cut(img, screen: pixels, whole: nil, tone: false,
                                                                wantsDepth: wantsDepth) {
                    built.append(FilmMontageBeatAsset(large: cut.large, focus: UnitPoint(x: cut.focus.x, y: cut.focus.y),
                                                      depth: cut.depthLarge))
                }
            }
            return built
        }
        for id in assetIDs {
            guard !Task.isCancelled else { return [] }
            let fetch = await ThumbnailCache.shared.cover(for: id, pixels: pixels)
            guard !Task.isCancelled, case .image(let img, _) = fetch else { continue }
            if let cut = await FilmImagePipeline.shared.cut(img, screen: pixels, whole: nil, tone: false,
                                                            assetID: id, wantsDepth: wantsDepth) {
                built.append(FilmMontageBeatAsset(large: cut.large, focus: UnitPoint(x: cut.focus.x, y: cut.focus.y),
                                                  depth: cut.depthLarge))
            }
        }
        return built
    }
}

extension FilmPlayer {
    func noteBecameWarm() {
        guard flight.edition == .journey, !flight.calm else { return }
        pictures.hasOpened = true
        measurement.openingPhotos = max(pictures.coldTrio.count, 1)
        askForOverview()
    }

    private func askForOverview() {
        guard flight.edition == .journey, !flight.calm else { return }
        FilmSnapshotGround.shared.schedule(last: flight.camera(at: flight.duration), lens: flight.lens, drawn: map.isLight)
    }

    /// The overview picture shows only while the map is seen, is not drawn and the picture lies on the same ground.
    func syncMapDrawBridge(_ frame: FilmFrame) {
        let seen = isWarm && frame.mapShows && !playback.isVisiting
        let bridge = seen ? FilmSnapshotGround.shared.overview.flatMap {
            FilmOverviewBridge($0.picture, camera: map.shownCamera ?? frame.camera, lens: flight.lens)
        } : nil
        let shows = bridge != nil && !map.isDrawn
        if motion.bridge != bridge { motion.bridge = bridge }
        measurement.bridge(at: playback.time, shows: shows)
        guard motion.bridgeShows != shows else { return }
        motion.bridgeShows = shows
        #if DEBUG
        log?(String(format: "FILM_BRIDGE t=%.2f shows=%d scale=%.2f", playback.time, shows ? 1 : 0, bridge?.scale ?? 0))
        #endif
    }

    /// Whether the stop's photos show as the fan over the map: as decided when its photo began (`decideFan`).
    func usesOrbitFan(for stop: Int) -> Bool { fanShows[stop] ?? false }

    /// The stop whose fan lies over the map now: the map stays with the film behind it (`FilmPlayback.frame`).
    var openFan: Int? { photo.flatMap { usesOrbitFan(for: $0.stop) ? $0.stop : nil } }

    /// Decides once per landing, as its photo begins to show, whether the fan shows it: photos that arrive later never swap
    /// the photo on the screen for the fan, and a fan never ends in the full-screen photo (review of update v2, 22.12.2026).
    func decideFan(_ photo: FilmPhoto?) {
        guard let photo, fanShows[photo.stop] == nil else { return }
        let fans = canFan(photo.stop)
        fanShows[photo.stop] = fans
        if fans { measurement.fans = (measurement.fans ?? 0) + 1 }
        #if DEBUG
        log?("FILM_BRIDGE picture=\(FilmSnapshotGround.shared.overview == nil ? 0 : 1) stop=\(photo.stop)")
        #endif
        askForOverview()
    }

    private func canFan(_ stop: Int) -> Bool {
        guard flight.edition == .journey,
              flight.wholeFirst != stop,
              flight.visits.indices.contains(stop),
              flight.visits[stop].pass == nil
        else { return false }
        let count = pictures.fanPhotoCount(for: stop)
        if count >= 2 { return true }
        return count == 1 && flight.stops.indices.contains(stop) && flight.stops[stop].hasDetailed3D
    }

    var coldPhotoAvailable: Bool {
        if !pictures.coldTrio.isEmpty { return true }
        if pictures.coldLarge != nil { return true }
        if !pictures.hasDedicatedColdOpen || pictures.coldFailed {
            return pictures.large[0] != nil
        }
        return false
    }

    var coldPhotoMissing: Bool {
        (!pictures.hasDedicatedColdOpen || pictures.coldFailed) && pictures.missing.contains(0)
    }

    var mayStart: Bool {
        (flight.paperRoute == nil || map.paperRoute != nil) && (!flight.opensOnPhoto || coldPhotoAvailable || coldPhotoMissing)
    }

    func speakJump(_ line: FilmJumpLine?) {
        guard let line, line.opacity > 0.5, line.jump != announcedJump, jumpWords.indices.contains(line.jump) else { return }
        announcedJump = line.jump
        guard UIAccessibility.isVoiceOverRunning else { return }
        UIAccessibility.post(notification: .announcement, argument: jumpWords[line.jump])
    }

    func showPostcard(_ card: FilmPostcard?) {
        if card != postcard { postcard = card }
        let origin = card.flatMap { map.point(ofStop: $0.stop) }
        if origin != postcardOrigin { postcardOrigin = origin }
        guard let card, card.caption > 0.5, card.stop != announcedPostcard, postcardWords.indices.contains(card.stop) else { return }
        announcedPostcard = card.stop
        guard UIAccessibility.isVoiceOverRunning else { return }
        UIAccessibility.post(notification: .announcement, argument: postcardWords[card.stop])
    }

    func showApproach(_ name: FilmApproach?) {
        if name != approach { approach = name }
        let origin = name.flatMap { map.point(ofStop: $0.stop) }
        if origin != approachOrigin { approachOrigin = origin }
    }

    func speakLeg(_ line: FilmLegLine?) {
        guard let line, line.opacity > 0.5, line.from != announcedLeg, legWords.indices.contains(line.from) else { return }
        announcedLeg = line.from
        guard UIAccessibility.isVoiceOverRunning else { return }
        UIAccessibility.post(notification: .announcement, argument: legWords[line.from])
    }

    func measureMemory() {
        let now = playback.time
        guard now - memoryMeasured >= 0.5 || now < memoryMeasured else { return }
        memoryMeasured = now
        if let megabytes = FilmMemory.megabytes() { measurement.memoryPeak = max(measurement.memoryPeak ?? 0, megabytes) }
    }

    func paired(_ photo: FilmPhoto?, _ second: FilmSecondPhoto?) -> (FilmPhoto?, FilmSecondPhoto?) {
        guard var photo, let pair = flight.visits.indices.contains(photo.stop) ? flight.visits[photo.stop].pair : nil else {
            return (photo, nil)
        }
        let stop = photo.stop
        if pairShows[stop] == nil, second?.stop == stop {
            // The fan already holds the second photo (`FilmPictures.startFanLoadIfNeeded`): never the same photo twice.
            pairShows[stop] = !usesOrbitFan(for: stop) && pictures.second[stop] != nil
                && (pair.form == .print || pictures.whole[stop] != nil) && !pictures.showsOtherThanBest(stop)
        }
        guard pairShows[stop] == true else {
            photo.pair = 0
            return (photo, nil)
        }
        return (photo, second?.stop == stop ? second : nil)
    }

    func keepPictures() {
        let time = playback.time
        let next = flight.visits.firstIndex { time < $0.closed } ?? flight.visits.count
        guard next != nextVisit else { return }
        nextVisit = next
        pictures.keep(Self.keptStops(
            closedTimes: flight.visits.map(\.closed),
            passing: flight.passing,
            at: time,
            edition: flight.edition,
            lineupPhotos: flight.lineupPhotos,
            keepsMapInFinale: map.editorialFinale.keepsMapVisible
        ))
    }

    static func keptStops(
        closedTimes: [Double],
        passing: Set<Int>,
        at time: Double,
        edition: FilmEdition,
        lineupPhotos: Bool,
        keepsMapInFinale: Bool = false
    ) -> [Int] {
        FilmRoundTrip.keptStops(
            closedTimes: closedTimes,
            passing: passing,
            at: time,
            edition: edition,
            lineupPhotos: lineupPhotos,
            keepsMapInFinale: keepsMapInFinale
        )
    }

    func updateColdOpenAppear() {
        if playback.time > 0, coldOpen == nil, pictures.coldLarge != nil {
            pictures.releaseColdOpen()
        }
        let evaluated = Self.coldOpenOpacity(
            time: playback.time,
            since: coldPhotoSince,
            isWarm: isWarm,
            hasPhoto: coldPhotoAvailable,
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

    func updateHighlightMontage(_ first: FilmPhoto?) {
        let count = first.map { pictures.montageCount(for: $0.stop) } ?? 0
        let nextBeat = flight.highlightMontage(at: playback.time, photo: first, availableBeats: count)
        if motion.highlightBeat != nextBeat { motion.highlightBeat = nextBeat }
    }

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
