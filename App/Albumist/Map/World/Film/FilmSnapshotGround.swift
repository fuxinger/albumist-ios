import MapKit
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
        // Known already (the Mac proof's trip): nothing to ask.
        guard enabled, !stops.isEmpty, !stops.contains(where: \.hasDetailed3D) else { return stops }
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
/// (JPEG, on the iPhone's storage: `BytesAside`) and unpacked only shortly before their flight; kept for „Nochmal“ and the next time (one
/// trip, `M3c`), gone with another trip's film and on `MemoryPressure`.
@MainActor
final class FilmSnapshotGround {
    static let shared = FilmSnapshotGround()

    struct Picture: Sendable {
        let data: Data
        /// It lies on the iPhone's storage (`BytesAside`), so it takes no memory.
        var isAside = false
        /// How much larger than the film's lens says Apple took it, and how far beside its middle, points.
        var zoom: Double
        var beside: CGVector
        /// In small, for its colours beside the others' (`FilmGroundTone`).
        var small: FilmGroundTone.Small?
        /// The layer that takes away its veil (`FilmGroundVeil`).
        var veil: FilmGroundVeil.Layer?
        /// How much of it is missing: Apple's empty grey tiles (`FilmGroundBlank`), 0 ... 1.
        var blank = 0.0
        var isPatchy: Bool { blank > FilmGroundBlank.least }
    }

    static let timeLimit: Duration = .seconds(10)
    /// Taken this many times as wide and high as the screen and then made as small as it (`FilmSoftPicture.smaller`): Apple's map
    /// brings finer pictures of the ground for it. 1 until its time is measured; the Mac proof of 22.12.2026 takes 1.5 (Fuchs:
    /// „Nachschärfen kann man den anderen Teil nicht oder?“).
    static var larger = 1.0
    /// Only those that show at least so long (seconds): on the way down or up each lies there for a third of a second, too short to be
    /// looked at (23 of the Tuscany film's 59 are left; all of them took 47 instead of 31 s to load, run 51122725380).
    static let lingers = 1.0
    /// This many at once.
    static let atOnce = 2

    private(set) var shots: [FilmGroundShot] = []
    private(set) var pictures: [Int: Picture] = [:]
    /// The unpacked pictures, those of the flight now and next: with their veil, and without (`FilmGroundVeil.lifted`).
    private(set) var images: [Int: CGImage] = [:]
    private(set) var unveiled: [Int: CGImage] = [:]
    private(set) var ready: Set<Int> = []
    private var time = 0.0
    private var asked: [Int: Int] = [:]
    /// Those Apple is asked for a second time, as a piece of them was missing.
    private(set) var askedAgain: Set<Int> = []
    private var unpacking: Set<Int> = []
    private var looks = FilmGroundLooks()
    /// How often a picture could not be unpacked: after twice the map shows in its place.
    private var failed: [Int: Int] = [:]
    private var running: [Int: MKMapSnapshotter] = [:]
    private var drawn = false
    private var scale = 1.0
    /// Counts up with every new film: what comes for the one before is dropped.
    private var round = 0
    /// The film the pictures are for, by its number: one that closes late never rests the next one's (`TripFlightView`).
    private(set) var film = 0
    /// How long the pictures took together, seconds.
    private var spent = 0.0
    #if DEBUG
    var log: (@MainActor (String) -> Void)?
    private(set) var started = 0.0
    #endif

    private init() {
        MemoryPressure.shared.register("filmSnapshot", owner: self) { $0.makeRoom() }
    }

    /// Every picture is taken, or did not come twice, and those the film shows first are unpacked: it may set off (`FilmPlayback.frame`).
    var isComplete: Bool { running.isEmpty && unpacking.isEmpty && !shots.indices.contains(where: isOpen) }
    /// How many of them are there, 0 ... 1 (`FilmPlayback.loaded`).
    var share: Double { shots.isEmpty ? 1 : Double(pictures.count) / Double(shots.count) }
    /// How long one took on average, for the diagnostics; nil without any.
    var seconds: Double? { pictures.isEmpty ? nil : spent / Double(pictures.count) }

    /// The pictures with a piece missing, and when the film shows them, for the report.
    var blanks: [FilmBareMeasurement.Blank] {
        pictures.compactMap { index, picture in
            guard picture.isPatchy, shots.indices.contains(index) else { return nil }
            return .init(second: shots[index].from, share: max(Int((picture.blank * 100).rounded()), 1))
        }
    }

    /// Whether a flight wants a picture at the film's `time` that is not there.
    func isLate(at time: Double) -> Bool {
        shots.indices.contains { shots[$0].from <= time && time < shots[$0].flies && !ready.contains($0) }
    }

    /// Memory is short. Pictures on the iPhone's storage take none, only the few unpacked ones do, and those the film needs now: until
    /// 24.12.2026 all of them went, and every later flight of that film showed Apple's map alone, grey where it had not loaded.
    private func makeRoom() {
        // In its first second the film has none yet: there is nothing to give, and what it ordered stays ordered (finding Z624).
        guard !pictures.isEmpty else { return }
        guard pictures.values.allSatisfy(\.isAside) else { return clear() }
        follow(time)
    }

    func clear() {
        round += 1
        running.values.forEach { $0.cancel() }
        running = [:]
        shots = []
        (pictures, images, unveiled) = ([:], [:], [:])
        ready = []
        asked = [:]
        askedAgain = []
        unpacking = []
        spent = 0
        forget()
    }

    /// The film is closed. Its pictures take no memory where they wait, so they stay for the next time: the same trip's film sets off at once
    /// then, where it stood in its clouds for up to 8 s after the short album (Z551).
    func rest() {
        guard !pictures.isEmpty, pictures.values.allSatisfy(\.isAside) else { return clear() }
        round += 1
        running.values.forEach { $0.cancel() }
        running = [:]
        (images, unveiled, ready, unpacking) = ([:], [:], [], [])
        forget()
    }

    /// Begins to take `shots`; those of the same film taken before stay („Nochmal“).
    func take(_ shots: [FilmGroundShot], scale: Double, drawn: Bool) {
        time = 0
        film += 1
        if self.shots != shots || self.drawn != drawn || self.scale != scale { clear() }
        self.shots = shots
        self.scale = scale
        self.drawn = drawn
        asked = asked.filter { pictures[$0.key] != nil || running[$0.key] != nil }
        // What came too late for its flight the last time is there now.
        forget()
        #if DEBUG
        started = CACurrentMediaTime()
        #endif
        next()
        unpack()
    }

    private func forget() {
        looks = FilmGroundLooks()
        failed = [:]
    }

    /// The film is at `time`: the pictures it needs soon are unpacked, those behind it packed away.
    func follow(_ time: Double) {
        guard !shots.isEmpty else { return }
        self.time = time
        let needed = FilmGroundCover.needed(shots, at: time)
        for index in ready where !needed.contains(index) {
            images[index] = nil
            unveiled[index] = nil
            ready.remove(index)
        }
        unpack()
    }

    private func unpack() {
        for index in FilmGroundCover.needed(shots, at: time) {
            guard let data = pictures[index]?.data, !ready.contains(index), !unpacking.contains(index), failed[index, default: 0] < 2,
                  time > 0 || isWhole(index) else { continue }
            unpacking.insert(index)
            let round = self.round, foot = FilmGroundPlace.foot / shots[index].lens.height
            let look = looks.look(index, of: shots, small: pictures.compactMapValues(\.small), veils: pictures.compactMapValues(\.veil))
            #if DEBUG
            log?("FILM_LOOK shot=\(index) veiled=\(look.veiled.note) clear=\(look.clear.note)")
            #endif
            // One without a veil looks the same twice.
            let both = look.veiled == look.clear ? [look.veiled] : [look.veiled, look.clear]
            Task {
                let taken = await FilmSoftPicture.unpacked(data, foot: foot, looks: both)
                guard round == self.round else { return }
                unpacking.remove(index)
                guard let taken else {
                    failed[index, default: 0] += 1
                    return
                }
                images[index] = taken.first
                unveiled[index] = taken.count > 1 ? taken.last : nil
                ready.insert(index)
            }
        }
    }

    /// None of the flight of picture `index` is still to come. Before the film sets off they wait for each other, as they are made to
    /// fit beside each other: in recording 51087547003 the first flight kept its veil, worked out when its first picture came.
    private func isWhole(_ index: Int) -> Bool {
        let flight = FilmGroundTone.flights(shots).first { $0.contains(index) }
        return flight?.contains { running[$0] != nil || isOpen($0) } == false
    }

    /// The film still needs picture `index`, and it was asked for less than twice.
    private func isOpen(_ index: Int) -> Bool {
        pictures[index]?.isPatchy != false && running[index] == nil && asked[index, default: 0] < 2 && shots[index].until > time + 0.5
    }

    /// Takes the next pictures the film still needs.
    private func next() {
        while running.count < Self.atOnce {
            let open = shots.indices.filter(isOpen)
            guard let index = open.min(by: { (asked[$0, default: 0], $0) < (asked[$1, default: 0], $1) }) else { return }
            asked[index, default: 0] += 1
            if pictures[index] != nil { askedAgain.insert(index) }
            capture(index)
        }
    }

    /// A still of Apple's map as the film's own map looks (`FilmMap`).
    static func options(_ camera: FilmCamera, size: CGSize, scale: Double, drawn: Bool) -> MKMapSnapshotter.Options {
        let options = MKMapSnapshotter.Options()
        options.camera = MKMapCamera(lookingAtCenter: CLLocationCoordinate2D(latitude: camera.center.latitude, longitude: camera.center.longitude),
                                     fromDistance: camera.distance, pitch: CGFloat(camera.pitch), heading: camera.heading)
        options.size = size
        options.scale = scale
        if drawn {
            let look = MKStandardMapConfiguration(elevationStyle: .realistic, emphasisStyle: .muted)
            look.pointOfInterestFilter = .excludingAll
            options.preferredConfiguration = look
            options.traitCollection = UITraitCollection(userInterfaceStyle: .light)
        } else {
            options.preferredConfiguration = MKImageryMapConfiguration(elevationStyle: .realistic)
        }
        return options
    }

    private func capture(_ index: Int) {
        let shot = shots[index], camera = shot.camera, larger = shot.until - shot.from >= Self.lingers ? Self.larger : 1
        let options = Self.options(camera, size: CGSize(width: shot.lens.width * larger, height: shot.lens.height * larger), scale: scale, drawn: drawn)
        let snapshotter = MKMapSnapshotter(options: options)
        running[index] = snapshotter
        let round = self.round, drawn = self.drawn, began = CACurrentMediaTime()
        Task {
            let answer = FilmFirstAnswer<Picture?>()
            let picture: Picture? = await withCheckedContinuation { continuation in
                answer.wait(continuation)
                snapshotter.start(with: .global(qos: .userInitiated)) { snapshot, _ in
                    answer.give(snapshot.flatMap { Self.picture($0, of: shot, larger: larger, drawn: drawn) })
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
            // One that came a second time counts where less of it is missing, and only before the film shows it.
            if let picture, pictures[index].map({ picture.blank < $0.blank && !ready.contains(index) && !unpacking.contains(index) }) ?? true {
                pictures[index] = picture
            }
            if picture != nil { spent += now - began }
            #if DEBUG
            log?(String(format: "FILM_GROUND shot=%ld taken=%d ms=%.0f larger=%.1f since=%.1f kb=%ld zoom=%.4f beside=%.1f,%.1f film=%.1f mem=%ld", index,
                        picture == nil ? 0 : 1, (now - began) * 1_000, larger, now - started, (picture?.data.count ?? 0) / 1_024, picture?.zoom ?? 0,
                        picture?.beside.dx ?? 0, picture?.beside.dy ?? 0, time, FilmMemory.megabytes() ?? 0))
            #endif
            unpack()
            next()
        }
    }

    /// The picture as Apple took it: its zoom and middle, read from two points of its ground beside the middle, its colours, and
    /// what takes away its veil (a drawn map has none).
    nonisolated private static func picture(_ snapshot: MKMapSnapshotter.Snapshot, of shot: FilmGroundShot, larger: Double, drawn: Bool) -> Picture? {
        let whole = snapshot.image.cgImage
        let image = larger == 1 ? nil : whole.flatMap {
            FilmSoftPicture.smaller($0, width: Int((Double($0.width) / larger).rounded()), height: Int((Double($0.height) / larger).rounded()))
        }
        guard let data = (image.map { UIImage(cgImage: $0) } ?? snapshot.image).jpegData(compressionQuality: 0.9) else { return nil }
        let lens = shot.lens, width = Int(lens.width), height = Int(lens.height)
        let aside = BytesAside.put(data)
        var own = Picture(data: aside ?? data, isAside: aside != nil, zoom: 1, beside: .zero)
        if let points = (image ?? whole).flatMap({ FilmSoftPicture.points($0, width: width, height: height) }) {
            own.small = FilmGroundTone.Small(bytes: points, wide: width, tall: height)
            own.veil = drawn ? nil : FilmGroundVeil.layer(over: points, width: width, height: height, metres: FilmGroundVeil.metres(shot))
            // A drawn map is as smooth and grey itself.
            own.blank = drawn ? 0 : FilmGroundBlank.share(points, width: width, height: height, foot: Int(FilmGroundPlace.foot))
        }
        func point(_ x: Double) -> CGPoint? {
            lens.ground(x: x, y: lens.height / 2, camera: shot.camera).map {
                snapshot.point(for: CLLocationCoordinate2D(latitude: $0.latitude, longitude: $0.longitude))
            }.map { CGPoint(x: $0.x / larger, y: $0.y / larger) }
        }
        guard let left = point(lens.width / 4), let right = point(lens.width * 3 / 4) else { return own }
        let zoom = Double(hypot(right.x - left.x, right.y - left.y)) / (lens.width / 2)
        let beside = CGVector(dx: Double(left.x + right.x) / 2 - lens.width / 2, dy: Double(left.y + right.y) / 2 - lens.height / 2)
        // Anything else is no lens but a mistake: then the film's own.
        guard zoom.isFinite, abs(zoom - 1) < 0.1, hypot(beside.dx, beside.dy) < 40 else { return own }
        own.zoom = zoom
        own.beside = beside
        return own
    }
}
