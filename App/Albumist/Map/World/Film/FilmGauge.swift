import Foundation
import QuartzCore
import Synchronization
import UIKit
import AlbumistCore
import AlbumistMap

/// Measures the trip film on the iPhone for the diagnostics report: where its memory goes (`FilmMemoryMeasurement`) and what holds its
/// frames up (`FilmWork`). It also says how fine the swinging photo is drawn (`FilmSwingPace`).
@MainActor
final class FilmGauge {
    private(set) var memory = FilmMemoryMeasurement()
    private(set) var work = FilmWork()
    /// How still the light line lies on its ground, and where the map shows bare.
    private(set) var line = FilmLineWatch()
    private(set) var bare = FilmBareWatch()
    /// Where the graphics chip leaves how long it took for the swinging photo.
    let chip = FilmChipTimes()
    private var looked: Double?
    private var observer: CFRunLoopObserver?

    /// How much of its full width and height the swinging photo is drawn with.
    var swingShare: Double { work.pace.share }

    /// `before`: the memory as the film was opened, before anything of it was there.
    func opened(_ before: FilmMemoryMeasurement.Reading?) {
        if let before { memory.opened(before) }
    }

    /// Listens to the main thread waking up and going to sleep, after Core Animation has handed its picture on.
    func start() {
        guard observer == nil else { return }
        let when: CFRunLoopActivity = [.afterWaiting, .beforeWaiting]
        observer = CFRunLoopObserverCreateWithHandler(nil, when.rawValue, true, .max) { [weak self] _, activity in
            MainActor.assumeIsolated {
                let now = CACurrentMediaTime()
                if activity == .afterWaiting { self?.work.wakes(at: now) } else { self?.work.rests(at: now) }
            }
        }
        CFRunLoopAddObserver(CFRunLoopGetMain(), observer, .commonModes)
    }

    func stop() {
        if let observer { CFRunLoopRemoveObserver(CFRunLoopGetMain(), observer, .commonModes) }
        observer = nil
    }

    func paused() {
        work.paused()
        looksAway()
    }

    /// The map does not show: nothing of it is compared with the frame before.
    func looksAway() {
        line.paused()
        bare.paused()
    }

    /// What the map shows in this frame (`FilmPlayer.noteForReport`).
    func looks(at screen: Double, _ moment: FilmMoment, _ ground: FilmBareWatch.Ground, spots: [FilmLineWatch.Place: FilmLineWatch.Spot]) {
        line.frame(at: screen, moment: moment, pictures: ground.pictures, spots: spots)
        bare.frame(at: screen, moment: moment, ground)
    }

    /// The light line was drawn anew; the main thread waited so long for the graphics chip.
    func lineDrawn(waited: Double) { line.drew(waited: waited) }

    /// The film sets off with these pictures of the ground.
    func has(_ blanks: [FilmBareMeasurement.Blank], askedAgain: Int) { bare.has(blanks, askedAgain: askedAgain) }

    /// A frame for `screen` begins.
    func frame(at screen: Double, period: Double, scale: Double) {
        work.took(chip: chip.taken())
        work.frame(at: screen, now: CACurrentMediaTime(), period: period, scale: scale)
    }

    /// What the frame shows, and where the film is; `owners`: what the app holds itself, megabytes.
    func shows(_ scene: FilmWorkMeasurement.Scene?, at moment: FilmMemoryMeasurement.Moment, owners: () -> [FilmMemoryMeasurement.Owner: Int]) {
        work.shows(scene)
        let now = CACurrentMediaTime()
        guard now - (looked ?? -.infinity) >= FilmMemoryMeasurement.pause else { return }
        looked = now
        if let reading = FilmMemory.reading() { memory.note(reading, at: moment, owners: owners) }
    }

    func swung(waited: Double) { work.swung(waited: waited) }

    /// A photo with depth was drawn; the main thread waited so long until the screen had room for the picture.
    func photoDrawn(waited: Double) { work.photoDrawn(waited: waited) }

    /// With less than this left the film lets go of what lies under it before it sets off, megabytes: always on an iPhone with 4 GB, whose
    /// apps get 2,098, never on one with 12 (Fuchs' had more than 4,000 left at its most, 24.12.2026).
    static let scarce = 1_500

    /// The page under the film finds all of it again: the globe reads its pictures in 0.2 s, the lists their thumbnails from Photos.
    static func makeRoom() {
        guard let left = FilmMemory.left(), left < scarce else { return }
        MemoryPressure.shared.makeRoom(without: ["thumbnails", "album tiles", "sorting show photos", "photos in their own light"])
        EarthRenderer.makeRoom()
    }
}

/// The times the graphics chip took, left here by its own thread until the next frame.
final class FilmChipTimes: Sendable {
    private let times = Mutex<[Double]>([])

    func add(_ seconds: Double) { times.withLock { if $0.count < 60 { $0.append(seconds) } } }

    func taken() -> [Double] {
        times.withLock { kept in
            defer { kept = [] }
            return kept
        }
    }
}

extension FilmPlayer {
    /// After a frame has been put together (`tick`), for the screen's time `screen`.
    func noteForReport(_ frame: FilmFrame, at screen: Double) {
        guard newFilm else { return }
        gauge.shows(scene, at: moment) { [pictures] in
            let ground = FilmSnapshotGround.shared.megabytes, photos = pictures.megabytes
            return [.waiting: ground.waiting, .unpacked: ground.unpacked, .photos: photos.photos, .layers: photos.layers,
                    .globe: EarthRenderer.megabytes]
        }
        guard isWarm, frame.mapShows, !flight.calm, let scene else { return gauge.looksAway() }
        let pictures = map.flightGround
        let ground = FilmBareWatch.Ground(pictures: pictures.share, covered: FilmGroundHold.covers(pictures.sheets, share: pictures.share, lens: map.lens),
                                          isDrawn: map.isDrawn, isLate: FilmSnapshotGround.shared.isLate(at: playback.time))
        gauge.looks(at: screen, FilmMoment(second: playback.time, scene: scene, stop: max(nextVisit, 0) + 1), ground, spots: map.lineSpots(frame))
    }

    /// The iPhone's warmth in the report's words (`ProcessInfo.ThermalState`).
    static func warmth() -> String {
        switch ProcessInfo.processInfo.thermalState {
        case .nominal: "nominal"
        case .fair: "fair"
        case .serious: "serious"
        case .critical: "critical"
        @unknown default: "unknown"
        }
    }

    private var isUnderAlbum: Bool { isInAlbum || book.map { !$0.isAtCut } ?? false }

    private var moment: FilmMemoryMeasurement.Moment {
        if isInAlbum { return .goodbye }
        if isUnderAlbum { return .album }
        guard playback.isLoaded else { return .title }
        return .film(flight.part(at: playback.time), stop: max(nextVisit, 0))
    }

    private var scene: FilmWorkMeasurement.Scene? {
        guard !isUnderAlbum, playback.isLoaded else { return nil }
        if photo != nil { return openFan == nil ? .photo : .fan }
        guard flight.part(at: playback.time) == .flight else { return nil }
        return map.flightGround.share > 0.5 ? .ground : .map
    }
}

extension FilmSnapshotGround {
    /// What the flights' pictures take in memory: waiting (nothing on the iPhone's storage, `BytesAside`), and unpacked with both their looks.
    var megabytes: (waiting: Int, unpacked: Int) {
        let waiting = pictures.values.reduce(0) { $0 + ($1.isAside ? 0 : $1.data.count) }
        let unpacked = [images, unveiled].flatMap(\.values).reduce(0) { $0 + $1.bytesPerRow * $1.height }
        return (waiting / 1_048_576, unpacked / 1_048_576)
    }
}

extension FilmPictures {
    /// What the film's photos take now, and those with layers of their own.
    var megabytes: (photos: Int, layers: Int) {
        var seen: Set<ObjectIdentifier> = [], photos = 0, layers = 0
        /// The same picture often stands in two of these.
        func size(_ image: UIImage?) -> Int {
            guard let image, seen.insert(image.cgImage.map { ObjectIdentifier($0) } ?? ObjectIdentifier(image)).inserted else { return 0 }
            return image.bytesInMemory
        }
        for pictures in [large, soft, round, gallery, second, whole, finalePrints] { photos += pictures.values.reduce(0) { $0 + size($1) } }
        photos += montage.values.joined().reduce(0) { $0 + size($1.large) }
        photos += fanExtras.values.joined().reduce(0) { $0 + size($1.image) }
        photos += (coldTrio + [coldLarge].compactMap(\.self)).reduce(0) { $0 + size($1) }
        for depth in Array(depthLarge.values) + Array(depthWhole.values) + montage.values.joined().compactMap(\.depth) {
            layers += depth.bytes.count + (depth.prebuiltColor?.allocatedSize ?? 0) + (depth.prebuiltDepth?.allocatedSize ?? 0)
        }
        for cut in cutouts.values { layers += size(cut.ground) + size(cut.subject) + size(cut.shadow) }
        for swing in swings.values {
            let textures = swing.textures
            layers += [textures.photo, textures.own, textures.ground, textures.depths].reduce(0) { $0 + $1.allocatedSize }
            layers += (textures.subject?.allocatedSize ?? 0) + size(swing.shadow)
        }
        return (photos / 1_048_576, layers / 1_048_576)
    }
}
