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
    #if DEBUG
    /// The Mac proof's recording waits for everything: the simulator takes the pictures of the ground several times slower
    /// than it plays the film, and the recording leaves the waiting out.
    static var longestLoad = FilmTimeline.longestLoad
    #else
    static let longestLoad = FilmTimeline.longestLoad
    #endif

    /// A ground of the film's own in place of Apple's map; nil in every film but the sample one of Fuchs' own builds (`OwnWorld`).
    var ownGround: FilmOwnGround? {
        #if ALBUMIST_OWNER
        own?.state
        #else
        nil
        #endif
    }

    /// How far that has loaded, for the title card's line.
    var ownProgress: Double? {
        #if ALBUMIST_OWNER
        own?.state == nil ? nil : own?.progress
        #else
        nil
        #endif
    }

    func noteBecameWarm() {
        guard flight.edition == .journey, !flight.calm else { return }
        pictures.hasOpened = true
        measurement.openingPhotos = max(pictures.coldTrio.count, 1)
    }

    /// The film's first frame: the hidden map has visited its views, and the markers it was read by (`FilmReliefMarkers`) go. (Not once
    /// the screen runs smoothly, `noteBecameWarm`: the visits only begin then, and recording 51164790419 read none.)
    private func noteSetsOff() {
        measurement.grounds = FilmSnapshotGround.shared.shots.count
        measurement.groundsReady = FilmSnapshotGround.shared.pictures.count
        measurement.groundSeconds = FilmSnapshotGround.shared.seconds
        gauge.has(FilmSnapshotGround.shared.blanks, askedAgain: FilmSnapshotGround.shared.askedAgain.count)
        guard let relief = map.relief else { return }
        relief.remove(from: map.view)
        #if DEBUG
        log?(String(format: "FILM_RELIEF points=%ld known=%.2f views=%ld unsteady=%ld seconds=%.2f read=%@", relief.relief.points.count,
                    relief.relief.known, relief.note.views, relief.note.unsteady, relief.note.seconds, relief.readings.joined(separator: " ")))
        #endif
    }

    /// Under the cover, while the map shows a view the hidden map visits: whether it has to stay there to be read. Where it draws the
    /// stop it looks at, so that lands in the middle (`FilmAim`), then how high the ground lies along the roads (`FilmRelief`).
    func readsMap(at now: Double) -> Bool {
        if let stop = playback.stopToAim, let below = map.below(ofStop: stop) {
            #if DEBUG
            let lifts = playback.aim.lifts
            #endif
            if playback.measureAim(stop: stop, below: below, height: Double(map.view.bounds.height), at: now) {
                #if DEBUG
                if let log, playback.aim.lifts != lifts { noteAim(lifts, log: log) }
                #endif
                return true
            }
        }
        guard playback.isVisiting, map.readsRelief(at: now) else { return false }
        playback.keepView()
        return true
    }

    /// In a flight the pictures of the ground lie over Apple's map (`FilmGroundCover`); at the stops the map shows itself. Before
    /// the map shows its frame: the markers and the line lie on the pictures (`FilmMap.hold`).
    func syncMapDrawBridge(_ frame: FilmFrame) {
        guard !flight.calm else { return }
        let ground = map.flightGround
        FilmSnapshotGround.shared.follow(playback.time)
        var covers = false
        map.hold = nil
        if ownGround == nil, isWarm, frame.mapShows, !playback.isVisiting, map.lieFlightGround() {
            covers = ground.show(at: playback.time, camera: frame.camera, lens: map.lens, drawn: map.isDrawn)
            if ground.share > 0 {
                let sheets = map.relief == nil ? [] : ground.sheets
                map.hold = FilmGroundHold(camera: frame.camera, lens: map.lens, share: ground.share, sheets: sheets)
            }
            if covers, measurement.lensOff == nil { measurement.lensOff = map.lensOff() }
        } else {
            ground.hide()
        }
        measurement.bridge(at: playback.time, shows: covers)
        if playback.time > 0, measurement.grounds == nil { noteSetsOff() }
        #if DEBUG
        if let note = ground.change { log?(String(format: "FILM_BRIDGE t=%.2f shows=%@ drawn=%d", playback.time, note, map.isDrawn ? 1 : 0)) }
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
        let shown = opensCard(photo.stop)
        // Without a photo the map stays in sight under the place's name, never an empty card (Z569).
        let isBare = shown == .nothing && flight.edition == .journey && !flight.calm
        let softly = isBare ? nil : map.softStops[photo.stop]
        // The ground shows the photo itself: the film stands over it like over a place without one.
        if !isBare, map.exactStops.contains(photo.stop) {
            exactLandings.insert(photo.stop)
            return fanShows[photo.stop] = true
        }
        let fans = isBare || flight.fans(photo.stop, photos: pictures.fanPhotoCount(for: photo.stop), softly: softly != nil)
        (fanShows[photo.stop], softLandings[photo.stop]) = (fans, softly)
        guard fans, !isBare else { return }
        measurement.fans = (measurement.fans ?? 0) + 1
        decideSwing(photo.stop)
        if swingShows[photo.stop] == true { measurement.swings = (measurement.swings ?? 0) + 1 }
    }

    @discardableResult private func opensCard(_ stop: Int) -> FilmPhotoArrivals.Shown {
        let shown = pictures.opens(stop)
        #if DEBUG
        log?(String(format: "FILM_CARD t=%.2f stop=%ld ", playback.time, stop) + "shows=\(shown)")
        #endif
        return shown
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
        if let card, card.stop != postcard?.stop { opensCard(card.stop) }
        if card != postcard { postcard = card }
        let origin = card.flatMap { map.point(ofStop: $0.stop) }
        if origin != postcardOrigin { postcardOrigin = origin }
        guard let card, card.caption > 0.5, card.stop != announcedPostcard, postcardWords.indices.contains(card.stop) else { return }
        announcedPostcard = card.stop
        guard UIAccessibility.isVoiceOverRunning else { return }
        UIAccessibility.post(notification: .announcement, argument: postcardWords[card.stop])
    }

    func showApproach(_ name: FilmApproach?) {
        // Into a photo the camera flies right past the place: its name would run out of the picture.
        let name = name.flatMap { map.exactStops.contains($0.stop) ? nil : $0 }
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

    /// VoiceOver says the place and day when its photo fills the screen.
    func announce(_ photo: FilmPhoto?) {
        guard let photo, photo.caption > 0.5, photo.stop != announced, captions.indices.contains(photo.stop) else { return }
        announced = photo.stop
        guard UIAccessibility.isVoiceOverRunning else { return }
        UIAccessibility.post(notification: .announcement, argument: captions[photo.stop].spoken)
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
            if growing { measurement.landed(offset: offset, height: Double(size.height), drawing: !map.isOwn && !map.isDrawn) }
        } else if let origin, let before = photoOrigin {
            measurement.photoMoved(by: hypot(Double(origin.x - before.x), Double(origin.y - before.y)) * (1 - shown.growth))
        }
        if origin != photoOrigin { photoOrigin = origin }
    }
}

extension FilmMeasurement {
    /// How the film's photos came.
    @MainActor
    mutating func take(_ pictures: FilmPictures) {
        photosAsked = pictures.asked
        photosSharp = pictures.sharp
        photosMissing = pictures.missing.count
        photosNoAnswer = pictures.unanswered.count
        cards = pictures.arrivals.measured
    }
}
