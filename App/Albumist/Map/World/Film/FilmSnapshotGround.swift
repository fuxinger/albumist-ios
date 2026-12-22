import MapKit
import Synchronization
import UIKit
import AlbumistCore
import AlbumistMap

/// MainActor-isolated, cancellation-safe 3D Flyover / LookAround probe (`<= 650 ms` hard wall-clock budget, explicit
/// `MKLookAroundSceneRequest.cancel()`, timeouts excluded from cache (`K1`), selective urban showcase picking (`O3`)).
@MainActor
enum FilmLookAroundProbe {
    private enum Outcome: Sendable {
        case available
        case unavailable
        case timedOut
    }

    private static var cache: [String: Bool] = [:]
    static let hardTimeout: Duration = .milliseconds(650)

    private static func key(for coordinate: GeoCoordinate) -> String {
        String(format: "%.3f,%.3f", coordinate.latitude, coordinate.longitude)
    }

    /// Selects at most 1–2 showcase stops for close-up 3D orbit (`O3`), keeping rural intermediate stops and the final
    /// stop before a multi-stop regional `.rise` at smooth skyline height so VectorKit VRAM tiles do not thrash.
    static func candidateIndices(
        stops: [TripFlight.Stop],
        passing: Set<Int>,
        highlight: Int?
    ) -> [Int] {
        let landings = stops.indices.filter { !passing.contains($0) }
        guard !landings.isEmpty else { return [] }
        if stops.count <= 3 {
            return Array(landings.prefix(2))
        }
        let nonFinal = landings.filter { $0 < stops.count - 1 }
        var picked: [Int] = []
        if let highlight, nonFinal.contains(highlight) {
            picked.append(highlight)
        }
        if picked.isEmpty, let mid = nonFinal.dropFirst().first ?? nonFinal.first {
            picked.append(mid)
        }
        return Array(picked.prefix(1))
    }

    static func enrich(
        stops: [TripFlight.Stop],
        passing: Set<Int>,
        highlight: Int?,
        enabled: Bool
    ) async -> [TripFlight.Stop] {
        guard enabled, !stops.isEmpty else { return stops }
        let candidates = candidateIndices(stops: stops, passing: passing, highlight: highlight)
        guard !candidates.isEmpty else { return stops }

        var detailed: Set<Int> = []
        for index in candidates {
            guard !Task.isCancelled else { break }
            let target = stops[index].focusCoordinate
            let cacheKey = key(for: target)
            if let cached = cache[cacheKey] {
                if cached { detailed.insert(index) }
                continue
            }
            switch await probeSingleWithHardTimeout(target) {
            case .available:
                cache[cacheKey] = true
                detailed.insert(index)
            case .unavailable:
                cache[cacheKey] = false
            case .timedOut:
                break
            }
        }
        guard !detailed.isEmpty else { return stops }
        return stops.enumerated().map { idx, stop in
            var copy = stop
            copy.hasDetailed3D = detailed.contains(idx)
            return copy
        }
    }

    private static func probeSingleWithHardTimeout(_ coordinate: GeoCoordinate) async -> Outcome {
        guard coordinate.isPlausible else { return .unavailable }
        // The exact place, on purpose (Fuchs 21.12.2026: „Nein, er soll schon genau sein. Wird später evtl gebaucht“); only
        // the coordinate goes to Apple's Look Around service, never a photo or a name (docs/PRIVACY.md, second check B2).
        let cl = CLLocationCoordinate2D(latitude: coordinate.latitude, longitude: coordinate.longitude)
        let request = MKLookAroundSceneRequest(coordinate: cl)
        let answer = FilmFirstAnswer<Outcome>()
        return await withCheckedContinuation { continuation in
            answer.wait(continuation)
            // An error (offline, Apple's server) is no answer: only a place without a scene is remembered as such (K1).
            request.getSceneWithCompletionHandler { scene, error in
                answer.give(scene != nil ? .available : error == nil ? .unavailable : .timedOut)
            }
            Task { @MainActor in
                try? await Task.sleep(for: hardTimeout)
                // The time limit really ends the request: a cancelled Swift task does not reach Apple's completion
                // handler (second check M6).
                if answer.give(.timedOut) { request.cancel() }
            }
        }
    }
}

/// The pictures of the ground for the film's flights (`TripFlight.groundShots`), taken by Apple's `MKMapSnapshotter` in the
/// background from the title card on, in the order the film needs them (`FilmFlightGroundView` shows them). Kept small
/// (JPEG) and unpacked only shortly before their flight; kept for „Nochmal“ (one trip, `M3c`), gone on close and on
/// `MemoryPressure`.
@MainActor
final class FilmSnapshotGround {
    static let shared = FilmSnapshotGround()

    struct Picture: Sendable {
        let data: Data
        /// How much larger than the film's lens says Apple took it, and how far beside its middle, points.
        let zoom: Double
        let beside: CGVector
        /// In small, for its colours beside the others' (`FilmGroundTone`).
        let small: FilmGroundTone.Small?
    }

    static let timeLimit: Duration = .seconds(10)
    /// This many at once.
    static let atOnce = 2

    private(set) var shots: [FilmGroundShot] = []
    private(set) var pictures: [Int: Picture] = [:]
    /// The unpacked pictures: those of the flight now and next.
    private(set) var images: [Int: CGImage] = [:]
    private(set) var ready: Set<Int> = []
    private var time = 0.0
    private var asked: [Int: Int] = [:]
    private var unpacking: Set<Int> = []
    private var tones: [Int: SIMD3<Double>] = [:]
    private var running: [Int: MKMapSnapshotter] = [:]
    private var drawn = false
    private var scale = 1.0
    /// Counts up with every new film: what comes for the one before is dropped.
    private var round = 0
    /// How long the pictures took together, seconds.
    private var spent = 0.0
    #if DEBUG
    var log: (@MainActor (String) -> Void)?
    private(set) var started = 0.0
    #endif

    private init() {
        MemoryPressure.shared.register("filmSnapshot", owner: self) { $0.clear() }
    }

    /// Every picture is taken, or did not come twice: the film may set off (`FilmPlayback.frame`).
    var isComplete: Bool { running.isEmpty && !shots.indices.contains(where: isOpen) }
    /// How many of them are there, 0 ... 1 (`FilmPlayback.loaded`).
    var share: Double { shots.isEmpty ? 1 : Double(pictures.count) / Double(shots.count) }
    /// How long one took on average, for the diagnostics; nil without any.
    var seconds: Double? { pictures.isEmpty ? nil : spent / Double(pictures.count) }

    func clear() {
        round += 1
        running.values.forEach { $0.cancel() }
        running = [:]
        shots = []
        pictures = [:]
        images = [:]
        ready = []
        asked = [:]
        unpacking = []
        tones = [:]
        spent = 0
    }

    /// Begins to take `shots`; those of the same film taken before stay („Nochmal“).
    func take(_ shots: [FilmGroundShot], scale: Double, drawn: Bool) {
        time = 0
        if self.shots != shots || self.drawn != drawn || self.scale != scale { clear() }
        self.shots = shots
        self.scale = scale
        self.drawn = drawn
        asked = asked.filter { pictures[$0.key] != nil || running[$0.key] != nil }
        #if DEBUG
        started = CACurrentMediaTime()
        #endif
        next()
        unpack()
    }

    /// The film is at `time`: the pictures it needs soon are unpacked, those behind it packed away.
    func follow(_ time: Double) {
        guard !shots.isEmpty else { return }
        self.time = time
        let needed = FilmGroundCover.needed(shots, at: time)
        for index in images.keys where !needed.contains(index) {
            images[index] = nil
            ready.remove(index)
        }
        unpack()
    }

    private func unpack() {
        for index in FilmGroundCover.needed(shots, at: time) {
            guard images[index] == nil, !unpacking.contains(index), let data = pictures[index]?.data else { continue }
            unpacking.insert(index)
            let round = self.round, foot = FilmGroundPlace.foot / shots[index].lens.height, tone = tone(index)
            Task {
                let image = await FilmSoftPicture.unpacked(data, foot: foot, tone: tone)
                guard round == self.round else { return }
                unpacking.remove(index)
                if let image {
                    images[index] = image
                    ready.insert(index)
                }
            }
        }
    }

    /// The tone of picture `index`: worked out for its whole flight once, when the first one of it is unpacked.
    private func tone(_ index: Int) -> SIMD3<Double> {
        if let tone = tones[index] { return tone }
        guard let flight = FilmGroundTone.flights(shots).first(where: { $0.contains(index) }) else { return .zero }
        for (shot, tone) in zip(flight, FilmGroundTone.tones(shots, flight: flight, small: pictures.compactMapValues(\.small))) {
            tones[shot] = tone
            #if DEBUG
            log?(String(format: "FILM_TONE shot=%ld red=%.2f green=%.2f blue=%.2f", shot, tone.x, tone.y, tone.z))
            #endif
        }
        return tones[index] ?? .zero
    }

    /// The film still needs picture `index`, and it was asked for less than twice.
    private func isOpen(_ index: Int) -> Bool {
        pictures[index] == nil && running[index] == nil && asked[index, default: 0] < 2 && shots[index].until > time + 0.5
    }

    /// Takes the next pictures the film still needs.
    private func next() {
        while running.count < Self.atOnce {
            let open = shots.indices.filter(isOpen)
            guard let index = open.min(by: { (asked[$0, default: 0], $0) < (asked[$1, default: 0], $1) }) else { return }
            asked[index, default: 0] += 1
            capture(index)
        }
    }

    private func capture(_ index: Int) {
        let shot = shots[index], camera = shot.camera
        let options = MKMapSnapshotter.Options()
        options.camera = MKMapCamera(lookingAtCenter: CLLocationCoordinate2D(latitude: camera.center.latitude, longitude: camera.center.longitude),
                                     fromDistance: camera.distance, pitch: CGFloat(camera.pitch), heading: camera.heading)
        options.size = CGSize(width: shot.lens.width, height: shot.lens.height)
        options.scale = scale
        if drawn {
            let look = MKStandardMapConfiguration(elevationStyle: .realistic, emphasisStyle: .muted)
            look.pointOfInterestFilter = .excludingAll
            options.preferredConfiguration = look
            options.traitCollection = UITraitCollection(userInterfaceStyle: .light)
        } else {
            options.preferredConfiguration = MKImageryMapConfiguration(elevationStyle: .realistic)
        }
        let snapshotter = MKMapSnapshotter(options: options)
        running[index] = snapshotter
        let round = self.round, began = CACurrentMediaTime()
        Task {
            let answer = FilmFirstAnswer<Picture?>()
            let picture: Picture? = await withCheckedContinuation { continuation in
                answer.wait(continuation)
                snapshotter.start(with: .global(qos: .userInitiated)) { snapshot, _ in
                    answer.give(snapshot.flatMap { Self.picture($0, of: shot) })
                }
                Task { @MainActor in
                    try? await Task.sleep(for: Self.timeLimit)
                    // A cancelled Swift task does not stop the snapshotter: the time limit cancels it (second check M6).
                    if answer.give(nil) { snapshotter.cancel() }
                }
            }
            guard round == self.round else { return }
            running[index] = nil
            let now = CACurrentMediaTime()
            if let picture {
                pictures[index] = picture
                spent += now - began
            }
            #if DEBUG
            log?(String(format: "FILM_GROUND shot=%ld taken=%d ms=%.0f since=%.1f kb=%ld zoom=%.4f beside=%.1f,%.1f film=%.1f mem=%ld", index,
                        picture == nil ? 0 : 1, (now - began) * 1_000, now - started, (picture?.data.count ?? 0) / 1_024, picture?.zoom ?? 0,
                        picture?.beside.dx ?? 0, picture?.beside.dy ?? 0, time, FilmMemory.megabytes() ?? 0))
            #endif
            unpack()
            next()
        }
    }

    /// The picture with its zoom and middle as Apple took it, read from two points of its ground beside the middle.
    nonisolated private static func picture(_ snapshot: MKMapSnapshotter.Snapshot, of shot: FilmGroundShot) -> Picture? {
        guard let data = snapshot.image.jpegData(compressionQuality: 0.9) else { return nil }
        let lens = shot.lens, small = snapshot.image.cgImage.flatMap(FilmSoftPicture.small)
        func point(_ x: Double) -> CGPoint? {
            lens.ground(x: x, y: lens.height / 2, camera: shot.camera).map {
                snapshot.point(for: CLLocationCoordinate2D(latitude: $0.latitude, longitude: $0.longitude))
            }
        }
        guard let left = point(lens.width / 4), let right = point(lens.width * 3 / 4) else {
            return Picture(data: data, zoom: 1, beside: .zero, small: small)
        }
        let zoom = Double(hypot(right.x - left.x, right.y - left.y)) / (lens.width / 2)
        let beside = CGVector(dx: Double(left.x + right.x) / 2 - lens.width / 2, dy: Double(left.y + right.y) / 2 - lens.height / 2)
        // Anything else is no lens but a mistake: then the film's own.
        guard zoom.isFinite, abs(zoom - 1) < 0.1, hypot(beside.dx, beside.dy) < 40 else {
            return Picture(data: data, zoom: 1, beside: .zero, small: small)
        }
        return Picture(data: data, zoom: zoom, beside: beside, small: small)
    }
}

/// Retains at most ONE warm `MKMapView` strictly across „Nochmal“ replays (`forReplay == true`) and purges immediately
/// on film close or iOS `MemoryPressure` (`M3a`, `M3b`, `O8`, `K4`).
@MainActor
final class FilmWarmMapPool {
    static let shared = FilmWarmMapPool()

    private var warmView: MKMapView?

    private init() {
        MemoryPressure.shared.register("filmWarmMap", owner: self) { $0.purge() }
    }

    func acquire(size: CGSize) -> MKMapView {
        if let view = warmView {
            warmView = nil
            view.frame = CGRect(origin: .zero, size: size)
            view.overrideUserInterfaceStyle = .unspecified
            return view
        }
        return MKMapView(frame: CGRect(origin: .zero, size: size))
    }

    func release(_ view: MKMapView, owner: any MKMapViewDelegate, forReplay: Bool) {
        if view.delegate === owner || view.delegate == nil {
            view.delegate = nil
            view.removeOverlays(view.overlays)
            view.removeAnnotations(view.annotations)
            view.overrideUserInterfaceStyle = .unspecified
        }
        if forReplay {
            warmView = view
        } else if warmView === view || !forReplay {
            warmView = nil
        }
    }

    func purge() {
        warmView?.delegate = nil
        if let warmView {
            warmView.removeOverlays(warmView.overlays)
            warmView.removeAnnotations(warmView.annotations)
        }
        warmView = nil
    }
}

/// The first of several answers wins, later ones are dropped: Apple's completion handler or the time limit (second check of
/// the film update 21.12.2026, M6). `give` says whether this answer was the first.
final class FilmFirstAnswer<Value: Sendable>: Sendable {
    private struct Box {
        var continuation: CheckedContinuation<Value, Never>?
        var pending: Value?
        var done = false
    }

    private let state = Mutex(Box())

    func wait(_ continuation: CheckedContinuation<Value, Never>) {
        let early: Value? = state.withLock { box in
            if box.done, let value = box.pending { box.pending = nil; return value }
            box.continuation = continuation
            return nil
        }
        if let early { continuation.resume(returning: early) }
    }

    @discardableResult
    func give(_ value: Value) -> Bool {
        let waiting: (first: Bool, continuation: CheckedContinuation<Value, Never>?) = state.withLock { box in
            guard !box.done else { return (false, nil) }
            box.done = true
            guard let continuation = box.continuation else { box.pending = value; return (true, nil) }
            box.continuation = nil
            return (true, continuation)
        }
        waiting.continuation?.resume(returning: value)
        return waiting.first
    }
}
