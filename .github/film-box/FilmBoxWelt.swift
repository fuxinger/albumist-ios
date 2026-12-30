import SwiftUI
import UIKit
import WebKit
import AlbumistCore
import AlbumistMap

/// The film on a ground of its own (A244): the sample film of Fuchs' own builds over the invented island (`insel`), whose page speaks and
/// reckons like the real landscape's. The page draws a magenta cross where a place lies on its ground, the app a green ring where the
/// film puts its line or marker for that place. The screen is recorded, and `own_world_proof.py` measures in the recording how far apart
/// they are: first while the film stands still at many moments, a few times with a mistake of three points planted, then while it runs,
/// then on the wide ground. The recording ends there. After it what may go wrong: the page's process ends in the film, the page does not
/// load. The recording leaves the Mac readable, so a black screen lies over everything while Apple's map could be seen (`Front`).
@MainActor
enum FilmBoxWelt {
    private struct Spot {
        var name: String
        var place: GeoCoordinate
        var at: CGPoint
    }

    /// One picture for the script: what it is of, and where the app put its rings, in points. Its name ends with the number the film
    /// clock's squares show meanwhile.
    private struct Shot: Encodable {
        var name: String
        var time: Double
        /// The screen's, in points.
        var width: Double
        var spots: [[Double]]
        var names: [String]
        /// While it runs: film time and place of the ring for the next second, to read the delay from.
        var way: [[Double]]?
    }

    private static let stills = 36, wideStills = 10, runs = 14
    /// How long the title card stays for the page, in seconds, and how long the probe waits for it.
    private static let patience = 60.0, longest = patience + 15
    private static var number = 0
    private static let rings = Rings(frame: .zero)
    private static var front: Front?
    private static var closed = false
    private static var width: Double { Double(window?.bounds.width ?? 0) }
    private static var window: UIWindow?
    /// The place the ring follows while the film runs.
    private static var followed: (leg: Int, along: Double)?

    static func run() async throws {
        let island = try XCTUnwrap(Bundle.main.url(forResource: "insel", withExtension: nil), "the invented island is missing")
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.windowLevel = .alert + 1
        self.window = window
        window.makeKeyAndVisible()
        front = Front(scene)
        // As in the film's other recordings: the simulator reckons the page's pictures without a graphics chip, and the very first page after
        // the app's start took longer than the title card stays on an iPhone (run 52302971757: more than 15 s, the film's later pages 6 to 8).
        FilmPlayer.longestLoad = patience
        // The album's page at the film's beginning has Apple's picture of the country from above, also in this film. At its end it lay there too
        // once ours had faded (run 52346474450); since then the landscape brings its own (`FilmBoxWeltAlbum`).
        TravelBookLand.drawnForTesting = { $0.width == TravelBookSheet.width ? sheet : nil }
        await part("the picture from above") { note(try await FilmBoxWeltAlbum.check(trip)) }
        await addresses("before the first page", pause: 0)
        await part("whole film") { try await wholeFilm(island) }
        await addresses("after page 1")
        await part("wide, closed early") { try await wideAndClosedEarly(island) }
        await addresses("after page 2")
        front?.end()
        print("WELT_RECORDED")
        fflush(nil)
        // While the Mac wrote the recording it heard nothing for 150 s, and the next film was over before (run 52369436314).
        await part("the recording is written") {
            try await until("the recording is written", 240) { FileManager.default.fileExists(atPath: folder.appendingPathComponent("geschrieben").path) }
        }
        await part("the page ended") { try await endedPage(island) }
        await addresses("after page 3")
        await part("no page") { try await wrongPage() }
        await addresses("after page 4")
        nothingGrows()
        window.isHidden = true
    }

    /// One film that fails does not hide what the others show: a Mac run is dear.
    private static func part(_ name: String, _ play: () async throws -> Void) async {
        note("begins: \(name)")
        do { try await play() } catch {
            FilmBoxChecks.failures.append("\(name): \(error)")
            if let player = FilmPlayer.watched { try? await close(player) }
        }
    }

    // MARK: Addresses

    /// Before the first page, then after each (crash of 28.12., 19:23: the app had memory left, but no addresses).
    private static var spaces: [AddressSpace] = []
    private static var known: Set<UInt64> = []

    /// What the films' pages leave behind: the app's memory and addresses now, and what changed since before the first page and since the last
    /// call. `pause`: the seconds the system gets to take back what a closed film had. A Mac has far more addresses than an iPhone, and
    /// WebKit takes its blocks by that: here counts what stays and how it grows, not how much is left.
    private static func addresses(_ when: String, pause: Double = 4) async {
        try? await Task.sleep(for: .seconds(pause))
        let began = CACurrentMediaTime()
        guard let now = AddressSpace.now() else { return note("addresses \(when): the system does not say") }
        let took = (CACurrentMediaTime() - began) * 1_000, regions = AddressSpace.list()
        note(String(format: "addresses %@: memory %ld MB, read in %.1f ms; %@", when, FilmMemory.megabytes() ?? -1, took, now.line))
        if let first = spaces.first, let last = spaces.last {
            note("addresses \(when), since before the first page: \(now.change(since: first))")
            note("addresses \(when), since the page before: \(now.change(since: last))")
        }
        // The large blocks that are new; the first call only learns which there are.
        let large = regions.filter { $0.size >= 64 << 20 && !known.contains($0.start) }.sorted { $0.size > $1.size }
        for region in large where !spaces.isEmpty { note("addresses \(when), new block: \(region.size >> 20) MB, tag \(region.tag)") }
        known.formUnion(large.map(\.start))
        spaces.append(now)
    }

    /// The first page's WebKit stays for good, but no later film may leave anything behind (run 52369436314: 6 MB after three more).
    private static func nothingGrows() {
        guard spaces.count > 2, let last = spaces.last else { return XCTAssertEqual(spaces.count, 5, "the addresses were not read") }
        let grown = spaces[1].free - last.free
        note("addresses: \(grown) MB more taken after \(spaces.count - 2) more films")
        XCTAssertEqual(grown < 128, true, "\(grown) MB of addresses stay taken after \(spaces.count - 2) more films")
    }

    // MARK: The films

    private static func wholeFilm(_ island: URL) async throws {
        // Eight runs needed 1.5 to 3.8 s for the page's last picture, two 8.1 and 6.8 s: then the app rightly took Apple's, and the runs showed
        // nothing of the album (52697967686, 52703416585). How long the film waits at most is tested on Linux (`theFilmWaitsForTheLastPicture`).
        FilmPlayer.proofStand = 40
        defer { FilmPlayer.proofStand = FilmTimeline.longestStand }
        let player = try await film(OwnWorldFiles(all: island), look: .own, album: true), own = try XCTUnwrap(player.own)
        try await until("the own ground shows", longest) { own.state == .shows && player.playback.time > 0 }
        note("ready=\(own.measurement.ready ?? -1) flight=\(own.measurement.flight ?? -1) legs=\(player.flight.route.legs.count)")
        try await network(own)
        player.pause()
        // The same question as at the film's end, while nothing else is going on: what this Mac needs for it anyway.
        for _ in 0..<3 {
            let asked = CACurrentMediaTime(), answer = OwnWorldMessage.Picture(await own.look(OwnWorldWord.picture))
            note("picture at a stand after \(Int((CACurrentMediaTime() - asked) * 1_000)) ms (waited \(answer?.waited ?? -1), made \(answer?.made ?? -1))")
        }
        try await inFront(player, own) {
            try await measure(player, own, "still", stills, planted: true)
            player.resume()
            try await measureRunning(player, own)
        }
        _ = await own.look("window.welt.probe([]); return 1")
        // Pictures of the film as it is, to be looked at.
        while !player.isFinished, !closed {
            try await look("film", player)
            // Closer together where a photo comes out of its light or goes back into it.
            if !isLanding(player) { try await Task.sleep(for: .seconds(2.5)) }
        }
        XCTAssertEqual(own.measurement.problem, nil, "the own ground failed")
        XCTAssertEqual(own.measurement.hasLastPicture, true, "Apple's map lies in the closing album, not the own ground")
        XCTAssertEqual(own.measurement.hasOwnPage, true, "the closing album's page has Apple's picture, not the own ground's")
        // Drawn ahead while the camera rests, and how long the main thread took to lay it in (Z517, K1).
        note(player.measurement.book?.line ?? "no album")
        XCTAssertEqual(player.measurement.book?.endAhead != nil, true, "the film's last picture was not drawn ahead")
        XCTAssertEqual(own.measurement.strays, 0, "the film's camera strayed from the page's")
        XCTAssertEqual(own.measurement.drawsLine, true, "the page does not draw the film's line")
        landed(own, stops: player.flight.visits.count { $0.pass == nil })
        try await Task.sleep(for: .seconds(3))
        try await look("ende", player)
        try await close(player)
        // Three seconds after the end the report gets its last numbers.
        try await Task.sleep(for: .seconds(4))
        for line in WorldMapDiagnostics.lines() where line.contains("own world") { note(line) }
    }

    private static func isLanding(_ player: FilmPlayer) -> Bool {
        let time = player.playback.time
        return player.softLandings.keys.contains { stop in
            let visit = player.flight.visits[stop]
            return (-0.6...1.4).contains(time - visit.open) || (-0.4...1.2).contains(visit.closed - time)
        }
    }

    /// Every stop has photos here: the film ends softly in all of them, and the page puts its lights where the app's photos come from (A272).
    private static func landed(_ own: OwnWorld, stops: Int) {
        guard let photos = own.measurement.photos else { return FilmBoxChecks.failures.append("the page was not told of the photos") }
        note("photos asked=\(photos.asked) taken=\(photos.taken) hidden=\(photos.hidden) apart=\(photos.apart ?? -1)")
        XCTAssertEqual(photos.asked, stops, "the film does not end softly in every photo")
        XCTAssertEqual(photos.taken, stops, "the page did not take every photo")
        XCTAssertEqual((photos.apart ?? 99) < 1, true, "the photos grow \(photos.apart ?? -1) points beside their lights")
    }

    /// iOS ends the page's process while it shows: Apple's map plays the film on.
    private static func endedPage(_ island: URL) async throws {
        let player = try await film(OwnWorldFiles(all: island), look: .own), own = try XCTUnwrap(player.own)
        try await until("the second film's ground shows", longest) { own.state == .shows && player.playback.time > 2 }
        try end(own)
        try await until("the page's process ends", 20) { own.measurement.problem != nil }
        try await until("Apple's map comes back", 12) { own.state == nil && !player.map.isOwn && !player.map.view.isHidden }
        let before = player.playback.time
        XCTAssertEqual(own.measurement.problem, .ended)
        try await Task.sleep(for: .seconds(3))
        XCTAssertEqual(player.playback.time > before + 1, true, "the film stands still without its page")
        XCTAssertEqual(player.map.hold?.ground == nil, true, "the markers still lie on the page's ground")
        XCTAssertEqual(player.map.groundDrawsLine, false, "the film has no line any more without its page")
        try await close(player)
    }

    /// iOS ends a page's process where memory is short; here the probe does it by the process's number. Asked for it, the Mac took 2 to 176 s
    /// (runs 52320656916 to 52378722544): `pkill -f` first reads how every single process there was started.
    private static func end(_ own: OwnWorld) throws {
        let web = try XCTUnwrap(own.view.subviews.compactMap { $0 as? WKWebView }.first), number = "_webProcessIdentifier"
        guard web.responds(to: NSSelectorFromString(number)), let process = web.value(forKey: number) as? Int32, process > 0 else {
            throw XCTSkip("the page's process has no number")
        }
        let isAllowed = kill(process, SIGKILL) == 0
        note("ends the page's process: \(isAllowed ? "done" : "refused, the Mac is asked")")
        if !isAllowed { print("WELT_KILL \(process)") }
    }

    /// No page at all: the film plays over Apple's map, as without the own world.
    private static func wrongPage() async throws {
        let nothing = FileManager.default.temporaryDirectory.appendingPathComponent("leer")
        let player = try await film(OwnWorldFiles(root: nothing, names: []), look: .own), own = try XCTUnwrap(player.own)
        try await until("the film without a page starts", 60) { player.playback.time > 1 }
        XCTAssertEqual(own.measurement.problem, .page)
        XCTAssertEqual(player.map.isOwn, false)
        try await close(player)
    }

    private static func wideAndClosedEarly(_ island: URL) async throws {
        weak let gone = try await wide(island)
        FilmPlayer.watched = nil
        window?.rootViewController = UIViewController()
        try? await until("the page's world is let go", 10) { gone == nil }
        note("closed early, world gone=\(gone == nil)")
    }

    /// Apart from the look afterwards, which would find the film's player held by its own name for it.
    private static func wide(_ island: URL) async throws -> OwnWorld? {
        let player = try await film(OwnWorldFiles(all: island), look: .wide)
        try await until("the wide ground shows", longest) { player.own?.state == .shows && player.playback.time > 0 }
        player.pause()
        let own = try XCTUnwrap(player.own)
        try await inFront(player, own) { try await measure(player, own, "weit", wideStills, planted: false) }
        player.resume()
        try await close(player)
        return own
    }

    /// The sample trip with winding roads, as a landscape brings them; the last way is too short for one.
    private static var trip: OwnWorldTrip {
        var trip = OwnWorldTrip.sample
        trip.ways = zip(trip.places, trip.places.dropFirst()).map { from, to in
            (0...240).map { step in
                let along = Double(step) / 240, north = to.at[0] - from.at[0], east = to.at[1] - from.at[1]
                let aside = 0.06 * sin(along * 6 * .pi) + 0.02 * sin(along * 26 * .pi)
                return [from.at[0] + north * along - east * aside, from.at[1] + east * along + north * aside]
            }
        }
        return trip
    }

    /// The album's page from above, drawn: the invented island in its sea.
    private static let sheet: CGImage? = {
        let size = CGSize(width: 1_240, height: 900), format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: size, format: format).image { context in
            UIColor(red: 0.13, green: 0.26, blue: 0.31, alpha: 1).setFill()
            context.fill(CGRect(origin: .zero, size: size))
            UIColor(red: 0.25, green: 0.31, blue: 0.20, alpha: 1).setFill()
            context.cgContext.fillEllipse(in: CGRect(x: 270, y: 100, width: 700, height: 700))
        }.cgImage
    }()

    private static func film(_ files: OwnWorldFiles, look: OwnWorldLook, album: Bool = false) async throws -> FilmPlayer {
        let names = [["lissabon-morgen", "lissabon-gasse"], ["montalcino", "pienza"], ["lissabon-abend", "lissabon-tram"], ["san-quirico", "siena"]]
        var request = FilmRequest.ownSample(trip, title: "Insel", photos: names.map { $0.compactMap { FilmProofTests.photo(named: $0) } },
                                            page: album ? try FilmBoxWeltAlbum.page(trip) : nil)
        // A recording has no sound; the album only once, in its short form.
        request.sound = nil
        if album { TravelBookSeen.insert(FilmRequest.tripID) } else { request.book = nil }
        request.ownWorld = OwnWorld.Asked(look: look, number: 0, files: files, isWatched: true)
        FilmPlayer.watched = nil
        closed = false
        let view = TripFlightView(request: request, onClose: { closed = true }, onAgain: {}, log: { line in
            if line.hasPrefix("OWN_WORLD"), !line.contains("beat") { print("FILM_\(line.prefix(200))") }
        }, onFrame: { _ in follow() })
        window?.rootViewController = UIHostingController(rootView: view.environment(\.scenePhase, .active).id(request.id))
        front?.isClosing = false
        try await until("the film is made", 60) { FilmPlayer.watched != nil }
        note("the film is made")
        return try XCTUnwrap(FilmPlayer.watched)
    }

    private static func close(_ player: FilmPlayer) async throws {
        front?.isClosing = true
        player.stop()
        window?.rootViewController = UIViewController()
        try await Task.sleep(for: .seconds(1))
    }

    /// Every file came from the app, and nothing gets out.
    private static func network(_ own: OwnWorld) async throws {
        let others = await own.look("return performance.getEntriesByType('resource').filter(e => !e.name.startsWith('welt:')).length") as? Int
        let out = await own.look("return await fetch('https://www.apple.com/', {mode: 'no-cors'}).then(() => 1, () => 0)") as? Int
        XCTAssertEqual(others, 0, "the page asked somebody else")
        XCTAssertEqual(out, 0, "the page reached the network")
    }

    // MARK: Measuring

    /// Only the page and the app's rings, without the film's cards over them. The film's markers lie on the page, just over the crosses of
    /// their stops: unseen meanwhile (run 52302971757 missed every such cross). `placeMarks` puts them where the rings are.
    private static func inFront(_ player: FilmPlayer, _ own: OwnWorld, _ measure: () async throws -> Void) async throws {
        guard let window, let home = own.view.superview else { throw FilmBoxMissing(line: #line) }
        let front = UIView(frame: window.bounds)
        window.addSubview(front)
        front.addSubview(own.view)
        rings.frame = window.bounds
        front.addSubview(rings)
        player.map.marks.alpha = 0
        defer {
            player.map.marks.alpha = 1
            home.addSubview(own.view)
            front.removeFromSuperview()
        }
        try await measure()
    }

    private static func measure(_ player: FilmPlayer, _ own: OwnWorld, _ kind: String, _ count: Int, planted: Bool) async throws {
        let flight = player.flight, from = 0.5, to = (flight.farewell ?? flight.duration) - 0.5
        for index in 0..<count {
            let time = from + (to - from) * Double(index) / Double(count - 1), spots = stand(player, own, at: time)
            guard !spots.isEmpty else { continue }
            try await draw(spots, own)
            rings.show(spots.map(\.at))
            let names = spots.map(\.name)
            try await photograph(Shot(name: name(kind), time: time, width: width, spots: spots.map { numbers($0.at) }, names: names))
            // More than once: a recording may leave out a moment.
            if planted, index % 12 == 6 {
                let wrong = spots.map { CGPoint(x: $0.at.x + 1.8, y: $0.at.y + 2.4) }
                rings.show(wrong)
                try await photograph(Shot(name: name("fehler"), time: time, width: width, spots: wrong.map(numbers), names: names))
            }
        }
        rings.show([])
    }

    /// The film stands at `time`, as `FilmPlayer.show` has the map stand there; the places of the picture that lie well apart.
    private static func stand(_ player: FilmPlayer, _ own: OwnWorld, at time: Double) -> [Spot] {
        var frame = player.flight.frame(at: time)
        // The page's camera is the film's as it will play, turned after an open fan; this frame knows of none.
        let strays = own.measurement.strays
        frame = player.standingOnOwnWorld(frame, at: time)
        own.measurement.strays = strays
        player.map.show(frame, camera: frame.camera, time: time)
        let now = CACurrentMediaTime()
        own.follow(time: time, now: now, isRunning: false, pace: 1)
        var all: [Spot] = []
        for index in player.flight.stops.indices {
            if let at = player.map.point(ofStop: index) { all.append(Spot(name: "stop \(index)", place: player.flight.stops[index].coordinate, at: at)) }
        }
        for leg in player.flight.route.legs.indices {
            for step in 1...19 {
                let along = Double(step) / 20
                guard let place = linePlace(player, leg, along), let at = player.map.linePoint(leg, along: along, camera: frame.camera, now: now)
                else { continue }
                all.append(Spot(name: "leg \(leg) \(along)", place: place, at: CGPoint(x: at.x, y: at.y)))
            }
        }
        let room = rings.bounds.insetBy(dx: 24, dy: 72)
        return all.reduce(into: []) { kept, spot in
            if room.contains(spot.at), kept.allSatisfy({ hypot($0.at.x - spot.at.x, $0.at.y - spot.at.y) > 46 }) { kept.append(spot) }
        }
    }

    private static func linePlace(_ player: FilmPlayer, _ leg: Int, _ along: Double) -> GeoCoordinate? {
        player.map.hold.map { player.flight.route.legs[leg].shown(along: along, scale: FilmRoute.Leg.scale($0.camera, lens: $0.lens)) }
    }

    /// The page puts its crosses there and has drawn them.
    private static func draw(_ spots: [Spot], _ own: OwnWorld) async throws {
        let places = try JSONEncoder().encode(spots.map { [$0.place.latitude, $0.place.longitude] })
        let answer = await own.look("""
            window.welt.probe(JSON.parse(orte));
            return await new Promise(fertig => { let n = 0; const warte = () => ++n > 3 ? fertig(1) : requestAnimationFrame(warte); warte(); });
            """, ["orte": String(decoding: places, as: UTF8.self)])
        XCTAssertEqual(answer != nil, true, "the page did not draw the crosses")
        try await Task.sleep(for: .milliseconds(80))
    }

    /// While the film runs the page's picture comes from another process: how long after the film's own does it reach the screen?
    private static func measureRunning(_ player: FilmPlayer, _ own: OwnWorld) async throws {
        for _ in 0..<runs {
            let time = player.playback.time
            guard time < (player.flight.farewell ?? player.flight.duration) - 6 else { break }
            // The point of the line that comes nearest to the upper middle in half a second, where the ground runs fastest.
            var best: (leg: Int, along: Double, off: Double)?
            for leg in player.flight.route.legs.indices {
                for along in stride(from: 0.05, through: 0.95, by: 0.05) {
                    guard let at = place(player, own, leg, along, at: time + 0.6) else { continue }
                    let off = hypot(at.x - 200, at.y - 300)
                    if off < best?.off ?? 260 { best = (leg, along, off) }
                }
            }
            if let best, let place = linePlace(player, best.leg, best.along) {
                try await draw([Spot(name: "", place: place, at: .zero)], own)
                followed = (best.leg, best.along)
                let start = player.playback.time
                let way = stride(from: 0.0, through: 5, by: 1.0 / 60).compactMap { later in
                    self.place(player, own, best.leg, best.along, at: start + later).map { [start + later] + numbers($0) }
                }
                try await photograph(Shot(name: name("lauf"), time: start, width: width, spots: [], names: [], way: way))
                followed = nil
            }
            try await Task.sleep(for: .seconds(0.7))
        }
        rings.show([])
    }

    /// Where the film will have a point of its line at `time`.
    private static func place(_ player: FilmPlayer, _ own: OwnWorld, _ leg: Int, _ along: Double, at time: Double) -> CGPoint? {
        guard let ground = own.ground else { return nil }
        let hold = FilmGroundHold(camera: own.track.view(at: time).camera, lens: player.map.lens, share: 1, ground: ground)
        return hold.linePoint(leg, of: player.flight.route.legs[leg], along: along).map { CGPoint(x: $0.x, y: $0.y) }
    }

    /// After the film's picture, in the same moment as its own layers.
    private static func follow() {
        guard let followed, let player = FilmPlayer.watched, let hold = player.map.hold else { return }
        let at = hold.linePoint(followed.leg, of: player.flight.route.legs[followed.leg], along: followed.along)
        rings.show(at.map { [CGPoint(x: $0.x, y: $0.y)] } ?? [])
    }

    // MARK: With the script

    private static var folder: URL {
        URL(fileURLWithPath: ProcessInfo.processInfo.environment["FILM_BOX_FOLDER"] ?? NSTemporaryDirectory(), isDirectory: true)
    }

    private static func name(_ kind: String) -> String {
        number += 1
        return String(format: "%@-%03ld", kind, number)
    }

    private static func note(_ line: String) { print("FILM_WELT \(line)") }

    private static func numbers(_ at: CGPoint) -> [Double] { [Double(at.x), Double(at.y)] }

    /// The film as it is, to be looked at.
    private static func look(_ kind: String, _ player: FilmPlayer) async throws {
        guard player.map.isOwn else { return }
        try await photograph(Shot(name: name(kind), time: player.playback.time, width: width, spots: [], names: []))
    }

    /// The recording gets at least `Front.enough` pictures with the shot's number: a recording takes what changes, and the squares change
    /// with every picture of the screen, also while the film stands.
    private static func photograph(_ shot: Shot) async throws {
        try JSONEncoder().encode(shot).write(to: folder.appendingPathComponent(shot.name + ".json"))
        print("WELT_SHOT \(shot.name)")
        fflush(nil)
        CATransaction.flush()
        try await Task.sleep(for: .milliseconds(60))
        front?.show(number)
        defer { front?.show(0) }
        try await Task.sleep(for: .seconds(0.4))
        try await until("the screen's pictures of \(shot.name)", 10, every: 0.03) { front.map { $0.pictures >= Front.enough } ?? true }
    }

    private static func until(_ what: String, _ seconds: Double, every pause: Double = 0.1, _ isSo: () -> Bool) async throws {
        let end = Date().addingTimeInterval(seconds)
        while !isSo() {
            guard Date() < end else { throw XCTSkip("waited \(seconds) s: \(what)") }
            try await Task.sleep(for: .seconds(pause))
        }
    }

    /// Over the film's window: the squares with the picture's number, and black wherever Apple's map could be seen.
    @MainActor
    private final class Front: NSObject {
        static let enough = 15
        /// A film that closes lets its ground go: black at once, and no word about it.
        var isClosing = false { didSet { black.isHidden = black.isHidden && !isClosing } }
        private(set) var pictures = 0
        private let window: UIWindow, black = UIView(), strip = FilmClockStrip()
        private var link: CADisplayLink?
        private var number = 0

        init(_ scene: UIWindowScene) {
            window = UIWindow(windowScene: scene)
            super.init()
            window.windowLevel = .alert + 2
            window.isUserInteractionEnabled = false
            window.backgroundColor = .clear
            window.rootViewController = UIViewController()
            window.rootViewController?.view.backgroundColor = .clear
            black.frame = window.bounds
            black.backgroundColor = .black
            window.addSubview(black)
            window.addSubview(strip)
            window.isHidden = false
            show(0)
            let link = CADisplayLink(target: self, selector: #selector(tick))
            link.add(to: .main, forMode: .common)
            self.link = link
        }

        /// 0: between two pictures.
        func show(_ number: Int) {
            (self.number, pictures) = (number, 0)
            strip.show(Double(number))
        }

        /// The recording's end: nothing of the film shows any more.
        func end() {
            link?.invalidate()
            link = nil
            (black.isHidden, number) = (false, 0)
            strip.show(0)
        }

        @objc private func tick() {
            let player = FilmPlayer.watched
            // Without the page's last picture Apple's map lies in the closing album (run 52320656916 showed it).
            let isOwn = !isClosing && player?.map.isOwn == true && (player?.isInAlbum != true || player?.own?.measurement.hasLastPicture == true)
            if black.isHidden, !isOwn, FilmPlayer.watched != nil { note("Apple's map took over") }
            black.isHidden = isOwn
            guard number > 0 else { return }
            pictures += 1
            strip.show(Double(number) + Double(min(pictures, 999)) / 1_000)
        }
    }

    /// Four green squares round each place: the page's cross fits between them.
    private final class Rings: UIView {
        private var squares: [CALayer] = []

        override init(frame: CGRect) {
            super.init(frame: frame)
            isUserInteractionEnabled = false
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) { fatalError("not used") }

        func show(_ places: [CGPoint]) {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            while squares.count < places.count * 4 {
                let square = CALayer()
                square.backgroundColor = UIColor(red: 0, green: 1, blue: 0, alpha: 1).cgColor
                square.bounds = CGRect(x: 0, y: 0, width: 4, height: 4)
                layer.addSublayer(square)
                squares.append(square)
            }
            for (index, square) in squares.enumerated() {
                square.isHidden = index / 4 >= places.count
                guard !square.isHidden else { continue }
                let side = [(12.0, 0.0), (-12, 0), (0, 12), (0, -12)][index % 4], at = places[index / 4]
                square.position = CGPoint(x: at.x + side.0, y: at.y + side.1)
            }
            CATransaction.commit()
        }
    }
}
